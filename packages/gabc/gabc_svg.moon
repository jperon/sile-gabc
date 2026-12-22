-- SVG slice parsing for the direct renderer.
--
-- The engine emits a small, known SVG subset per system: groups with
-- translate/scale/matrix transforms, <use> references to glyph definitions
-- (<defs><g id=... class="glyph" transform=...><path d=.../>...), staff lines
-- (<line>), bars and stems (<rect>), text with <tspan> runs, and the drop cap
-- image (<image>). This module reads that subset into a flat list of drawing
-- operations with the group transforms applied, and reports the first
-- unsupported construct so the package can fall back to the external
-- renderer instead of drawing something wrong.
--
-- Plain Lua, no SILE dependency: unit-tested under bare LuaJIT.

gabc_pdf = require "gabc_pdf"

M = {}

-- Affine matrix { a, b, c, d, e, f }: x' = a x + c y + e, y' = b x + d y + f.
M.identity = -> { a: 1, b: 0, c: 0, d: 1, e: 0, f: 0 }

-- m1 after m2 (apply m2 first).
M.multiply = (m1, m2) ->
   {
      a: m1.a * m2.a + m1.c * m2.b
      b: m1.b * m2.a + m1.d * m2.b
      c: m1.a * m2.c + m1.c * m2.d
      d: m1.b * m2.c + m1.d * m2.d
      e: m1.a * m2.e + m1.c * m2.f + m1.e
      f: m1.b * m2.e + m1.d * m2.f + m1.f
   }

M.is_translation = (m) ->
   math.abs(m.a - 1) < 1e-12 and math.abs(m.b) < 1e-12 and
      math.abs(m.c) < 1e-12 and math.abs(m.d - 1) < 1e-12

-- "translate(1,2) scale(3)" -> matrix. Unknown or malformed functions
-- return nil (the caller treats the slice as unsupported).
M.parse_transform = (text) ->
   matrix = M.identity()
   return matrix if not text or text == ""
   for name, args in text\gmatch "([%a]+)%s*%(([^%)]*)%)"
      numbers = {}
      for value in args\gmatch "[%-+]?%d*%.?%d+[eE][%-+]?%d+"
         numbers[#numbers + 1] = tonumber value
      if #numbers == 0
         for value in args\gmatch "[%-+]?%d*%.?%d+"
            numbers[#numbers + 1] = tonumber value
      local local_matrix
      switch name
         when "translate"
            local_matrix = { a: 1, b: 0, c: 0, d: 1, e: numbers[1] or 0, f: numbers[2] or 0 }
         when "scale"
            sx = numbers[1] or 1
            sy = numbers[2]
            sy = sx if sy == nil
            local_matrix = { a: sx, b: 0, c: 0, d: sy, e: 0, f: 0 }
         when "matrix"
            if #numbers < 6
               return nil
            local_matrix = {
               a: numbers[1], b: numbers[2], c: numbers[3]
               d: numbers[4], e: numbers[5], f: numbers[6]
            }
         when "rotate"
            angle = math.rad numbers[1] or 0
            cos, sin = math.cos(angle), math.sin(angle)
            local_matrix = { a: cos, b: sin, c: -sin, d: cos, e: 0, f: 0 }
            if numbers[2] and numbers[3]
               cx, cy = numbers[2], numbers[3]
               local_matrix = M.multiply(
                  M.multiply({ a: 1, b: 0, c: 0, d: 1, e: cx, f: cy }, local_matrix),
                  { a: 1, b: 0, c: 0, d: 1, e: -cx, f: -cy })
         else
            return nil
      matrix = M.multiply matrix, local_matrix
   matrix

-- ---------------------------------------------------------------------------
-- Path data
-- ---------------------------------------------------------------------------

-- Tokenize a `d` attribute into command letters and numbers.
tokenize_path = (d) ->
   tokens = {}
   position = 1
   length = #d
   while position <= length
      char = d\sub position, position
      if char\match "[%s,]"
         position += 1
      elseif char\match "[MmZzLlHhVvCcSsQqTtAa]"
         tokens[#tokens + 1] = char
         position += 1
      else
         -- Anchored at `position`: no copy of the rest of the string.
         number = d\match("^[-+]?%d*%.?%d+[eE][-+]?%d+", position) or
            d\match("^[-+]?%d*%.?%d+", position) or d\match("^[-+]?%d+%.?", position)
         unless number
            return nil, "bad path number near '" .. d\sub(position, position + 11) .. "'"
         tokens[#tokens + 1] = tonumber number
         position += #number
   tokens

-- An arc segment as cubic Béziers (SVG implementation notes F.6.5).
arc_to_cubics = (out, x0, y0, rx, ry, rotation_deg, large, sweep, x, y) ->
   rx, ry = math.abs(rx), math.abs(ry)
   if rx == 0 or ry == 0 or (x0 == x and y0 == y)
      out[#out + 1] = { cmd: "C", x, y, x1: x0, y1: y0, x2: x, y2: y }
      return
   phi = math.rad rotation_deg
   cos, sin = math.cos(phi), math.sin(phi)
   dx, dy = (x0 - x) / 2, (y0 - y) / 2
   x1p = cos * dx + sin * dy
   y1p = -sin * dx + cos * dy
   lambda = (x1p * x1p) / (rx * rx) + (y1p * y1p) / (ry * ry)
   if lambda > 1
      scale = math.sqrt lambda
      rx, ry = rx * scale, ry * scale
   sign = large == sweep and -1 or 1
   num = rx * rx * ry * ry - rx * rx * y1p * y1p - ry * ry * x1p * x1p
   den = rx * rx * y1p * y1p + ry * ry * x1p * x1p
   coefficient = math.sqrt math.max(0, num / den) * sign
   cxp = coefficient * rx * y1p / ry
   cyp = -coefficient * ry * x1p / rx
   cx = cos * cxp - sin * cyp + (x0 + x) / 2
   cy = sin * cxp + cos * cyp + (y0 + y) / 2
   angle = (ux, uy, vx, vy) ->
      dot = ux * vx + uy * vy
      len = math.sqrt(ux * ux + uy * uy) * math.sqrt(vx * vx + vy * vy)
      value = math.max(-1, math.min(1, dot / (len == 0 and 1 or len)))
      a = math.acos value
      if ux * vy - uy * vx < 0 then -a else a
   theta1 = angle 1, 0, (x1p - cxp) / rx, (y1p - cyp) / ry
   delta = angle (x1p - cxp) / rx, (y1p - cyp) / ry, (-x1p - cxp) / rx, (-y1p - cyp) / ry
   if not sweep and delta > 0
      delta -= 2 * math.pi
   elseif sweep and delta < 0
      delta += 2 * math.pi
   segments = math.max 1, math.ceil math.abs(delta) / (math.pi / 2)
   step = delta / segments
   point = (t) ->
      ct, st = math.cos(t), math.sin(t)
      { cos * rx * ct - sin * ry * st + cx, sin * rx * ct + cos * ry * st + cy }
   derivative = (t) ->
      ct, st = math.cos(t), math.sin(t)
      { -cos * rx * st - sin * ry * ct, -sin * rx * st + cos * ry * ct }
   t = theta1
   for index = 1, segments
      t2 = t + step
      p1, dp1 = point(t), derivative(t)
      p2, dp2 = point(t2), derivative(t2)
      alpha = 4 / 3 * math.tan((t2 - t) / 4)
      out[#out + 1] = {
         cmd: "C", x: p2[1], y: p2[2]
         x1: p1[1] + alpha * dp1[1], y1: p1[2] + alpha * dp1[2]
         x2: p2[1] - alpha * dp2[1], y2: p2[2] - alpha * dp2[2]
      }
      t = t2

-- Parse a `d` attribute into subpaths: each starts with { cmd: "M" } and holds
-- L, C, Q segments (absolute coordinates; arcs become C, H/V become L,
-- S/T reflect the previous control point).
M.parse_path = (d) ->
   tokens, err = tokenize_path d or ""
   return nil, err unless tokens
   subpaths = {}
   current = nil
   x, y = 0, 0
   start_x, start_y = 0, 0
   last_cmd = nil
   last_cx, last_cy = nil, nil
   -- One shared set of segment coordinates: a `local` inside a branch would
   -- shadow the others and leave the next command reading nils.
   nx, ny, x1, y1, x2, y2 = nil, nil, nil, nil, nil, nil
   command = nil
   index = 1
   while index <= #tokens
      token = tokens[index]
      if type(token) == "string"
         command = token
         index += 1
         if command == "Z" or command == "z"
            if current
               current[#current + 1] = { cmd: "Z" }
               current = nil
            x, y = start_x, start_y
            last_cmd = "Z"
         continue
      -- implicit repeat: after M/m the next pairs are L/l
      relative = command\match("[a-z]") != nil
      upper = command\upper!
      value = (n) -> tonumber tokens[index + n - 1]
      if upper == "M"
         nx, ny = value(1), value(2)
         if relative then nx, ny = x + nx, y + ny
         x, y = nx, ny
         start_x, start_y = x, y
         current = { { cmd: "M", x: x, y: y } }
         subpaths[#subpaths + 1] = current
         index += 2
         command = relative and "l" or "L"
         last_cmd = "M"
      elseif upper == "L" or upper == "H" or upper == "V"
         if upper == "L"
            nx, ny = value(1), value(2)
            if relative then nx, ny = x + nx, y + ny
            index += 2
         elseif upper == "H"
            nx = value(1)
            nx = x + nx if relative
            ny = y
            index += 1
         else
            ny = value(1)
            ny = y + ny if relative
            nx = x
            index += 1
         current = { { cmd: "M", x: x, y: y } } unless current
         current[#current + 1] = { cmd: "L", x: nx, y: ny }
         x, y = nx, ny
         last_cmd = upper
      elseif upper == "C" or upper == "S"
         if upper == "C"
            x1, y1, x2, y2, nx, ny = value(1), value(2), value(3), value(4), value(5), value(6)
            if relative
               x1, y1, x2, y2, nx, ny = x + x1, y + y1, x + x2, y + y2, x + nx, y + ny
            index += 6
         else
            x2, y2, nx, ny = value(1), value(2), value(3), value(4)
            if relative
               x2, y2, nx, ny = x + x2, y + y2, x + nx, y + ny
            if last_cmd == "C" or last_cmd == "S"
               x1, y1 = 2 * x - last_cx, 2 * y - last_cy
            else
               x1, y1 = x, y
            index += 4
         last_cx, last_cy = x2, y2
         current = { { cmd: "M", x: x, y: y } } unless current
         current[#current + 1] = { cmd: "C", x1: x1, y1: y1, x2: x2, y2: y2, x: nx, y: ny }
         x, y = nx, ny
         last_cmd = "C"
      elseif upper == "Q" or upper == "T"
         if upper == "Q"
            x1, y1, nx, ny = value(1), value(2), value(3), value(4)
            if relative
               x1, y1, nx, ny = x + x1, y + y1, x + nx, y + ny
            index += 4
         else
            nx, ny = value(1), value(2)
            if relative then nx, ny = x + nx, y + ny
            if last_cmd == "Q" or last_cmd == "T"
               x1, y1 = 2 * x - last_cx, 2 * y - last_cy
            else
               x1, y1 = x, y
            index += 2
         last_cx, last_cy = x1, y1
         current = { { cmd: "M", x: x, y: y } } unless current
         current[#current + 1] = { cmd: "Q", x1: x1, y1: y1, x: nx, y: ny }
         x, y = nx, ny
         last_cmd = "Q"
      elseif upper == "A"
         rx, ry, rotation = value(1), value(2), value(3)
         large, sweep, nx, ny = value(4), value(5), value(6), value(7)
         if relative then nx, ny = x + nx, y + ny
         current = { { cmd: "M", x: x, y: y } } unless current
         arc_to_cubics current, x, y, rx, ry, rotation, large != 0, sweep != 0, nx, ny
         x, y = nx, ny
         index += 7
         last_cmd = "A"
      else
         return nil, "unsupported path command '" .. tostring(command) .. "'"
   subpaths

-- ---------------------------------------------------------------------------
-- XML
-- ---------------------------------------------------------------------------

-- Minimal XML reader for the engine's output: elements, attributes and text
-- content. Comments, the XML declaration and processing instructions are
-- skipped. Returns the root node { tag, attrs, children, text }.

-- XML entity decoding of text and attribute values.
-- A Unicode code point as UTF-8 bytes (string.char only takes bytes).
utf8_char = (code) ->
   return string.char code if code < 0x80
   if code < 0x800
      return string.char 0xC0 + math.floor(code / 64), 0x80 + code % 64
   if code < 0x10000
      return string.char 0xE0 + math.floor(code / 4096),
         0x80 + math.floor(code / 64) % 64, 0x80 + code % 64
   string.char 0xF0 + math.floor(code / 262144),
      0x80 + math.floor(code / 4096) % 64, 0x80 + math.floor(code / 64) % 64,
      0x80 + code % 64

M.decode_entities = (text) ->
   return text unless text and text\find "&", 1, true
   text\gsub "&(#?[%w]+);", (entity) ->
      return "&" if entity == "amp"
      return "<" if entity == "lt"
      return ">" if entity == "gt"
      return '"' if entity == "quot"
      return "'" if entity == "apos"
      hex = entity\match "^#x(%x+)$"
      return utf8_char(tonumber(hex, 16)) if hex
      decimal = entity\match "^#(%d+)$"
      return utf8_char(tonumber(decimal)) if decimal
      "&" .. entity .. ";"

-- Colour attribute to an RGB triplet and whether it is understood. nil for
-- no paint ("none"); the lyric sentinel colours are drawn black, like the
-- PDF rewrite of the rsvg path does.
BLACK = { 0, 0, 0 }

sentinel_colors = {}
for sentinel in *gabc_pdf.SENTINELS
   sentinel_colors[sentinel] = true

parse_color = (text) ->
   text = (text or "")\match "^%s*(.-)%s*$"
   return nil, true if text == "none" or text == "transparent"
   return BLACK, true if text == "" or text == "black" or text == "#000" or
      text == "#000000" or sentinel_colors[text]
   return { 255, 255, 255 }, true if text == "white" or text == "#fff" or
      text == "#ffffff"
   hex = text\match "^#(%x%x%x%x?%x?%x?)$"
   if hex
      if #hex == 3
         r, g, b = hex\match "(%x)(%x)(%x)"
         hex = r .. r .. g .. g .. b .. b
      rgb = gabc_pdf.hex_rgb "#" .. hex
      return { rgb[1] * 255, rgb[2] * 255, rgb[3] * 255 }, true
   r, g, b = text\match "^rgb%(%s*(%d+)%s*,%s*(%d+)%s*,%s*(%d+)%s*%)$"
   return { tonumber(r), tonumber(g), tonumber(b) }, true if r
   nil, false

M.parse_color = parse_color
M.BLACK = BLACK

M.parse_xml = (source) ->
   root = nil
   stack = {}
   depth = 0
   current = nil
   position = 1
   length = #source
   append_text = (piece) ->
      return if piece == ""
      if current.text == ""
         current.text = piece
      else
         current.text = current.text .. piece
   while position <= length
      lt = source\find "<", position, true
      if not lt
         if current
            append_text M.decode_entities(source\sub(position))
         break
      if lt > position and current
         append_text M.decode_entities(source\sub(position, lt - 1))
      second = source\byte lt + 1
      if second == 33 and source\byte(lt + 2) == 45 and source\byte(lt + 3) == 45
         -- "<!--"
         closing = source\find "-->", lt + 4, true
         return nil, "unterminated comment" unless closing
         position = closing + 3
         continue
      if second == 63
         -- "<?"
         closing = source\find "?>", lt + 2, true
         return nil, "unterminated declaration" unless closing
         position = closing + 2
         continue
      -- Find the closing '>', hopping from one delimiter to the next and
      -- skipping quoted values (their '>' is not the end of the tag).
      gt = nil
      scan = lt + 1
      while not gt
         found = source\find "[\"'>]", scan
         return nil, "unterminated tag" unless found
         char = source\sub found, found
         if char == ">"
            gt = found
         else
            closing = source\find char, found + 1, true
            return nil, "unterminated tag" unless closing
            scan = closing + 1
      raw = source\sub lt + 1, gt - 1
      if raw\sub(1, 1) == "/"
         unless current and current.tag == raw\match "^/%s*([^%s]+)"
            return nil, "mismatched closing tag " .. raw
         stack[depth] = nil
         depth -= 1
         current = stack[depth]
      else
         self_closing = raw\sub(-1) == "/"
         raw = raw\sub(1, -2) if self_closing
         tag, rest = raw\match "^%s*([^%s]+)(.*)$"
         node = { tag: tag, attrs: {}, children: {}, text: "" }
         for name, value in rest\gmatch '([%w:_%-]+)%s*=%s*"([^"]*)"'
            node.attrs[name] = M.decode_entities value
         -- A single-quoted attribute needs an apostrophe: without one the
         -- second pattern could only fail, one attempt per byte of the tag.
         if rest\find "'", 1, true
            for name, value in rest\gmatch "([%w:_%-]+)%s*=%s*'([^']*)'"
               node.attrs[name] = M.decode_entities value
         if current
            current.children[#current.children + 1] = node
         elseif not root
            root = node
         unless self_closing
            depth += 1
            stack[depth] = node
            current = node
      position = gt + 1
   return nil, "no root element" unless root
   root

-- ---------------------------------------------------------------------------
-- Slice
-- ---------------------------------------------------------------------------

-- Elements the direct renderer knows how to draw.
supported_tags = {
   svg: true, g: true, defs: true, use: true, path: true, rect: true
   line: true, text: true, tspan: true, image: true
}

-- Axis-aligned box { x0, y0, x1, y1 } of points { { x, y }, ... }, nil if none.
M.bounds_of_points = (points) ->
   x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
   for point in *points
      x, y = point[1], point[2]
      x0 = x if x < x0
      y0 = y if y < y0
      x1 = x if x > x1
      y1 = y if y > y1
   return nil if x0 == math.huge
   { x0: x0, y0: y0, x1: x1, y1: y1 }

-- Box of parsed path segments (control points included: conservative).
M.subpath_bounds = (subpaths) ->
   points = {}
   for subpath in *subpaths
      for segment in *subpath
         if segment.x != nil
            points[#points + 1] = { segment.x, segment.y }
         if segment.x1 != nil
            points[#points + 1] = { segment.x1, segment.y1 }
         if segment.x2 != nil
            points[#points + 1] = { segment.x2, segment.y2 }
   M.bounds_of_points points

M.union_bounds = (a, b) ->
   return a unless b
   return b unless a
   {
      x0: math.min(a.x0, b.x0)
      y0: math.min(a.y0, b.y0)
      x1: math.max(a.x1, b.x1)
      y1: math.max(a.y1, b.y1)
   }

M.transform_bounds = (matrix, bounds) ->
   return nil unless bounds
   points = {}
   for x in *{ bounds.x0, bounds.x1 }
      for y in *{ bounds.y0, bounds.y1 }
         points[#points + 1] = {
            matrix.a * x + matrix.c * y + matrix.e
            matrix.b * x + matrix.d * y + matrix.f
         }
   M.bounds_of_points points

M.bounds_intersect = (bounds, left, top, right, bottom) ->
   bounds.x1 >= left and bounds.x0 <= right and
      bounds.y1 >= top and bounds.y0 <= bottom

-- Box of one glyph definition, in the definition's own coordinates (its
-- transform applied), cached per document. nil for an empty definition.
def_bounds = (document, id) ->
   cached = document.def_bounds[id]
   return cached if cached ~= nil
   bounds = nil
   error_message = nil
   def = document.defs[id]
   if def
      collect = nil
      collect = (node, matrix) ->
         for child in *node.children
            return if error_message
            if child.tag == "path"
               data = child.attrs.d or ""
               subpaths = document.paths[data]
               unless subpaths
                  subpaths, error_message = M.parse_path data
                  -- Never cache an error: another window would read it back.
                  return unless subpaths
                  document.paths[data] = subpaths
               piece = M.transform_bounds matrix, M.subpath_bounds(subpaths)
               bounds = M.union_bounds bounds, piece
            elseif child.tag == "g"
               inner = M.parse_transform child.attrs.transform
               collect child, M.multiply(matrix, inner) if inner
      collect def, (M.parse_transform(def.attrs.transform) or M.identity())
   return nil, error_message if error_message
   document.def_bounds[id] = bounds or false
   bounds

-- Read the whole SVG once into the drawing operations of the score, with
-- their boxes in the file's own coordinates. Every slice of a piece holds
-- the same operations and differs only by its viewBox, so this is the part
-- worth caching (see init.moon): M.select then keeps the window.
M.parse_document = (source) ->
   root, err = M.parse_xml source
   return nil, err unless root
   document = {
      width: tonumber root.attrs.width
      height: tonumber root.attrs.height
      defs: {}
      def_bounds: {}
      paths: {}
      ops: {}
   }
   unsupported = nil
   walk = nil
   walk = (node, ctm) ->
      return if unsupported
      unless supported_tags[node.tag]
         unsupported = "element <" .. tostring(node.tag) .. ">"
         return
      local_matrix = M.parse_transform node.attrs.transform
      unless local_matrix
         unsupported = "transform '" .. tostring(node.attrs.transform) .. "'"
         return
      here = M.multiply ctm, local_matrix
      if node.tag == "defs"
         for child in *node.children
            if child.attrs.id
               document.defs[child.attrs.id] = child
         return
      if node.tag == "g" or node.tag == "svg"
         for child in *node.children
            walk child, here
      elseif node.tag == "use"
         use_matrix = M.parse_transform node.attrs.transform
         unless use_matrix
            unsupported = "use transform '" .. tostring(node.attrs.transform) .. "'"
            return
         href = (node.attrs["xlink:href"] or node.attrs.href or "")\gsub "^#", ""
         x, y = tonumber(node.attrs.x) or 0, tonumber(node.attrs.y) or 0
         bounds, bounds_err = def_bounds document, href
         if bounds_err
            unsupported = bounds_err
            return
         if bounds
            bounds = M.transform_bounds here, {
               x0: bounds.x0 + x, y0: bounds.y0 + y
               x1: bounds.x1 + x, y1: bounds.y1 + y
            }
         document.ops[#document.ops + 1] = {
            kind: "use", id: href, x: x, y: y
            ctm: M.multiply here, use_matrix
            bounds: bounds
         }
      elseif node.tag == "path"
         -- The engine inlines the same glyph outlines in every system: parse
         -- each distinct `d` once per document.
         path_data = node.attrs.d or ""
         subpaths = document.paths[path_data]
         unless subpaths
            subpaths, path_err = M.parse_path path_data
            unless subpaths
               unsupported = path_err
               return
            document.paths[path_data] = subpaths
         document.ops[#document.ops + 1] = {
            kind: "path"
            fill: node.attrs.fill or "black"
            fill_rule: node.attrs["fill-rule"]
            ctm: here
            subpaths: subpaths
            bounds: M.transform_bounds(here, M.subpath_bounds(subpaths))
         }
      elseif node.tag == "rect"
         x, y = tonumber(node.attrs.x) or 0, tonumber(node.attrs.y) or 0
         width, height = tonumber(node.attrs.width) or 0, tonumber(node.attrs.height) or 0
         document.ops[#document.ops + 1] = {
            kind: "rect", x: x, y: y, width: width, height: height
            fill: node.attrs.fill or "black"
            ctm: here
            bounds: M.transform_bounds here, { x0: x, y0: y, x1: x + width, y1: y + height }
         }
      elseif node.tag == "line"
         x1, y1 = tonumber(node.attrs.x1) or 0, tonumber(node.attrs.y1) or 0
         x2, y2 = tonumber(node.attrs.x2) or 0, tonumber(node.attrs.y2) or 0
         document.ops[#document.ops + 1] = {
            kind: "line", x1: x1, y1: y1, x2: x2, y2: y2
            stroke: node.attrs.stroke or "black"
            stroke_width: tonumber(node.attrs["stroke-width"]) or 1
            ctm: here
            bounds: M.transform_bounds here, M.bounds_of_points { { x1, y1 }, { x2, y2 } }
         }
      elseif node.tag == "image"
         href = node.attrs["xlink:href"] or node.attrs.href
         unless href and href\match "^data:image/png;base64,"
            unsupported = "image without a PNG data URI"
            return
         x, y = tonumber(node.attrs.x) or 0, tonumber(node.attrs.y) or 0
         width, height = tonumber(node.attrs.width) or 0, tonumber(node.attrs.height) or 0
         document.ops[#document.ops + 1] = {
            kind: "image", href: href, x: x, y: y, width: width, height: height
            ctm: here
            bounds: M.transform_bounds here, { x0: x, y0: y, x1: x + width, y1: y + height }
         }
      elseif node.tag == "text"
         unless M.is_translation here
            unsupported = "text under a scaling transform"
            return
         spans = {}
         collect = nil
         collect = (element, inherited_space) ->
            for child in *element.children
               if child.tag == "tspan"
                  -- Only the span's own style: the direct renderer applies
                  -- the inheritance itself (a relative size or an em would
                  -- otherwise be resolved twice).
                  space = child.attrs["xml:space"] or inherited_space
                  spans[#spans + 1] = {
                     text: child.text
                     style: child.attrs.style or ""
                     x: tonumber child.attrs.x
                     dy: child.attrs.dy
                     class: child.attrs.class or ""
                     xml_space: space
                  }
                  collect child, space
               elseif child.tag == "text" or child.tag == "g"
                  collect child, inherited_space
         collect node, node.attrs["xml:space"]
         text_x = tonumber(node.attrs.x) or 0
         text_y = tonumber(node.attrs.y) or 0
         origin_x = here.a * text_x + here.c * text_y + here.e
         origin_y = here.b * text_x + here.d * text_y + here.f
         -- The engine emits 2^53-1 as "no position" for a repeated directive:
         -- rsvg clips it far off the page, and drawing it would overflow
         -- libtexpdf's fixed point coordinates.
         return if math.abs(origin_x) > 1e6 or math.abs(origin_y) > 1e6
         size = tonumber(node.attrs["font-size"]) or 12
         length = 0
         for span in *spans
            length += #span.text
         document.ops[#document.ops + 1] = {
            kind: "text"
            x: text_x
            y: text_y
            anchor: node.attrs["text-anchor"] or "start"
            family: node.attrs["font-family"] or ""
            size: size
            style: node.attrs.style or ""
            class: node.attrs.class or ""
            letter_spacing: tonumber(node.attrs["letter-spacing"]) or 0
            spans: spans
            ctm: here
            -- Conservative: full glyph box, the whole text to the right
            -- (anchor start), one em of margin for accents and jambages.
            bounds: {
               x0: origin_x - size
               y0: origin_y - 1.5 * size
               x1: origin_x + (length + 1) * size
               y1: origin_y + 0.8 * size
            }
         }
   walk root, M.identity()
   return nil, unsupported if unsupported
   document

-- The slice's viewBox window { minx, miny, width, height } (the file's own
-- coordinates), read from the root tag without parsing the whole SVG.
M.viewbox = (source) ->
   head = (source or "")\match "<svg[^>]*>"
   return { minx: 0, miny: 0, width: 0, height: 0 } unless head
   minx, miny, width, height = 0, 0, nil, nil
   viewbox = head\match 'viewBox="([^"]+)"'
   if viewbox
      minx, miny, width, height = viewbox\match(
         "([%-%d%.eE]+)%s+([%-%d%.eE]+)%s+([%-%d%.eE]+)%s+([%-%d%.eE]+)")
      minx, miny = tonumber(minx) or 0, tonumber(miny) or 0
      width, height = tonumber(width), tonumber(height)
   width = width or tonumber(head\match 'width="([%d%.]+)"')
   height = height or tonumber(head\match 'height="([%d%.]+)"')
   { minx: minx, miny: miny, width: width or 0, height: height or 0 }

-- The operations touching a window, in document order. An element whose box
-- does not reach the window (with a margin for what straddles it) is left
-- out: the engine's slices all hold the whole score.
M.select = (document, minx, miny, width, height, margin) ->
   margin = margin or 8
   left, top = minx - margin, miny - margin
   right, bottom = minx + width + margin, miny + height + margin
   selected = {}
   for op in *document.ops
      if not op.bounds or M.bounds_intersect(op.bounds, left, top, right, bottom)
         selected[#selected + 1] = op
   selected

-- Whether an id belongs to the NABC glyph corpus (drawn from a different
-- font-data set; the direct renderer leaves those slices to rsvg).
M.is_nabc = (id) -> ((id or "")\match "^Nabc%-") != nil

M
