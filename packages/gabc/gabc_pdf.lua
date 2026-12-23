local M = { }
local SENTINELS = {
  "#010203",
  "#020301",
  "#030102",
  "#010302",
  "#020103",
  "#030201"
}
local hex_rgb
hex_rgb = function(hex)
  local r = tonumber(hex:sub(2, 3), 16)
  local g = tonumber(hex:sub(4, 5), 16)
  local b = tonumber(hex:sub(6, 7), 16)
  return {
    r / 255,
    g / 255,
    b / 255
  }
end
local format_number
format_number = function(value)
  if value == 0 then
    return "0"
  end
  local text = string.format("%.6f", value)
  text = text:gsub("0+$", "")
  text = text:gsub("%.$", "")
  return text
end
M.sentinel_for = function(svg)
  local lower = (svg or ""):lower()
  for _index_0 = 1, #SENTINELS do
    local candidate = SENTINELS[_index_0]
    if not (lower:find(candidate, 1, true)) then
      return candidate
    end
  end
  return SENTINELS[1]
end
local is_lyric_class
is_lyric_class = function(classes)
  for token in (classes or ""):gmatch("%S+") do
    if token == "lyric" then
      return true
    end
  end
  return false
end
M.mark_lyrics = function(svg, sentinel)
  sentinel = sentinel or M.sentinel_for(svg)
  local marked = svg:gsub('(<text[^>]-)>', function(tag)
    local classes = tag:match('class="([^"]*)"')
    if not (is_lyric_class(classes)) then
      return tag .. ">"
    end
    if tag:find('style="', 1, true) then
      local replaced = tag:gsub('style="([^"]*)"', function(style)
        if style == "" then
          return 'style="fill:' .. sentinel .. '"'
        else
          return 'style="' .. style .. ';fill:' .. sentinel .. '"'
        end
      end)
      return replaced .. ">"
    else
      return tag .. ' style="fill:' .. sentinel .. '">'
    end
  end)
  return marked, sentinel
end
local parse_rgb
parse_rgb = function(line)
  local r, g, b = line:match("^%s*([%d%.%-]+)%s+([%d%.%-]+)%s+([%d%.%-]+)%s+rg%s*$")
  if not (r) then
    return nil
  end
  return {
    tonumber(r),
    tonumber(g),
    tonumber(b)
  }
end
local is_target
is_target = function(rgb, target)
  for index = 1, 3 do
    if math.abs(rgb[index] - target[index]) > 5e-4 then
      return false
    end
  end
  return true
end
local parse_tm
parse_tm = function(line)
  if not (line:match("Tm%s*$")) then
    return nil
  end
  local values = { }
  for value in line:gmatch("[%d%.%-]+") do
    values[#values + 1] = tonumber(value)
  end
  if not (#values == 6) then
    return nil
  end
  return values
end
local scale_tm
scale_tm = function(values, scale)
  local parts = {
    format_number(values[1] * scale),
    format_number(values[2] * scale),
    format_number(values[3]),
    format_number(values[4]),
    format_number(values[5]),
    format_number(values[6])
  }
  return table.concat(parts, " ") .. " Tm"
end
local trim_tm
trim_tm = function(line)
  local tokens = { }
  for token in line:gmatch("%S+") do
    tokens[#tokens + 1] = token
  end
  for index = 6, 5, -1 do
    local _continue_0 = false
    repeat
      local token = tokens[index]
      if token and token:find("%.") then
        local shortened = token:sub(1, -2)
        if shortened:match("%.$") then
          shortened = shortened:sub(1, -2)
        end
        if shortened == "" or shortened == "-" then
          _continue_0 = true
          break
        end
        local removed = #token - #shortened
        tokens[index] = shortened
        return table.concat(tokens, " "), removed
      end
      _continue_0 = true
    until true
    if not _continue_0 then
      break
    end
  end
  return nil
end
local scale_text
scale_text = function(scale)
  return format_number(scale * 100) .. " Tz"
end
local split_lines
split_lines = function(content)
  local lines = { }
  local position = 1
  while true do
    local newline = content:find("\n", position, true)
    if newline then
      lines[#lines + 1] = content:sub(position, newline - 1)
      position = newline + 1
    else
      lines[#lines + 1] = content:sub(position)
      break
    end
  end
  return lines
end
local condense_color_line
condense_color_line = function(state, lines, index, line, rgb, scale, target)
  if not (is_target(rgb, target)) then
    state.sentinel = false
    return 
  end
  local replacement = "0 0 0 rg"
  local scope = state.scopes[#state.scopes]
  if scope then
    replacement = replacement .. " " .. scale_text(scale)
    scope.lyric = true
    scope.scaled = true
  else
    state.pending = true
  end
  state.sentinel = true
  state.delta = state.delta + #replacement - #line
  lines[index] = replacement
  state.color_line = state.color_line or index
  state.changed = true
end
local condense_open_scope
condense_open_scope = function(state, lines, index, line, scale)
  local outer = state.scopes[#state.scopes]
  local lyric = state.pending or state.sentinel or (outer and outer.lyric) or false
  local scope = {
    sentinel = state.sentinel,
    lyric = lyric,
    scaled = false
  }
  state.scopes[#state.scopes + 1] = scope
  if state.pending then
    local insertion = " " .. scale_text(scale)
    lines[index] = line .. insertion
    state.delta = state.delta + #insertion
    scope.scaled = true
    state.pending = false
  end
end
local condense_close_scope
condense_close_scope = function(state)
  local scope = table.remove(state.scopes)
  if scope then
    state.sentinel = scope.sentinel
  end
end
local condense_text_matrix
condense_text_matrix = function(state, lines, index, line, scale)
  local values = parse_tm(line)
  local scaled_scope = false
  local _list_0 = state.scopes
  for _index_0 = 1, #_list_0 do
    local scope = _list_0[_index_0]
    if scope.scaled then
      scaled_scope = true
    end
  end
  local top = state.scopes[#state.scopes]
  if values and not scaled_scope and (state.pending or state.sentinel or (top and top.lyric)) then
    local replacement = scale_tm(values, scale)
    state.delta = state.delta + #replacement - #line
    lines[index] = replacement
    state.tm_lines[#state.tm_lines + 1] = index
    state.changed = true
  end
end
local fix_stream_length
fix_stream_length = function(state, lines)
  if state.delta > 0 then
    for index = #state.tm_lines, 1, -1 do
      if state.delta == 0 then
        break
      end
      local position = state.tm_lines[index]
      while state.delta > 0 do
        local trimmed, removed = trim_tm(lines[position])
        if not (trimmed) then
          break
        end
        lines[position] = trimmed
        state.delta = state.delta - removed
      end
    end
  end
  if state.delta < 0 and state.color_line then
    lines[state.color_line] = lines[state.color_line] .. string.rep(" ", -state.delta)
    state.delta = 0
  end
  return state.delta == 0
end
local condense_stream
condense_stream = function(content, scale, target)
  local lines = split_lines(content)
  local state = {
    sentinel = false,
    pending = false,
    scopes = { },
    delta = 0,
    color_line = nil,
    tm_lines = { },
    changed = false
  }
  for index, line in ipairs(lines) do
    local _continue_0 = false
    repeat
      local rgb = parse_rgb(line)
      if rgb then
        condense_color_line(state, lines, index, line, rgb, scale, target)
        _continue_0 = true
        break
      end
      local trimmed = line:match("^%s*(.-)%s*$")
      if trimmed == "q" then
        condense_open_scope(state, lines, index, line, scale)
      elseif trimmed == "Q" then
        condense_close_scope(state)
      else
        condense_text_matrix(state, lines, index, line, scale)
      end
      _continue_0 = true
    until true
    if not _continue_0 then
      break
    end
  end
  if not (state.changed) then
    return content, false
  end
  if not (fix_stream_length(state, lines)) then
    return content, false
  end
  return table.concat(lines, "\n"), true
end
M.condense_lyrics = function(pdf, scale, sentinel)
  scale = tonumber(scale)
  if not scale or scale == 1 or not sentinel then
    return pdf
  end
  local target = hex_rgb(sentinel)
  local pieces = { }
  local position = 1
  local scan = 1
  local changed = false
  while true do
    local _continue_0 = false
    repeat
      local stream_start = pdf:find("stream", scan, true)
      if not (stream_start) then
        break
      end
      local after = stream_start + 6
      local eol = pdf:sub(after, after)
      if pdf:sub(stream_start - 3, stream_start - 1) == "end" or (eol ~= "\n" and eol ~= "\r") then
        scan = after
        _continue_0 = true
        break
      end
      local content_start = after + 1
      if eol == "\r" then
        content_start = after + 2
      end
      local stream_end = pdf:find("\nendstream", content_start, true)
      if not (stream_end) then
        break
      end
      local content = pdf:sub(content_start, stream_end - 1)
      local condensed, modified = content, false
      if content:find("BT", 1, true) then
        condensed, modified = condense_stream(content, scale, target)
      end
      pieces[#pieces + 1] = pdf:sub(position, content_start - 1)
      pieces[#pieces + 1] = condensed
      position = stream_end
      scan = stream_end
      changed = changed or modified
      _continue_0 = true
    until true
    if not _continue_0 then
      break
    end
  end
  if not (changed) then
    return pdf
  end
  pieces[#pieces + 1] = pdf:sub(position)
  return table.concat(pieces)
end
M.SENTINELS = SENTINELS
M.hex_rgb = hex_rgb
return M
