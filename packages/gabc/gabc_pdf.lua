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
local condense_stream
condense_stream = function(content, scale, target)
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
  local sentinel = false
  local pending = false
  local scopes = { }
  local delta = 0
  local color_line = nil
  local tm_lines = { }
  local changed = false
  for index, line in ipairs(lines) do
    local _continue_0 = false
    repeat
      local rgb = parse_rgb(line)
      if rgb then
        if is_target(rgb, target) then
          local replacement = "0 0 0 rg"
          local scope = scopes[#scopes]
          if scope then
            replacement = replacement .. " " .. scale_text(scale)
            scope.lyric = true
            scope.scaled = true
          else
            pending = true
          end
          sentinel = true
          delta = delta + #replacement - #line
          lines[index] = replacement
          color_line = color_line or index
          changed = true
        else
          sentinel = false
        end
        _continue_0 = true
        break
      end
      local trimmed = line:match("^%s*(.-)%s*$")
      if trimmed == "q" then
        local outer = scopes[#scopes]
        local lyric = pending or sentinel or (outer and outer.lyric) or false
        local scope = {
          sentinel = sentinel,
          lyric = lyric,
          scaled = false
        }
        scopes[#scopes + 1] = scope
        if pending then
          local insertion = " " .. scale_text(scale)
          lines[index] = line .. insertion
          delta = delta + #insertion
          scope.scaled = true
          pending = false
        end
      elseif trimmed == "Q" then
        local scope = table.remove(scopes)
        if scope then
          sentinel = scope.sentinel
        end
      else
        local values = parse_tm(line)
        local scaled_scope = false
        for _index_0 = 1, #scopes do
          local scope = scopes[_index_0]
          if scope.scaled then
            scaled_scope = true
          end
        end
        if values and not scaled_scope and (pending or sentinel or (scopes[#scopes] and scopes[#scopes].lyric)) then
          local replacement = scale_tm(values, scale)
          delta = delta + #replacement - #line
          lines[index] = replacement
          tm_lines[#tm_lines + 1] = index
          changed = true
        end
      end
      _continue_0 = true
    until true
    if not _continue_0 then
      break
    end
  end
  if not (changed) then
    return content, false
  end
  if delta > 0 then
    for index = #tm_lines, 1, -1 do
      if delta == 0 then
        break
      end
      position = tm_lines[index]
      while delta > 0 do
        local trimmed, removed = trim_tm(lines[position])
        if not (trimmed) then
          break
        end
        lines[position] = trimmed
        delta = delta - removed
      end
    end
  end
  if delta < 0 and color_line then
    lines[color_line] = lines[color_line] .. string.rep(" ", -delta)
    delta = 0
  end
  if not (delta == 0) then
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
