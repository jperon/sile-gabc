local M = { }
local split_header
split_header = function(source)
  local header, body = source, source
  local position = 1
  while position <= #source do
    local newline = source:find("\n", position, true)
    local stop = newline or (#source + 1)
    local line = source:sub(position, stop - 1)
    if line:match("^[ \t]*%%+[ \t\r]*$") then
      header = source:sub(1, position - 1)
      body = source:sub(stop)
      break
    end
    if not newline then
      break
    end
    position = newline + 1
  end
  return header, body
end
local OPTION_ALIASES = {
  ["initial-style"] = "initial",
  ["initial-image"] = "initialimage",
  ["initial-print"] = "initialprint",
  ["initial-margin"] = "initialmargin",
  ["initial-height"] = "initialheight",
  ["initial-threshold"] = "initialthreshold",
  ["initial-opening"] = "initialopening",
  ["initial-scale"] = "initialscale",
  ["initial-x-offset"] = "initialxoffset",
  ["initial-y-offset"] = "initialyoffset"
}
local normalize_options
normalize_options = function(options)
  local normalized = options
  for alias, name in pairs(OPTION_ALIASES) do
    if options[alias] ~= nil then
      if normalized == options then
        normalized = { }
        for key, value in pairs(options) do
          if OPTION_ALIASES[key] == nil then
            normalized[key] = value
          end
        end
      end
      if normalized[name] == nil then
        normalized[name] = options[alias]
      end
    end
  end
  return normalized
end
local force_initial
force_initial = function(source, initial, fail)
  if not initial or initial == "" or initial == "auto" then
    return source
  end
  local number = nil
  if initial == "none" or initial == "false" or initial == "0" or initial == 0 then
    number = 0
  else
    number = tonumber(initial)
  end
  if not number or number < 0 then
    fail("gabc: invalid initial value '" .. tostring(initial) .. "' (auto, none or N lines)")
  end
  number = math.floor(number)
  local header, body = split_header(source)
  if header ~= source then
    return "initial-style: " .. number .. ";\n" .. header .. "%%\n" .. body
  end
  return "initial-style: " .. number .. ";\n%%\n" .. source
end
local dimensions_key
dimensions_key = function(values)
  if not values then
    return ""
  end
  local names = { }
  for name in pairs(values) do
    names[#names + 1] = name
  end
  table.sort(names)
  local parts = { }
  for _, name in ipairs(names) do
    parts[#parts + 1] = name .. "=" .. tostring(values[name])
  end
  return table.concat(parts, ",")
end
local shell_quote
shell_quote = function(text)
  return "'" .. tostring(text):gsub("'", "'\\''") .. "'"
end
local atomic_sequence = 0
local process_id
process_id = function()
  local handle = io.open("/proc/self/stat", "r")
  if handle then
    local line = handle:read("*l")
    handle:close()
    local value = line and tonumber(line:match("^%d+"))
    if value then
      return value
    end
  end
  return nil
end
local temporary_path
temporary_path = function(path)
  atomic_sequence = atomic_sequence + 1
  return path .. ".tmp-" .. tostring(process_id() or 0) .. "-" .. tostring(atomic_sequence)
end
local atomic_write
atomic_write = function(path, data)
  local temporary = temporary_path(path)
  local handle, open_err = io.open(temporary, "wb")
  if not (handle) then
    return nil, open_err or ("cannot write " .. temporary)
  end
  local written, write_err = handle:write(data)
  handle:close()
  if not (written) then
    os.remove(temporary)
    return nil, write_err or ("cannot write " .. temporary)
  end
  if not (os.rename(temporary, path)) then
    os.remove(temporary)
    return nil, "cannot rename " .. temporary .. " to " .. path
  end
  return true
end
local file_exists
file_exists = function(path)
  local handle = io.open(path, "rb")
  if handle then
    handle:close()
    return true
  end
  return false
end
local ensure_directory
ensure_directory = function(path)
  local lfs = require("lfs")
  local attributes = lfs.attributes(path)
  if attributes and attributes.mode == "directory" then
    return true
  end
  local ok, err = lfs.mkdir(path)
  if ok then
    return true
  end
  attributes = lfs.attributes(path)
  if attributes and attributes.mode == "directory" then
    return true
  end
  return false, err
end
local PNG_SIGNATURE = "\137PNG\r\n\26\n"
local u32
u32 = function(data, position)
  local a, b, c, d = data:byte(position, position + 3)
  if not d then
    return nil
  end
  return a * 16777216 + b * 65536 + c * 256 + d
end
local png_chunks
png_chunks = function(data)
  if data:sub(1, #PNG_SIGNATURE) ~= PNG_SIGNATURE then
    return nil, "not a PNG"
  end
  local position = #PNG_SIGNATURE + 1
  local chunks = { }
  while position + 11 <= #data do
    local length = u32(data, position)
    if not length then
      break
    end
    local kind = data:sub(position + 4, position + 7)
    local payload = data:sub(position + 8, position + 7 + length)
    chunks[kind] = chunks[kind] or { }
    chunks[kind][#chunks[kind] + 1] = payload
    position = position + 12 + length
    if kind == "IEND" then
      break
    end
  end
  return chunks
end
local paeth
paeth = function(a, b, c)
  local p = a + b - c
  local pa, pb, pc = math.abs(p - a), math.abs(p - b), math.abs(p - c)
  if pa <= pb and pa <= pc then
    return a
  elseif pb <= pc then
    return b
  end
  return c
end
local unfilter_line
unfilter_line = function(raw, position, stride, bpp, previous, row)
  local filter = raw:byte(position)
  if not (filter) then
    return nil, "truncated PNG data"
  end
  position = position + 1
  if filter == 0 then
    for start = 1, stride, 256 do
      local stop = math.min(stride, start + 255)
      local bytes = {
        raw:byte(position + start - 1, position + stop - 1)
      }
      if #bytes < stop - start + 1 then
        return nil, "truncated PNG data"
      end
      for i = start, stop do
        row[i] = bytes[i - start + 1]
      end
    end
  elseif filter == 1 then
    for start = 1, stride, 256 do
      local stop = math.min(stride, start + 255)
      local bytes = {
        raw:byte(position + start - 1, position + stop - 1)
      }
      if #bytes < stop - start + 1 then
        return nil, "truncated PNG data"
      end
      for i = start, stop do
        local left = i > bpp and row[i - bpp] or 0
        row[i] = (bytes[i - start + 1] + left) % 256
      end
    end
  elseif filter == 2 then
    for start = 1, stride, 256 do
      local stop = math.min(stride, start + 255)
      local bytes = {
        raw:byte(position + start - 1, position + stop - 1)
      }
      if #bytes < stop - start + 1 then
        return nil, "truncated PNG data"
      end
      for i = start, stop do
        row[i] = (bytes[i - start + 1] + (previous[i] or 0)) % 256
      end
    end
  elseif filter == 3 then
    for start = 1, stride, 256 do
      local stop = math.min(stride, start + 255)
      local bytes = {
        raw:byte(position + start - 1, position + stop - 1)
      }
      if #bytes < stop - start + 1 then
        return nil, "truncated PNG data"
      end
      for i = start, stop do
        local left = i > bpp and row[i - bpp] or 0
        row[i] = (bytes[i - start + 1] + math.floor((left + (previous[i] or 0)) / 2)) % 256
      end
    end
  elseif filter == 4 then
    for start = 1, stride, 256 do
      local stop = math.min(stride, start + 255)
      local bytes = {
        raw:byte(position + start - 1, position + stop - 1)
      }
      if #bytes < stop - start + 1 then
        return nil, "truncated PNG data"
      end
      for i = start, stop do
        local left = i > bpp and row[i - bpp] or 0
        local up = previous[i] or 0
        local upleft = i > bpp and previous[i - bpp] or 0
        local p = left + up - upleft
        local pa, pb, pc = math.abs(p - left), math.abs(p - up), math.abs(p - upleft)
        local predictor
        if pa <= pb and pa <= pc then
          predictor = left
        elseif pb <= pc then
          predictor = up
        else
          predictor = upleft
        end
        row[i] = (bytes[i - start + 1] + predictor) % 256
      end
    end
  elseif stride > 0 then
    if not raw:byte(position) then
      return nil, "truncated PNG data"
    end
    return nil, "unknown PNG filter " .. filter
  end
  return position + stride
end
local each_unfiltered_line
each_unfiltered_line = function(raw, height, stride, bpp, fn)
  local position = 1
  local previous = { }
  local row = { }
  for y = 1, height do
    local err
    position, err = unfilter_line(raw, position, stride, bpp, previous, row)
    if not (position) then
      return nil, err
    end
    fn(row, y)
    previous, row = row, previous
  end
  return true
end
local unfilter_png
unfilter_png = function(raw, height, stride, bpp)
  local rows = { }
  local position = 1
  local previous = { }
  for y = 1, height do
    local row = { }
    local err
    position, err = unfilter_line(raw, position, stride, bpp, previous, row)
    if not (position) then
      return nil, err
    end
    rows[y] = row
    previous = row
  end
  return rows
end
local png_sample
png_sample = function(row, index, depth)
  if depth == 8 then
    return row[index + 1] or 0
  elseif depth == 16 then
    return row[index * 2 + 1] or 0
  end
  local bit = index * depth
  local byte = row[math.floor(bit / 8) + 1] or 0
  local shift = 8 - depth - (bit % 8)
  return math.floor(byte / 2 ^ shift) % 2 ^ depth
end
local scaled_sample
scaled_sample = function(row, index, depth)
  local value = png_sample(row, index, depth)
  if depth == 8 or depth == 16 then
    return value
  end
  return math.floor(value * 255 / (2 ^ depth - 1) + 0.5)
end
local luminance
luminance = function(r, g, b)
  return math.floor((r * 299 + g * 587 + b * 114) / 1000 + 0.5)
end
local sliding_filter
sliding_filter = function(rows, width, height, radius, is_max)
  local horizontal = { }
  for y = 1, height do
    local row = rows[y]
    local line = { }
    local positions, values = { }, { }
    local head, tail = 1, 0
    for x = 1, width + radius do
      local value = 0
      if x <= width and row and row[x] then
        value = 1
      end
      while tail >= head and ((is_max and values[tail] <= value) or (not is_max and values[tail] >= value)) do
        tail = tail - 1
      end
      tail = tail + 1
      positions[tail] = x
      values[tail] = value
      if positions[head] < x - 2 * radius then
        head = head + 1
      end
      local column = x - radius
      if column >= 1 and column <= width then
        line[column] = values[head] == 1
      end
    end
    horizontal[y] = line
  end
  local vertical = { }
  for y = 1, height do
    vertical[y] = { }
  end
  for x = 1, width do
    local positions, values = { }, { }
    local head, tail = 1, 0
    for y = 1, height + radius do
      local value = 0
      if y <= height and horizontal[y][x] then
        value = 1
      end
      while tail >= head and ((is_max and values[tail] <= value) or (not is_max and values[tail] >= value)) do
        tail = tail - 1
      end
      tail = tail + 1
      positions[tail] = y
      values[tail] = value
      if positions[head] < y - 2 * radius then
        head = head + 1
      end
      local row = y - radius
      if row >= 1 and row <= height then
        vertical[row][x] = values[head] == 1
      end
    end
  end
  return vertical
end
local open_mask
open_mask = function(rows, width, height, radius)
  radius = math.floor(radius + 0.5)
  if radius <= 0 then
    return rows
  end
  local eroded = sliding_filter(rows, width, height, radius, false)
  return sliding_filter(eroded, width, height, radius, true)
end
local PNG_CHANNELS = {
  [0] = 1,
  [2] = 3,
  [3] = 1,
  [4] = 2,
  [6] = 4
}
local png_size
png_size = function(data)
  local chunks, err = png_chunks(data)
  if not (chunks) then
    return nil, err
  end
  local header = chunks.IHDR and chunks.IHDR[1]
  if not header or #header < 13 then
    return nil, "missing PNG header"
  end
  local width, height = u32(header, 1), u32(header, 5)
  if not width or width == 0 or not height or height == 0 then
    return nil, "empty PNG"
  end
  return {
    width = width,
    height = height
  }
end
local png_mask_header
png_mask_header = function(chunks)
  local header = chunks.IHDR and chunks.IHDR[1]
  if not header or #header < 13 then
    return nil, "missing PNG header"
  end
  local width, height = u32(header, 1), u32(header, 5)
  local depth, color = header:byte(9), header:byte(10)
  local compression, filter, interlace = header:byte(11), header:byte(12), header:byte(13)
  if not width or width == 0 or not height or height == 0 then
    return nil, "empty PNG"
  end
  if compression ~= 0 or filter ~= 0 then
    return nil, "unsupported PNG compression"
  end
  if interlace ~= 0 then
    return nil, "interlaced PNG unsupported"
  end
  return {
    width = width,
    height = height,
    depth = depth,
    color = color
  }
end
local png_inflated
png_inflated = function(chunks)
  local compressed = table.concat(chunks.IDAT or { })
  if #compressed == 0 then
    return nil, "missing PNG image data"
  end
  local ok, zlib = pcall(require, "zlib")
  if not ok then
    return nil, "zlib unavailable: " .. tostring(zlib)
  end
  local inflate = zlib.inflate()
  local raw, inflated = inflate(compressed, "finish")
  if not inflated or not raw then
    return nil, "corrupt PNG image data"
  end
  return raw
end
local png_mask_rows
png_mask_rows = function(chunks, width, height, channels, depth)
  local raw, inflate_err = png_inflated(chunks)
  if not (raw) then
    return nil, inflate_err
  end
  local bits = channels * depth
  local stride = math.floor((width * bits + 7) / 8)
  local bpp = math.max(1, math.floor((bits + 7) / 8))
  local rows, unfilter_err = unfilter_png(raw, height, stride, bpp)
  if not (rows) then
    return nil, unfilter_err
  end
  return rows
end
local png_palette
png_palette = function(chunks)
  local palette = { }
  local plte = chunks.PLTE and chunks.PLTE[1]
  if plte then
    for i = 1, #plte, 3 do
      palette[#palette + 1] = {
        plte:byte(i, i + 2)
      }
    end
  end
  local transparency = chunks.tRNS and chunks.tRNS[1] or ""
  return palette, transparency
end
local png_pixel_value
png_pixel_value = function(row, x, color, depth, palette, transparency)
  if color == 6 then
    return png_sample(row, (x - 1) * 4 + 3, depth)
  end
  if color == 4 then
    return png_sample(row, (x - 1) * 2 + 1, depth)
  end
  if color == 3 then
    local index = png_sample(row, x - 1, depth) + 1
    if #transparency > 0 then
      return transparency:byte(index) or 255
    end
    local rgb = palette[index] or {
      255,
      255,
      255
    }
    return 255 - luminance(rgb[1], rgb[2], rgb[3])
  end
  if color == 2 then
    local r = scaled_sample(row, (x - 1) * 3, depth)
    local g = scaled_sample(row, (x - 1) * 3 + 1, depth)
    local b = scaled_sample(row, (x - 1) * 3 + 2, depth)
    return 255 - luminance(r, g, b)
  end
  return 255 - scaled_sample(row, x - 1, depth)
end
local png_coverage
png_coverage = function(rows, width, height, color, depth, palette, transparency)
  local coverage = { }
  for y = 1, height do
    local row = rows[y]
    local line = { }
    for x = 1, width do
      line[x] = png_pixel_value(row, x, color, depth, palette, transparency)
    end
    coverage[y] = line
  end
  return coverage
end
local decode_png_mask
decode_png_mask = function(data, mask_options)
  local chunks, err = png_chunks(data)
  if not (chunks) then
    return nil, err
  end
  local header, header_err = png_mask_header(chunks)
  if not (header) then
    return nil, header_err
  end
  local width, height = header.width, header.height
  local depth, color = header.depth, header.color
  local channels = PNG_CHANNELS[color]
  if not channels then
    return nil, "unsupported PNG colour type " .. tostring(color)
  end
  if depth ~= 8 and depth ~= 16 and not (color == 0 or color == 3) then
    return nil, "unsupported PNG bit depth " .. tostring(depth)
  end
  local threshold = mask_options and mask_options.threshold or 128
  local opening = mask_options and mask_options.opening or 0
  if depth == 8 and (color == 4 or color == 6) and not (opening and opening > 0) then
    local raw, raw_err = png_inflated(chunks)
    if not (raw) then
      return nil, raw_err
    end
    local bits = channels * depth
    local stride = math.floor((width * bits + 7) / 8)
    local bpp = math.max(1, math.floor((bits + 7) / 8))
    local rows_mask = { }
    local rightmosts = { }
    local ok, stream_err = each_unfiltered_line(raw, height, stride, bpp, function(row, y)
      local sparse = { }
      local rightmost = 0
      for x = width, 1, -1 do
        if row[(x - 1) * channels + channels] >= threshold then
          sparse[x] = true
          rightmost = x
          break
        end
      end
      rows_mask[y] = sparse
      rightmosts[y] = rightmost
    end)
    if not (ok) then
      return nil, stream_err
    end
    return {
      width = width,
      height = height,
      rows = rows_mask,
      rightmosts = rightmosts
    }
  end
  local rows, rows_err = png_mask_rows(chunks, width, height, channels, depth)
  if not (rows) then
    return nil, rows_err
  end
  local palette, transparency = png_palette(chunks)
  local coverage = png_coverage(rows, width, height, color, depth, palette, transparency)
  local mask = require("gabc_dropcap").mask_from_coverage(coverage, width, height, threshold)
  local rows_mask = mask.rows
  if opening and opening > 0 then
    rows_mask = open_mask(rows_mask, width, height, opening * height)
  end
  return {
    width = width,
    height = height,
    rows = rows_mask
  }
end
local BASE64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local base64
base64 = function(data)
  local out = { }
  for i = 1, #data, 3 do
    local a, b, c = data:byte(i, i + 2)
    local n = a * 65536 + (b or 0) * 256 + (c or 0)
    local c1 = math.floor(n / 262144) % 64
    local c2 = math.floor(n / 4096) % 64
    local c3 = math.floor(n / 64) % 64
    local c4 = n % 64
    out[#out + 1] = BASE64:sub(c1 + 1, c1 + 1) .. BASE64:sub(c2 + 1, c2 + 1)
    out[#out + 1] = (b and BASE64:sub(c3 + 1, c3 + 1) or "=") .. (c and BASE64:sub(c4 + 1, c4 + 1) or "=")
  end
  return table.concat(out)
end
local BASE64_BYTE_VALUES = { }
for index = 1, #BASE64 do
  BASE64_BYTE_VALUES[BASE64:byte(index)] = index - 1
end
local base64_decode
base64_decode = function(text)
  local data = tostring(text or ""):gsub("%s", "")
  data = data:gsub("=+$", "")
  local out = { }
  local block = { }
  local length = #data
  local full = length - length % 4
  local position = 1
  while position <= full do
    local block_last = math.min(full - 3, position + 4092)
    for i = position, block_last, 4 do
      local a, b, c, d = data:byte(i, i + 3)
      local va, vb = BASE64_BYTE_VALUES[a], BASE64_BYTE_VALUES[b]
      local vc, vd = BASE64_BYTE_VALUES[c], BASE64_BYTE_VALUES[d]
      if not (va and vb and vc and vd) then
        return nil, "invalid base64 character"
      end
      local n = va * 262144 + vb * 4096 + vc * 64 + vd
      block[#block + 1] = string.char(math.floor(n / 65536) % 256, math.floor(n / 256) % 256, n % 256)
    end
    out[#out + 1] = table.concat(block)
    block = { }
    position = block_last + 4
  end
  local remaining = length - full
  if remaining > 0 then
    local a, b, c = data:byte(full + 1, length)
    local va = BASE64_BYTE_VALUES[a]
    if not (va) then
      return nil, "invalid base64 character"
    end
    if remaining == 1 then
      return nil, "truncated base64"
    end
    local vb = BASE64_BYTE_VALUES[b]
    if not (vb) then
      return nil, "invalid base64 character"
    end
    if remaining == 2 then
      if vb % 16 ~= 0 then
        return nil, "non-zero base64 padding"
      end
      out[#out + 1] = string.char(va * 4 + math.floor(vb / 16))
    else
      local vc = BASE64_BYTE_VALUES[c]
      if not (vc) then
        return nil, "invalid base64 character"
      end
      if vc % 4 ~= 0 then
        return nil, "non-zero base64 padding"
      end
      out[#out + 1] = string.char(va * 4 + math.floor(vb / 16), (vb % 16) * 16 + math.floor(vc / 4))
    end
  end
  return table.concat(out)
end
local pad_svg
pad_svg = function(svg, margin, side)
  if not margin or margin <= 0 then
    return svg
  end
  local head = svg:match("<svg[^>]*>")
  if not head then
    return svg
  end
  local width = tonumber(head:match('width="([%d%.]+)"'))
  local viewbox = head:match('viewBox="([^"]+)"')
  local minx, miny, viewwidth, viewheight = nil, nil, nil, nil
  if viewbox then
    minx, miny, viewwidth, viewheight = viewbox:match("([%-%d%.]+)%s+([%-%d%.]+)%s+([%-%d%.]+)%s+([%-%d%.]+)")
  end
  if not (width and minx) then
    return svg
  end
  local new_minx
  if side < 0 then
    new_minx = tonumber(minx) - margin
  else
    new_minx = minx
  end
  local new_head = head:gsub('width="[^"]*"', 'width="' .. (width + margin) .. '"', 1)
  new_head = new_head:gsub('viewBox="[^"]*"', 'viewBox="' .. new_minx .. " " .. miny .. " " .. (tonumber(viewwidth) + margin) .. " " .. viewheight .. '"', 1)
  local start, stop = svg:find(head, 1, true)
  return svg:sub(1, start - 1) .. new_head .. svg:sub(stop + 1)
end
local pad_svg_right
pad_svg_right = function(svg, margin)
  return pad_svg(svg, margin, 1)
end
local pad_svg_left
pad_svg_left = function(svg, margin)
  return pad_svg(svg, margin, -1)
end
local for_each_system
for_each_system = function(svg, fn)
  svg = svg or ""
  local index = 0
  local position = 1
  while true do
    local start, stop = svg:find('<g class="chantLine"', position, true)
    if not (start) then
      break
    end
    local next_start = svg:find('<g class="chantLine"', stop + 1, true)
    index = index + 1
    fn(svg:sub(stop + 1, (next_start or #svg + 1) - 1), index)
    position = stop + 1
  end
end
local first_line_translate
first_line_translate = function(svg)
  local x, y = (svg or ""):match('<g class="chantLine"[^>]*transform="translate%(([^,]+),([^)]+)%)"')
  return tonumber(x) or 0, tonumber(y) or 0
end
local extract_dropcap_image
extract_dropcap_image = function(svg, geometry)
  if not geometry then
    return svg, nil
  end
  local start, stop = svg:find('<image[^>]*class="dropCapImage"[^>]*>')
  if not start then
    return svg, nil
  end
  local close_start, close_stop = svg:find("</image>", stop + 1, true)
  local image_stop = close_stop or stop
  local line_x, line_y = first_line_translate(svg)
  return svg:sub(1, start - 1) .. svg:sub(image_stop + 1), {
    x = line_x + geometry.x,
    y = line_y + geometry.y,
    width = geometry.width,
    height = geometry.height
  }
end
local dropcap_extent
dropcap_extent = function(svg, geometry)
  if not geometry or not geometry.height or geometry.height <= 0 then
    return nil
  end
  local _, line_y = first_line_translate(svg)
  local top = line_y + (geometry.y or 0)
  return {
    top = top,
    bottom = top + geometry.height
  }
end
local dropcap_systemes
dropcap_systemes = function(bounds, extent, declared)
  if not bounds or #bounds == 0 then
    return 1
  end
  if not extent then
    return math.max(1, math.min(math.ceil(declared or 1), #bounds))
  end
  for index, bound in ipairs(bounds) do
    if extent.bottom <= bound[2] + 0.001 then
      return index
    end
  end
  return #bounds
end
local SPECIAL_CHARS = {
  V = "℣",
  v = "℣",
  R = "℟",
  r = "℟"
}
local rewrite_special_chars
rewrite_special_chars = function(svg, family)
  if not family or family == "" then
    return svg
  end
  return svg:gsub("(<tspan[^>]-)font%-family: 'Exsurge Characters'([^>]*>)(.-)(</tspan>)", function(open, rest, text, close)
    local mapped = text:gsub("[vVrR]", function(char)
      return SPECIAL_CHARS[char]
    end)
    if mapped == text then
      return open .. "font-family: 'Exsurge Characters'" .. rest .. text .. close
    end
    return open .. "font-family: '" .. family .. "'" .. rest .. mapped .. close
  end)
end
local ending_words
ending_words = function(svg)
  local words = { }
  for_each_system(svg, function(group, index)
    local last = nil
    for classe, contenu in group:gmatch('<text[^>]-class="([^"]*)"[^>]*>(.-)</text>') do
      if classe == "lyric" then
        local texte = contenu:gsub("<[^>]->", "")
        texte = texte:match("^%s*(.-)%s*$")
        if texte ~= "" then
          last = texte
        end
      end
    end
    words[index] = not (last and last:sub(-1) == "-")
  end)
  return words
end
local choose_special_family
choose_special_family = function(family, candidates, faces, face_of)
  local has_signs
  has_signs = function(name)
    local file = face_of(name)
    return file and faces[file]
  end
  if has_signs(family) then
    return family
  end
  for _index_0 = 1, #candidates do
    local candidate = candidates[_index_0]
    if has_signs(candidate) then
      return candidate
    end
  end
  return family
end
M.split_header = split_header
M.normalize_options = normalize_options
M.force_initial = force_initial
M.dimensions_key = dimensions_key
M.shell_quote = shell_quote
M.atomic_write = atomic_write
M.temporary_path = temporary_path
M.process_id = process_id
M.PNG_SIGNATURE = PNG_SIGNATURE
M.u32 = u32
M.png_chunks = png_chunks
M.paeth = paeth
M.unfilter_png = unfilter_png
M.unfilter_line = unfilter_line
M.each_unfiltered_line = each_unfiltered_line
M.png_sample = png_sample
M.png_size = png_size
M.scaled_sample = scaled_sample
M.luminance = luminance
M.sliding_filter = sliding_filter
M.open_mask = open_mask
M.decode_png_mask = decode_png_mask
M.base64 = base64
M.base64_decode = base64_decode
M.pad_svg_right = pad_svg_right
M.pad_svg_left = pad_svg_left
M.for_each_system = for_each_system
M.first_line_translate = first_line_translate
M.file_exists = file_exists
M.ensure_directory = ensure_directory
M.extract_dropcap_image = extract_dropcap_image
M.dropcap_extent = dropcap_extent
M.dropcap_systemes = dropcap_systemes
M.SPECIAL_CHARS = SPECIAL_CHARS
M.rewrite_special_chars = rewrite_special_chars
M.choose_special_family = choose_special_family
M.ending_words = ending_words
return M
