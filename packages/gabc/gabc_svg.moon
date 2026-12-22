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

M.apply = (m, x, y) ->
   { m.a * x + m.c * y + m.e, m.b * x + m.d * y + m.f }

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
         rest = d\sub position
         number = rest\match("^[-+]?%d*%.?%d+[eE][-+]?%d+") or
            rest\match("^[-+]?%d*%.?%d+") or rest\match("^[-+]?%d+%.?")
         unless number
            return nil, "bad path number near '" .. rest\sub(1, 12) .. "'"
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
M.decode_entities = (text) ->
   return text unless text and text\find "&", 1, true
   text\gsub "&(#?[%w]+);", (entity) ->
      return "&" if entity == "amp"
      return "<" if entity == "lt"
      return ">" if entity == "gt"
      return '"' if entity == "quot"
      return "'" if entity == "apos"
      hex = entity\match "^#x(%x+)$"
      return string.char(tonumber(hex, 16)) if hex
      decimal = entity\match "^#(%d+)$"
      return string.char(tonumber(decimal)) if decimal
      "&" .. entity .. ";"

M.parse_xml = (source) ->
   root = nil
   stack = {}
   position = 1
   length = #source
   while position <= length
      lt = source\find "<", position, true
      if not lt
         if stack[#stack] then
            stack[#stack].text = stack[#stack].text .. M.decode_entities(source\sub(position))
         break
      if lt > position and stack[#stack]
         stack[#stack].text = stack[#stack].text .. M.decode_entities(source\sub(position, lt - 1))
      if source\sub(lt, lt + 3) == "<!--"
         closing = source\find "-->", lt + 4, true
         return nil, "unterminated comment" unless closing
         position = closing + 3
         continue
      if source\sub(lt, lt + 1) == "<?" then
         closing = source\find "?>", lt + 2, true
         return nil, "unterminated declaration" unless closing
         position = closing + 2
         continue
      -- Find the closing '>' outside quotes.
      gt = lt + 1
      quote = nil
      while gt <= length
         char = source\sub gt, gt
         if quote
            quote = nil if char == quote
         elseif char == '"' or char == "'"
            quote = char
         elseif char == ">"
            break
         gt += 1
      return nil, "unterminated tag" if gt > length
      raw = source\sub lt + 1, gt - 1
      if raw\sub(1, 1) == "/"
         unless stack[#stack] and stack[#stack].tag == raw\sub(2)\match "^%s*([^%s]+)"
            return nil, "mismatched closing tag " .. raw
         stack[#stack] = nil
      else
         self_closing = raw\sub(-1) == "/"
         raw = raw\sub(1, -2) if self_closing
         tag, rest = raw\match "^%s*([^%s]+)(.*)$"
         node = { tag: tag, attrs: {}, children: {}, text: "" }
         for name, value in rest\gmatch '([%w:_%-]+)%s*=%s*"([^"]*)"' do
            node.attrs[name] = M.decode_entities(value)
         for name, value in rest\gmatch "([%w:_%-]+)%s*=%s*'([^']*)'" do
            node.attrs[name] = M.decode_entities(value)
         if stack[#stack]
            table.insert stack[#stack].children, node
         elseif not root
            root = node
         if not self_closing
            stack[#stack + 1] = node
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

-- Walk the tree with the current transform and collect the drawing
-- operations in document order. Defs are gathered by id for the glyph font.
M.parse = (source) ->
   root, err = M.parse_xml source
   return nil, err unless root
   -- The slice keeps the score's coordinates and clips them with its
   -- viewBox: everything is drawn in viewBox-local coordinates, like an
   -- inserted image of the slice.
   minx, miny = 0, 0
   if root.attrs.viewBox
      vx, vy = root.attrs.viewBox\match "([%-%d%.]+)%s+([%-%d%.]+)"
      minx, miny = tonumber(vx) or 0, tonumber(vy) or 0
   result = {
      width: tonumber root.attrs.width
      height: tonumber root.attrs.height
      defs: {}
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
               result.defs[child.attrs.id] = child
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
         result.ops[#result.ops + 1] = {
            kind: "use", id: href
            x: tonumber(node.attrs.x) or 0
            y: tonumber(node.attrs.y) or 0
            ctm: M.multiply here, use_matrix
         }
      elseif node.tag == "path"
         result.ops[#result.ops + 1] = {
            kind: "path", d: node.attrs.d or ""
            fill: node.attrs.fill or "black"
            fill_rule: node.attrs["fill-rule"]
            ctm: here
         }
      elseif node.tag == "rect"
         result.ops[#result.ops + 1] = {
            kind: "rect"
            x: tonumber(node.attrs.x) or 0
            y: tonumber(node.attrs.y) or 0
            width: tonumber(node.attrs.width) or 0
            height: tonumber(node.attrs.height) or 0
            fill: node.attrs.fill or "black"
            ctm: here
         }
      elseif node.tag == "line"
         result.ops[#result.ops + 1] = {
            kind: "line"
            x1: tonumber(node.attrs.x1) or 0
            y1: tonumber(node.attrs.y1) or 0
            x2: tonumber(node.attrs.x2) or 0
            y2: tonumber(node.attrs.y2) or 0
            stroke: node.attrs.stroke or "black"
            stroke_width: tonumber(node.attrs["stroke-width"]) or 1
            ctm: here
         }
      elseif node.tag == "image"
         href = node.attrs["xlink:href"] or node.attrs.href
         unless href and href\match "^data:image/png;base64,"
            unsupported = "image without a PNG data URI"
            return
         result.ops[#result.ops + 1] = {
            kind: "image"
            href: href
            x: tonumber(node.attrs.x) or 0
            y: tonumber(node.attrs.y) or 0
            width: tonumber(node.attrs.width) or 0
            height: tonumber(node.attrs.height) or 0
            ctm: here
         }
      elseif node.tag == "text"
         unless M.is_translation here
            unsupported = "text under a scaling transform"
            return
         spans = {}
         collect = nil
         collect = (element, inherited) ->
            for child in *element.children
               if child.tag == "tspan"
                  style = child.attrs.style or inherited.style or ""
                  span = {
                     text: child.text
                     style: style
                     x: tonumber child.attrs.x
                     dy: child.attrs.dy
                     class: child.attrs.class or ""
                  }
                  spans[#spans + 1] = span
                  collect child, inherited
               elseif child.tag == "text" or child.tag == "g"
                  collect child, inherited
         collect node, {}
         text_x = tonumber(node.attrs.x) or 0
         text_y = tonumber(node.attrs.y) or 0
         -- The engine emits 2^53-1 as "no position" for a repeated directive:
         -- rsvg clips it far off the page, and drawing it would overflow
         -- libtexpdf's fixed point coordinates.
         origin_x = here.a * text_x + here.c * text_y + here.e
         origin_y = here.b * text_x + here.d * text_y + here.f
         return if math.abs(origin_x) > 1e6 or math.abs(origin_y) > 1e6
         result.ops[#result.ops + 1] = {
            kind: "text"
            x: text_x
            y: text_y
            anchor: node.attrs["text-anchor"] or "start"
            family: node.attrs["font-family"] or ""
            size: tonumber(node.attrs["font-size"]) or 12
            style: node.attrs.style or ""
            class: node.attrs.class or ""
            letter_spacing: tonumber(node.attrs["letter-spacing"]) or 0
            spans: spans
            ctm: here
         }
      -- Anything else inside a known container is walked by its parent.
   walk root, { a: 1, b: 0, c: 0, d: 1, e: -minx, f: -miny }
   return nil, unsupported if unsupported
   result

-- Whether an id belongs to the NABC glyph corpus (drawn from a different
-- font-data set; the direct renderer leaves those slices to rsvg).
M.is_nabc = (id) -> ((id or "")\match "^Nabc%-") != nil

M

