-- sile-gabc: Gregorian chant from GABC for SILE.
--
-- The engraver is the pure Lua/MoonScript port of exsurge in the
-- vendor/gabc submodule (gabc-engine, see vendor/gabc/README.md). This
-- package is only the SILE integration: it measures text with SILE's own
-- shaper (so the SVG text and SILE agree on the font), engraves at the
-- current frame width, splits the
-- score by system, and inserts each system as its own vertical box.
--
-- SVG user units are CSS pixels (1 px = 1/96 in); SILE works in points
-- (1 pt = 1/72 in), hence the 96/72 factor below.

local base = require("packages.base")

local package = pl.class(base)
package._name = "gabc"

-- Make the vendored engine reachable from this file's own location:
-- <root>/packages/gabc/init.lua -> <root>/vendor/gabc.
local here = debug.getinfo(1, "S").source:match("^@(.*)/packages/gabc/init%.lua$")
local root = here or "."
_G.package.path = root .. "/vendor/gabc/?.lua;" .. root .. "/vendor/gabc/?/init.lua;" .. _G.package.path

local gabc_env = require("gabc_env")
local gabc_pure = require("gabc_pure")
local gabc_engine = require("gabc_engine")
local gabc_sha1 = require("gabc_sha1")
-- Named layout dimensions of the engine (exsurge/dimensions.moon).
local dimension_defs = require("exsurge.dimensions").defs
-- Position/size options of the image drop cap, applied to the vendored
-- engine at runtime (the submodule is never edited).
_G.package.path = root .. "/packages/gabc/?.lua;" .. _G.package.path
local dropcap_overlay = require("gabc_dropcap_overlay")
local engine_digest = require("gabc_engine_digest")

local VERSION = "sile-gabc/0.1.7"
-- libtexpdf accepts Ghostscript's PDF 1.4 output. At 1.3 Ghostscript has no
-- transparency and flattens a page containing an image with alpha (the drop
-- cap) into one big raster; 1.4 keeps the vectors and a small image + SMask.
local PDF_COMPATIBILITY = "1.4"
local SVG_PER_PT = 96 / 72 -- 1 pt = 4/3 SVG user unit
-- Exsurge lays each line out exactly to the requested width: the final bar
-- and the custos sit flush against the right edge of the SVG, where rsvg
-- clips them. Keep one staff space (the staff lines are 12 units apart) of
-- right margin in every system slice.
local SVG_RIGHT_MARGIN = 12

-- ---------------------------------------------------------------------------
-- Settings
-- ---------------------------------------------------------------------------

function package:declareSettings()
   local declarations = {
      { "gabc.width", "string or nil", nil, "Engraving width; nil = current frame width" },
      { "gabc.notescale", "number", 1, "Scale factor for the neumes" },
      { "gabc.textscale", "number", 1, "Scale factor for the lyric text" },
      { "gabc.stafflinecolor", "string", "#000000", "Colour of the staff lines" },
      { "gabc.cache", "string", "tmp-gabc", "Cache directory for engraved systems" },
      { "gabc.initial", "string or nil", nil, "Drop cap height in lines: auto, none or N" },
      { "gabc.initialimage", "string or nil", nil, "Drop cap image: PNG path or data" },
      { "gabc.initialmargin", "number or nil", nil, "Gap after the image ink, in staff intervals" },
      { "gabc.initialheight", "number or nil", nil, "Drop cap image height in lines; default: initial" },
      { "gabc.initialthreshold", "number or nil", nil, "Ink threshold (0-255) for the drop cap image mask" },
      { "gabc.initialopening", "number or nil", nil, "Drop cap mask opening radius, as a fraction of the image height" },
      { "gabc.initialscale", "string or number or nil", nil, "Scale of the drop cap image, independent of its height in lines" },
      { "gabc.initialxoffset", "string or number or nil", nil, "Horizontal offset of the drop cap image; negative = left" },
      { "gabc.initialyoffset", "string or number or nil", nil, "Vertical offset of the drop cap image; positive = down" },
      { "gabc.textfont", "string", "", "Font family for the lyrics; empty = document font" },
      { "gabc.renderer", "string", "auto", "auto, rsvg or sile (SVG renderer)" },
      { "gabc.orthography", "string", "1962", "Latin orthography: 1962 (default) or original" },
      { "gabc.barbreakpreference", "number", 1, "Line break preference after a bar: 0 = historical, 1 = graded by bar weight" },
      { "gabc.pagebreakpreference", "number", 1, "Page break preference after an important bar: 0 = none, 1 = -50 x (weight - 1)" },
   }
   for _, declaration in ipairs(declarations) do
      SILE.settings:declare({
         parameter = declaration[1],
         type = declaration[2],
         default = declaration[3],
         help = declaration[4],
      })
   end
   -- One setting per engine dimension; nil keeps the engine default.
   for name, def in pairs(dimension_defs) do
      SILE.settings:declare({
         parameter = "gabc." .. name,
         type = "string or number or nil",
         default = nil,
         help = "Engine dimension " .. name .. ": " .. tostring(def.description or ""),
      })
   end
end

-- ---------------------------------------------------------------------------
-- Text metrics for exsurge, taken from SILE's shaper
-- ---------------------------------------------------------------------------

-- exsurge lays text out with a font object { unitsPerEm, layout(text) }.
-- SILE's shaper resolves the same fontconfig faces the SVG renderer will
-- use, so measuring with it keeps note/lyric spacing exact. We shape at
-- 1000 pt and claim unitsPerEm = 1000: a width in points is then numerically
-- the width in font units.
local function sile_measure(family, weight, style)
   local options = SILE.font.loadDefaults({
      family = family,
      size = 1000,
      weight = weight,
      style = style,
   })
   -- A document using \font[filename=...] must not replace our family.
   options.family = family
   options.filename = nil
   local function layout(text)
      local items = SILE.shaper:shapeToken(text, options)
      local width = 0
      for i = 1, #items do
         width = width + items[i].width
      end
      -- Vertical extents only guide lyric collision spacing; keep the values
      -- of the fake font the engine was designed around.
      return { advanceWidth = width, bbox = { minX = 0, maxY = 700, height = 900 } }
   end
   return { unitsPerEm = 1000, layout = layout }
end

local function resolved_family(family, weight, style)
   local options = SILE.font.loadDefaults({
      family = family,
      size = 1000,
      weight = weight,
      style = style,
   })
   options.family = family
   options.filename = nil
   local face = SILE.font.cache(options, SILE.shaper.getFace)
   return face and face.family or family
end

local font_cache = {}

local function sile_font(requested)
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
      Regular = { 400, "normal" },
      Italic = { 400, "italic" },
      Bold = { 700, "normal" },
      BoldItalic = { 700, "italic" },
   }
   local dictionary = {}
   for name, variant in pairs(variants) do
      dictionary[name] = sile_measure(actual, variant[1], variant[2])
      -- exsurge replaces "{}" in the family by the style name.
      dictionary[actual .. name] = dictionary[name]
   end
   local font = { family = actual .. "{}", dictionary = dictionary }
   font_cache[actual] = font
   return font
end

-- Defined with the drop cap image helpers below; provider closes over it.
local image_loader

-- The engine gets its dependencies through gabc_env. Everything comes from
-- the vendored pure adapter except the font, which SILE measures, and the
-- log, which goes to SILE's debug output.
local function provider(base_dir, options)
   local deps = {}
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
         SU.warn(tostring(message))
      end,
      info = function(message)
         SU.debug("gabc", tostring(message))
      end,
   }
   return deps
end

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------

local function split_header(source)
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

-- The engine names its drop cap options initial-style / initial-image in the
-- GABC header and dropCapLines / dropCapImage / dropCapImageHeight /
-- dropCapMargin in render options. The package keeps its flat names
-- (initial, initialimage, ...) and accepts the dashed engine names as
-- aliases.
local OPTION_ALIASES = {
   ["initial-style"] = "initial",
   ["initial-image"] = "initialimage",
   ["initial-margin"] = "initialmargin",
   ["initial-height"] = "initialheight",
   ["initial-threshold"] = "initialthreshold",
   ["initial-opening"] = "initialopening",
   ["initial-scale"] = "initialscale",
   ["initial-x-offset"] = "initialxoffset",
   ["initial-y-offset"] = "initialyoffset",
}

local function normalize_options(options)
   local normalized = options
   for alias, name in pairs(OPTION_ALIASES) do
      if options[alias] ~= nil then
         if normalized == options then
            normalized = {}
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

-- Force the drop cap style: 0 = none, N = N lines. The engine reads the
-- first `initial-style` header field (gabc_engine.moon, initial_style), so
-- prepending one wins over the file's own value.
local function force_initial(source, initial)
   if not initial or initial == "" or initial == "auto" then
      return source
   end
   local number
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

local function frame_width_pt()
   return SILE.typesetter.frame:getLineWidth():tonumber()
end

local function width_pt(options)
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

local function option(options, name)
   local value = options[name]
   if value ~= nil then
      return value
   end
   return SILE.settings:get("gabc." .. name)
end

local function number_option(options, name, default)
   local value = option(options, name)
   if value == nil or value == "" then
      return default
   end
   return tonumber(value) or default
end

-- initialscale: a plain multiplier, also accepted as a percentage.
local function scale_option(options)
   local value = option(options, "initialscale")
   if value == nil or value == "" then
      return 1
   end
   local scale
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

-- initialxoffset / initialyoffset: a bare number is in staff intervals (like
-- the engine dimensions), a percentage is a fraction of the drawn image
-- width/height, and a SILE length (pt, mm, ...) is resolved by SILE and
-- converted to SVG user units (1 pt = 96/72 unit).
local function offset_option(options, name)
   local value = option(options, name)
   if value == nil or value == "" then
      return { value = 0, unit = "staff" }
   end
   if type(value) == "number" then
      return { value = value, unit = "staff" }
   end
   local text = tostring(value):match("^%s*(.-)%s*$")
   local number, unit = text:match("^([+-]?[%d.,]+)%s*([%a%%]*)$")
   if number then
      number = tonumber((number:gsub(",", ".")))
      if unit == "%" then
         return { value = number / 100, unit = "fraction" }
      elseif unit == "" or unit == "staff" or unit == "si" then
         return { value = number, unit = "staff" }
      elseif SILE.types.unit[unit] then
         local ok, measurement = pcall(SU.cast, "measurement", text)
         if ok and measurement then
            return { value = measurement:tonumber() * SVG_PER_PT, unit = "svg" }
         end
      end
   end
   SU.error("gabc: invalid " .. name .. " value '" .. text ..
      "' (staff intervals, SILE length or percentage)")
end

-- Engine dimensions take their own units: staff intervals (bare number,
-- staff/si/em), TeX units (pt, mm, ...) or a percentage of the default.
-- SILE lengths are accepted too: for a length dimension, a value carrying a
-- SILE unit (pt, mm, in, %fw, ...) is resolved by SILE and handed to the
-- engine as PostScript points ("bp"), because SILE's pt is 1/72 in (a TeX
-- bp) while the engine's pt is a TeX point (1/72.27 in). Ratio dimensions
-- (staffsize, stafflinethickness, condensingtolerance) are multipliers: only
-- numbers and percentages make sense there.
local function dimension_value(name, value, def)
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
   -- Only hand simple SILE measurements to SILE: an unparsable string would
   -- print its own error before the engine gets to give the readable one, and
   -- TeX extended forms ("10 true pt") are the engine's business.
   if number and SILE.types.unit[unit] then
      local ok, measurement = pcall(SU.cast, "measurement", text)
      if ok and measurement then
         return string.format("%.10gbp", measurement:tonumber())
      end
   end
   -- Not a SILE measurement: leave it to the engine for its readable error.
   return text
end

-- The dimensions explicitly set for this block (nil when none is).
local function dimension_options(options)
   local values = {}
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

-- Stable cache-key fragment for a dimensions table.
local function dimensions_key(values)
   if not values then
      return ""
   end
   local names = {}
   for name in pairs(values) do
      names[#names + 1] = name
   end
   table.sort(names)
   local parts = {}
   for _, name in ipairs(names) do
      parts[#parts + 1] = name .. "=" .. tostring(values[name])
   end
   return table.concat(parts, ",")
end

-- The engine applies the 1962 orthography (cœli -> cæli, numquam ->
-- nunquam, ...) to the lyric text by default; `original` keeps the spelling
-- of the GABC source. Passed through render_opts, which takes precedence
-- over the engine's own global flag.
local function orthography_1962(options)
   local value = tostring(option(options, "orthography") or "1962")
   if value == "1962" then
      return true
   elseif value == "original" then
      return false
   end
   SU.error("gabc: invalid orthography value '" .. value .. "' (1962 or original)")
end

local function cache_directory(options)
   local directory = option(options, "cache")
   if not directory or directory == "" or directory == "none" or directory == "false" then
      return nil
   end
   return directory
end

local function ensure_directory(path)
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

local function file_exists(path)
   local handle = io.open(path, "rb")
   if handle then
      handle:close()
      return true
   end
   return false
end

local function shell_quote(text)
   return "'" .. tostring(text):gsub("'", "'\\''") .. "'"
end

local function run(command)
   local result = os.execute(command)
   if type(result) == "number" then
      return result == 0, result
   end
   return result == true, result
end

local rsvg_checked = nil

local function have_rsvg()
   if rsvg_checked == nil then
      rsvg_checked = run("command -v rsvg-convert >/dev/null 2>&1")
   end
   return rsvg_checked
end

-- ---------------------------------------------------------------------------
-- Drop cap images
-- ---------------------------------------------------------------------------
-- gabc_env.load_image(source) -> { width, height, rows, href }: rows is the
-- binary ink mask (gabc_dropcap.mask_from_coverage) and href the SVG data
-- URI. PNG is decoded here without a heavy dependency: zlib ships with SILE,
-- the chunk and scanline handling is plain Lua.

local PNG_SIGNATURE = "\137PNG\r\n\26\n"

local function u32(data, position)
   local a, b, c, d = data:byte(position, position + 3)
   if not d then
      return nil
   end
   return a * 16777216 + b * 65536 + c * 256 + d
end

local function png_chunks(data)
   if data:sub(1, #PNG_SIGNATURE) ~= PNG_SIGNATURE then
      return nil, "not a PNG"
   end
   local position = #PNG_SIGNATURE + 1
   local chunks = {}
   while position + 11 <= #data do
      local length = u32(data, position)
      if not length then
         break
      end
      local kind = data:sub(position + 4, position + 7)
      local payload = data:sub(position + 8, position + 7 + length)
      chunks[kind] = chunks[kind] or {}
      chunks[kind][#chunks[kind] + 1] = payload
      position = position + 12 + length
      if kind == "IEND" then
         break
      end
   end
   return chunks
end

local function paeth(a, b, c)
   local p = a + b - c
   local pa, pb, pc = math.abs(p - a), math.abs(p - b), math.abs(p - c)
   if pa <= pb and pa <= pc then
      return a
   elseif pb <= pc then
      return b
   end
   return c
end

-- Undo the per-scanline filters; rows[y] is an array of bytes.
local function unfilter_png(raw, height, stride, bpp)
   local rows = {}
   local position = 1
   local previous = {}
   for y = 1, height do
      local filter = raw:byte(position)
      position = position + 1
      if not filter then
         return nil, "truncated PNG data"
      end
      local row = {}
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

-- Sample `index` (0-based) of a scanline: 8-bit values as-is, 16-bit high
-- byte, sub-byte values unpacked from their bit position.
local function png_sample(row, index, depth)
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

local function scaled_sample(row, index, depth)
   local value = png_sample(row, index, depth)
   if depth == 8 or depth == 16 then
      return value
   end
   return math.floor(value * 255 / (2 ^ depth - 1) + 0.5)
end

local function luminance(r, g, b)
   return math.floor((r * 299 + g * 587 + b * 114) / 1000 + 0.5)
end

-- Separable sliding-window minimum (erosion) or maximum (dilation) on a
-- binary mask of booleans, with a square element of the given radius.
-- Pixels outside the image count as empty, like a zero border.
local function sliding_filter(rows, width, height, radius, is_max)
   local horizontal = {}
   for y = 1, height do
      local row = rows[y]
      local line = {}
      local positions, values = {}, {}
      local head, tail = 1, 0
      for x = 1, width + radius do
         local value = 0
         if x <= width and row and row[x] then
            value = 1
         end
         while tail >= head and
            ((is_max and values[tail] <= value) or (not is_max and values[tail] >= value)) do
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
   local vertical = {}
   for y = 1, height do
      vertical[y] = {}
   end
   for x = 1, width do
      local positions, values = {}, {}
      local head, tail = 1, 0
      for y = 1, height + radius do
         local value = 0
         if y <= height and horizontal[y][x] then
            value = 1
         end
         while tail >= head and
            ((is_max and values[tail] <= value) or (not is_max and values[tail] >= value)) do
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

-- Binary morphological opening: erosion then dilation with a square
-- element. It removes ink details thinner than 2 * radius + 1 pixels while
-- keeping the thick parts of the letter, so the wrap indents follow the
-- letter body and not its thin flourishes.
local function open_mask(rows, width, height, radius)
   radius = math.floor(radius + 0.5)
   if radius <= 0 then
      return rows
   end
   local eroded = sliding_filter(rows, width, height, radius, false)
   return sliding_filter(eroded, width, height, radius, true)
end

-- Decode a PNG into a binary ink mask: alpha when the image has one, else
-- 255 - luminance (white = no ink). mask_options tune the mask: `threshold`
-- (0-255, default 128) is the coverage level of ink, and `opening` (a
-- fraction of the image height) removes details thinner than that.
local function decode_png_mask(data, mask_options)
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
   local channels = ({ [0] = 1, [2] = 3, [3] = 1, [4] = 2, [6] = 4 })[color]
   if not channels then
      return nil, "unsupported PNG colour type " .. tostring(color)
   end
   if depth ~= 8 and depth ~= 16 and not (color == 0 or color == 3) then
      return nil, "unsupported PNG bit depth " .. tostring(depth)
   end
   local compressed = table.concat(chunks.IDAT or {})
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
   -- Palette colours and their optional transparency.
   local palette = {}
   local plte = chunks.PLTE and chunks.PLTE[1]
   if plte then
      for i = 1, #plte, 3 do
         palette[#palette + 1] = { plte:byte(i, i + 2) }
      end
   end
   local transparency = chunks.tRNS and chunks.tRNS[1] or ""
   local coverage = {}
   for y = 1, height do
      local row = rows[y]
      local line = {}
      for x = 1, width do
         local value
         if color == 6 then -- RGBA
            value = png_sample(row, (x - 1) * 4 + 3, depth)
         elseif color == 4 then -- grey + alpha
            value = png_sample(row, (x - 1) * 2 + 1, depth)
         elseif color == 3 then -- palette
            local index = png_sample(row, x - 1, depth) + 1
            if #transparency > 0 then
               -- tRNS lists alpha per palette entry; entries past its end
               -- are fully opaque (PNG spec), not luminance-inked.
               value = transparency:byte(index) or 255
            else
               local rgb = palette[index] or { 255, 255, 255 }
               value = 255 - luminance(rgb[1], rgb[2], rgb[3])
            end
         elseif color == 2 then -- RGB
            local r = scaled_sample(row, (x - 1) * 3, depth)
            local g = scaled_sample(row, (x - 1) * 3 + 1, depth)
            local b = scaled_sample(row, (x - 1) * 3 + 2, depth)
            value = 255 - luminance(r, g, b)
         else -- grey
            value = 255 - scaled_sample(row, x - 1, depth)
         end
         line[x] = value
      end
      coverage[y] = line
   end
   local mask = require("gabc_dropcap").mask_from_coverage(coverage, width, height,
      mask_options and mask_options.threshold or 128)
   local opening = mask_options and mask_options.opening or 0
   local rows_mask = mask.rows
   if opening and opening > 0 then
      rows_mask = open_mask(rows_mask, width, height, opening * height)
   end
   return { width = width, height = height, rows = rows_mask }
end

local BASE64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

local function base64(data)
   local out = {}
   for i = 1, #data, 3 do
      local a, b, c = data:byte(i, i + 2)
      local n = a * 65536 + (b or 0) * 256 + (c or 0)
      local c1 = math.floor(n / 262144) % 64
      local c2 = math.floor(n / 4096) % 64
      local c3 = math.floor(n / 64) % 64
      local c4 = n % 64
      out[#out + 1] = BASE64:sub(c1 + 1, c1 + 1) .. BASE64:sub(c2 + 1, c2 + 1)
      out[#out + 1] = (b and BASE64:sub(c3 + 1, c3 + 1) or "=") ..
         (c and BASE64:sub(c4 + 1, c4 + 1) or "=")
   end
   return table.concat(out)
end

-- A source is either raw PNG data or a path, looked up next to the GABC file
-- first, then through SILE's input paths, then the current directory.
local function read_image_source(source, base_dir)
   if source:sub(1, #PNG_SIGNATURE) == PNG_SIGNATURE then
      return source
   end
   local candidates = {}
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
      options = options or {}
      local decoded, err = decode_png_mask(data, {
         threshold = number_option(options, "initialthreshold", 128),
         opening = number_option(options, "initialopening", 0),
      })
      if not decoded then
         SU.warn("gabc: lettrine image ignorée : " .. tostring(err))
         return nil
      end
      decoded.href = "data:image/png;base64," .. base64(data)
      return decoded
   end
end

local function image_cache_key(options, base_dir)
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

-- ---------------------------------------------------------------------------
-- Engraving and system insertion
-- ---------------------------------------------------------------------------

-- Widen a slice's viewBox (and width attribute) on the right, so elements
-- placed at the engraved width are not flush against the clipping edge.
local function pad_svg_right(svg, margin)
   local head = svg:match("<svg[^>]*>")
   if not head then
      return svg
   end
   local width = tonumber(head:match('width="([%d%.]+)"'))
   local viewbox = head:match('viewBox="([^"]+)"')
   local minx, miny, viewwidth, viewheight
   if viewbox then
      minx, miny, viewwidth, viewheight =
         viewbox:match("([%-%d%.]+)%s+([%-%d%.]+)%s+([%-%d%.]+)%s+([%-%d%.]+)")
   end
   if not (width and minx) then
      return svg
   end
   local new_head = head:gsub('width="[^"]*"', 'width="' .. (width + margin) .. '"', 1)
   new_head = new_head:gsub('viewBox="[^"]*"',
      'viewBox="' .. minx .. " " .. miny .. " " ..
      (tonumber(viewwidth) + margin) .. " " .. viewheight .. '"', 1)
   local start, stop = svg:find(head, 1, true)
   return svg:sub(1, start - 1) .. new_head .. svg:sub(stop + 1)
end

-- Widen a slice's viewBox (and width attribute) on the left, so an image
-- drawn at a negative x (over the margin) is not clipped. The content keeps
-- its coordinates: svg x = 0 stays at its place when the slice is drawn with
-- the matching left offset (see insert_system).
local function pad_svg_left(svg, margin)
   if not margin or margin <= 0 then
      return svg
   end
   local head = svg:match("<svg[^>]*>")
   if not head then
      return svg
   end
   local width = tonumber(head:match('width="([%d%.]+)"'))
   local viewbox = head:match('viewBox="([^"]+)"')
   local minx, miny, viewwidth, viewheight
   if viewbox then
      minx, miny, viewwidth, viewheight =
         viewbox:match("([%-%d%.]+)%s+([%-%d%.]+)%s+([%-%d%.]+)%s+([%-%d%.]+)")
   end
   if not (width and minx) then
      return svg
   end
   local new_head = head:gsub('width="[^"]*"', 'width="' .. (width + margin) .. '"', 1)
   new_head = new_head:gsub('viewBox="[^"]*"',
      'viewBox="' .. (tonumber(minx) - margin) .. " " .. miny .. " " ..
      (tonumber(viewwidth) + margin) .. " " .. viewheight .. '"', 1)
   local start, stop = svg:find(head, 1, true)
   return svg:sub(1, start - 1) .. new_head .. svg:sub(stop + 1)
end

-- The svg package's minimal renderer ignores <image>. Remove the drop cap
-- image from a slice and return where it goes in slice coordinates: the
-- geometry recorded by gabc_dropcap_overlay, shifted by the translate of the
-- chant line group that contains it. Returns the cleaned slice and the
-- geometry, or the slice unchanged when it has no drop cap image.
local function extract_dropcap_image(svg, geometry)
   if not geometry then
      return svg, nil
   end
   local start, stop = svg:find('<image[^>]*class="dropCapImage"[^>]*>')
   if not start then
      return svg, nil
   end
   local close_start, close_stop = svg:find("</image>", stop + 1, true)
   local image_stop = close_stop or stop
   local line_x, line_y = svg:match(
      '<g class="chantLine"[^>]*transform="translate%(([^,]+),([^)]+)%)"')
   return svg:sub(1, start - 1) .. svg:sub(image_stop + 1), {
      x = (tonumber(line_x) or 0) + geometry.x,
      y = (tonumber(line_y) or 0) + geometry.y,
      width = geometry.width,
      height = geometry.height,
   }
end

-- Number of systems the drop cap image is laid beside: its explicit height,
-- else the initial style (option or GABC header), as the engine resolves it.
local function drop_cap_lines(options, source)
   local height = number_option(options, "initialheight", nil)
   if height then
      return math.max(1, math.ceil(height))
   end
   local initial = option(options, "initial")
   local lines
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

-- Importance of the bar that ends a system, for the page break preference.
-- Same scale as the engine's exsurge/barbreak.moon, except that only the bars
-- worth a break get a bonus: virgula and minima weigh 1.
local BAR_WEIGHTS = {
   ["bar@minor"] = 2,
   ["bar@dominican"] = 2,
   ["bar@maior"] = 3,
   ["bar@finalis"] = 4,
}

-- spaceName of the bar ending each system ("" when it ends otherwise). The
-- engine returns only the vertical extents of its ChantLines, so the bar is
-- read from the SVG: each system is a chantLine group, and its notations are
-- emitted in order, the last bar being the one that ends it.
local BAR_CLASSES = {
   ["Virgula"] = "bar@virgula",
   ["DivisioMinimis"] = "bar@minimis",
   ["QuarterBar"] = "bar@minima",
   ["HalfBar"] = "bar@minor",
   ["DominicanBar"] = "bar@dominican",
   ["FullBar"] = "bar@maior",
   ["DoubleBar"] = "bar@finalis",
}

local function ending_bars(svg)
   local bars = {}
   local index = 0
   local position = 1
   while true do
      local group_start, group_stop = svg:find('<g class="chantLine"', position, true)
      local bar_start, bar_stop, class =
         svg:find('class="ChantNotationElement ([%a]+)"', position)
      if not group_start and not bar_start then
         break
      end
      if group_start and (not bar_start or group_start < bar_start) then
         index = index + 1
         bars[index] = bars[index] or ""
         position = group_stop + 1
      else
         local name = BAR_CLASSES[class]
         if name and index > 0 then
            bars[index] = name
         end
         position = bar_stop + 1
      end
   end
   return bars
end

-- Measure, engrave, and cut the score into one SVG slice per system.
local function engrave(source, width, options, base_dir, dimensions, renderer)
   gabc_env.set(provider(base_dir, options))
   local note_scale = number_option(options, "notescale", 1)
   local text_scale = number_option(options, "textscale", 1)
   gabc_engine.set_sizes(note_scale, text_scale)
   local color = option(options, "stafflinecolor")
   local render_options = {
      text_font = option(options, "textfont"),
      orthography_1962 = orthography_1962(options),
      dimensions = dimensions,
      -- Render options are snake_case; the engine reads this one as
      -- barBreakPreference (0 = historical breaks, 1 = graded by bar).
      bar_break_preference = number_option(options, "barbreakpreference", 1),
   }
   -- The engine's default is already black lines with rubric accents; only
   -- forward an explicit non-black colour so the red accents survive.
   if color and color ~= "" and color ~= "#000" and color ~= "#000000" then
      render_options.staff_line_color = color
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
   -- The margin is taken from the engraving width, not added to it: the
   -- padded slice is exactly `width_svg` wide, so the image box stays at
   -- `width` points.
   local engrave_svg = math.max(1, width_svg - SVG_RIGHT_MARGIN)
   local pad = width_svg - engrave_svg
   dropcap_overlay.configure({
      scale = scale_option(options),
      x = offset_option(options, "initialxoffset"),
      y = offset_option(options, "initialyoffset"),
   })
   local svg, lines, err = gabc_engine.render(source, engrave_svg, render_options)
   local left_overflow = dropcap_overlay.left_overflow()
   local dropcap_svg = dropcap_overlay.image_geometry()
   dropcap_overlay.reset()
   if not svg then
      return nil, err
   end
   -- The svg package inserts the slice at the requested width: the slice is
   -- not padded left for it (the drop cap image is drawn separately, see
   -- below), so the system keeps the frame's left edge.
   if renderer == "sile" then
      left_overflow = 0
   end
   local _, height = gabc_engine.parse_size(svg)
   local bounds = gabc_engine.system_bounds(lines, height)
   -- Bar ending each system, in the same order as bounds; kept for the page
   -- break preference and stored in the cache manifest.
   local bars = ending_bars(svg)
   -- The drop cap image spans the first systems: keep them in one slice.
   -- Sliced one system at a time, the image is cut at every seam (and its
   -- base64 data repeated in each slice).
   local merge = 1
   if image and image ~= "" then
      merge = math.min(drop_cap_lines(options, source), #bounds)
   end
   local slices = {}
   local slice_bars = {}
   local image_page = nil
   local index = 1
   while index <= #bounds do
      local last = index == 1 and merge or index
      local slice = pad_svg_right(
         gabc_engine.svg_for_page(svg, bounds[index][1], bounds[last][2]), pad)
      if index == 1 then
         if renderer == "sile" then
            -- The svg package ignores <image>: remove it here and record
            -- where it goes, in points from the slice's top-left corner
            -- (the slice is inserted `width` points wide).
            local image_svg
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
                  system_height = view_height * scale,
               }
            end
         else
            -- The drop cap of the first slice may reach left of the frame:
            -- keep it in the viewBox. insert_system draws that slice offset
            -- so the system itself does not move.
            slice = pad_svg_left(slice, left_overflow)
         end
      end
      slices[#slices + 1] = slice
      slice_bars[#slice_bars + 1] = bars[last] or ""
      index = last + 1
   end
   return slices, left_overflow, image_page, slice_bars
end

-- Write one system as a PDF 1.4 file: rsvg-convert renders the SVG
-- (text, <use>, transforms, colours) and Ghostscript rewrites its PDF in a
-- flavour libtexpdf can embed (measured: cairo's PDF 1.7 is rejected by
-- libtexpdf's imagebbox, PDF 1.4 is accepted). 1.4 keeps transparency, so an
-- image with alpha stays a small image + SMask instead of flattening the
-- whole page.
local function system_pdf(svg, svg_path, pdf_path, renderer)
   local handle = assert(io.open(svg_path, "wb"))
   handle:write(svg)
   handle:close()
   if renderer == "sile" then
      return svg_path
   end
   local raw_pdf = pdf_path:gsub("%.pdf$", ".rsvg.pdf")
   local ok, status = have_rsvg()
   if not ok then
      SU.error("gabc: rsvg-convert not found; run SILE inside `nix-shell -p librsvg` " ..
         "or install librsvg")
   end
   local command = "rsvg-convert -f pdf -o " .. shell_quote(raw_pdf) .. " " .. shell_quote(svg_path)
   ok, status = run(command)
   if not ok then
      SU.error("gabc: rsvg-convert failed (" .. tostring(status) .. ") for " .. svg_path)
   end
   command = "gs -q -dNOPAUSE -dBATCH -sDEVICE=pdfwrite -dCompatibilityLevel=" ..
      PDF_COMPATIBILITY .. " -sOutputFile=" .. shell_quote(pdf_path) .. " " ..
      shell_quote(raw_pdf)
   ok, status = run(command)
   if not ok then
      SU.error("gabc: Ghostscript failed (" .. tostring(status) .. ") for " .. raw_pdf)
   end
   os.remove(raw_pdf)
   return pdf_path
end

local function insert_system(path, width, renderer, left, dropcap)
   SILE.typesetter:leaveHmode()
   left = left or 0
   if renderer == "sile" then
      -- Scale the slice to the frame width, like the default renderer does
      -- through \img (its natural width is in SVG user units, 4/3 of a pt).
      SILE.call("svg", { src = path, width = string.format("%.4fpt", width) })
      if dropcap then
         -- The svg package ignored <image>, so the drop cap was removed from
         -- the slice: draw it with SILE's image outputter from a zero-width
         -- box placed after the system. Negative x is the margin overflow.
         SILE.typesetter:pushHbox({
            width = 0,
            height = 0,
            depth = 0,
            outputYourself = function (_, typesetter, _)
               local cursor_x = SU.cast("number", typesetter.frame.state.cursorX)
               local cursor_y = SU.cast("number", typesetter.frame.state.cursorY)
               SILE.outputter:drawImage(dropcap.path,
                  cursor_x - width + dropcap.x,
                  cursor_y - dropcap.system_height + dropcap.y,
                  dropcap.width, dropcap.height, 1)
            end,
         })
      end
   elseif left <= 0 then
      SILE.call("img", { src = path, width = string.format("%.4fpt", width) })
   else
      -- The slice was widened on the left for the drop cap: draw it at its
      -- natural size shifted left, while claiming only `width` so the system
      -- keeps its place in the frame.
      local full_width = width + left
      local box_width, box_height = SILE.outputter:getImageSize(path, 1)
      local height = box_height * full_width / box_width
      SILE.typesetter:pushHbox({
         width = width,
         height = height,
         depth = 0,
         value = path,
         outputYourself = function (node, typesetter, _)
            SILE.outputter:drawImage(node.value,
               typesetter.frame.state.cursorX - left,
               typesetter.frame.state.cursorY - node.height,
               full_width, node.height, 1)
            typesetter.frame:advanceWritingDirection(node.width)
         end,
      })
   end
   SILE.typesetter:leaveHmode()
   -- A little stretch makes an underfull page break worthwhile for the page
   -- builder (with zero stretch it rates such a break as "deplorable" and
   -- keeps piling systems up until the frame overflows).
   SILE.typesetter:pushVglue(SILE.types.node.vglue("0pt plus 1pt"))
   SILE.call("penalty", { penalty = 0 })
end

-- Render one GABC block and insert every system. `base_dir` is the
-- directory of the GABC file, for relative image paths; nil for inline GABC.
local function render_gabc(source, options, self, base_dir)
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
      PDF_COMPATIBILITY,
   }, "\0"))
   local extension = renderer == "sile" and ".svg" or ".pdf"
   self:loadPackage("image")
   if renderer == "sile" then
      self:loadPackage("svg")
   end

   -- renderer=sile draws the drop cap image with SILE's image outputter, from
   -- the PNG file: keep it next to the cached slices.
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

   -- Cache hit: the manifest stores the number of systems, the left
   -- overflow (points) of the first one, and for renderer=sile the geometry
   -- of the drop cap image drawn outside the SVG (system height, then x, y,
   -- width, height, all in points from the slice's top-left corner).
   local manifest = use_manifest and (directory .. "/" .. key .. ".manifest") or nil
   local systems = {}
   local left_offsets = {}
   local image_pages = {}
   -- Bar ending each system, for the page break preference.
   local bars = {}
   if manifest and file_exists(manifest) then
      local handle = io.open(manifest, "r")
      local content = handle:read("*a")
      handle:close()
      local fields = {}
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
               height = tonumber(fields[7]) or 0,
            }
         end
         -- One bar name per system follows the image fields ("-" = none).
         local first_bar = has_image and 8 or 3
         for index = 1, count do
            local name = fields[first_bar + index - 1]
            if name and name ~= "-" then
               bars[index] = name
            end
         end
      else
         systems = {}
      end
   end

   if #systems == 0 then
      local slices, left_overflow, image_page, slice_bars =
         engrave(source, width, options, base_dir, dimensions, renderer)
      if not slices then
         SU.error(tostring(left_overflow))
      end
      bars = slice_bars or {}
      local left = (left_overflow or 0) / SVG_PER_PT
      for index, slice in ipairs(slices) do
         -- Strip exsurge's "{}" style template from the CSS family names.
         slice = slice:gsub('font%-family="([^"]*)"', function(value)
            return 'font-family="' .. value:gsub("{}", "") .. '"'
         end)
         local base = directory .. "/" .. key .. "-" .. index
         systems[index] = system_pdf(slice, base .. ".svg", base .. extension, renderer)
         left_offsets[index] = index == 1 and left or 0
      end
      image_pages[1] = image_page
      if manifest then
         local handle = assert(io.open(manifest, "w"))
         local values = { tostring(#systems), string.format("%.6f", left) }
         if image_page then
            for _, name in ipairs({ "system_height", "x", "y", "width", "height" }) do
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

   -- Each system is a full-width box. Without this, the paragraph indent
   -- shifts it right of the frame's left margin and it overflows the frame.
   SILE.settings:pushState()
   SILE.settings:set("document.parindent", SILE.types.node.glue())
   local page_preference = number_option(options, "pagebreakpreference", 1)
   for index, path in ipairs(systems) do
      insert_system(path, width, renderer, left_offsets[index] or 0,
         index == 1 and image_pages[1] or nil)
      -- A break after an important bar is slightly preferable. The penalty
      -- never forces a break (SILE's inf_bad is 10000).
      if index < #systems and page_preference > 0 then
         local weight = BAR_WEIGHTS[bars[index] or ""] or 1
         if weight > 1 then
            SILE.typesetter:pushVpenalty({
               penalty = math.max(-9999, -50 * page_preference * (weight - 1)),
            })
         end
      end
   end
   SILE.settings:popState()
end

-- ---------------------------------------------------------------------------
-- Commands
-- ---------------------------------------------------------------------------

local function content_source(content)
   if not content then
      return ""
   end
   return SU.ast.contentToString(content)
end

function package:registerRawHandlers()
   self:registerRawHandler("gabc", function (options, content)
      render_gabc(content[1], options, self)
   end)
end

function package:registerCommands()
   self:registerCommand("gabc", function (options, content)
      render_gabc(content_source(content), options, self)
   end, "Engraves inline GABC chant")

   self:registerCommand("gabcfile", function (options, content)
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
      render_gabc(source, options, self, directory)
   end, "Engraves a GABC file")

   self:registerCommand("gabcsetup", function (options, _)
      options = normalize_options(options)
      local names = {
         width = "width",
         notescale = "notescale",
         textscale = "textscale",
         stafflinecolor = "stafflinecolor",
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
         pagebreakpreference = "pagebreakpreference",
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
   end, "Sets global GABC options")
end

package.documentation = [[
\begin{document}
The \autodoc:package{gabc} package engraves Gregorian chant written in GABC:
\autodoc:command{\gabc[options]{...}}, the environment
\autodoc:command{\begin[options]{gabc} ... \end{gabc}} and
\autodoc:command{\gabcfile[options]{path.gabc}}.
Options: \autodoc:parameter{width}, \autodoc:parameter{notescale},
\autodoc:parameter{textscale}, \autodoc:parameter{stafflinecolor},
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
