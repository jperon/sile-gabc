local gabc_pdf = require("gabc_pdf")
local M = { }
M.identity = function()
  return {
    a = 1,
    b = 0,
    c = 0,
    d = 1,
    e = 0,
    f = 0
  }
end
M.multiply = function(m1, m2)
  return {
    a = m1.a * m2.a + m1.c * m2.b,
    b = m1.b * m2.a + m1.d * m2.b,
    c = m1.a * m2.c + m1.c * m2.d,
    d = m1.b * m2.c + m1.d * m2.d,
    e = m1.a * m2.e + m1.c * m2.f + m1.e,
    f = m1.b * m2.e + m1.d * m2.f + m1.f
  }
end
M.is_translation = function(m)
  return math.abs(m.a - 1) < 1e-12 and math.abs(m.b) < 1e-12 and math.abs(m.c) < 1e-12 and math.abs(m.d - 1) < 1e-12
end
M.parse_transform = function(text)
  local matrix = M.identity()
  if not text or text == "" then
    return matrix
  end
  for name, args in text:gmatch("([%a]+)%s*%(([^%)]*)%)") do
    local numbers = { }
    for value in args:gmatch("[%-+]?%d*%.?%d+[eE][%-+]?%d+") do
      numbers[#numbers + 1] = tonumber(value)
    end
    if #numbers == 0 then
      for value in args:gmatch("[%-+]?%d*%.?%d+") do
        numbers[#numbers + 1] = tonumber(value)
      end
    end
    local local_matrix
    local _exp_0 = name
    if "translate" == _exp_0 then
      local_matrix = {
        a = 1,
        b = 0,
        c = 0,
        d = 1,
        e = numbers[1] or 0,
        f = numbers[2] or 0
      }
    elseif "scale" == _exp_0 then
      local sx = numbers[1] or 1
      local sy = numbers[2]
      if sy == nil then
        sy = sx
      end
      local_matrix = {
        a = sx,
        b = 0,
        c = 0,
        d = sy,
        e = 0,
        f = 0
      }
    elseif "matrix" == _exp_0 then
      if #numbers < 6 then
        return nil
      end
      local_matrix = {
        a = numbers[1],
        b = numbers[2],
        c = numbers[3],
        d = numbers[4],
        e = numbers[5],
        f = numbers[6]
      }
    elseif "rotate" == _exp_0 then
      local angle = math.rad(numbers[1] or 0)
      local cos, sin = math.cos(angle), math.sin(angle)
      local_matrix = {
        a = cos,
        b = sin,
        c = -sin,
        d = cos,
        e = 0,
        f = 0
      }
      if numbers[2] and numbers[3] then
        local cx, cy = numbers[2], numbers[3]
        local_matrix = M.multiply(M.multiply({
          a = 1,
          b = 0,
          c = 0,
          d = 1,
          e = cx,
          f = cy
        }, local_matrix), {
          a = 1,
          b = 0,
          c = 0,
          d = 1,
          e = -cx,
          f = -cy
        })
      end
    else
      return nil
    end
    matrix = M.multiply(matrix, local_matrix)
  end
  return matrix
end
local tokenize_path
tokenize_path = function(d)
  local tokens = { }
  local position = 1
  local length = #d
  while position <= length do
    local char = d:sub(position, position)
    if char:match("[%s,]") then
      position = position + 1
    elseif char:match("[MmZzLlHhVvCcSsQqTtAa]") then
      tokens[#tokens + 1] = char
      position = position + 1
    else
      local number = d:match("^[-+]?%d*%.?%d+[eE][-+]?%d+", position) or d:match("^[-+]?%d*%.?%d+", position) or d:match("^[-+]?%d+%.?", position)
      if not (number) then
        return nil, "bad path number near '" .. d:sub(position, position + 11) .. "'"
      end
      tokens[#tokens + 1] = tonumber(number)
      position = position + #number
    end
  end
  return tokens
end
local arc_to_cubics
arc_to_cubics = function(out, x0, y0, rx, ry, rotation_deg, large, sweep, x, y)
  rx, ry = math.abs(rx), math.abs(ry)
  if rx == 0 or ry == 0 or (x0 == x and y0 == y) then
    out[#out + 1] = {
      cmd = "C",
      x,
      y,
      x1 = x0,
      y1 = y0,
      x2 = x,
      y2 = y
    }
    return 
  end
  local phi = math.rad(rotation_deg)
  local cos, sin = math.cos(phi), math.sin(phi)
  local dx, dy = (x0 - x) / 2, (y0 - y) / 2
  local x1p = cos * dx + sin * dy
  local y1p = -sin * dx + cos * dy
  local lambda = (x1p * x1p) / (rx * rx) + (y1p * y1p) / (ry * ry)
  if lambda > 1 then
    local scale = math.sqrt(lambda)
    rx, ry = rx * scale, ry * scale
  end
  local sign = large == sweep and -1 or 1
  local num = rx * rx * ry * ry - rx * rx * y1p * y1p - ry * ry * x1p * x1p
  local den = rx * rx * y1p * y1p + ry * ry * x1p * x1p
  local coefficient = math.sqrt(math.max(0, num / den) * sign)
  local cxp = coefficient * rx * y1p / ry
  local cyp = -coefficient * ry * x1p / rx
  local cx = cos * cxp - sin * cyp + (x0 + x) / 2
  local cy = sin * cxp + cos * cyp + (y0 + y) / 2
  local angle
  angle = function(ux, uy, vx, vy)
    local dot = ux * vx + uy * vy
    local len = math.sqrt(ux * ux + uy * uy) * math.sqrt(vx * vx + vy * vy)
    local value = math.max(-1, math.min(1, dot / (len == 0 and 1 or len)))
    local a = math.acos(value)
    if ux * vy - uy * vx < 0 then
      return -a
    else
      return a
    end
  end
  local theta1 = angle(1, 0, (x1p - cxp) / rx, (y1p - cyp) / ry)
  local delta = angle((x1p - cxp) / rx, (y1p - cyp) / ry, (-x1p - cxp) / rx, (-y1p - cyp) / ry)
  if not sweep and delta > 0 then
    delta = delta - (2 * math.pi)
  elseif sweep and delta < 0 then
    delta = delta + (2 * math.pi)
  end
  local segments = math.max(1, math.ceil(math.abs(delta) / (math.pi / 2)))
  local step = delta / segments
  local point
  point = function(t)
    local ct, st = math.cos(t), math.sin(t)
    return {
      cos * rx * ct - sin * ry * st + cx,
      sin * rx * ct + cos * ry * st + cy
    }
  end
  local derivative
  derivative = function(t)
    local ct, st = math.cos(t), math.sin(t)
    return {
      -cos * rx * st - sin * ry * ct,
      -sin * rx * st + cos * ry * ct
    }
  end
  local t = theta1
  for index = 1, segments do
    local t2 = t + step
    local p1, dp1 = point(t), derivative(t)
    local p2, dp2 = point(t2), derivative(t2)
    local alpha = 4 / 3 * math.tan((t2 - t) / 4)
    out[#out + 1] = {
      cmd = "C",
      x = p2[1],
      y = p2[2],
      x1 = p1[1] + alpha * dp1[1],
      y1 = p1[2] + alpha * dp1[2],
      x2 = p2[1] - alpha * dp2[1],
      y2 = p2[2] - alpha * dp2[2]
    }
    t = t2
  end
end
local path_state
path_state = function(tokens)
  return {
    tokens = tokens,
    index = 1,
    command = nil,
    subpaths = { },
    current = nil,
    x = 0,
    y = 0,
    start_x = 0,
    start_y = 0,
    last_cmd = nil,
    last_cx = nil,
    last_cy = nil
  }
end
local path_value
path_value = function(state, offset)
  return tonumber(state.tokens[state.index + offset - 1])
end
local begin_subpath
begin_subpath = function(state)
  if not (state.current) then
    state.current = {
      {
        cmd = "M",
        x = state.x,
        y = state.y
      }
    }
  end
  return state.current
end
local path_move
path_move = function(state, relative)
  local nx, ny = path_value(state, 1), path_value(state, 2)
  if relative then
    nx, ny = state.x + nx, state.y + ny
  end
  state.x, state.y = nx, ny
  state.start_x, state.start_y = nx, ny
  state.current = {
    {
      cmd = "M",
      x = nx,
      y = ny
    }
  }
  state.subpaths[#state.subpaths + 1] = state.current
  state.index = state.index + 2
  state.command = relative and "l" or "L"
  state.last_cmd = "M"
end
local path_line
path_line = function(state, upper, relative)
  local nx, ny = nil, nil
  if upper == "L" then
    nx, ny = path_value(state, 1), path_value(state, 2)
    if relative then
      nx, ny = state.x + nx, state.y + ny
    end
    state.index = state.index + 2
  elseif upper == "H" then
    nx = path_value(state, 1)
    if relative then
      nx = state.x + nx
    end
    ny = state.y
    state.index = state.index + 1
  else
    ny = path_value(state, 1)
    if relative then
      ny = state.y + ny
    end
    nx = state.x
    state.index = state.index + 1
  end
  begin_subpath(state)
  state.current[#state.current + 1] = {
    cmd = "L",
    x = nx,
    y = ny
  }
  state.x, state.y = nx, ny
  state.last_cmd = upper
end
local path_curve
path_curve = function(state, upper, relative)
  local x1, y1, x2, y2, nx, ny = nil, nil, nil, nil, nil, nil
  if upper == "C" then
    x1, y1 = path_value(state, 1), path_value(state, 2)
    x2, y2 = path_value(state, 3), path_value(state, 4)
    nx, ny = path_value(state, 5), path_value(state, 6)
    if relative then
      x1, y1, x2, y2 = state.x + x1, state.y + y1, state.x + x2, state.y + y2
      nx, ny = state.x + nx, state.y + ny
    end
    state.index = state.index + 6
  else
    x2, y2 = path_value(state, 1), path_value(state, 2)
    nx, ny = path_value(state, 3), path_value(state, 4)
    if relative then
      x2, y2, nx, ny = state.x + x2, state.y + y2, state.x + nx, state.y + ny
    end
    if state.last_cmd == "C" or state.last_cmd == "S" then
      x1, y1 = 2 * state.x - state.last_cx, 2 * state.y - state.last_cy
    else
      x1, y1 = state.x, state.y
    end
    state.index = state.index + 4
  end
  state.last_cx, state.last_cy = x2, y2
  begin_subpath(state)
  state.current[#state.current + 1] = {
    cmd = "C",
    x1 = x1,
    y1 = y1,
    x2 = x2,
    y2 = y2,
    x = nx,
    y = ny
  }
  state.x, state.y = nx, ny
  state.last_cmd = "C"
end
local path_quad
path_quad = function(state, upper, relative)
  local x1, y1, nx, ny = nil, nil, nil, nil
  if upper == "Q" then
    x1, y1 = path_value(state, 1), path_value(state, 2)
    nx, ny = path_value(state, 3), path_value(state, 4)
    if relative then
      x1, y1, nx, ny = state.x + x1, state.y + y1, state.x + nx, state.y + ny
    end
    state.index = state.index + 4
  else
    nx, ny = path_value(state, 1), path_value(state, 2)
    if relative then
      nx, ny = state.x + nx, state.y + ny
    end
    if state.last_cmd == "Q" or state.last_cmd == "T" then
      x1, y1 = 2 * state.x - state.last_cx, 2 * state.y - state.last_cy
    else
      x1, y1 = state.x, state.y
    end
    state.index = state.index + 2
  end
  state.last_cx, state.last_cy = x1, y1
  begin_subpath(state)
  state.current[#state.current + 1] = {
    cmd = "Q",
    x1 = x1,
    y1 = y1,
    x = nx,
    y = ny
  }
  state.x, state.y = nx, ny
  state.last_cmd = "Q"
end
local path_arc
path_arc = function(state, relative)
  local rx, ry, rotation = path_value(state, 1), path_value(state, 2), path_value(state, 3)
  local large, sweep = path_value(state, 4), path_value(state, 5)
  local nx, ny = path_value(state, 6), path_value(state, 7)
  if relative then
    nx, ny = state.x + nx, state.y + ny
  end
  begin_subpath(state)
  arc_to_cubics(state.current, state.x, state.y, rx, ry, rotation, large ~= 0, sweep ~= 0, nx, ny)
  state.x, state.y = nx, ny
  state.index = state.index + 7
  state.last_cmd = "A"
end
M.parse_path = function(d)
  local tokens, err = tokenize_path(d or "")
  if not (tokens) then
    return nil, err
  end
  local state = path_state(tokens)
  while state.index <= #tokens do
    local _continue_0 = false
    repeat
      local token = tokens[state.index]
      if type(token) == "string" then
        state.command = token
        state.index = state.index + 1
        if state.command == "Z" or state.command == "z" then
          if state.current then
            state.current[#state.current + 1] = {
              cmd = "Z"
            }
            state.current = nil
          end
          state.x, state.y = state.start_x, state.start_y
          state.last_cmd = "Z"
        end
        _continue_0 = true
        break
      end
      local relative = state.command:match("[a-z]") ~= nil
      local upper = state.command:upper()
      if upper == "M" then
        path_move(state, relative)
      elseif upper == "L" or upper == "H" or upper == "V" then
        path_line(state, upper, relative)
      elseif upper == "C" or upper == "S" then
        path_curve(state, upper, relative)
      elseif upper == "Q" or upper == "T" then
        path_quad(state, upper, relative)
      elseif upper == "A" then
        path_arc(state, relative)
      else
        return nil, "unsupported path command '" .. tostring(state.command) .. "'"
      end
      _continue_0 = true
    until true
    if not _continue_0 then
      break
    end
  end
  return state.subpaths
end
local utf8_char
utf8_char = function(code)
  if code < 0x80 then
    return string.char(code)
  end
  if code < 0x800 then
    return string.char(0xC0 + math.floor(code / 64), 0x80 + code % 64)
  end
  if code < 0x10000 then
    return string.char(0xE0 + math.floor(code / 4096), 0x80 + math.floor(code / 64) % 64, 0x80 + code % 64)
  end
  return string.char(0xF0 + math.floor(code / 262144), 0x80 + math.floor(code / 4096) % 64, 0x80 + math.floor(code / 64) % 64, 0x80 + code % 64)
end
M.decode_entities = function(text)
  if not (text and text:find("&", 1, true)) then
    return text
  end
  return text:gsub("&(#?[%w]+);", function(entity)
    if entity == "amp" then
      return "&"
    end
    if entity == "lt" then
      return "<"
    end
    if entity == "gt" then
      return ">"
    end
    if entity == "quot" then
      return '"'
    end
    if entity == "apos" then
      return "'"
    end
    local hex = entity:match("^#x(%x+)$")
    if hex then
      return utf8_char(tonumber(hex, 16))
    end
    local decimal = entity:match("^#(%d+)$")
    if decimal then
      return utf8_char(tonumber(decimal))
    end
    return "&" .. entity .. ";"
  end)
end
local BLACK = {
  0,
  0,
  0
}
local sentinel_colors = { }
local _list_0 = gabc_pdf.SENTINELS
for _index_0 = 1, #_list_0 do
  local sentinel = _list_0[_index_0]
  sentinel_colors[sentinel] = true
end
local parse_color
parse_color = function(text)
  text = (text or ""):match("^%s*(.-)%s*$")
  if text == "none" or text == "transparent" then
    return nil, true
  end
  if text == "" or text == "black" or text == "#000" or text == "#000000" or sentinel_colors[text] then
    return BLACK, true
  end
  if text == "white" or text == "#fff" or text == "#ffffff" then
    return {
      255,
      255,
      255
    }, true
  end
  local hex = text:match("^#(%x%x%x%x?%x?%x?)$")
  if hex then
    if #hex == 3 then
      local r, g, b = hex:match("(%x)(%x)(%x)")
      hex = r .. r .. g .. g .. b .. b
    end
    local rgb = gabc_pdf.hex_rgb("#" .. hex)
    return {
      rgb[1] * 255,
      rgb[2] * 255,
      rgb[3] * 255
    }, true
  end
  local r, g, b = text:match("^rgb%(%s*(%d+)%s*,%s*(%d+)%s*,%s*(%d+)%s*%)$")
  if r then
    return {
      tonumber(r),
      tonumber(g),
      tonumber(b)
    }, true
  end
  return nil, false
end
M.parse_color = parse_color
M.BLACK = BLACK
local skip_markup
skip_markup = function(source, lt, second)
  if second == 33 and source:byte(lt + 2) == 45 and source:byte(lt + 3) == 45 then
    local closing = source:find("-->", lt + 4, true)
    if not (closing) then
      return nil, "unterminated comment"
    end
    return closing + 3
  end
  if second == 63 then
    local closing = source:find("?>", lt + 2, true)
    if not (closing) then
      return nil, "unterminated declaration"
    end
    return closing + 2
  end
  return nil
end
local tag_end
tag_end = function(source, lt)
  local gt = nil
  local scan = lt + 1
  while not gt do
    local found = source:find("[\"'>]", scan)
    if not (found) then
      return nil, "unterminated tag"
    end
    local char = source:sub(found, found)
    if char == ">" then
      gt = found
    else
      local closing = source:find(char, found + 1, true)
      if not (closing) then
        return nil, "unterminated tag"
      end
      scan = closing + 1
    end
  end
  return gt
end
local parse_attrs
parse_attrs = function(node, rest)
  for name, value in rest:gmatch('([%w:_%-]+)%s*=%s*"([^"]*)"') do
    node.attrs[name] = M.decode_entities(value)
  end
  if rest:find("'", 1, true) then
    for name, value in rest:gmatch("([%w:_%-]+)%s*=%s*'([^']*)'") do
      node.attrs[name] = M.decode_entities(value)
    end
  end
end
local parse_tag
parse_tag = function(raw)
  local self_closing = raw:sub(-1) == "/"
  if self_closing then
    raw = raw:sub(1, -2)
  end
  local tag, rest = raw:match("^%s*([^%s]+)(.*)$")
  local node = {
    tag = tag,
    attrs = { },
    children = { },
    text = ""
  }
  parse_attrs(node, rest)
  return node, self_closing
end
local append_text
append_text = function(node, piece)
  if piece == "" then
    return 
  end
  if node.text == "" then
    node.text = piece
  else
    node.text = node.text .. piece
  end
end
local close_element
close_element = function(stack, depth, current, raw)
  local name = raw:match("^/%s*([^%s]+)")
  if not (current and current.tag == name) then
    return nil, nil, "mismatched closing tag " .. raw
  end
  stack[depth] = nil
  depth = depth - 1
  return stack[depth], depth
end
M.parse_xml = function(source)
  local root = nil
  local stack = { }
  local depth = 0
  local current = nil
  local position = 1
  local length = #source
  while position <= length do
    local _continue_0 = false
    repeat
      local lt = source:find("<", position, true)
      if not lt then
        if current then
          append_text(current, M.decode_entities(source:sub(position)))
        end
        break
      end
      if lt > position and current then
        append_text(current, M.decode_entities(source:sub(position, lt - 1)))
      end
      local second = source:byte(lt + 1)
      local skipped, skip_err = skip_markup(source, lt, second)
      if skip_err then
        return nil, skip_err
      end
      if skipped then
        position = skipped
        _continue_0 = true
        break
      end
      local gt, tag_err = tag_end(source, lt)
      if not (gt) then
        return nil, tag_err
      end
      local raw = source:sub(lt + 1, gt - 1)
      if raw:sub(1, 1) == "/" then
        local close_err
        current, depth, close_err = close_element(stack, depth, current, raw)
        if close_err then
          return nil, close_err
        end
      else
        local node, self_closing = parse_tag(raw)
        if current then
          current.children[#current.children + 1] = node
        elseif not root then
          root = node
        end
        if not (self_closing) then
          depth = depth + 1
          stack[depth] = node
          current = node
        end
      end
      position = gt + 1
      _continue_0 = true
    until true
    if not _continue_0 then
      break
    end
  end
  if not (root) then
    return nil, "no root element"
  end
  return root
end
local supported_tags = {
  svg = true,
  g = true,
  defs = true,
  use = true,
  path = true,
  rect = true,
  line = true,
  text = true,
  tspan = true,
  image = true
}
M.bounds_of_points = function(points)
  local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
  for _index_0 = 1, #points do
    local point = points[_index_0]
    local x, y = point[1], point[2]
    if x < x0 then
      x0 = x
    end
    if y < y0 then
      y0 = y
    end
    if x > x1 then
      x1 = x
    end
    if y > y1 then
      y1 = y
    end
  end
  if x0 == math.huge then
    return nil
  end
  return {
    x0 = x0,
    y0 = y0,
    x1 = x1,
    y1 = y1
  }
end
M.subpath_bounds = function(subpaths)
  local points = { }
  for _index_0 = 1, #subpaths do
    local subpath = subpaths[_index_0]
    for _index_1 = 1, #subpath do
      local segment = subpath[_index_1]
      if segment.x ~= nil then
        points[#points + 1] = {
          segment.x,
          segment.y
        }
      end
      if segment.x1 ~= nil then
        points[#points + 1] = {
          segment.x1,
          segment.y1
        }
      end
      if segment.x2 ~= nil then
        points[#points + 1] = {
          segment.x2,
          segment.y2
        }
      end
    end
  end
  return M.bounds_of_points(points)
end
M.union_bounds = function(a, b)
  if not (b) then
    return a
  end
  if not (a) then
    return b
  end
  return {
    x0 = math.min(a.x0, b.x0),
    y0 = math.min(a.y0, b.y0),
    x1 = math.max(a.x1, b.x1),
    y1 = math.max(a.y1, b.y1)
  }
end
M.transform_bounds = function(matrix, bounds)
  if not (bounds) then
    return nil
  end
  local points = { }
  local _list_1 = {
    bounds.x0,
    bounds.x1
  }
  for _index_0 = 1, #_list_1 do
    local x = _list_1[_index_0]
    local _list_2 = {
      bounds.y0,
      bounds.y1
    }
    for _index_1 = 1, #_list_2 do
      local y = _list_2[_index_1]
      points[#points + 1] = {
        matrix.a * x + matrix.c * y + matrix.e,
        matrix.b * x + matrix.d * y + matrix.f
      }
    end
  end
  return M.bounds_of_points(points)
end
M.bounds_intersect = function(bounds, left, top, right, bottom)
  return bounds.x1 >= left and bounds.x0 <= right and bounds.y1 >= top and bounds.y0 <= bottom
end
local def_bounds
def_bounds = function(document, id)
  local cached = document.def_bounds[id]
  if cached ~= nil then
    return cached
  end
  local bounds = nil
  local error_message = nil
  local def = document.defs[id]
  if def then
    local collect = nil
    collect = function(node, matrix)
      local _list_1 = node.children
      for _index_0 = 1, #_list_1 do
        local child = _list_1[_index_0]
        if error_message then
          return 
        end
        if child.tag == "path" then
          local data = child.attrs.d or ""
          local subpaths = document.paths[data]
          if not (subpaths) then
            subpaths, error_message = M.parse_path(data)
            if not (subpaths) then
              return 
            end
            document.paths[data] = subpaths
          end
          local piece = M.transform_bounds(matrix, M.subpath_bounds(subpaths))
          bounds = M.union_bounds(bounds, piece)
        elseif child.tag == "g" then
          local inner = M.parse_transform(child.attrs.transform)
          if inner then
            collect(child, M.multiply(matrix, inner))
          end
        end
      end
    end
    collect(def, (M.parse_transform(def.attrs.transform) or M.identity()))
  end
  if error_message then
    return nil, error_message
  end
  document.def_bounds[id] = bounds or false
  return bounds
end
local document_context
document_context = function(document)
  return {
    document = document,
    unsupported = nil
  }
end
local add_operation
add_operation = function(context, operation)
  local ops = context.document.ops
  ops[#ops + 1] = operation
end
local document_path
document_path = function(context, data)
  local paths = context.document.paths
  local subpaths = paths[data]
  if subpaths then
    return subpaths
  end
  local err
  subpaths, err = M.parse_path(data)
  if not (subpaths) then
    return nil, err
  end
  paths[data] = subpaths
  return subpaths
end
local walk_defs
walk_defs = function(context, node)
  local _list_1 = node.children
  for _index_0 = 1, #_list_1 do
    local child = _list_1[_index_0]
    if child.attrs.id then
      context.document.defs[child.attrs.id] = child
    end
  end
end
local walk_use
walk_use = function(context, node, here)
  local use_matrix = M.parse_transform(node.attrs.transform)
  if not (use_matrix) then
    return "use transform '" .. tostring(node.attrs.transform) .. "'"
  end
  local href = (node.attrs["xlink:href"] or node.attrs.href or ""):gsub("^#", "")
  local x, y = tonumber(node.attrs.x) or 0, tonumber(node.attrs.y) or 0
  local bounds, bounds_err = def_bounds(context.document, href)
  if bounds_err then
    return bounds_err
  end
  if bounds then
    bounds = M.transform_bounds(here, {
      x0 = bounds.x0 + x,
      y0 = bounds.y0 + y,
      x1 = bounds.x1 + x,
      y1 = bounds.y1 + y
    })
  end
  return add_operation(context, {
    kind = "use",
    id = href,
    x = x,
    y = y,
    ctm = M.multiply(here, use_matrix),
    bounds = bounds
  })
end
local walk_path
walk_path = function(context, node, here)
  local subpaths, err = document_path(context, node.attrs.d or "")
  if not (subpaths) then
    return err
  end
  return add_operation(context, {
    kind = "path",
    fill = node.attrs.fill or "black",
    fill_rule = node.attrs["fill-rule"],
    ctm = here,
    subpaths = subpaths,
    bounds = M.transform_bounds(here, M.subpath_bounds(subpaths))
  })
end
local walk_rect
walk_rect = function(context, node, here)
  local x, y = tonumber(node.attrs.x) or 0, tonumber(node.attrs.y) or 0
  local width, height = tonumber(node.attrs.width) or 0, tonumber(node.attrs.height) or 0
  return add_operation(context, {
    kind = "rect",
    x = x,
    y = y,
    width = width,
    height = height,
    fill = node.attrs.fill or "black",
    ctm = here,
    bounds = M.transform_bounds(here, {
      x0 = x,
      y0 = y,
      x1 = x + width,
      y1 = y + height
    })
  })
end
local walk_line
walk_line = function(context, node, here)
  local x1, y1 = tonumber(node.attrs.x1) or 0, tonumber(node.attrs.y1) or 0
  local x2, y2 = tonumber(node.attrs.x2) or 0, tonumber(node.attrs.y2) or 0
  local stroke_width = tonumber(node.attrs["stroke-width"]) or 1
  local half = stroke_width / 2
  local box = M.bounds_of_points({
    {
      x1,
      y1
    },
    {
      x2,
      y2
    }
  })
  box = {
    x0 = box.x0 - half,
    y0 = box.y0 - half,
    x1 = box.x1 + half,
    y1 = box.y1 + half
  }
  return add_operation(context, {
    kind = "line",
    x1 = x1,
    y1 = y1,
    x2 = x2,
    y2 = y2,
    stroke = node.attrs.stroke or "black",
    stroke_width = stroke_width,
    ctm = here,
    bounds = M.transform_bounds(here, box)
  })
end
local walk_image
walk_image = function(context, node, here)
  local href = node.attrs["xlink:href"] or node.attrs.href
  if not (href and (href:match("^data:image/png;base64,") or href:match("^data:application/pdf;base64,"))) then
    return "image without a PNG or PDF data URI"
  end
  local x, y = tonumber(node.attrs.x) or 0, tonumber(node.attrs.y) or 0
  local width, height = tonumber(node.attrs.width) or 0, tonumber(node.attrs.height) or 0
  return add_operation(context, {
    kind = "image",
    href = href,
    x = x,
    y = y,
    width = width,
    height = height,
    ctm = here,
    bounds = M.transform_bounds(here, {
      x0 = x,
      y0 = y,
      x1 = x + width,
      y1 = y + height
    })
  })
end
local collect_spans
collect_spans = function(spans, element, inherited_space)
  local _list_1 = element.children
  for _index_0 = 1, #_list_1 do
    local child = _list_1[_index_0]
    if child.tag == "tspan" then
      local space = child.attrs["xml:space"] or inherited_space
      spans[#spans + 1] = {
        text = child.text,
        style = child.attrs.style or "",
        x = tonumber(child.attrs.x),
        dy = child.attrs.dy,
        class = child.attrs.class or "",
        xml_space = space
      }
      collect_spans(spans, child, space)
    elseif child.tag == "text" or child.tag == "g" then
      collect_spans(spans, child, inherited_space)
    end
  end
end
local walk_text
walk_text = function(context, node, here)
  if not (M.is_translation(here)) then
    return "text under a scaling transform"
  end
  local spans = { }
  collect_spans(spans, node, node.attrs["xml:space"])
  local text_x = tonumber(node.attrs.x) or 0
  local text_y = tonumber(node.attrs.y) or 0
  local origin_x = here.a * text_x + here.c * text_y + here.e
  local origin_y = here.b * text_x + here.d * text_y + here.f
  if math.abs(origin_x) > 1e6 or math.abs(origin_y) > 1e6 then
    return 
  end
  local size = tonumber(node.attrs["font-size"]) or 12
  local length = 0
  for _index_0 = 1, #spans do
    local span = spans[_index_0]
    length = length + #span.text
  end
  return add_operation(context, {
    kind = "text",
    x = text_x,
    y = text_y,
    anchor = node.attrs["text-anchor"] or "start",
    family = node.attrs["font-family"] or "",
    size = size,
    style = node.attrs.style or "",
    class = node.attrs.class or "",
    letter_spacing = tonumber(node.attrs["letter-spacing"]) or 0,
    spans = spans,
    ctm = here,
    bounds = {
      x0 = origin_x - size,
      y0 = origin_y - 1.5 * size,
      x1 = origin_x + (length + 1) * size,
      y1 = origin_y + 0.8 * size
    }
  })
end
local walk_node
walk_node = function(context, node, ctm)
  if context.unsupported then
    return 
  end
  if not (supported_tags[node.tag]) then
    context.unsupported = "element <" .. tostring(node.tag) .. ">"
    return 
  end
  local local_matrix = M.parse_transform(node.attrs.transform)
  if not (local_matrix) then
    context.unsupported = "transform '" .. tostring(node.attrs.transform) .. "'"
    return 
  end
  local here = M.multiply(ctm, local_matrix)
  if node.tag == "defs" then
    walk_defs(context, node)
    return 
  end
  if node.tag == "g" or node.tag == "svg" then
    local _list_1 = node.children
    for _index_0 = 1, #_list_1 do
      local child = _list_1[_index_0]
      walk_node(context, child, here)
    end
  elseif node.tag == "use" then
    context.unsupported = walk_use(context, node, here)
  elseif node.tag == "path" then
    context.unsupported = walk_path(context, node, here)
  elseif node.tag == "rect" then
    return walk_rect(context, node, here)
  elseif node.tag == "line" then
    return walk_line(context, node, here)
  elseif node.tag == "image" then
    context.unsupported = walk_image(context, node, here)
  elseif node.tag == "text" then
    context.unsupported = walk_text(context, node, here)
  end
end
M.parse_document = function(source)
  local root, err = M.parse_xml(source)
  if not (root) then
    return nil, err
  end
  local document = {
    width = tonumber(root.attrs.width),
    height = tonumber(root.attrs.height),
    defs = { },
    def_bounds = { },
    paths = { },
    ops = { }
  }
  local context = document_context(document)
  walk_node(context, root, M.identity())
  if context.unsupported then
    return nil, context.unsupported
  end
  return document
end
M.viewbox = function(source)
  local head = (source or ""):match("<svg[^>]*>")
  if not (head) then
    return {
      minx = 0,
      miny = 0,
      width = 0,
      height = 0
    }
  end
  local minx, miny, width, height = 0, 0, nil, nil
  local viewbox = head:match('viewBox="([^"]+)"')
  if viewbox then
    minx, miny, width, height = viewbox:match("([%-%d%.eE]+)%s+([%-%d%.eE]+)%s+([%-%d%.eE]+)%s+([%-%d%.eE]+)")
    minx, miny = tonumber(minx) or 0, tonumber(miny) or 0
    width, height = tonumber(width), tonumber(height)
  end
  width = width or tonumber(head:match('width="([%d%.]+)"'))
  height = height or tonumber(head:match('height="([%d%.]+)"'))
  return {
    minx = minx,
    miny = miny,
    width = width or 0,
    height = height or 0
  }
end
local EDGE_TOLERANCE = 0.05
local horizontal_intersect
horizontal_intersect = function(bounds, left, right)
  return bounds.x1 >= left and bounds.x0 <= right
end
local vertical_penetrates
vertical_penetrates = function(bounds, top, bottom)
  if bounds.y0 == bounds.y1 then
    return bounds.y0 >= top and bounds.y0 <= bottom
  else
    return math.min(bounds.y1, bottom) - math.max(bounds.y0, top) > EDGE_TOLERANCE
  end
end
M.select = function(document, minx, miny, width, height, margin)
  margin = margin or 8
  local left, right = minx - margin, minx + width + margin
  local top, bottom = miny, miny + height
  if height <= 0 then
    top, bottom = miny - margin, miny + margin
  end
  local selected = { }
  local _list_1 = document.ops
  for _index_0 = 1, #_list_1 do
    local op = _list_1[_index_0]
    local bounds = op.bounds
    if not bounds then
      selected[#selected + 1] = op
    elseif op.kind == "text" then
      if M.bounds_intersect(bounds, left, miny - margin, right, miny + height + margin) then
        selected[#selected + 1] = op
      end
    elseif horizontal_intersect(bounds, left, right) and vertical_penetrates(bounds, top, bottom) then
      selected[#selected + 1] = op
    end
  end
  return selected
end
M.is_nabc = function(id)
  return ((id or ""):match("^Nabc%-")) ~= nil
end
return M
