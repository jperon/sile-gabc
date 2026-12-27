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

-- Pen state of one M.parse_path call, shared by the command handlers below:
-- the token list and position, the open subpath, the current and subpath
-- start points, and what the last command left for S/T reflection.
path_state = (tokens) ->
   {
      tokens: tokens
      index: 1
      command: nil
      subpaths: {}
      current: nil
      x: 0, y: 0
      start_x: 0, start_y: 0
      last_cmd: nil
      last_cx: nil, last_cy: nil
   }

path_value = (state, offset) -> tonumber state.tokens[state.index + offset - 1]

-- Open the implicit subpath of a drawing command that comes before any M.
begin_subpath = (state) ->
   unless state.current
      state.current = { { cmd: "M", x: state.x, y: state.y } }
   state.current

-- M/m: start a subpath at the point; the following pairs repeat as L/l.
path_move = (state, relative) ->
   nx, ny = path_value(state, 1), path_value(state, 2)
   if relative then nx, ny = state.x + nx, state.y + ny
   state.x, state.y = nx, ny
   state.start_x, state.start_y = nx, ny
   state.current = { { cmd: "M", x: nx, y: ny } }
   state.subpaths[#state.subpaths + 1] = state.current
   state.index += 2
   state.command = relative and "l" or "L"
   state.last_cmd = "M"

-- L/l, H/h, V/v: straight line to the point.
path_line = (state, upper, relative) ->
   -- Segment coordinates declared once per handler: a `local` inside a branch
   -- would not reach the code after it.
   nx, ny = nil, nil
   if upper == "L"
      nx, ny = path_value(state, 1), path_value(state, 2)
      if relative then nx, ny = state.x + nx, state.y + ny
      state.index += 2
   elseif upper == "H"
      nx = path_value state, 1
      nx = state.x + nx if relative
      ny = state.y
      state.index += 1
   else
      ny = path_value state, 1
      ny = state.y + ny if relative
      nx = state.x
      state.index += 1
   begin_subpath state
   state.current[#state.current + 1] = { cmd: "L", x: nx, y: ny }
   state.x, state.y = nx, ny
   state.last_cmd = upper

-- C/c, S/s: cubic curve; S reflects the previous C/S control point. The
-- command stays "C" after S, so the next S reflects it too.
path_curve = (state, upper, relative) ->
   x1, y1, x2, y2, nx, ny = nil, nil, nil, nil, nil, nil
   if upper == "C"
      x1, y1 = path_value(state, 1), path_value(state, 2)
      x2, y2 = path_value(state, 3), path_value(state, 4)
      nx, ny = path_value(state, 5), path_value(state, 6)
      if relative
         x1, y1, x2, y2 = state.x + x1, state.y + y1, state.x + x2, state.y + y2
         nx, ny = state.x + nx, state.y + ny
      state.index += 6
   else
      x2, y2 = path_value(state, 1), path_value(state, 2)
      nx, ny = path_value(state, 3), path_value(state, 4)
      if relative
         x2, y2, nx, ny = state.x + x2, state.y + y2, state.x + nx, state.y + ny
      if state.last_cmd == "C" or state.last_cmd == "S"
         x1, y1 = 2 * state.x - state.last_cx, 2 * state.y - state.last_cy
      else
         x1, y1 = state.x, state.y
      state.index += 4
   state.last_cx, state.last_cy = x2, y2
   begin_subpath state
   state.current[#state.current + 1] = { cmd: "C", x1: x1, y1: y1, x2: x2, y2: y2, x: nx, y: ny }
   state.x, state.y = nx, ny
   state.last_cmd = "C"

-- Q/q, T/t: quadratic curve; T reflects the previous Q/T control point and
-- leaves "Q" as the last command.
path_quad = (state, upper, relative) ->
   x1, y1, nx, ny = nil, nil, nil, nil
   if upper == "Q"
      x1, y1 = path_value(state, 1), path_value(state, 2)
      nx, ny = path_value(state, 3), path_value(state, 4)
      if relative
         x1, y1, nx, ny = state.x + x1, state.y + y1, state.x + nx, state.y + ny
      state.index += 4
   else
      nx, ny = path_value(state, 1), path_value(state, 2)
      if relative then nx, ny = state.x + nx, state.y + ny
      if state.last_cmd == "Q" or state.last_cmd == "T"
         x1, y1 = 2 * state.x - state.last_cx, 2 * state.y - state.last_cy
      else
         x1, y1 = state.x, state.y
      state.index += 2
   state.last_cx, state.last_cy = x1, y1
   begin_subpath state
   state.current[#state.current + 1] = { cmd: "Q", x1: x1, y1: y1, x: nx, y: ny }
   state.x, state.y = nx, ny
   state.last_cmd = "Q"

-- A/a: elliptical arc, expanded into cubic segments of the subpath.
path_arc = (state, relative) ->
   rx, ry, rotation = path_value(state, 1), path_value(state, 2), path_value(state, 3)
   large, sweep = path_value(state, 4), path_value(state, 5)
   nx, ny = path_value(state, 6), path_value(state, 7)
   if relative then nx, ny = state.x + nx, state.y + ny
   begin_subpath state
   arc_to_cubics state.current, state.x, state.y, rx, ry, rotation, large != 0, sweep != 0, nx, ny
   state.x, state.y = nx, ny
   state.index += 7
   state.last_cmd = "A"

-- Parse a `d` attribute into subpaths: each starts with { cmd: "M" } and holds
-- L, C, Q segments (absolute coordinates; arcs become C, H/V become L,
-- S/T reflect the previous control point).
M.parse_path = (d) ->
   tokens, err = tokenize_path d or ""
   return nil, err unless tokens
   state = path_state tokens
   while state.index <= #tokens
      token = tokens[state.index]
      if type(token) == "string"
         state.command = token
         state.index += 1
         if state.command == "Z" or state.command == "z"
            if state.current
               state.current[#state.current + 1] = { cmd: "Z" }
               state.current = nil
            state.x, state.y = state.start_x, state.start_y
            state.last_cmd = "Z"
         continue
      -- implicit repeat: after M/m the next pairs are L/l
      relative = state.command\match("[a-z]") != nil
      upper = state.command\upper!
      if upper == "M"
         path_move state, relative
      elseif upper == "L" or upper == "H" or upper == "V"
         path_line state, upper, relative
      elseif upper == "C" or upper == "S"
         path_curve state, upper, relative
      elseif upper == "Q" or upper == "T"
         path_quad state, upper, relative
      elseif upper == "A"
         path_arc state, relative
      else
         return nil, "unsupported path command '" .. tostring(state.command) .. "'"
   state.subpaths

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

-- Position after a comment or a declaration ("<?" ... "?>") starting at
-- `lt`, nil when the markup is neither, or nil and an error message when it
-- is unterminated.
skip_markup = (source, lt, second) ->
   if second == 33 and source\byte(lt + 2) == 45 and source\byte(lt + 3) == 45
      -- "<!--"
      closing = source\find "-->", lt + 4, true
      return nil, "unterminated comment" unless closing
      return closing + 3
   if second == 63
      -- "<?"
      closing = source\find "?>", lt + 2, true
      return nil, "unterminated declaration" unless closing
      return closing + 2
   nil

-- End of the tag starting at `lt`, hopping from one delimiter to the next and
-- skipping quoted values (their '>' is not the end of the tag). nil and an
-- error message when the tag is unterminated.
tag_end = (source, lt) ->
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
   gt

-- Attributes of a tag body into node.attrs. Double-quoted values first; a
-- single-quoted attribute needs an apostrophe: without one the second
-- pattern could only fail, one attempt per byte of the tag.
parse_attrs = (node, rest) ->
   for name, value in rest\gmatch '([%w:_%-]+)%s*=%s*"([^"]*)"'
      node.attrs[name] = M.decode_entities value
   if rest\find "'", 1, true
      for name, value in rest\gmatch "([%w:_%-]+)%s*=%s*'([^']*)'"
         node.attrs[name] = M.decode_entities value

-- One opening tag ("name attr=...") into a node, and whether it self-closes.
parse_tag = (raw) ->
   self_closing = raw\sub(-1) == "/"
   raw = raw\sub(1, -2) if self_closing
   tag, rest = raw\match "^%s*([^%s]+)(.*)$"
   node = { tag: tag, attrs: {}, children: {}, text: "" }
   parse_attrs node, rest
   node, self_closing

-- Append a text piece to the element being read.
append_text = (node, piece) ->
   return if piece == ""
   if node.text == ""
      node.text = piece
   else
      node.text = node.text .. piece

-- Close the element named by a closing tag: the new current node and depth,
-- or nil and the error when it does not match the open element.
close_element = (stack, depth, current, raw) ->
   name = raw\match "^/%s*([^%s]+)"
   unless current and current.tag == name
      return nil, nil, "mismatched closing tag " .. raw
   stack[depth] = nil
   depth -= 1
   stack[depth], depth

M.parse_xml = (source) ->
   root = nil
   stack = {}
   depth = 0
   current = nil
   position = 1
   length = #source
   while position <= length
      lt = source\find "<", position, true
      if not lt
         if current
            append_text current, M.decode_entities(source\sub(position))
         break
      if lt > position and current
         append_text current, M.decode_entities(source\sub(position, lt - 1))
      second = source\byte lt + 1
      skipped, skip_err = skip_markup source, lt, second
      return nil, skip_err if skip_err
      if skipped
         position = skipped
         continue
      gt, tag_err = tag_end source, lt
      return nil, tag_err unless gt
      raw = source\sub lt + 1, gt - 1
      if raw\sub(1, 1) == "/"
         current, depth, close_err = close_element stack, depth, current, raw
         return nil, close_err if close_err
      else
         node, self_closing = parse_tag raw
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

-- Context of one document walk: the operations being built and the first
-- unsupported construct, which stops the walk.
document_context = (document) -> { document: document, unsupported: nil }

-- Add one drawing operation to the document.
add_operation = (context, operation) ->
   ops = context.document.ops
   ops[#ops + 1] = operation

-- Subpaths of one `d` attribute, cached per document: the engine inlines the
-- same glyph outlines in every system, so each distinct `d` is parsed once.
-- Returns nil and the parse error on failure.
document_path = (context, data) ->
   paths = context.document.paths
   subpaths = paths[data]
   return subpaths if subpaths
   subpaths, err = M.parse_path data
   return nil, err unless subpaths
   paths[data] = subpaths
   subpaths

-- <defs>: every identified child is a glyph definition.
walk_defs = (context, node) ->
   for child in *node.children
      if child.attrs.id
         context.document.defs[child.attrs.id] = child

-- <use>: a reference to a definition, with its box when it has one.
walk_use = (context, node, here) ->
   use_matrix = M.parse_transform node.attrs.transform
   unless use_matrix
      return "use transform '" .. tostring(node.attrs.transform) .. "'"
   href = (node.attrs["xlink:href"] or node.attrs.href or "")\gsub "^#", ""
   x, y = tonumber(node.attrs.x) or 0, tonumber(node.attrs.y) or 0
   bounds, bounds_err = def_bounds context.document, href
   return bounds_err if bounds_err
   if bounds
      bounds = M.transform_bounds here, {
         x0: bounds.x0 + x, y0: bounds.y0 + y
         x1: bounds.x1 + x, y1: bounds.y1 + y
      }
   add_operation context, {
      kind: "use", id: href, x: x, y: y
      ctm: M.multiply here, use_matrix
      bounds: bounds
   }

-- <path>: one outline, its subpaths shared between the systems.
walk_path = (context, node, here) ->
   subpaths, err = document_path context, node.attrs.d or ""
   return err unless subpaths
   add_operation context, {
      kind: "path"
      fill: node.attrs.fill or "black"
      fill_rule: node.attrs["fill-rule"]
      ctm: here
      subpaths: subpaths
      bounds: M.transform_bounds(here, M.subpath_bounds(subpaths))
   }

-- <rect>: one filled rectangle.
walk_rect = (context, node, here) ->
   x, y = tonumber(node.attrs.x) or 0, tonumber(node.attrs.y) or 0
   width, height = tonumber(node.attrs.width) or 0, tonumber(node.attrs.height) or 0
   add_operation context, {
      kind: "rect", x: x, y: y, width: width, height: height
      fill: node.attrs.fill or "black"
      ctm: here
      bounds: M.transform_bounds here, { x0: x, y0: y, x1: x + width, y1: y + height }
   }

-- <line>: one stroked segment. Its box includes half the stroke width, in the
-- element's own units and then scaled by the ctm, so that a staff line whose
-- ink only reaches into a slice is not lost.
walk_line = (context, node, here) ->
   x1, y1 = tonumber(node.attrs.x1) or 0, tonumber(node.attrs.y1) or 0
   x2, y2 = tonumber(node.attrs.x2) or 0, tonumber(node.attrs.y2) or 0
   stroke_width = tonumber(node.attrs["stroke-width"]) or 1
   half = stroke_width / 2
   box = M.bounds_of_points { { x1, y1 }, { x2, y2 } }
   box = { x0: box.x0 - half, y0: box.y0 - half, x1: box.x1 + half, y1: box.y1 + half }
   add_operation context, {
      kind: "line", x1: x1, y1: y1, x2: x2, y2: y2
      stroke: node.attrs.stroke or "black"
      stroke_width: stroke_width
      ctm: here
      bounds: M.transform_bounds here, box
   }

-- <image>: only PNG and the deterministic PDF lettrine data URIs can be
-- drawn directly.
walk_image = (context, node, here) ->
   href = node.attrs["xlink:href"] or node.attrs.href
   unless href and (href\match("^data:image/png;base64,") or href\match("^data:application/pdf;base64,"))
      return "image without a PNG or PDF data URI"
   x, y = tonumber(node.attrs.x) or 0, tonumber(node.attrs.y) or 0
   width, height = tonumber(node.attrs.width) or 0, tonumber(node.attrs.height) or 0
   add_operation context, {
      kind: "image", href: href, x: x, y: y, width: width, height: height
      ctm: here
      bounds: M.transform_bounds here, { x0: x, y0: y, x1: x + width, y1: y + height }
   }

-- Text runs of a <text> element, in document order. Only the span's own
-- style: the direct renderer applies the inheritance itself (a relative size
-- or an em would otherwise be resolved twice).
collect_spans = (spans, element, inherited_space) ->
   for child in *element.children
      if child.tag == "tspan"
         space = child.attrs["xml:space"] or inherited_space
         spans[#spans + 1] = {
            text: child.text
            style: child.attrs.style or ""
            x: tonumber child.attrs.x
            dy: child.attrs.dy
            class: child.attrs.class or ""
            xml_space: space
         }
         collect_spans spans, child, space
      elseif child.tag == "text" or child.tag == "g"
         collect_spans spans, child, inherited_space

-- <text>: one text operation with a conservative glyph box.
walk_text = (context, node, here) ->
   unless M.is_translation here
      return "text under a scaling transform"
   spans = {}
   collect_spans spans, node, node.attrs["xml:space"]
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
   add_operation context, {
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

-- Walk one element: check it, recurse into groups, hand its tag to its handler.
-- The first error lands in context.unsupported and stops the walk.
walk_node = (context, node, ctm) ->
   return if context.unsupported
   unless supported_tags[node.tag]
      context.unsupported = "element <" .. tostring(node.tag) .. ">"
      return
   local_matrix = M.parse_transform node.attrs.transform
   unless local_matrix
      context.unsupported = "transform '" .. tostring(node.attrs.transform) .. "'"
      return
   here = M.multiply ctm, local_matrix
   if node.tag == "defs"
      walk_defs context, node
      return
   if node.tag == "g" or node.tag == "svg"
      for child in *node.children
         walk_node context, child, here
   elseif node.tag == "use"
      context.unsupported = walk_use context, node, here
   elseif node.tag == "path"
      context.unsupported = walk_path context, node, here
   elseif node.tag == "rect"
      walk_rect context, node, here
   elseif node.tag == "line"
      walk_line context, node, here
   elseif node.tag == "image"
      context.unsupported = walk_image context, node, here
   elseif node.tag == "text"
      context.unsupported = walk_text context, node, here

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
   context = document_context document
   walk_node context, root, M.identity()
   return nil, context.unsupported if context.unsupported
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

-- A box that only touches a slice edge, up to this tolerance (SVG units),
-- belongs to the neighbouring slice. The engine writes the whole score into
-- every slice and clips by viewBox, and the boundary is exactly the top of the
-- next system's highest note: drawn by both slices, it can leave a one-pixel
-- sliver at the page edge in some PDF viewers.
EDGE_TOLERANCE = 0.05

-- Whether a box reaches the [left, right] span horizontally.
horizontal_intersect = (bounds, left, right) ->
   bounds.x1 >= left and bounds.x0 <= right

-- Whether a box enters [top, bottom] vertically by more than EDGE_TOLERANCE.
-- A flat box inside the window has no penetration but is kept.
vertical_penetrates = (bounds, top, bottom) ->
   if bounds.y0 == bounds.y1
      bounds.y0 >= top and bounds.y0 <= bottom
   else
      math.min(bounds.y1, bottom) - math.max(bounds.y0, top) > EDGE_TOLERANCE

-- The operations touching a window, in document order. An element whose box
-- does not reach the window (with a margin for what straddles it) is left
-- out: the engine's slices all hold the whole score. Exact boxes (glyphs,
-- paths, rects, lines, images) must penetrate the window vertically beyond
-- EDGE_TOLERANCE; text keeps the wider margin because its box is approximate.
M.select = (document, minx, miny, width, height, margin) ->
   margin = margin or 8
   left, right = minx - margin, minx + width + margin
   -- A window without height (an SVG with no viewBox or dimensions) draws no
   -- slice boundary: keep the margin rule there.
   top, bottom = miny, miny + height
   if height <= 0
      top, bottom = miny - margin, miny + margin
   selected = {}
   for op in *document.ops
      bounds = op.bounds
      if not bounds
         selected[#selected + 1] = op
      elseif op.kind == "text"
         if M.bounds_intersect bounds, left, miny - margin, right, miny + height + margin
            selected[#selected + 1] = op
      elseif horizontal_intersect(bounds, left, right) and vertical_penetrates(bounds, top, bottom)
         selected[#selected + 1] = op
   selected

-- Whether an id belongs to the NABC glyph corpus (drawn from a different
-- font-data set; the direct renderer leaves those slices to rsvg).
M.is_nabc = (id) -> ((id or "")\match "^Nabc%-") != nil

M
