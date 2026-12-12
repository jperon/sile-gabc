local base = require("packages.base")
local package = pl.class(base)
package._name = "gabc"
local here = debug.getinfo(1, "S").source:match("^@(.*)/packages/gabc/init%.lua$")
local root = here or "."
_G.package.path = root .. "/vendor/gabc/?.lua;" .. root .. "/vendor/gabc/?/init.lua;" .. _G.package.path
local gabc_env = require("gabc_env")
local gabc_pure = require("gabc_pure")
local gabc_engine = require("gabc_engine")
local gabc_sha1 = require("gabc_sha1")
local dimension_defs = require("exsurge.dimensions").defs
_G.package.path = root .. "/packages/gabc/?.lua;" .. _G.package.path
local dropcap_overlay = require("gabc_dropcap_overlay")
local engine_digest = require("gabc_engine_digest")
local gabc_bars = require("gabc_bars")
local VERSION = "sile-gabc/0.1.7"
local PDF_COMPATIBILITY = "1.4"
local SVG_PER_PT = 96 / 72
local SVG_RIGHT_MARGIN = 12
package.declareSettings = function(self)
  local declarations = {
    {
      "gabc.width",
      "string or nil",
      nil,
      "Engraving width; nil = current frame width"
    },
    {
      "gabc.notescale",
      "number",
      1,
      "Scale factor for the neumes"
    },
    {
      "gabc.textscale",
      "number",
      1,
      "Scale factor for the lyric text"
    },
    {
      "gabc.stafflinecolor",
      "string",
      "#000000",
      "Colour of the staff lines"
    },
    {
      "gabc.annotationcolor",
      "string",
      "",
      "Colour of the annotation; empty = engine default"
    },
    {
      "gabc.cache",
      "string",
      "tmp-gabc",
      "Cache directory for engraved systems"
    },
    {
      "gabc.initial",
      "string or nil",
      nil,
      "Drop cap height in lines: auto, none or N"
    },
    {
      "gabc.initialimage",
      "string or nil",
      nil,
      "Drop cap image: PNG path or data"
    },
    {
      "gabc.initialmargin",
      "number or nil",
      nil,
      "Gap after the image ink, in staff intervals"
    },
    {
      "gabc.initialheight",
      "number or nil",
      nil,
      "Drop cap image height in lines; default: initial"
    },
    {
      "gabc.initialthreshold",
      "number or nil",
      nil,
      "Ink threshold (0-255) for the drop cap image mask"
    },
    {
      "gabc.initialopening",
      "number or nil",
      nil,
      "Drop cap mask opening radius, as a fraction of the image height"
    },
    {
      "gabc.initialscale",
      "string or number or nil",
      nil,
      "Scale of the drop cap image, independent of its height in lines"
    },
    {
      "gabc.initialxoffset",
      "string or number or nil",
      nil,
      "Horizontal offset of the drop cap image; negative = left"
    },
    {
      "gabc.initialyoffset",
      "string or number or nil",
      nil,
      "Vertical offset of the drop cap image; positive = down"
    },
    {
      "gabc.textfont",
      "string",
      "",
      "Font family for the lyrics; empty = document font"
    },
    {
      "gabc.renderer",
      "string",
      "auto",
      "auto, rsvg or sile (SVG renderer)"
    },
    {
      "gabc.orthography",
      "string",
      "1962",
      "Latin orthography: 1962 (default) or original"
    },
    {
      "gabc.barbreakpreference",
      "number",
      1,
      "Line break preference after a bar: 0 = historical, 1 = graded by bar weight"
    },
    {
      "gabc.pagebreakpreference",
      "number",
      1,
      "Page break preference after an important bar: 0 = none, 1 = -50 x (weight - 1)"
    }
  }
  for _, declaration in ipairs(declarations) do
    SILE.settings:declare({
      parameter = declaration[1],
      type = declaration[2],
      default = declaration[3],
      help = declaration[4]
    })
  end
  for name, def in pairs(dimension_defs) do
    SILE.settings:declare({
      parameter = "gabc." .. name,
      type = "string or number or nil",
      default = nil,
      help = "Engine dimension " .. name .. ": " .. tostring(def.description or "")
    })
  end
end
local sile_measure
sile_measure = function(family, weight, style)
  local options = SILE.font.loadDefaults({
    family = family,
    size = 1000,
    weight = weight,
    style = style
  })
  options.family = family
  options.filename = nil
  local layout
  layout = function(text)
    local items = SILE.shaper:shapeToken(text, options)
    local width = 0
    for i = 1, #items do
      width = width + items[i].width
    end
    return {
      advanceWidth = width,
      bbox = {
        minX = 0,
        maxY = 700,
        height = 900
      }
    }
  end
  return {
    unitsPerEm = 1000,
    layout = layout
  }
end
local resolved_family
resolved_family = function(family, weight, style)
  local options = SILE.font.loadDefaults({
    family = family,
    size = 1000,
    weight = weight,
    style = style
  })
  options.family = family
  options.filename = nil
  local face = SILE.font.cache(options, SILE.shaper.getFace)
  return face and face.family or family
end
local font_cache = { }
local sile_font
sile_font = function(requested)
  local family = requested
  if not family or family == "" then
    family = SILE.settings:get("gabc.textfont")
  end
  if not family or family == "" then
    family = SILE.settings:get("font.family")
  end
  local actual = resolved_family(family, 400, "normal")
  if font_cache[actual] then
    return font_cache[actual]
  end
  local variants = {
    Regular = {
      400,
      "normal"
    },
    Italic = {
      400,
      "italic"
    },
    Bold = {
      700,
      "normal"
    },
    BoldItalic = {
      700,
      "italic"
    }
  }
  local dictionary = { }
  for name, variant in pairs(variants) do
    dictionary[name] = sile_measure(actual, variant[1], variant[2])
    dictionary[actual .. name] = dictionary[name]
  end
  local font = {
    family = actual .. "{}",
    dictionary = dictionary
  }
  font_cache[actual] = font
  return font
end
local image_loader = nil
local provider
provider = function(base_dir, options)
  local deps = { }
  for key, value in pairs(gabc_pure) do
    deps[key] = value
  end
  deps.load_font = function(requested)
    return sile_font(requested)
  end
  deps.load_image = image_loader(base_dir, options)
  deps.tr = function(text)
    return text
  end
  deps.log = {
    warn = function(message)
      return SU.warn(tostring(message))
    end,
    info = function(message)
      return SU.debug("gabc", tostring(message))
    end
  }
  return deps
end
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
force_initial = function(source, initial)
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
    SU.error("gabc: invalid initial value '" .. tostring(initial) .. "' (auto, none or N lines)")
  end
  number = math.floor(number)
  local header, body = split_header(source)
  if header ~= source then
    return "initial-style: " .. number .. ";\n" .. header .. "%%\n" .. body
  end
  return "initial-style: " .. number .. ";\n%%\n" .. source
end
local frame_width_pt
frame_width_pt = function()
  return SILE.typesetter.frame:getLineWidth():tonumber()
end
local width_pt
width_pt = function(options)
  local spec = options.width or SILE.settings:get("gabc.width")
  if not spec or spec == "" then
    return frame_width_pt()
  end
  spec = tostring(spec)
  if spec:match("%%$") then
    spec = spec .. "fw"
  end
  return SU.cast("measurement", spec):tonumber()
end
local option
option = function(options, name)
  local value = options[name]
  if value ~= nil then
    return value
  end
  return SILE.settings:get("gabc." .. name)
end
local number_option
number_option = function(options, name, default)
  local value = option(options, name)
  if value == nil or value == "" then
    return default
  end
  return tonumber(value) or default
end
local scale_option
scale_option = function(options)
  local value = option(options, "initialscale")
  if value == nil or value == "" then
    return 1
  end
  local scale = nil
  if type(value) == "number" then
    scale = value
  else
    local text = tostring(value):match("^%s*(.-)%s*$")
    local number, unit = text:match("^([+-]?[%d.,]+)%s*(%%?)$")
    if not number then
      SU.error("gabc: invalid initialscale value '" .. text .. "' (number or percentage)")
    end
    scale = tonumber((number:gsub(",", ".")))
    if unit == "%" then
      scale = scale / 100
    end
  end
  if not scale or scale <= 0 then
    SU.error("gabc: initialscale must be positive")
  end
  return scale
end
local offset_option
offset_option = function(options, name)
  local value = option(options, name)
  if value == nil or value == "" then
    return {
      value = 0,
      unit = "staff"
    }
  end
  if type(value) == "number" then
    return {
      value = value,
      unit = "staff"
    }
  end
  local text = tostring(value):match("^%s*(.-)%s*$")
  local number, unit = text:match("^([+-]?[%d.,]+)%s*([%a%%]*)$")
  if number then
    number = tonumber((number:gsub(",", ".")))
    if unit == "%" then
      return {
        value = number / 100,
        unit = "fraction"
      }
    elseif unit == "" or unit == "staff" or unit == "si" then
      return {
        value = number,
        unit = "staff"
      }
    elseif SILE.types.unit[unit] then
      local ok, measurement = pcall(SU.cast, "measurement", text)
      if ok and measurement then
        return {
          value = measurement:tonumber() * SVG_PER_PT,
          unit = "svg"
        }
      end
    end
  end
  return SU.error("gabc: invalid " .. name .. " value '" .. text .. "' (staff intervals, SILE length or percentage)")
end
local dimension_value
dimension_value = function(name, value, def)
  if type(value) == "number" then
    return value
  end
  local text = tostring(value):match("^%s*(.-)%s*$")
  if text == "" then
    return nil
  end
  local number, unit = text:match("^([+-]?[%d.,]+)%s*([%a%%]*)$")
  local is_percentage = number ~= nil and unit == "%"
  local is_bare = number ~= nil and (unit == "" or is_percentage)
  if def.kind == "ratio" then
    if is_bare then
      return text
    end
    SU.error("gabc: dimension " .. name .. " is a factor (number or percentage), not a length: '" .. text .. "'")
  end
  if is_bare or (number and (unit == "staff" or unit == "si" or unit == "em")) then
    return text
  end
  if number and SILE.types.unit[unit] then
    local ok, measurement = pcall(SU.cast, "measurement", text)
    if ok and measurement then
      return string.format("%.10gbp", measurement:tonumber())
    end
  end
  return text
end
local dimension_options
dimension_options = function(options)
  local values = { }
  for name, def in pairs(dimension_defs) do
    local value = option(options, name)
    if value ~= nil then
      local converted = dimension_value(name, value, def)
      if converted ~= nil then
        values[name] = converted
      end
    end
  end
  if next(values) == nil then
    return nil
  end
  return values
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
local orthography_1962
orthography_1962 = function(options)
  local value = tostring(option(options, "orthography") or "1962")
  if value == "1962" then
    return true
  elseif value == "original" then
    return false
  end
  return SU.error("gabc: invalid orthography value '" .. value .. "' (1962 or original)")
end
local cache_directory
cache_directory = function(options)
  local directory = option(options, "cache")
  if not directory or directory == "" or directory == "none" or directory == "false" then
    return nil
  end
  return directory
end
local ensure_directory
ensure_directory = function(path)
  local lfs = require("lfs")
  local attributes = lfs.attributes(path)
  if attributes and attributes.mode == "directory" then
    return true
  end
  local ok, err = lfs.mkdir(path)
  if not ok and not (lfs.attributes(path) and lfs.attributes(path).mode == "directory") then
    SU.error("gabc: cannot create cache directory '" .. path .. "': " .. tostring(err))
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
local shell_quote
shell_quote = function(text)
  return "'" .. tostring(text):gsub("'", "'\\''") .. "'"
end
local run
run = function(command)
  local result = os.execute(command)
  if type(result) == "number" then
    return result == 0, result
  end
  return result == true, result
end
local rsvg_checked = nil
local have_rsvg
have_rsvg = function()
  if rsvg_checked == nil then
    rsvg_checked = run("command -v rsvg-convert >/dev/null 2>&1")
  end
  return rsvg_checked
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
local unfilter_png
unfilter_png = function(raw, height, stride, bpp)
  local rows = { }
  local position = 1
  local previous = { }
  for y = 1, height do
    local filter = raw:byte(position)
    position = position + 1
    if not filter then
      return nil, "truncated PNG data"
    end
    local row = { }
    for i = 1, stride do
      local byte = raw:byte(position)
      position = position + 1
      if not byte then
        return nil, "truncated PNG data"
      end
      local left = i > bpp and row[i - bpp] or 0
      local up = previous[i] or 0
      local upleft = i > bpp and previous[i - bpp] or 0
      if filter == 1 then
        byte = (byte + left) % 256
      elseif filter == 2 then
        byte = (byte + up) % 256
      elseif filter == 3 then
        byte = (byte + math.floor((left + up) / 2)) % 256
      elseif filter == 4 then
        byte = (byte + paeth(left, up, upleft)) % 256
      elseif filter ~= 0 then
        return nil, "unknown PNG filter " .. filter
      end
      row[i] = byte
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
local decode_png_mask
decode_png_mask = function(data, mask_options)
  local chunks, err = png_chunks(data)
  if not chunks then
    return nil, err
  end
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
  local channels = ({
    [0] = 1,
    [2] = 3,
    [3] = 1,
    [4] = 2,
    [6] = 4
  })[color]
  if not channels then
    return nil, "unsupported PNG colour type " .. tostring(color)
  end
  if depth ~= 8 and depth ~= 16 and not (color == 0 or color == 3) then
    return nil, "unsupported PNG bit depth " .. tostring(depth)
  end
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
  local bits = channels * depth
  local stride = math.floor((width * bits + 7) / 8)
  local bpp = math.max(1, math.floor((bits + 7) / 8))
  local rows, unfilter_err = unfilter_png(raw, height, stride, bpp)
  if not rows then
    return nil, unfilter_err
  end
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
  local coverage = { }
  for y = 1, height do
    local row = rows[y]
    local line = { }
    for x = 1, width do
      local value = nil
      if color == 6 then
        value = png_sample(row, (x - 1) * 4 + 3, depth)
      elseif color == 4 then
        value = png_sample(row, (x - 1) * 2 + 1, depth)
      elseif color == 3 then
        local index = png_sample(row, x - 1, depth) + 1
        if #transparency > 0 then
          value = transparency:byte(index) or 255
        else
          local rgb = palette[index] or {
            255,
            255,
            255
          }
          value = 255 - luminance(rgb[1], rgb[2], rgb[3])
        end
      elseif color == 2 then
        local r = scaled_sample(row, (x - 1) * 3, depth)
        local g = scaled_sample(row, (x - 1) * 3 + 1, depth)
        local b = scaled_sample(row, (x - 1) * 3 + 2, depth)
        value = 255 - luminance(r, g, b)
      else
        value = 255 - scaled_sample(row, x - 1, depth)
      end
      line[x] = value
    end
    coverage[y] = line
  end
  local mask = require("gabc_dropcap").mask_from_coverage(coverage, width, height, mask_options and mask_options.threshold or 128)
  local opening = mask_options and mask_options.opening or 0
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
local read_image_source
read_image_source = function(source, base_dir)
  if source:sub(1, #PNG_SIGNATURE) == PNG_SIGNATURE then
    return source
  end
  local candidates = { }
  if base_dir and base_dir ~= "" then
    candidates[#candidates + 1] = base_dir .. "/" .. source
  end
  if SILE.resolveFile then
    local resolved = SILE.resolveFile(source)
    if resolved then
      candidates[#candidates + 1] = resolved
    end
  end
  candidates[#candidates + 1] = source
  for _, path in ipairs(candidates) do
    local handle = io.open(path, "rb")
    if handle then
      local data = handle:read("*a")
      handle:close()
      return data, path
    end
  end
  return nil
end
image_loader = function(base_dir, options)
  return function(source)
    if type(source) ~= "string" then
      return nil
    end
    source = source:match("^%s*(.-)%s*$")
    if source == "" then
      return nil
    end
    local data = read_image_source(source, base_dir)
    if not data then
      return nil
    end
    options = options or { }
    local decoded, err = decode_png_mask(data, {
      threshold = number_option(options, "initialthreshold", 128),
      opening = number_option(options, "initialopening", 0)
    })
    if not decoded then
      SU.warn("gabc: lettrine image ignorée : " .. tostring(err))
      return nil
    end
    decoded.href = "data:image/png;base64," .. base64(data)
    return decoded
  end
end
local image_cache_key
image_cache_key = function(options, base_dir)
  local source = option(options, "initialimage")
  if not source or source == "" then
    return ""
  end
  local data = read_image_source(source, base_dir)
  if data then
    return tostring(source) .. ":" .. gabc_sha1(data)
  end
  return tostring(source)
end
local pad_svg_right
pad_svg_right = function(svg, margin)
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
  local new_head = head:gsub('width="[^"]*"', 'width="' .. (width + margin) .. '"', 1)
  new_head = new_head:gsub('viewBox="[^"]*"', 'viewBox="' .. minx .. " " .. miny .. " " .. (tonumber(viewwidth) + margin) .. " " .. viewheight .. '"', 1)
  local start, stop = svg:find(head, 1, true)
  return svg:sub(1, start - 1) .. new_head .. svg:sub(stop + 1)
end
local pad_svg_left
pad_svg_left = function(svg, margin)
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
  local new_head = head:gsub('width="[^"]*"', 'width="' .. (width + margin) .. '"', 1)
  new_head = new_head:gsub('viewBox="[^"]*"', 'viewBox="' .. (tonumber(minx) - margin) .. " " .. miny .. " " .. (tonumber(viewwidth) + margin) .. " " .. viewheight .. '"', 1)
  local start, stop = svg:find(head, 1, true)
  return svg:sub(1, start - 1) .. new_head .. svg:sub(stop + 1)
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
  local line_x, line_y = svg:match('<g class="chantLine"[^>]*transform="translate%(([^,]+),([^)]+)%)"')
  return svg:sub(1, start - 1) .. svg:sub(image_stop + 1), {
    x = (tonumber(line_x) or 0) + geometry.x,
    y = (tonumber(line_y) or 0) + geometry.y,
    width = geometry.width,
    height = geometry.height
  }
end
local drop_cap_lines
drop_cap_lines = function(options, source)
  local height = number_option(options, "initialheight", nil)
  if height then
    return math.max(1, math.ceil(height))
  end
  local initial = option(options, "initial")
  local lines = nil
  if initial == nil or initial == "" or initial == "auto" then
    local header = split_header(source)
    lines = tonumber(header:match("initial%-style%s*:%s*(%d+)")) or 1
  elseif initial == "none" or initial == "false" or initial == 0 then
    lines = 0
  else
    lines = tonumber(initial) or 0
  end
  return math.max(1, math.ceil(lines))
end
local engrave
engrave = function(source, width, options, base_dir, dimensions, renderer)
  gabc_env.set(provider(base_dir, options))
  local note_scale = number_option(options, "notescale", 1)
  local text_scale = number_option(options, "textscale", 1)
  gabc_engine.set_sizes(note_scale, text_scale)
  local color = option(options, "stafflinecolor")
  local render_options = {
    text_font = option(options, "textfont"),
    orthography_1962 = orthography_1962(options),
    dimensions = dimensions,
    bar_break_preference = number_option(options, "barbreakpreference", 1)
  }
  if color and color ~= "" and color ~= "#000" and color ~= "#000000" then
    render_options.staff_line_color = color
  end
  local annotation_color = option(options, "annotationcolor")
  if annotation_color and annotation_color ~= "" then
    render_options.annotation_color = annotation_color
  end
  local initial = option(options, "initial")
  source = force_initial(source, initial)
  local image = option(options, "initialimage")
  if image and image ~= "" then
    render_options.dropCapImage = image
    render_options.dropCapImageHeight = number_option(options, "initialheight", nil)
    render_options.dropCapMargin = number_option(options, "initialmargin", nil)
  end
  local width_svg = width * SVG_PER_PT
  local engrave_svg = math.max(1, width_svg - SVG_RIGHT_MARGIN)
  local pad = width_svg - engrave_svg
  dropcap_overlay.configure({
    scale = scale_option(options),
    x = offset_option(options, "initialxoffset"),
    y = offset_option(options, "initialyoffset")
  })
  local svg, lines, err = gabc_engine.render(source, engrave_svg, render_options)
  local left_overflow = dropcap_overlay.left_overflow()
  local dropcap_svg = dropcap_overlay.image_geometry()
  dropcap_overlay.reset()
  if not svg then
    return nil, err
  end
  if renderer == "sile" then
    left_overflow = 0
  end
  local _, height = gabc_engine.parse_size(svg)
  local bounds = gabc_engine.system_bounds(lines, height)
  local bars = gabc_bars.ending_bars(svg)
  local merge = 1
  if image and image ~= "" then
    merge = math.min(drop_cap_lines(options, source), #bounds)
  end
  local slices = { }
  local slice_bars = { }
  local image_page = nil
  local index = 1
  while index <= #bounds do
    local last = index == 1 and merge or index
    local slice = pad_svg_right(gabc_engine.svg_for_page(svg, bounds[index][1], bounds[last][2]), pad)
    if index == 1 then
      if renderer == "sile" then
        local image_svg = nil
        slice, image_svg = extract_dropcap_image(slice, dropcap_svg)
        local head = slice:match("<svg[^>]*>")
        local view_width = head and tonumber(head:match('width="([%d%.]+)"'))
        local view_height = head and tonumber(head:match('height="([%d%.]+)"'))
        if image_svg and view_width and view_width > 0 and view_height then
          local scale = width / view_width
          image_page = {
            x = image_svg.x * scale,
            y = image_svg.y * scale,
            width = image_svg.width * scale,
            height = image_svg.height * scale,
            system_height = view_height * scale
          }
        end
      else
        slice = pad_svg_left(slice, left_overflow)
      end
    end
    slices[#slices + 1] = slice
    slice_bars[#slice_bars + 1] = bars[last] or ""
    index = last + 1
  end
  return slices, left_overflow, image_page, slice_bars
end
local system_pdf
system_pdf = function(svg, svg_path, pdf_path, renderer)
  local handle = assert(io.open(svg_path, "wb"))
  handle:write(svg)
  handle:close()
  if renderer == "sile" then
    return svg_path
  end
  local raw_pdf = pdf_path:gsub("%.pdf$", ".rsvg.pdf")
  local ok, status = have_rsvg()
  if not ok then
    SU.error("gabc: rsvg-convert not found; run SILE inside `nix-shell -p librsvg` " .. "or install librsvg")
  end
  local command = "rsvg-convert -f pdf -o " .. shell_quote(raw_pdf) .. " " .. shell_quote(svg_path)
  ok, status = run(command)
  if not ok then
    SU.error("gabc: rsvg-convert failed (" .. tostring(status) .. ") for " .. svg_path)
  end
  command = "gs -q -dNOPAUSE -dBATCH -sDEVICE=pdfwrite -dCompatibilityLevel=" .. PDF_COMPATIBILITY .. " -sOutputFile=" .. shell_quote(pdf_path) .. " " .. shell_quote(raw_pdf)
  ok, status = run(command)
  if not ok then
    SU.error("gabc: Ghostscript failed (" .. tostring(status) .. ") for " .. raw_pdf)
  end
  os.remove(raw_pdf)
  return pdf_path
end
local insert_system
insert_system = function(path, width, renderer, left, dropcap)
  SILE.typesetter:leaveHmode()
  left = left or 0
  if renderer == "sile" then
    SILE.call("svg", {
      src = path,
      width = string.format("%.4fpt", width)
    })
    if dropcap then
      SILE.typesetter:pushHbox({
        width = 0,
        height = 0,
        depth = 0,
        outputYourself = function(_, typesetter, _)
          local cursor_x = SU.cast("number", typesetter.frame.state.cursorX)
          local cursor_y = SU.cast("number", typesetter.frame.state.cursorY)
          return SILE.outputter:drawImage(dropcap.path, cursor_x - width + dropcap.x, cursor_y - dropcap.system_height + dropcap.y, dropcap.width, dropcap.height, 1)
        end
      })
    end
  elseif left <= 0 then
    SILE.call("img", {
      src = path,
      width = string.format("%.4fpt", width)
    })
  else
    local full_width = width + left
    local box_width, box_height = SILE.outputter:getImageSize(path, 1)
    local height = box_height * full_width / box_width
    SILE.typesetter:pushHbox({
      width = width,
      height = height,
      depth = 0,
      value = path,
      outputYourself = function(node, typesetter, _)
        SILE.outputter:drawImage(node.value, typesetter.frame.state.cursorX - left, typesetter.frame.state.cursorY - node.height, full_width, node.height, 1)
        return typesetter.frame:advanceWritingDirection(node.width)
      end
    })
  end
  SILE.typesetter:leaveHmode()
  SILE.typesetter:pushVglue(SILE.types.node.vglue("0pt plus 1pt"))
  return SILE.call("penalty", {
    penalty = 0
  })
end
local render_gabc
render_gabc = function(source, options, self, base_dir)
  options = normalize_options(options)
  if not source or source:match("^%s*$") then
    SU.error("gabc: empty GABC source")
  end
  source = source:gsub("\r\n", "\n"):gsub("\r", "\n")
  if not source:match("\n$") then
    source = source .. "\n"
  end
  local width = width_pt(options)
  local dimensions = dimension_options(options)
  local renderer = option(options, "renderer") or "auto"
  local directory = cache_directory(options)
  local use_manifest = directory ~= nil
  if not directory then
    directory = "tmp-gabc"
  end
  ensure_directory(directory)
  local font_family = sile_font(option(options, "textfont")).family
  local key = gabc_sha1(table.concat({
    VERSION,
    engine_digest.digest(root),
    source,
    string.format("%.6f", width),
    tostring(number_option(options, "notescale", 1)),
    tostring(number_option(options, "textscale", 1)),
    tostring(option(options, "stafflinecolor")),
    tostring(option(options, "annotationcolor")),
    tostring(option(options, "initial")),
    tostring(option(options, "initialmargin")),
    tostring(option(options, "initialheight")),
    tostring(option(options, "initialthreshold")),
    tostring(option(options, "initialopening")),
    tostring(option(options, "initialscale")),
    tostring(option(options, "initialxoffset")),
    tostring(option(options, "initialyoffset")),
    image_cache_key(options, base_dir),
    font_family,
    renderer,
    tostring(orthography_1962(options)),
    tostring(number_option(options, "barbreakpreference", 1)),
    dimensions_key(dimensions),
    tostring(SVG_RIGHT_MARGIN),
    PDF_COMPATIBILITY
  }, "\0"))
  local extension = renderer == "sile" and ".svg" or ".pdf"
  self:loadPackage("image")
  if renderer == "sile" then
    self:loadPackage("svg")
  end
  local dropcap_png = nil
  local initial_image = option(options, "initialimage")
  if renderer == "sile" and initial_image and initial_image ~= "" then
    local data = read_image_source(initial_image, base_dir)
    if data then
      dropcap_png = directory .. "/" .. key .. "-dropcap.png"
      local handle = assert(io.open(dropcap_png, "wb"))
      handle:write(data)
      handle:close()
    end
  end
  local manifest = use_manifest and (directory .. "/" .. key .. ".manifest") or nil
  local systems = { }
  local left_offsets = { }
  local image_pages = { }
  local bars = { }
  if manifest and file_exists(manifest) then
    local handle = io.open(manifest, "r")
    local content = handle:read("*a")
    handle:close()
    local fields = { }
    for field in content:gmatch("%S+") do
      fields[#fields + 1] = field
    end
    local count = tonumber(fields[1])
    local left = tonumber(fields[2]) or 0
    local complete = count and count > 0
    for index = 1, count or 0 do
      local path = directory .. "/" .. key .. "-" .. index .. extension
      if not file_exists(path) then
        complete = false
        break
      end
      systems[index] = path
    end
    if complete then
      left_offsets[1] = left
      local has_image = tonumber(fields[3]) ~= nil
      if has_image then
        image_pages[1] = {
          system_height = tonumber(fields[3]),
          x = tonumber(fields[4]) or 0,
          y = tonumber(fields[5]) or 0,
          width = tonumber(fields[6]) or 0,
          height = tonumber(fields[7]) or 0
        }
      end
      local first_bar = has_image and 8 or 3
      for index = 1, count do
        local name = fields[first_bar + index - 1]
        if name and name ~= "-" then
          bars[index] = name
        end
      end
    else
      systems = { }
    end
  end
  if #systems == 0 then
    local slices, left_overflow, image_page, slice_bars = engrave(source, width, options, base_dir, dimensions, renderer)
    if not slices then
      SU.error(tostring(left_overflow))
    end
    bars = slice_bars or { }
    local left = (left_overflow or 0) / SVG_PER_PT
    for index, slice in ipairs(slices) do
      slice = slice:gsub('font%-family="([^"]*)"', function(value)
        return 'font-family="' .. value:gsub("{}", "") .. '"'
      end)
      local slice_base = directory .. "/" .. key .. "-" .. index
      systems[index] = system_pdf(slice, slice_base .. ".svg", slice_base .. extension, renderer)
      left_offsets[index] = index == 1 and left or 0
    end
    image_pages[1] = image_page
    if manifest then
      local handle = assert(io.open(manifest, "w"))
      local values = {
        tostring(#systems),
        string.format("%.6f", left)
      }
      if image_page then
        for _, name in ipairs({
          "system_height",
          "x",
          "y",
          "width",
          "height"
        }) do
          values[#values + 1] = string.format("%.6f", image_page[name])
        end
      end
      for index = 1, #systems do
        local name = bars[index]
        values[#values + 1] = (name and name ~= "") and name or "-"
      end
      handle:write(table.concat(values, " "))
      handle:close()
    end
  end
  if dropcap_png and image_pages[1] then
    image_pages[1].path = dropcap_png
  end
  SILE.settings:pushState()
  SILE.settings:set("document.parindent", SILE.types.node.glue())
  local page_preference = number_option(options, "pagebreakpreference", 1)
  for index, path in ipairs(systems) do
    insert_system(path, width, renderer, left_offsets[index] or 0, index == 1 and image_pages[1] or nil)
    if index < #systems then
      local penalty = gabc_bars.page_penalty(bars[index], page_preference)
      if penalty then
        SILE.typesetter:pushVpenalty({
          penalty = penalty
        })
      end
    end
  end
  return SILE.settings:popState()
end
local content_source
content_source = function(content)
  if not content then
    return ""
  end
  return SU.ast.contentToString(content)
end
package.registerRawHandlers = function(self)
  return self:registerRawHandler("gabc", function(options, content)
    return render_gabc(content[1], options, self)
  end)
end
package.registerCommands = function(self)
  self:registerCommand("gabc", (function(options, content)
    return render_gabc(content_source(content), options, self)
  end), "Engraves inline GABC chant")
  self:registerCommand("gabcfile", (function(options, content)
    local path = content_source(content):match("^%s*(.-)%s*$")
    if not path or path == "" then
      SU.error("gabcfile: missing file name")
    end
    local resolved = SILE.resolveFile(path)
    if not resolved then
      SU.error("gabcfile: cannot find '" .. path .. "'")
    end
    local handle = io.open(resolved, "rb")
    if not handle then
      SU.error("gabcfile: cannot read '" .. resolved .. "'")
    end
    local source = handle:read("*a")
    handle:close()
    local directory = resolved:match("^(.*)/[^/]*$")
    return render_gabc(source, options, self, directory)
  end), "Engraves a GABC file")
  return self:registerCommand("gabcsetup", (function(options, _)
    options = normalize_options(options)
    local names = {
      width = "width",
      notescale = "notescale",
      textscale = "textscale",
      stafflinecolor = "stafflinecolor",
      annotationcolor = "annotationcolor",
      cache = "cache",
      initial = "initial",
      initialimage = "initialimage",
      initialmargin = "initialmargin",
      initialheight = "initialheight",
      initialthreshold = "initialthreshold",
      initialopening = "initialopening",
      initialscale = "initialscale",
      initialxoffset = "initialxoffset",
      initialyoffset = "initialyoffset",
      textfont = "textfont",
      renderer = "renderer",
      orthography = "orthography",
      barbreakpreference = "barbreakpreference",
      pagebreakpreference = "pagebreakpreference"
    }
    for name in pairs(dimension_defs) do
      names[name] = name
    end
    for name, value in pairs(options) do
      local setting = names[name]
      if not setting then
        SU.error("gabcsetup: unknown option '" .. tostring(name) .. "'")
      end
      SILE.settings:set("gabc." .. setting, value)
    end
  end), "Sets global GABC options")
end
package.documentation = [[\begin{document}
The \autodoc:package{gabc} package engraves Gregorian chant written in GABC:
\autodoc:command{\gabc[options]{...}}, the environment
\autodoc:command{\begin[options]{gabc} ... \end{gabc}} and
\autodoc:command{\gabcfile[options]{path.gabc}}.
Options: \autodoc:parameter{width}, \autodoc:parameter{notescale},
\autodoc:parameter{textscale}, \autodoc:parameter{stafflinecolor},
\autodoc:parameter{annotationcolor},
\autodoc:parameter{initial}, \autodoc:parameter{initialimage},
\autodoc:parameter{initialmargin}, \autodoc:parameter{initialheight},
\autodoc:parameter{initialthreshold}, \autodoc:parameter{initialopening},
\autodoc:parameter{initialscale}, \autodoc:parameter{initialxoffset},
\autodoc:parameter{initialyoffset}, \autodoc:parameter{cache}, \autodoc:parameter{textfont},
\autodoc:parameter{renderer}, \autodoc:parameter{orthography},
\autodoc:parameter{barbreakpreference} and \autodoc:parameter{pagebreakpreference}.
The engine's layout dimensions are accepted under their own names
(\autodoc:parameter{staffsize}, \autodoc:parameter{interglyphspace},
\autodoc:parameter{interwordspacenotes}, ...; see the README).
\autodoc:parameter{initialscale} scales the image drop cap independently of
the lines it covers; \autodoc:parameter{initialxoffset} and
\autodoc:parameter{initialyoffset} shift it (negative x = left, positive y =
down). A bare number is in staff intervals; a SILE length or a percentage of
the drawn image size is accepted too. The wrap follows the drawn image.
\autodoc:parameter{barbreakpreference} grades line breaks after a bar
(0 = historical, 1 = by bar importance); \autodoc:parameter{pagebreakpreference}
grades page breaks the same way (0 = no penalty, 1 = -50 per step).
\end{document}
]]
return package
