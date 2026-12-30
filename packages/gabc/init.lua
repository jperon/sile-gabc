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
local engine_digest = require("gabc_engine_digest")
local gabc_async = require("gabc_async")
local gabc_bars = require("gabc_bars")
local gabc_pdf = require("gabc_pdf")
local gabc_direct = require("gabc_direct")
local gabc_util = require("gabc_util")
local gabc_pdf_image = require("gabc_pdf_image")
local gabc_options = require("gabc_options")
local VERSION = "sile-gabc/0.1.10"
local PDF_COMPATIBILITY = "1.4"
local SVG_PER_PT = gabc_options.SVG_PER_PT
local SVG_RIGHT_MARGIN = 12
local TARGETLINES_MIN_SCALE = 0.9
local TARGETLINES_MAX_SCALE = 1.1
local SURVEY_MAX_PASSES = 24
local SURVEY_SAMPLES = 11
local setting_declarations = {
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
    "gabc.lyricwidthscale",
    "number",
    1,
    "Horizontal scaling of the lyric glyphs (0.9-1.1)"
  },
  {
    "gabc.lyricletterspacing",
    "number",
    0,
    "Letter spacing of the lyrics, as a fraction of their size (max 0.02)"
  },
  {
    "gabc.annotationscale",
    "number",
    1,
    "Scale factor of the annotation above the drop cap"
  },
  {
    "gabc.targetlines",
    "string",
    "",
    "Target number of systems: N, a list N1,N2 (preferred first) or -1 (one fewer than the natural count); empty = off"
  },
  {
    "gabc.targetlinesminscale",
    "number",
    TARGETLINES_MIN_SCALE,
    "Narrowest lyric scale allowed by targetlines"
  },
  {
    "gabc.targetlinesmaxscale",
    "number",
    TARGETLINES_MAX_SCALE,
    "Widest lyric scale allowed by targetlines"
  },
  {
    "gabc.targetlinesscale",
    "number or nil",
    nil,
    "Starting lyric scale of the targetlines search for its first target"
  },
  {
    "gabc.survey",
    "boolean",
    false,
    "Survey the reachable system counts instead of engraving; the series is in SILE.scratch.gabc.series"
  },
  {
    "gabc.surveymaxpasses",
    "number",
    SURVEY_MAX_PASSES,
    "Layout budget of a survey"
  },
  {
    "gabc.surveybarvariants",
    "number",
    0,
    "Survey: extra entries per system count, chosen for their end-of-line bars (0 = one entry per count)"
  },
  {
    "gabc.surveysamples",
    "number",
    SURVEY_SAMPLES,
    "Survey: scales regularly spaced over the bounds, evaluated when surveybarvariants > 0"
  },
  {
    "gabc.fontsize",
    "string",
    "document",
    "Score text size: document (font.size), engine (12/18) or a SILE length"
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
    "Drop cap image: PNG or graduale PDF/JP2 path or data"
  },
  {
    "gabc.initialprint",
    "string or nil",
    nil,
    "Drop cap print image: file drawn instead of initialimage, which keeps contour and size"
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
    "auto, rsvg, sile or direct (SVG renderer)"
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
    "gabc.linebreaking",
    "string",
    "greedy",
    "Line breaking mode: greedy (default) or optimal"
  },
  {
    "gabc.greedystretchlimit",
    "boolean",
    true,
    "Greedy mode: refuse a break leaving justification stretch above maxextraspace"
  },
  {
    "gabc.rubricitalics",
    "boolean",
    true,
    "Colour the rubrics (Ps., ij., Non repetitur.…) like <c> at engraving time"
  },
  {
    "gabc.rubricaltscale",
    "number or nil",
    nil,
    "Size of the above-staff annotations (<alt>) as a multiple of the lyric size; nil = unchanged"
  },
  {
    "gabc.justifybetweensyllables",
    "boolean",
    false,
    "Justify at every syllable gap and around bars, spreading the whole line space"
  },
  {
    "gabc.hyphenatewithinsyllables",
    "boolean",
    false,
    "Hyphenate inside a syllable when breaking a line: the neume stays with the right part of the word"
  },
  {
    "gabc.pagebreakpreference",
    "number",
    1,
    "Page break preference after an important bar: 0 = none, 1 = -50 x (weight - 1)"
  },
  {
    "gabc.async",
    "boolean or nil",
    nil,
    "Engrave cache misses in a background pool (GABC_ASYNC=1 from the environment)"
  },
  {
    "gabc.jobs",
    "number or nil",
    nil,
    "Async pool workers; nil = number of CPUs"
  },
  {
    "gabc.asyncvariants",
    "string or table or nil",
    nil,
    "Async prewarm: bounds sets (min:max[:passes]) whose survey series and every reachable system count are also engraved"
  }
}
local setting_names = { }
for _index_0 = 1, #setting_declarations do
  local declaration = setting_declarations[_index_0]
  setting_names[#setting_names + 1] = declaration[1]:match("gabc%.(.+)$")
end
for name in pairs(dimension_defs) do
  setting_names[#setting_names + 1] = name
end
package.declareSettings = function(self)
  for _, declaration in ipairs(setting_declarations) do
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
local font_descender
font_descender = function(options)
  local face = SILE.font.cache(options, SILE.shaper.getFace)
  if not (face and face.font and face.font.head) then
    return 0
  end
  local hb = require("justenoughharfbuzz")
  local ok, hhea = pcall(hb.get_table, face, "hhea")
  if not (ok and hhea and #hhea >= 8) then
    return 0
  end
  local descender = hhea:byte(7) * 256 + hhea:byte(8)
  if descender > 32767 then
    descender = descender - 65536
  end
  local upem = face.font.head.unitsPerEm
  if upem and upem > 0 and descender < 0 then
    return -descender / upem
  else
    return 0
  end
end
local measure_font_options
measure_font_options = function(family, weight, style)
  local options = SILE.font.loadDefaults({
    family = family,
    size = 1000,
    weight = weight,
    style = style
  })
  options.family = family
  options.filename = nil
  return options
end
local sile_measure
sile_measure = function(family, weight, style)
  local options = measure_font_options(family, weight, style)
  local layout
  layout = function(text)
    local items = gabc_direct.shape_token(text, options)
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
    layout = layout,
    descender = font_descender(options)
  }
end
local resolved_family
resolved_family = function(family, weight, style)
  local options = measure_font_options(family, weight, style)
  local face = SILE.font.cache(options, SILE.shaper.getFace)
  return face and face.family or family
end
local sign_data = nil
local family_face_cache = { }
local special_char_family_cache = { }
local font_sign_data
font_sign_data = function()
  if sign_data == nil then
    local families, faces = { }, { }
    local handle = io.popen("fc-list -f '%{file}\t%{family}\n' ':charset=2123 211f' 2>/dev/null")
    if handle then
      for line in handle:lines() do
        local file, names = line:match("^(.-)\t(.*)$")
        if file and file ~= "" then
          faces[file] = true
          for name in names:gmatch("[^,]+") do
            name = name:match("^%s*(.-)%s*$")
            if name ~= "" then
              families[#families + 1] = name
            end
          end
        end
      end
      handle:close()
    end
    sign_data = {
      families = families,
      faces = faces
    }
  end
  return sign_data
end
local family_face
family_face = function(family)
  local cached = family_face_cache[family]
  if cached ~= nil then
    return cached
  end
  local file = ""
  local handle = io.popen("fc-match -f '%{file}' " .. gabc_util.shell_quote(family) .. " 2>/dev/null")
  if handle then
    file = handle:read("*a")
    handle:close()
  end
  family_face_cache[family] = file
  return file
end
local special_char_family
special_char_family = function(family)
  family = family or ""
  local cached = special_char_family_cache[family]
  if cached ~= nil then
    return cached
  end
  local data = font_sign_data()
  local chosen = gabc_util.choose_special_family(family, data.families, data.faces, family_face)
  special_char_family_cache[family] = chosen
  return chosen
end
local special_measure
special_measure = function(family, weight, style)
  local measures = { }
  local layout
  layout = function(text)
    local mapped = text:gsub("[vVrR]", function(char)
      return gabc_util.SPECIAL_CHARS[char]
    end)
    local target
    if mapped ~= text then
      target = special_char_family(family)
    else
      target = family
    end
    local _update_0 = target
    measures[_update_0] = measures[_update_0] or sile_measure(target, weight, style)
    return measures[target].layout(mapped)
  end
  return {
    unitsPerEm = 1000,
    layout = layout
  }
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
  local _list_0 = {
    "'Exsurge Characters'",
    "Exsurge Characters"
  }
  for _index_0 = 1, #_list_0 do
    local key = _list_0[_index_0]
    for name, variant in pairs(variants) do
      dictionary[key .. name] = special_measure(actual, variant[1], variant[2])
    end
    dictionary[key] = dictionary[key .. "Regular"]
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
local split_header = gabc_util.split_header
local normalize_options = gabc_util.normalize_options
local force_initial
force_initial = function(source, initial)
  return gabc_util.force_initial(source, initial, SU.error)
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
local option = gabc_options.option
local number_option = gabc_options.number_option
local scale_option = gabc_options.scale_option
local offset_option = gabc_options.offset_option
local dimension_value = gabc_options.dimension_value
local dimension_options = gabc_options.dimension_options
local boolean_option
boolean_option = function(options, name)
  local value = option(options, name)
  if value == nil then
    return nil
  end
  if type(value) == "boolean" then
    return value
  end
  local text = tostring(value):lower()
  if text == "true" or text == "1" or text == "yes" or text == "on" then
    return true
  end
  if text == "false" or text == "0" or text == "no" or text == "off" or text == "" then
    return false
  end
  return SU.error("gabc: invalid boolean value '" .. tostring(value) .. "' for " .. name)
end
local justify_between_syllables
justify_between_syllables = function(options)
  return boolean_option(options, "justifybetweensyllables")
end
local dimensions_key = gabc_util.dimensions_key
local targetlines_bounds_options
targetlines_bounds_options = function(options)
  local lo = number_option(options, "targetlinesminscale", TARGETLINES_MIN_SCALE)
  local hi = number_option(options, "targetlinesmaxscale", TARGETLINES_MAX_SCALE)
  if lo > hi then
    lo, hi = hi, lo
  end
  return math.max(0.01, math.min(4, lo)), math.max(0.01, math.min(4, hi))
end
local survey_variant_options
survey_variant_options = function(options)
  local variants = number_option(options, "surveybarvariants", 0)
  if variants ~= variants then
    variants = 0
  end
  variants = math.max(0, math.floor(variants))
  local samples = number_option(options, "surveysamples", SURVEY_SAMPLES)
  if samples ~= samples then
    samples = SURVEY_SAMPLES
  end
  samples = math.max(0, math.floor(samples))
  return variants, samples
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
  local ok, err = gabc_util.ensure_directory(path)
  if not (ok) then
    SU.error("gabc: cannot create cache directory '" .. path .. "': " .. tostring(err))
  end
  return true
end
local file_exists = gabc_util.file_exists
local shell_quote = gabc_util.shell_quote
local atomic_write = gabc_util.atomic_write
local temporary_path = gabc_util.temporary_path
local SERIES_CACHE_VERSION = 2
local series_line_fields
series_line_fields = function(line, with_breaks)
  if with_breaks then
    return line:match("^(%d+) (%S+) (%S+) (%S+) (%d+) ([01])$")
  else
    return line:match("^(%d+) (%S+) (%S+) (%S+)$")
  end
end
local read_series
read_series = function(path, lo, hi, budget, with_breaks)
  local handle = io.open(path, "rb")
  if not (handle) then
    return nil
  end
  local content = handle:read("*a")
  handle:close()
  local header = content:match("^([^\n]*)")
  local version, saved_lo, saved_hi, saved_budget, saved_passes = header:match("^gabc%-series (%d+) (%S+) (%S+) (%d+) (%d+)$")
  if not (version and tonumber(version) == SERIES_CACHE_VERSION) then
    return nil
  end
  saved_lo, saved_hi = tonumber(saved_lo), tonumber(saved_hi)
  saved_budget, saved_passes = tonumber(saved_budget), tonumber(saved_passes)
  if not (saved_lo and saved_hi and saved_budget and saved_passes) then
    return nil
  end
  if not (saved_lo == lo and saved_hi == hi and saved_budget == budget) then
    return nil
  end
  local series = { }
  local body = content:match("^[^\n]*\n(.*)$" or "")
  for line in body:gmatch("[^\n]+") do
    local fields = {
      series_line_fields(line, with_breaks)
    }
    if not (fields[1]) then
      return nil
    end
    local entry = {
      lines = tonumber(fields[1]),
      scale = tonumber(fields[2]),
      width = tonumber(fields[3]),
      height = tonumber(fields[4])
    }
    if not (entry.scale and entry.width and entry.height) then
      return nil
    end
    if with_breaks then
      entry.breaks = tonumber(fields[5])
      if fields[6] == "1" then
        entry.extra = true
      end
      if not (entry.breaks and entry.breaks >= 0) then
        return nil
      end
      if entry.extra and entry.breaks == 0 then
        return nil
      end
    end
    if not (entry.lines > 0 and entry.scale >= lo - 1e-9 and entry.scale <= hi + 1e-9) then
      return nil
    end
    series[#series + 1] = entry
  end
  if #series == 0 then
    return nil
  end
  return series, saved_passes
end
local write_series
write_series = function(path, series, passes, lo, hi, budget, with_breaks)
  local values = {
    string.format("gabc-series %d %.17g %.17g %d %d", SERIES_CACHE_VERSION, lo, hi, budget, passes)
  }
  for _index_0 = 1, #series do
    local entry = series[_index_0]
    if with_breaks then
      values[#values + 1] = string.format("%d %.17g %.17g %.17g %d %d", entry.lines, entry.scale, entry.width or 0, entry.height or 0, entry.breaks or 0, entry.extra and 1 or 0)
    else
      values[#values + 1] = string.format("%d %.17g %.17g %.17g", entry.lines, entry.scale, entry.width or 0, entry.height or 0)
    end
  end
  return atomic_write(path, table.concat(values, "\n") .. "\n")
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
local PNG_SIGNATURE = gabc_util.PNG_SIGNATURE
local PDF_SIGNATURE = gabc_pdf_image.SIGNATURE
local u32 = gabc_util.u32
local png_chunks = gabc_util.png_chunks
local paeth = gabc_util.paeth
local unfilter_png = gabc_util.unfilter_png
local png_sample = gabc_util.png_sample
local luminance = gabc_util.luminance
local sliding_filter = gabc_util.sliding_filter
local open_mask = gabc_util.open_mask
local decode_png_mask = gabc_util.decode_png_mask
local decode_pdf_mask = gabc_pdf_image.decode
local base64 = gabc_util.base64
local image_mask_cache = nil
local image_key_cache = nil
local copy_image
copy_image = function(image)
  local copy = { }
  for name, value in pairs(image) do
    copy[name] = value
  end
  return copy
end
local read_image_source
read_image_source = function(source, base_dir)
  if source:sub(1, #PNG_SIGNATURE) == PNG_SIGNATURE or source:sub(1, #PDF_SIGNATURE) == PDF_SIGNATURE then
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
    local is_raw = source:sub(1, #PNG_SIGNATURE) == PNG_SIGNATURE or source:sub(1, #PDF_SIGNATURE) == PDF_SIGNATURE
    if not (is_raw) then
      source = source:match("^%s*(.-)%s*$")
    end
    if source == "" then
      return nil
    end
    local data = read_image_source(source, base_dir)
    if not data then
      return nil
    end
    options = options or { }
    local threshold = number_option(options, "initialthreshold", 128)
    local opening = number_option(options, "initialopening", 0)
    local cached = image_mask_cache
    if cached and cached.data == data and cached.threshold == threshold and cached.opening == opening then
      return copy_image(cached.image)
    end
    local is_pdf = data:sub(1, #PDF_SIGNATURE) == PDF_SIGNATURE
    local decoded, err
    if is_pdf then
      decoded, err = decode_pdf_mask(data, {
        threshold = threshold,
        opening = opening
      })
    else
      decoded, err = decode_png_mask(data, {
        threshold = threshold,
        opening = opening
      })
    end
    if not decoded then
      SU.warn("gabc: lettrine image ignorée : " .. tostring(err))
      return nil
    end
    decoded.href = ((function()
      if is_pdf then
        return "data:application/pdf;base64,"
      else
        return "data:image/png;base64,"
      end
    end)()) .. base64(data)
    image_mask_cache = {
      data = data,
      threshold = threshold,
      opening = opening,
      image = decoded
    }
    return copy_image(decoded)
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
    local cached = image_key_cache
    if cached and cached.data == data then
      return cached.value
    end
    local value = tostring(source) .. ":" .. gabc_sha1(data)
    image_key_cache = {
      data = data,
      value = value
    }
    return value
  end
  return tostring(source)
end
local resolve_initialprint
resolve_initialprint = function(options, base_dir)
  local source = option(options, "initialprint")
  if not (source and source ~= "") then
    return nil
  end
  local data, path = read_image_source(source, base_dir)
  if not (data and path) then
    SU.warn("gabc: lettrine d'impression introuvable : " .. tostring(source))
    return nil
  end
  return path
end
local pad_svg_right = gabc_util.pad_svg_right
local pad_svg_left = gabc_util.pad_svg_left
local extract_dropcap_image = gabc_util.extract_dropcap_image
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
local fontsize_pt
fontsize_pt = function(options)
  local value = option(options, "fontsize")
  if value == "engine" then
    return nil
  end
  if value == nil or value == "" or value == "document" then
    value = SILE.settings:get("font.size")
  end
  local ok, measurement = pcall(SILE.types.measurement, value)
  if not ok or not measurement then
    SU.error("gabc: invalid fontsize value '" .. tostring(value) .. "' (document, engine or a SILE length)")
  end
  return measurement:tonumber()
end
local prepare_engine
prepare_engine = function(source, width, options, base_dir, dimensions)
  gabc_env.set(provider(base_dir, options))
  local note_scale = number_option(options, "notescale", 1)
  local text_scale = number_option(options, "textscale", 1)
  local lyric_width_scale = number_option(options, "lyricwidthscale", 1)
  local lyric_letter_spacing = number_option(options, "lyricletterspacing", 0)
  local annotation_scale = number_option(options, "annotationscale", 1)
  gabc_engine.set_sizes(note_scale, text_scale)
  local text_size = fontsize_pt(options)
  if text_size then
    local text_units = text_size * SVG_PER_PT
    gabc_engine.set_base_sizes(text_units * 12 / 18, text_units)
  else
    gabc_engine.set_base_sizes(nil, nil)
  end
  local color = option(options, "stafflinecolor")
  local render_options = {
    text_font = option(options, "textfont"),
    orthography_1962 = orthography_1962(options),
    dimensions = dimensions,
    bar_break_preference = number_option(options, "barbreakpreference", 1),
    line_breaking = option(options, "linebreaking") or "greedy",
    lyricWidthScale = lyric_width_scale,
    lyricLetterSpacing = lyric_letter_spacing,
    targetlines_start_scale = number_option(options, "targetlinesscale", nil),
    annotationScale = annotation_scale,
    dropCapImageScale = scale_option(options),
    dropCapImageX = offset_option(options, "initialxoffset"),
    dropCapImageY = offset_option(options, "initialyoffset")
  }
  local rubric_italics = boolean_option(options, "rubricitalics")
  if rubric_italics ~= nil then
    render_options.rubric_italics = rubric_italics
  end
  local rubric_alt_scale = number_option(options, "rubricaltscale", nil)
  if rubric_alt_scale ~= nil then
    render_options.rubric_alt_scale = rubric_alt_scale
  end
  local greedy_stretch = boolean_option(options, "greedystretchlimit")
  if greedy_stretch ~= nil then
    render_options.greedy_stretch_limit = greedy_stretch
  end
  local between_syllables = justify_between_syllables(options)
  if between_syllables ~= nil then
    render_options.justify_between_syllables = between_syllables
  end
  local hyphenate_within = boolean_option(options, "hyphenatewithinsyllables")
  if hyphenate_within ~= nil then
    render_options.hyphenate_within_syllables = hyphenate_within
  end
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
  return source, render_options, engrave_svg, pad, image
end
local engrave_targets
engrave_targets = function(source, engrave_svg, render_options, options)
  local svg, lines, err = nil, nil, nil
  local target = tostring(option(options, "targetlines") or "")
  local lo = number_option(options, "targetlinesminscale", TARGETLINES_MIN_SCALE)
  local hi = number_option(options, "targetlinesmaxscale", TARGETLINES_MAX_SCALE)
  local base_scale = tonumber(render_options.lyricWidthScale) or 1
  local base_in_bounds = base_scale >= lo and base_scale <= hi and base_scale >= 0.9 and base_scale <= 1.1
  local targets = { }
  if target == "-1" then
    svg, lines, err = gabc_engine.render(source, engrave_svg, render_options)
    if svg then
      local count = #(lines or { })
      if count > 1 then
        targets[1] = count - 1
      end
    end
  elseif target ~= "" then
    for n in target:gmatch("%d+") do
      targets[#targets + 1] = tonumber(n)
    end
  end
  if not svg and (#targets == 0 or not base_in_bounds) then
    svg, lines, err = gabc_engine.render(source, engrave_svg, render_options)
  end
  if #targets > 0 then
    render_options.targetlines = targets
    render_options.targetlines_min_scale = lo
    render_options.targetlines_max_scale = hi
    local t_svg, t_lines, t_err = gabc_engine.render(source, engrave_svg, render_options)
    render_options.targetlines = nil
    if t_svg and (gabc_engine.targetlines_achieved or base_in_bounds) then
      svg, lines, err = t_svg, t_lines, t_err
    else
      svg, lines, err = gabc_engine.render(source, engrave_svg, render_options)
    end
  end
  return svg, lines, err
end
local engrave_geometry
engrave_geometry = function(svg, lines, source, options, dropcap_svg)
  local _, height = gabc_engine.parse_size(svg)
  local bounds = gabc_engine.system_bounds(lines, height)
  local bars = gabc_bars.ending_bars(svg)
  local words = gabc_util.ending_words(svg)
  local extent = gabc_util.dropcap_extent(svg, dropcap_svg)
  local lettrine_systems = gabc_util.dropcap_systemes(bounds, extent, (drop_cap_lines(options, source)))
  local merge = math.min(lettrine_systems, #bounds)
  return bounds, bars, words, lettrine_systems, merge
end
local cut_system
cut_system = function(svg, bounds, index, merge, pad)
  local last = index == 1 and merge or index
  local slice = pad_svg_right(gabc_engine.svg_for_page(svg, bounds[index][1], bounds[last][2]), pad)
  return last, slice
end
local place_first_slice
place_first_slice = function(slice, renderer, width, left_overflow, dropcap_svg)
  local image_page = nil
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
  return slice, image_page
end
local engrave
engrave = function(source, width, options, base_dir, dimensions, renderer)
  local render_options, engrave_svg, pad, image
  source, render_options, engrave_svg, pad, image = prepare_engine(source, width, options, base_dir, dimensions)
  local svg, lines, err = engrave_targets(source, engrave_svg, render_options, options)
  local lyric_scale_used = gabc_engine.lyric_width_scale
  local left_overflow = gabc_engine.left_overflow
  local dropcap_svg = gabc_engine.dropcap_geometry
  if not svg then
    return nil, err
  end
  if renderer == "sile" then
    left_overflow = 0
  end
  local bounds, bars, words, lettrine_systems, merge = engrave_geometry(svg, lines, source, options, dropcap_svg)
  local slices = { }
  local slice_bars = { }
  local slice_words = { }
  local image_page = nil
  local index = 1
  while index <= #bounds do
    local last, slice = cut_system(svg, bounds, index, merge, pad)
    if index == 1 then
      slice, image_page = place_first_slice(slice, renderer, width, left_overflow, dropcap_svg)
    end
    slices[#slices + 1] = slice
    slice_bars[#slice_bars + 1] = bars[last] or ""
    slice_words[#slice_words + 1] = words[last] == true
    index = last + 1
  end
  return slices, left_overflow, image_page, slice_bars, slice_words, lyric_scale_used, lettrine_systems, merge
end
local survey_gabc
survey_gabc = function(source, width, options, base_dir, dimensions)
  local render_options, engrave_svg
  source, render_options, engrave_svg = prepare_engine(source, width, options, base_dir, dimensions)
  render_options.targetlines_survey = true
  render_options.survey_max_passes = number_option(options, "surveymaxpasses", SURVEY_MAX_PASSES)
  render_options.targetlines_min_scale, render_options.targetlines_max_scale = targetlines_bounds_options(options)
  local variants, samples = survey_variant_options(options)
  render_options.survey_bar_variants = variants
  render_options.survey_samples = samples
  render_options.survey_breaks = function(svg, lines)
    return gabc_bars.good_breaks((gabc_bars.ending_bars(svg)), (gabc_util.ending_words(svg)))
  end
  local series, passes = gabc_engine.line_counts(source, engrave_svg, render_options)
  return series, passes
end
local ghostscript_pdf
ghostscript_pdf = function(input, output, compress)
  local command = "gs -q -dNOPAUSE -dBATCH -sDEVICE=pdfwrite -dCompatibilityLevel=" .. PDF_COMPATIBILITY
  if not (compress) then
    command = command .. " -dCompressStreams=false -dCompressPages=false"
  end
  command = command .. " -sOutputFile=" .. shell_quote(output) .. " " .. shell_quote(input)
  return run(command)
end
local convert_pdf
convert_pdf = function(svg_path, pdf_path, lyric)
  local raw_pdf = temporary_path((pdf_path:gsub("%.pdf$", ".rsvg.pdf")))
  local pdf_temporary = temporary_path(pdf_path)
  local condense = lyric and lyric.scale and lyric.scale ~= 1
  local intermediate = condense and temporary_path(pdf_path:gsub("%.pdf$", ".gs.pdf")) or pdf_temporary
  local cleanup
  cleanup = function()
    os.remove(raw_pdf)
    if condense then
      os.remove(intermediate)
    end
    return os.remove(pdf_temporary)
  end
  local ok, status = have_rsvg()
  if not ok then
    SU.error("gabc: rsvg-convert not found; run SILE inside `nix-shell -p librsvg` " .. "or install librsvg")
  end
  local command = "rsvg-convert -f pdf -o " .. shell_quote(raw_pdf) .. " " .. shell_quote(svg_path)
  ok, status = run(command)
  if not ok then
    cleanup()
    SU.error("gabc: rsvg-convert failed (" .. tostring(status) .. ") for " .. svg_path)
  end
  ok, status = ghostscript_pdf(raw_pdf, intermediate, not condense)
  os.remove(raw_pdf)
  if not ok then
    cleanup()
    SU.error("gabc: Ghostscript failed (" .. tostring(status) .. ") for " .. svg_path)
  end
  if condense then
    local handle = io.open(intermediate, "rb")
    local data = handle and handle:read("*a")
    if handle then
      handle:close()
    end
    if not (data) then
      cleanup()
      SU.error("gabc: cannot read " .. intermediate)
    end
    local rewritten = gabc_pdf.condense_lyrics(data, lyric.scale, lyric.sentinel)
    handle = io.open(intermediate, "wb")
    if not (handle) then
      cleanup()
      SU.error("gabc: cannot write " .. intermediate)
    end
    handle:write(rewritten)
    handle:close()
    ok, status = ghostscript_pdf(intermediate, pdf_temporary, true)
    os.remove(intermediate)
    if not ok then
      os.remove(pdf_temporary)
      SU.error("gabc: Ghostscript failed (" .. tostring(status) .. ") for " .. svg_path)
    end
  end
  if not (os.rename(pdf_temporary, pdf_path)) then
    os.remove(pdf_temporary)
    SU.error("gabc: cannot rename " .. pdf_temporary .. " to " .. pdf_path)
  end
  return pdf_path
end
local system_pdf
system_pdf = function(svg, svg_path, pdf_path, renderer, lyric)
  assert(atomic_write(svg_path, svg))
  if renderer == "sile" or renderer == "direct" then
    return svg_path
  end
  return convert_pdf(svg_path, pdf_path, lyric)
end
local push_system_break
push_system_break = function()
  local stretch = SILE.typesetter.frame:getTargetLength():tonumber() or 0
  local break_glue = SILE.types.node.vglue("0pt plus " .. tostring(stretch) .. "pt")
  break_glue.adjustGlue = function()
    return nil
  end
  SILE.typesetter:pushVglue(break_glue)
  return SILE.call("penalty", {
    penalty = 0
  })
end
local insert_system
insert_system = function(path, width, renderer, left, dropcap, word_end, lyric_scale, initialprint)
  SILE.typesetter:leaveHmode()
  left = left or 0
  local direct_done = false
  if renderer == "direct" then
    direct_done = gabc_direct.insert_system(path, width, lyric_scale, left, initialprint)
    if not (direct_done) then
      local fallback = (path:gsub("%.svg$", "")) .. ".fallback.pdf"
      if not (file_exists(fallback)) then
        local lyric = nil
        if lyric_scale and lyric_scale ~= 1 then
          local handle = io.open(path, "rb")
          local svg_text = handle and handle:read("*a")
          if handle then
            handle:close()
          end
          if svg_text then
            lyric = {
              scale = lyric_scale,
              sentinel = gabc_pdf.sentinel_for(svg_text)
            }
          end
        end
        convert_pdf(path, fallback, lyric)
      end
      path = fallback
    end
  end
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
  elseif not direct_done and left <= 0 then
    SILE.call("img", {
      src = path,
      width = string.format("%.4fpt", width)
    })
  elseif not direct_done then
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
  local queue = SILE.typesetter.state.outputQueue
  for i = #queue, 1, -1 do
    local node = queue[i]
    if node.is_vbox then
      node.gabc_word_end = word_end == true
      break
    end
  end
  return push_system_break()
end
local insert_provisional
insert_provisional = function(width, height)
  SILE.typesetter:leaveHmode()
  local box = SILE.types.node.vbox({
    width = SILE.types.length(width),
    height = SILE.types.length(height),
    depth = SILE.types.length(0)
  })
  SILE.typesetter:pushVbox(box)
  return push_system_break()
end
local async_state = nil
local pool_sequence = 0
local cpu_count_cache = nil
local async_enabled
async_enabled = function(options)
  local value = boolean_option(options, "async")
  if value ~= nil then
    return value
  end
  return os.getenv("GABC_ASYNC") == "1"
end
local cpu_count
cpu_count = function()
  if not (cpu_count_cache) then
    local handle = io.popen("nproc 2>/dev/null")
    local value = handle and tonumber(handle:read("*l"))
    if handle then
      handle:close()
    end
    cpu_count_cache = math.max(1, math.floor(value or 1))
  end
  return cpu_count_cache
end
local jobs_count
jobs_count = function(options)
  local value = number_option(options, "jobs", nil)
  if value then
    return math.max(1, math.floor(value))
  end
  return cpu_count()
end
local async_variants
async_variants = function(options)
  return gabc_async.parse_variants(option(options, "asyncvariants"))
end
local snapshot_options
snapshot_options = function(options)
  local copy = { }
  for name, value in pairs(options) do
    copy[name] = value
  end
  for _index_0 = 1, #setting_names do
    local name = setting_names[_index_0]
    if copy[name] == nil then
      local value = SILE.settings:get("gabc." .. name)
      if value ~= nil then
        copy[name] = value
      end
    end
  end
  copy.async = false
  return copy
end
local lyric_length
lyric_length = function(source)
  local _, body = split_header(source)
  local text = body:gsub("%b()", ""):gsub("%b[]", ""):gsub("%b<>", "")
  text = text:gsub("%s+", "")
  return #(text:gsub("[\128-\191]", ""))
end
local estimate_height
estimate_height = function(source, width, options)
  local text = (fontsize_pt(options) or 12) * number_option(options, "textscale", 1)
  local per_system = math.max(1, width / math.max(1, text / 2))
  local systems = math.max(1, math.ceil(lyric_length(source) / per_system))
  return systems * text * 6
end
local main_pid
main_pid = function()
  local handle = io.popen("sh -c 'echo $PPID'")
  local value = handle and tonumber(handle:read("*l"))
  if handle then
    handle:close()
  end
  return value
end
local start_pool
start_pool = function(options, directory)
  if async_state then
    return async_state
  end
  local pid = main_pid()
  pool_sequence = pool_sequence + 1
  local run_directory = directory .. "/async-" .. tostring(pid or 0) .. "-" .. os.time() .. "-" .. pool_sequence
  gabc_async.ensure_directory(run_directory)
  local jobs = jobs_count(options)
  async_state = {
    directory = run_directory,
    keys = { },
    sent = 0,
    jobs = jobs
  }
  if pid then
    assert(atomic_write(run_directory .. "/main.pid", tostring(pid)))
  end
  local executable = (arg and arg[0]) or "sile"
  local worker_document = root .. "/packages/gabc/async-worker.sil"
  if not (file_exists(worker_document)) then
    SU.error("gabc: async worker document not found: " .. worker_document)
  end
  for id = 1, jobs do
    local command = table.concat({
      "GABC_TASK_DIR=" .. shell_quote(run_directory),
      "GABC_WORKER_ID=" .. tostring(id),
      "GABC_ASYNC=0",
      shell_quote(executable),
      "-o " .. shell_quote(run_directory .. "/worker-" .. id .. ".pdf"),
      shell_quote(worker_document),
      "> " .. shell_quote(run_directory .. "/worker-" .. id .. ".log") .. " 2>&1 &",
      "echo $! > " .. shell_quote(run_directory .. "/worker-" .. id .. ".pid")
    }, " ")
    local ok, status = run(command)
    if not (ok) then
      SU.error("gabc: cannot start async worker: " .. tostring(status))
    end
  end
  return async_state
end
local queue_task
queue_task = function(options, directory, task)
  local state = start_pool(options, directory)
  if not (state.keys[task.key]) then
    if gabc_async.enqueue(state.directory, task) then
      state.keys[task.key] = true
      state.sent = state.sent + 1
    end
  end
  return true
end
local finish_async
finish_async = function()
  if not (async_state) then
    return 
  end
  local state = async_state
  async_state = nil
  local wait_started = os.time()
  local ok, message = gabc_async.wait_for(state.directory, state.keys, nil, function(done, total)
    return SU.warn("gabc: async pool: " .. done .. "/" .. total .. " pieces settled")
  end)
  local waited = os.time() - wait_started
  local stop_started = os.time()
  gabc_async.stop_workers(state.directory)
  local stopped = os.time() - stop_started
  SU.warn("gabc: async pool: " .. state.sent .. " pieces, " .. state.jobs .. " workers, " .. waited .. "s wait, " .. stopped .. "s stop")
  os.execute("rm -rf " .. shell_quote(state.directory))
  if not (ok) then
    return SU.error(message)
  end
end
local prepare_input
prepare_input = function(source, options, dimensions_override, width_override)
  options = normalize_options(options)
  SILE.scratch.gabc = SILE.scratch.gabc or { }
  SILE.scratch.gabc.lettrine_systemes = nil
  SILE.scratch.gabc.lettrine_fusion = nil
  if not source or source:match("^%s*$") then
    SU.error("gabc: empty GABC source")
  end
  source = source:gsub("\r\n", "\n"):gsub("\r", "\n")
  if not source:match("\n$") then
    source = source .. "\n"
  end
  local width = width_override or width_pt(options)
  local dimensions = dimensions_override or dimension_options(options)
  local renderer = option(options, "renderer") or "auto"
  local directory = cache_directory(options)
  local use_manifest = directory ~= nil
  if not directory then
    directory = "tmp-gabc"
  end
  ensure_directory(directory)
  return source, options, width, dimensions, renderer, directory, use_manifest
end
local cache_key
cache_key = function(options, source, width, dimensions, base_dir)
  local font_family = sile_font(option(options, "textfont")).family
  local renderer = option(options, "renderer") or "auto"
  if renderer == "direct" then
    renderer = "auto"
  end
  local parts = {
    VERSION,
    engine_digest.digest(root),
    source,
    string.format("%.6f", width),
    tostring(number_option(options, "notescale", 1)),
    tostring(number_option(options, "textscale", 1)),
    tostring(number_option(options, "lyricwidthscale", 1)),
    tostring(number_option(options, "lyricletterspacing", 0)),
    tostring(number_option(options, "annotationscale", 1)),
    tostring(option(options, "targetlines") or ""),
    tostring(number_option(options, "targetlinesminscale", TARGETLINES_MIN_SCALE)),
    tostring(number_option(options, "targetlinesmaxscale", TARGETLINES_MAX_SCALE)),
    tostring(number_option(options, "targetlinesscale", nil)),
    tostring(boolean_option(options, "survey") == true),
    tostring(number_option(options, "surveymaxpasses", SURVEY_MAX_PASSES)),
    tostring(fontsize_pt(options) or "engine"),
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
    tostring(option(options, "linebreaking") or "greedy"),
    tostring(boolean_option(options, "greedystretchlimit") ~= false),
    tostring(boolean_option(options, "rubricitalics") ~= false),
    tostring(number_option(options, "rubricaltscale", 1)),
    tostring(justify_between_syllables(options) == true),
    tostring(boolean_option(options, "hyphenatewithinsyllables") == true),
    dimensions_key(dimensions),
    tostring(SVG_RIGHT_MARGIN),
    PDF_COMPATIBILITY
  }
  local variants, samples = survey_variant_options(options)
  if boolean_option(options, "survey") == true and variants > 0 then
    parts[#parts + 1] = tostring(variants)
    parts[#parts + 1] = tostring(samples)
  end
  local key = gabc_sha1(table.concat(parts, "\0"))
  return key
end
local manifest_fields
manifest_fields = function(manifest)
  if not (manifest and file_exists(manifest)) then
    return nil
  end
  local handle = io.open(manifest, "r")
  local content = handle and handle:read("*a" or "")
  if handle then
    handle:close()
  end
  local fields = { }
  for field in content:gmatch("%S+") do
    fields[#fields + 1] = field
  end
  return fields
end
local manifest_systems
manifest_systems = function(count, directory, key, extension)
  local systems = { }
  for index = 1, count do
    local path = directory .. "/" .. key .. "-" .. index .. extension
    if not (file_exists(path)) then
      return nil
    end
    systems[index] = path
  end
  return systems
end
local manifest_metadata
manifest_metadata = function(fields, cursor, count)
  local metadata = {
    image_pages = { },
    bars = { },
    words = { }
  }
  local next_field
  next_field = function()
    cursor = cursor + 1
    return fields[cursor]
  end
  local image_height = tonumber(fields[cursor + 1])
  if image_height then
    cursor = cursor + 1
    metadata.image_pages[1] = {
      system_height = image_height,
      x = tonumber(next_field()) or 0,
      y = tonumber(next_field()) or 0,
      width = tonumber(next_field()) or 0,
      height = tonumber(next_field()) or 0
    }
  end
  for index = 1, count do
    local name = next_field()
    if name and name ~= "-" then
      metadata.bars[index] = name
    end
  end
  metadata.lyric_scale = tonumber(next_field())
  metadata.targetlines_achieved = tonumber(next_field()) == 1
  for index = 1, count do
    local flag = next_field()
    if flag then
      metadata.words[index] = flag == "1"
    end
  end
  metadata.lettrine_systems = tonumber(next_field())
  metadata.lettrine_merge = tonumber(next_field())
  return metadata
end
local empty_manifest
empty_manifest = function()
  return {
    systems = { },
    left_offsets = { },
    image_pages = { },
    bars = { },
    words = { },
    lyric_scale = nil,
    targetlines_achieved = false,
    lettrine_systems = nil,
    lettrine_merge = nil
  }
end
local read_manifest
read_manifest = function(manifest, directory, key, extension)
  local fields = manifest_fields(manifest)
  if not (fields) then
    return empty_manifest()
  end
  local count = tonumber(fields[1])
  local left = tonumber(fields[2]) or 0
  local systems = count and count > 0 and manifest_systems(count, directory, key, extension)
  if not (systems) then
    return empty_manifest()
  end
  local metadata = manifest_metadata(fields, 2, count)
  return {
    systems = systems,
    left_offsets = {
      left
    },
    image_pages = metadata.image_pages,
    bars = metadata.bars,
    words = metadata.words,
    lyric_scale = metadata.lyric_scale,
    targetlines_achieved = metadata.targetlines_achieved,
    lettrine_systems = metadata.lettrine_systems,
    lettrine_merge = metadata.lettrine_merge
  }
end
local rewrite_slice
rewrite_slice = function(slice, renderer, lyric_scale, text_family)
  slice = slice:gsub('font%-family="([^"]*)"', function(value)
    return 'font-family="' .. value:gsub("{}", "") .. '"'
  end)
  if slice:find("Exsurge Characters", 1, true) then
    slice = gabc_util.rewrite_special_chars(slice, special_char_family(text_family))
  end
  local lyric = nil
  if lyric_scale ~= 1 and renderer ~= "sile" then
    local sentinel = nil
    slice, sentinel = gabc_pdf.mark_lyrics(slice)
    lyric = {
      scale = lyric_scale,
      sentinel = sentinel
    }
  end
  return slice, lyric
end
local render_survey
render_survey = function(render)
  local lo, hi = targetlines_bounds_options(render.options)
  local budget = number_option(render.options, "surveymaxpasses", SURVEY_MAX_PASSES)
  local variants, samples = survey_variant_options(render.options)
  local with_breaks = variants > 0
  local series_path = render.use_manifest and (render.directory .. "/" .. render.key .. ".series") or nil
  local series, passes = nil, nil
  if series_path and file_exists(series_path) then
    series, passes = read_series(series_path, lo, hi, budget, with_breaks)
  end
  if not (series) then
    series, passes = survey_gabc(render.source, render.width, render.options, render.base_dir, render.dimensions)
    if not (series) then
      SU.error("gabc: survey failed: " .. tostring(passes))
    end
    if series_path then
      write_series(series_path, series, passes, lo, hi, budget, with_breaks)
    end
  end
  SILE.scratch.gabc = SILE.scratch.gabc or { }
  SILE.scratch.gabc.series = series
  SILE.scratch.gabc.series_bounds = {
    lo,
    hi
  }
  SILE.scratch.gabc.series_passes = passes
end
local queue_render
queue_render = function(render)
  return queue_task(render.options, render.directory, {
    key = render.key,
    source = render.source,
    options = snapshot_options(render.options),
    variants = async_variants(render.options),
    width = render.width,
    dimensions = render.dimensions,
    base_dir = render.base_dir,
    font = {
      family = SILE.settings:get("font.family"),
      size = tostring(SILE.settings:get("font.size")),
      weight = SILE.settings:get("font.weight"),
      style = SILE.settings:get("font.style")
    }
  })
end
local resolve_manifest
resolve_manifest = function(render)
  local manifest = render.use_manifest and (render.directory .. "/" .. render.key .. ".manifest") or nil
  local manifest_target = manifest
  if manifest and render.renderer == "direct" then
    manifest_target = render.directory .. "/" .. render.key .. ".direct.manifest"
    if file_exists(manifest_target) then
      manifest = manifest_target
    end
  end
  render.manifest, render.manifest_target = manifest, manifest_target
end
local load_render_cache
load_render_cache = function(render)
  local cached = read_manifest(render.manifest, render.directory, render.key, render.extension)
  render.systems = cached.systems
  render.left_offsets = cached.left_offsets
  render.image_pages = cached.image_pages
  render.bars = cached.bars
  render.words = cached.words
  render.lyric_scale_used = cached.lyric_scale
  render.targetlines_achieved = cached.targetlines_achieved
  render.lettrine_systems = cached.lettrine_systems
  render.lettrine_merge = cached.lettrine_merge
end
local engrave_render
engrave_render = function(render)
  local slices, left_overflow, image_page, slice_bars, slice_words, lyric_scale_used, lettrine_systems, lettrine_merge = engrave(render.source, render.width, render.options, render.base_dir, render.dimensions, render.renderer)
  if not slices then
    SU.error(tostring(left_overflow))
  end
  render.bars = slice_bars or { }
  render.words = slice_words or { }
  render.lettrine_systems = lettrine_systems
  render.lettrine_merge = lettrine_merge
  render.left = (left_overflow or 0) / SVG_PER_PT
  render.targetlines_achieved = gabc_engine.targetlines_achieved
  render.lyric_scale_used = lyric_scale_used
  local text_family = render.font_family:gsub("{}", "")
  local lyric_scale = lyric_scale_used or number_option(render.options, "lyricwidthscale", 1)
  for index, slice in ipairs(slices) do
    local lyric
    slice, lyric = rewrite_slice(slice, render.renderer, lyric_scale, text_family)
    local slice_base = render.directory .. "/" .. render.key .. "-" .. index
    render.systems[index] = system_pdf(slice, slice_base .. ".svg", slice_base .. render.extension, render.renderer, lyric)
    render.left_offsets[index] = index == 1 and render.left or 0
  end
  render.image_pages[1] = image_page
end
local write_render_manifest
write_render_manifest = function(render)
  if not (render.manifest) then
    return 
  end
  local values = {
    tostring(#render.systems),
    string.format("%.6f", render.left)
  }
  local image_page = render.image_pages[1]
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
  for index = 1, #render.systems do
    local name = render.bars[index]
    values[#values + 1] = (name and name ~= "") and name or "-"
  end
  values[#values + 1] = string.format("%.6f", render.lyric_scale_used or 1)
  values[#values + 1] = render.targetlines_achieved and "1" or "0"
  for index = 1, #render.systems do
    values[#values + 1] = render.words[index] and "1" or "0"
  end
  values[#values + 1] = tostring(render.lettrine_systems or "1")
  values[#values + 1] = tostring(render.lettrine_merge or "1")
  return assert(atomic_write(render.manifest_target, table.concat(values, " ")))
end
local insert_render_systems
insert_render_systems = function(render)
  SILE.settings:pushState()
  SILE.settings:set("document.parindent", SILE.types.node.glue())
  local page_preference = number_option(render.options, "pagebreakpreference", 1)
  for index, path in ipairs(render.systems) do
    insert_system(path, render.width, render.renderer, render.left_offsets[index] or 0, index == 1 and render.image_pages[1] or nil, render.words[index], render.lyric_scale_used or number_option(render.options, "lyricwidthscale", 1), render.dropcap_print)
    if index < #render.systems then
      local penalty = gabc_bars.page_penalty(render.bars[index], page_preference)
      if penalty then
        SILE.typesetter:pushVpenalty({
          penalty = penalty
        })
      end
    end
  end
  return SILE.settings:popState()
end
local publish_render_scratch
publish_render_scratch = function(render)
  SILE.scratch.gabc = SILE.scratch.gabc or { }
  SILE.scratch.gabc.lyric_width_scale = render.lyric_scale_used
  SILE.scratch.gabc.targetlines_achieved = render.targetlines_achieved
  SILE.scratch.gabc.lettrine_systemes = render.lettrine_systems
  SILE.scratch.gabc.lettrine_fusion = render.lettrine_merge
  SILE.scratch.gabc.systemes = #render.systems
end
local render_gabc
render_gabc = function(source, options, self, base_dir, dimensions_override, width_override)
  local width, dimensions, renderer, directory, use_manifest
  source, options, width, dimensions, renderer, directory, use_manifest = prepare_input(source, options, dimensions_override, width_override)
  local pdf_initial_image = option(options, "initialimage")
  if pdf_initial_image and pdf_initial_image ~= "" and renderer ~= "direct" and renderer ~= "sile" then
    local pdf_data = read_image_source(pdf_initial_image, base_dir)
    if pdf_data and pdf_data:sub(1, #PDF_SIGNATURE) == PDF_SIGNATURE then
      SU.error("gabc: PDF lettrine avec initialimage nécessite renderer=direct ou renderer=sile")
      return nil
    end
  end
  local font_family = sile_font(option(options, "textfont")).family
  local key = cache_key(options, source, width, dimensions, base_dir)
  local extension = (renderer == "sile" or renderer == "direct") and ".svg" or ".pdf"
  local render = {
    source = source,
    options = options,
    width = width,
    dimensions = dimensions,
    renderer = renderer,
    directory = directory,
    use_manifest = use_manifest,
    base_dir = base_dir,
    key = key,
    extension = extension,
    font_family = font_family,
    systems = { },
    left_offsets = { },
    image_pages = { },
    bars = { },
    words = { }
  }
  if boolean_option(options, "survey") then
    render_survey(render)
    return 
  end
  self:loadPackage("image")
  if renderer == "sile" then
    self:loadPackage("svg")
  end
  render.dropcap_file = nil
  render.dropcap_print = nil
  local initial_image = option(options, "initialimage")
  if initial_image and initial_image ~= "" then
    render.dropcap_print = resolve_initialprint(options, base_dir)
  end
  if renderer == "sile" and initial_image and initial_image ~= "" then
    local data = read_image_source(initial_image, base_dir)
    if data then
      if data:sub(1, #PDF_SIGNATURE) == PDF_SIGNATURE then
        extension = ".pdf"
      else
        extension = ".png"
      end
      render.dropcap_file = directory .. "/" .. key .. "-dropcap" .. extension
      assert(atomic_write(render.dropcap_file, data))
    end
  end
  resolve_manifest(render)
  load_render_cache(render)
  if #render.systems == 0 and use_manifest and async_enabled(options) then
    queue_render(render)
    insert_provisional(width, estimate_height(source, width, options))
    return 
  end
  if #render.systems == 0 then
    engrave_render(render)
    write_render_manifest(render)
  end
  if render.image_pages[1] then
    if render.dropcap_print then
      render.image_pages[1].path = render.dropcap_print
    elseif render.dropcap_file then
      render.image_pages[1].path = render.dropcap_file
    end
  end
  insert_render_systems(render)
  return publish_render_scratch(render)
end
local prewarm_variants
prewarm_variants = function(task, self)
  local sets = task.variants
  if not (sets and #sets > 0) then
    return 
  end
  local nominal = SILE.scratch.gabc and SILE.scratch.gabc.systemes
  local seen = { }
  for _index_0 = 1, #sets do
    local bounds = sets[_index_0]
    local survey = { }
    for name, value in pairs(task.options) do
      survey[name] = value
    end
    survey.survey = true
    survey.targetlines = ""
    survey.targetlinesminscale = bounds.min
    survey.targetlinesmaxscale = bounds.max
    if bounds.passes then
      survey.surveymaxpasses = bounds.passes
    end
    render_gabc(task.source, survey, self, task.base_dir, task.dimensions, task.width)
    local series = (SILE.scratch.gabc or { }).series or { }
    local reached = { }
    for _index_1 = 1, #series do
      local _continue_0 = false
      repeat
        local entry = series[_index_1]
        if seen[entry.lines] then
          _continue_0 = true
          break
        end
        reached[entry.lines] = true
        local variant = { }
        for name, value in pairs(task.options) do
          variant[name] = value
        end
        variant.survey = false
        if entry.extra then
          variant.targetlines = ""
          variant.lyricwidthscale = entry.scale
        else
          if nominal and entry.lines == nominal then
            _continue_0 = true
            break
          end
          variant.targetlines = tostring(entry.lines)
          variant.targetlinesminscale = bounds.min
          variant.targetlinesmaxscale = bounds.max
          variant.targetlinesscale = entry.scale
        end
        render_gabc(task.source, variant, self, task.base_dir, task.dimensions, task.width)
        SILE.typesetter.state.outputQueue = { }
        SILE.typesetter.state.nodes = { }
        _continue_0 = true
      until true
      if not _continue_0 then
        break
      end
    end
    for count in pairs(reached) do
      seen[count] = true
    end
  end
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
  self:registerCommand("gabcworker", (function(_, _)
    local directory = os.getenv("GABC_TASK_DIR")
    local id = os.getenv("GABC_WORKER_ID")
    return gabc_async.worker(directory, id, function(task)
      SILE.settings:pushState()
      local ok, err = pcall(function()
        SILE.settings:set("font.family", task.font.family)
        SILE.settings:set("font.size", task.font.size)
        if task.font.weight then
          SILE.settings:set("font.weight", task.font.weight)
        end
        if task.font.style then
          SILE.settings:set("font.style", task.font.style)
        end
        render_gabc(task.source, task.options, self, task.base_dir, task.dimensions, task.width)
        return prewarm_variants(task, self)
      end)
      SILE.settings:popState()
      SILE.typesetter.state.outputQueue = { }
      SILE.typesetter.state.nodes = { }
      if not (ok) then
        return error(err)
      end
    end)
  end), "Internal: async engraving worker")
  return self:registerCommand("gabcsetup", (function(options, _)
    options = normalize_options(options)
    local names = { }
    for _index_0 = 1, #setting_names do
      local name = setting_names[_index_0]
      names[name] = name
    end
    for name, value in pairs(options) do
      if not names[name] then
        SU.error("gabcsetup: unknown option '" .. tostring(name) .. "'")
      end
      SILE.settings:set("gabc." .. names[name], value)
    end
  end), "Sets global GABC options")
end
package.documentation = [[\begin{document}
The \autodoc:package{gabc} package engraves Gregorian chant written in GABC:
\autodoc:command{\gabc[options]{...}}, the environment
\autodoc:command{\begin[options]{gabc} ... \end{gabc}} and
\autodoc:command{\gabcfile[options]{path.gabc}}.
Options: \autodoc:parameter{width}, \autodoc:parameter{notescale},
\autodoc:parameter{textscale}, \autodoc:parameter{lyricwidthscale},
\autodoc:parameter{lyricletterspacing}, \autodoc:parameter{annotationscale},
\autodoc:parameter{fontsize},
\autodoc:parameter{stafflinecolor},
\autodoc:parameter{annotationcolor},
\autodoc:parameter{initial}, \autodoc:parameter{initialimage},
\autodoc:parameter{initialprint},
\autodoc:parameter{initialmargin}, \autodoc:parameter{initialheight},
\autodoc:parameter{initialthreshold}, \autodoc:parameter{initialopening},
\autodoc:parameter{initialscale}, \autodoc:parameter{initialxoffset},
\autodoc:parameter{initialyoffset}, \autodoc:parameter{cache}, \autodoc:parameter{textfont},
\autodoc:parameter{renderer}, \autodoc:parameter{orthography},
\autodoc:parameter{barbreakpreference}, \autodoc:parameter{linebreaking},
\autodoc:parameter{greedystretchlimit}, \autodoc:parameter{pagebreakpreference},
\autodoc:parameter{rubricitalics}, \autodoc:parameter{justifybetweensyllables},
\autodoc:parameter{hyphenatewithinsyllables},
\autodoc:parameter{async}, \autodoc:parameter{jobs},
\autodoc:parameter{survey}, \autodoc:parameter{surveybarvariants} and
\autodoc:parameter{surveysamples}.
The engine's layout dimensions are accepted under their own names
(\autodoc:parameter{staffsize}, \autodoc:parameter{interglyphspace},
\autodoc:parameter{interwordspacenotes}, ...; see the README).
\autodoc:parameter{initialprint} nomme un fichier (par exemple un PDF
JPEG 2000 avec masque) dessiné à la place de
\autodoc:parameter{initialimage}, qui ne sert alors qu'au contour et aux
dimensions : le même rectangle est dessiné par les rendus direct et
\verb|sile| ; un chemin introuvable avertit et laisse
\autodoc:parameter{initialimage} dessinée, et le rendu externe (rsvg,
repli du rendu direct) ne peut pas l'honorer.
\autodoc:parameter{initialscale} scales the image drop cap independently of
the lines it covers; \autodoc:parameter{initialxoffset} and
\autodoc:parameter{initialyoffset} shift it (negative x = left, positive y =
down). A bare number is in staff intervals; a SILE length or a percentage of
the drawn image size is accepted too. The wrap follows the drawn image.
\autodoc:parameter{barbreakpreference} grades line breaks after a bar
(0 = historical, 1 = by bar importance); \autodoc:parameter{pagebreakpreference}
grades page breaks the same way (0 = no penalty, 1 = -50 per step).
\autodoc:parameter{linebreaking} selects the line breaker: \verb|greedy|
(default) or \verb|optimal|. \autodoc:parameter{greedystretchlimit} (default
true) refuses, in greedy mode, a break that would leave the line stretched
beyond \autodoc:parameter{maxextraspace} per justification point, stepping
back to an earlier break that stays under the limit.
\autodoc:parameter{lyricwidthscale} scales the lyric glyphs horizontally
(default 1, bounded to 0.9-1.1: below 1 condenses, above 1 expands; width
changes, not the size or the baseline); \autodoc:parameter{lyricletterspacing}
spaces them, as a fraction of their size (default 0, bounded to ±0.02).
\autodoc:parameter{annotationscale} scales the annotation above the drop cap
(default 1): it multiplies the font size of both lines without moving their
centring over the drop cap.
\autodoc:parameter{rubricitalics} colours the rubrics of the GABC source
(\emph{Ps.}, \emph{ij.}, \emph{Non repetitur.}…) like \verb|<c>| at engraving
time without rewriting it (default true; false leaves them black).
\autodoc:parameter{rubricaltscale} scales the annotations printed above the
staff (\verb|<alt>|: \emph{Hic genuflectitur.}, \emph{Flexa.}…) as a
multiple of the lyric size (default nil: unchanged; e.g. 0.8 matches the
Graduale Romanum 1961).
\autodoc:parameter{justifybetweensyllables} justifies at every gap between
the syllables of a word and around bars, spreading the whole line space over
all usable gaps (each intra-word gap gets enough room for its hyphen;
default false). \autodoc:parameter{maxextraspace} still bounds the average
stretch used by \autodoc:parameter{greedystretchlimit}.
\autodoc:parameter{hyphenatewithinsyllables} allows a line break inside a
syllable, with a hyphen, the neume staying with the right part of the word
(default false).
\autodoc:parameter{async} engraves cache misses in a background pool
(\autodoc:parameter{GABC_ASYNC=1} enables it from the environment) and
\autodoc:parameter{jobs} sets the number of workers (default: CPUs).
\autodoc:parameter{asyncvariants} lists lyric-scale bounds sets, as
\verb|min:max[:passes]| entries separated by spaces (or a Lua table of
\verb|{ min, max, passes }|): each worker also surveys every set and engraves
every reachable system count with those bounds, so a later synchronous pass
that asks for the same renders only reads the cache.
\end{document}
]]
if not (SILE.finish == nil) then
  local real_finish = SILE.finish
  local finish_hook
  finish_hook = function()
    finish_async()
    return real_finish()
  end
  SILE.finish = finish_hook
end
return package
