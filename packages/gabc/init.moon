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

base = require "packages.base"

package = pl.class base
package._name = "gabc"

-- Make the vendored engine reachable from this file's own location:
-- <root>/packages/gabc/init.lua -> <root>/vendor/gabc.
here = debug.getinfo(1, "S").source\match "^@(.*)/packages/gabc/init%.lua$"
root = here or "."
_G.package.path = root .. "/vendor/gabc/?.lua;" .. root .. "/vendor/gabc/?/init.lua;" .. _G.package.path

gabc_env = require "gabc_env"
gabc_pure = require "gabc_pure"
gabc_engine = require "gabc_engine"
gabc_sha1 = require "gabc_sha1"
-- Named layout dimensions of the engine (exsurge/dimensions.moon).
dimension_defs = require("exsurge.dimensions").defs
-- The package's own modules are required by bare name (gabc_util, gabc_bars…).
_G.package.path = root .. "/packages/gabc/?.lua;" .. _G.package.path
engine_digest = require "gabc_engine_digest"
gabc_async = require "gabc_async"
gabc_bars = require "gabc_bars"
gabc_pdf = require "gabc_pdf"
gabc_direct = require "gabc_direct"
gabc_util = require "gabc_util"
gabc_pdf_image = require "gabc_pdf_image"
gabc_options = require "gabc_options"

VERSION = "sile-gabc/0.1.10"
-- libtexpdf accepts Ghostscript's PDF 1.4 output. At 1.3 Ghostscript has no
-- transparency and flattens a page containing an image with alpha (the drop
-- cap) into one big raster; 1.4 keeps the vectors and a small image + SMask.
PDF_COMPATIBILITY = "1.4"
SVG_PER_PT = gabc_options.SVG_PER_PT -- 1 pt = 4/3 SVG user unit
-- Exsurge lays each line out exactly to the requested width: the final bar
-- and the custos sit flush against the right edge of the SVG, where rsvg
-- clips them. Keep one staff space (the staff lines are 12 units apart) of
-- right margin in every system slice.
SVG_RIGHT_MARGIN = 12

-- Bounds of the lyric scale search for targetlines, inside the engine's lyric
-- width range (0.9-1.1): below 1 condenses, above 1 expands. The host may
-- narrow or widen them per document (gabc.targetlinesminscale/maxscale);
-- they are part of the cache key.
TARGETLINES_MIN_SCALE = 0.9
TARGETLINES_MAX_SCALE = 1.1
-- Layout budget of a survey (the engine's default; surveymaxpasses overrides
-- it). One pass is one full engraving at a lyric scale.
SURVEY_MAX_PASSES = 24
-- Regularly spaced scales the engine samples over the bounds when
-- surveybarvariants > 0 (surveysamples overrides it).
SURVEY_SAMPLES = 11

-- ---------------------------------------------------------------------------
-- Settings
-- ---------------------------------------------------------------------------

-- Global option declarations: name, type, default, help. Also the list the
-- async pool snapshots into a task (setting_names below).
setting_declarations = {
   { "gabc.width", "string or nil", nil, "Engraving width; nil = current frame width" }
   { "gabc.notescale", "number", 1, "Scale factor for the neumes" }
   { "gabc.textscale", "number", 1, "Scale factor for the lyric text" }
   { "gabc.lyricwidthscale", "number", 1, "Horizontal scaling of the lyric glyphs (0.9-1.1)" }
   { "gabc.lyricletterspacing", "number", 0, "Letter spacing of the lyrics, as a fraction of their size (max 0.02)" }
   { "gabc.annotationscale", "number", 1, "Scale factor of the annotation above the drop cap" }
   { "gabc.targetlines", "string", "", "Target number of systems: N, a list N1,N2 (preferred first) or -1 (one fewer than the natural count); empty = off" }
   { "gabc.targetlinesminscale", "number", TARGETLINES_MIN_SCALE, "Narrowest lyric scale allowed by targetlines" }
   { "gabc.targetlinesmaxscale", "number", TARGETLINES_MAX_SCALE, "Widest lyric scale allowed by targetlines" }
   { "gabc.targetlinesscale", "number or nil", nil, "Starting lyric scale of the targetlines search for its first target" }
   { "gabc.survey", "boolean", false, "Survey the reachable system counts instead of engraving; the series is in SILE.scratch.gabc.series" }
   { "gabc.surveymaxpasses", "number", SURVEY_MAX_PASSES, "Layout budget of a survey" }
   { "gabc.surveybarvariants", "number", 0, "Survey: extra entries per system count, chosen for their end-of-line bars (0 = one entry per count)" }
   { "gabc.surveysamples", "number", SURVEY_SAMPLES, "Survey: scales regularly spaced over the bounds, evaluated when surveybarvariants > 0" }
   { "gabc.fontsize", "string", "document", "Score text size: document (font.size), engine (12/18) or a SILE length" }
   { "gabc.stafflinecolor", "string", "#000000", "Colour of the staff lines" }
   { "gabc.annotationcolor", "string", "", "Colour of the annotation; empty = engine default" }
   { "gabc.cache", "string", "tmp-gabc", "Cache directory for engraved systems" }
   { "gabc.initial", "string or nil", nil, "Drop cap height in lines: auto, none or N" }
   { "gabc.initialimage", "string or nil", nil, "Drop cap image: PNG or graduale PDF/JP2 path or data" }
   { "gabc.initialprint", "string or nil", nil, "Drop cap print image: file drawn instead of initialimage, which keeps contour and size" }
   { "gabc.initialmargin", "number or nil", nil, "Gap after the image ink, in staff intervals" }
   { "gabc.initialheight", "number or nil", nil, "Drop cap image height in lines; default: initial" }
   { "gabc.initialthreshold", "number or nil", nil, "Ink threshold (0-255) for the drop cap image mask" }
   { "gabc.initialopening", "number or nil", nil, "Drop cap mask opening radius, as a fraction of the image height" }
   { "gabc.initialscale", "string or number or nil", nil, "Scale of the drop cap image, independent of its height in lines" }
   { "gabc.initialxoffset", "string or number or nil", nil, "Horizontal offset of the drop cap image; negative = left" }
   { "gabc.initialyoffset", "string or number or nil", nil, "Vertical offset of the drop cap image; positive = down" }
   { "gabc.textfont", "string", "", "Font family for the lyrics; empty = document font" }
   { "gabc.renderer", "string", "auto", "auto, rsvg, sile or direct (SVG renderer)" }
   { "gabc.orthography", "string", "1962", "Latin orthography: 1962 (default) or original" }
   { "gabc.barbreakpreference", "number", 1, "Line break preference after a bar: 0 = historical, 1 = graded by bar weight" }
   { "gabc.linebreaking", "string", "greedy", "Line breaking mode: greedy (default) or optimal" }
   { "gabc.greedystretchlimit", "boolean", true, "Greedy mode: refuse a break leaving justification stretch above maxextraspace" }
   { "gabc.rubricitalics", "boolean", true, "Colour the rubrics (Ps., ij., Non repetitur.…) like <c> at engraving time" }
   { "gabc.rubricaltscale", "number or nil", nil, "Size of the above-staff annotations (<alt>) as a multiple of the lyric size; nil = unchanged" }
   { "gabc.justifybetweensyllables", "boolean", false, "Justify at every syllable gap and around bars, spreading the whole line space" }
   { "gabc.hyphenatewithinsyllables", "boolean", false, "Hyphenate inside a syllable when breaking a line: the neume stays with the right part of the word" }
   { "gabc.pagebreakpreference", "number", 1, "Page break preference after an important bar: 0 = none, 1 = -50 x (weight - 1)" }
   { "gabc.async", "boolean or nil", nil, "Engrave cache misses in a background pool (GABC_ASYNC=1 from the environment)" }
   { "gabc.jobs", "number or nil", nil, "Async pool workers; nil = number of CPUs" }
   { "gabc.asyncvariants", "string or table or nil", nil, "Async prewarm: bounds sets (min:max[:passes]) whose survey series and every reachable system count are also engraved" }
}

-- Every option name a task inherits from the document settings.
setting_names = {}
for declaration in *setting_declarations
   setting_names[#setting_names + 1] = declaration[1]\match "gabc%.(.+)$"
for name in pairs dimension_defs
   setting_names[#setting_names + 1] = name

package.declareSettings = (self) ->
   for _, declaration in ipairs setting_declarations
      SILE.settings\declare {
         parameter: declaration[1]
         type: declaration[2]
         default: declaration[3]
         help: declaration[4]
      }
   -- One setting per engine dimension; nil keeps the engine default.
   for name, def in pairs dimension_defs
      SILE.settings\declare {
         parameter: "gabc." .. name
         type: "string or number or nil"
         default: nil
         help: "Engine dimension " .. name .. ": " .. tostring(def.description or "")
      }

-- ---------------------------------------------------------------------------
-- Text metrics for exsurge, taken from SILE's shaper
-- ---------------------------------------------------------------------------

-- exsurge lays text out with a font object { unitsPerEm, layout(text) }.
-- SILE's shaper resolves the same fontconfig faces the SVG renderer will
-- use, so measuring with it keeps note/lyric spacing exact. We shape at
-- 1000 pt and claim unitsPerEm = 1000: a width in points is then numerically
-- the width in font units.
--
-- Descender (profondeur sous la ligne de base) du fichier, en fraction de
-- l'em, lu dans hhea : le moteur en a besoin pour que la frontière de système
-- passe sous les jambages de la dernière ligne de paroles (Q, g, q, virgule).
-- Les métriques verticales de la mesure restent celles de la police factice.
font_descender = (options) ->
   face = SILE.font.cache options, SILE.shaper.getFace
   return 0 unless face and face.font and face.font.head
   hb = require "justenoughharfbuzz"
   ok, hhea = pcall hb.get_table, face, "hhea"
   return 0 unless ok and hhea and #hhea >= 8
   descender = hhea\byte(7) * 256 + hhea\byte(8)
   descender -= 65536 if descender > 32767
   upem = face.font.head.unitsPerEm
   if upem and upem > 0 and descender < 0
      -descender / upem
   else
      0

-- Options de la police factice du moteur : la famille demandée, à 1000 pt.
measure_font_options = (family, weight, style) ->
   options = SILE.font.loadDefaults {
      family: family
      size: 1000
      weight: weight
      style: style
   }
   -- A document using \font[filename=...] must not replace our family.
   options.family = family
   options.filename = nil
   options

sile_measure = (family, weight, style) ->
   options = measure_font_options family, weight, style
   layout = (text) ->
      items = gabc_direct.shape_token text, options
      width = 0
      for i = 1, #items
         width = width + items[i].width
      -- Vertical extents only guide lyric collision spacing; keep the values
      -- of the fake font the engine was designed around.
      { advanceWidth: width, bbox: { minX: 0, maxY: 700, height: 900 } }
   { unitsPerEm: 1000, layout: layout, descender: font_descender(options) }

resolved_family = (family, weight, style) ->
   options = measure_font_options family, weight, style
   face = SILE.font.cache options, SILE.shaper.getFace
   face and face.family or family

-- The engine draws the versicle/response signs (℣/℟) with its own
-- ExsurgeChar.otf, which we do not ship. They are recomposed in the text font
-- when the face fontconfig resolves for it has both signs, else in the first
-- system family whose face does. The family name alone is not enough: a
-- family may carry U+2123/U+211F in one face only (Linux Libertine O:
-- Semibold Italic) while the lyrics use the regular face. The query only runs
-- for a score that actually uses such a sign.
sign_data = nil
family_face_cache = {}
special_char_family_cache = {}

-- Families and font files that contain both signs, from one fontconfig query.
font_sign_data = ->
   if sign_data == nil
      families, faces = {}, {}
      handle = io.popen "fc-list -f '%{file}\t%{family}\n' ':charset=2123 211f' 2>/dev/null"
      if handle
         for line in handle\lines!
            file, names = line\match "^(.-)\t(.*)$"
            if file and file != ""
               faces[file] = true
               for name in names\gmatch "[^,]+"
                  name = name\match "^%s*(.-)%s*$"
                  if name != ""
                     families[#families + 1] = name
         handle\close!
      sign_data = { families: families, faces: faces }
   sign_data

-- The file of the regular face fontconfig picks for a family.
family_face = (family) ->
   cached = family_face_cache[family]
   return cached if cached != nil
   file = ""
   handle = io.popen "fc-match -f '%{file}' " .. gabc_util.shell_quote(family) .. " 2>/dev/null"
   if handle
      file = handle\read "*a"
      handle\close!
   family_face_cache[family] = file
   file

special_char_family = (family) ->
   family = family or ""
   cached = special_char_family_cache[family]
   return cached if cached != nil
   data = font_sign_data!
   chosen = gabc_util.choose_special_family family, data.families, data.faces, family_face
   special_char_family_cache[family] = chosen
   chosen

-- The engine lays out the versicle/response span under the family name
-- 'Exsurge Characters' as "V."/"R." (specialCharText); after engraving,
-- rewrite_special_chars draws ℣/℟ in the family special_char_family picks.
-- Measuring that span in the text font would reserve another advance than the
-- one drawn, and the engine spaces the next syllable from it. Give the
-- 'Exsurge Characters' entries a measure that maps the sign like the rewrite
-- and shapes it in the family it will be drawn in.
special_measure = (family, weight, style) ->
   measures = {}
   layout = (text) ->
      mapped = text\gsub "[vVrR]", (char) -> gabc_util.SPECIAL_CHARS[char]
      target = if mapped != text then special_char_family(family) else family
      measures[target] or= sile_measure target, weight, style
      measures[target].layout mapped
   { unitsPerEm: 1000, layout: layout }

font_cache = {}

sile_font = (requested) ->
   family = requested
   if not family or family == ""
      family = SILE.settings\get "gabc.textfont"
   if not family or family == ""
      family = SILE.settings\get "font.family"
   actual = resolved_family family, 400, "normal"
   return font_cache[actual] if font_cache[actual]
   variants = {
      Regular: { 400, "normal" }
      Italic: { 400, "italic" }
      Bold: { 700, "normal" }
      BoldItalic: { 700, "italic" }
   }
   dictionary = {}
   for name, variant in pairs variants
      dictionary[name] = sile_measure actual, variant[1], variant[2]
      -- exsurge replaces "{}" in the family by the style name.
      dictionary[actual .. name] = dictionary[name]
   -- The engine asks for its own sign font by family name, quoted as in the
   -- SVG style; map both spellings and the "{}"-expanded keys.
   for key in *{ "'Exsurge Characters'", "Exsurge Characters" }
      for name, variant in pairs variants
         dictionary[key .. name] = special_measure actual, variant[1], variant[2]
      dictionary[key] = dictionary[key .. "Regular"]
   font = { family: actual .. "{}", dictionary: dictionary }
   font_cache[actual] = font
   font

-- Defined with the drop cap image helpers below; provider closes over it.
image_loader = nil

-- The engine gets its dependencies through gabc_env. Everything comes from
-- the vendored pure adapter except the font, which SILE measures, and the
-- log, which goes to SILE's debug output.
provider = (base_dir, options) ->
   deps = {}
   for key, value in pairs gabc_pure
      deps[key] = value
   deps.load_font = (requested) ->
      sile_font requested
   deps.load_image = image_loader base_dir, options
   deps.tr = (text) ->
      text
   deps.log = {
      warn: (message) ->
         SU.warn tostring(message)
      info: (message) ->
         SU.debug "gabc", tostring(message)
   }
   deps

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------

split_header = gabc_util.split_header
normalize_options = gabc_util.normalize_options

force_initial = (source, initial) ->
   gabc_util.force_initial source, initial, SU.error

frame_width_pt = ->
   SILE.typesetter.frame\getLineWidth!\tonumber!

width_pt = (options) ->
   spec = options.width or SILE.settings\get "gabc.width"
   if not spec or spec == ""
      return frame_width_pt!
   spec = tostring spec
   if spec\match "%%$"
      spec = spec .. "fw"
   SU.cast("measurement", spec)\tonumber!

option = gabc_options.option
number_option = gabc_options.number_option
scale_option = gabc_options.scale_option
offset_option = gabc_options.offset_option
dimension_value = gabc_options.dimension_value
dimension_options = gabc_options.dimension_options

-- SILE options arrive as booleans (Lua API) or strings (\gabc[async=true]);
-- nil lets the caller fall back to its default.
boolean_option = (options, name) ->
   value = option options, name
   return nil if value == nil
   return value if type(value) == "boolean"
   text = tostring(value)\lower!
   return true if text == "true" or text == "1" or text == "yes" or text == "on"
   return false if text == "false" or text == "0" or text == "no" or text == "off" or text == ""
   SU.error "gabc: invalid boolean value '" .. tostring(value) .. "' for " .. name

-- Justification between syllables: every gap between the syllables of a word
-- and around bars becomes elastic, and the whole line space is spread over
-- all usable gaps (intra-word gaps first get enough room for their hyphen).
justify_between_syllables = (options) ->
   boolean_option options, "justifybetweensyllables"

dimensions_key = gabc_util.dimensions_key

-- Effective lyric scale bounds of a targetlines search or survey: ordered,
-- then clamped to the engine's positive range. The engine normalises the
-- same way; doing it here keeps the survey cache header comparable.
targetlines_bounds_options = (options) ->
   lo = number_option options, "targetlinesminscale", TARGETLINES_MIN_SCALE
   hi = number_option options, "targetlinesmaxscale", TARGETLINES_MAX_SCALE
   if lo > hi
      lo, hi = hi, lo
   math.max(0.01, math.min(4, lo)), math.max(0.01, math.min(4, hi))

-- Survey bar variants: how many extra entries per system count (chosen for
-- their end-of-line bars) and how many regularly spaced scales feed the
-- choice. Both are whole numbers. Only the first is a switch: at 0 the survey
-- neither samples nor stores breaks, so its series and cache key stay the
-- historical ones.
survey_variant_options = (options) ->
   variants = number_option options, "surveybarvariants", 0
   variants = 0 if variants != variants
   variants = math.max 0, math.floor variants
   samples = number_option options, "surveysamples", SURVEY_SAMPLES
   samples = SURVEY_SAMPLES if samples != samples
   samples = math.max 0, math.floor samples
   variants, samples

-- The engine applies the 1962 orthography (cœli -> cæli, numquam ->
-- nunquam, ...) to the lyric text by default; `original` keeps the spelling
-- of the GABC source. Passed through render_opts, which takes precedence
-- over the engine's own global flag.
orthography_1962 = (options) ->
   value = tostring(option(options, "orthography") or "1962")
   if value == "1962"
      return true
   elseif value == "original"
      return false
   SU.error "gabc: invalid orthography value '" .. value .. "' (1962 or original)"

cache_directory = (options) ->
   directory = option options, "cache"
   if not directory or directory == "" or directory == "none" or directory == "false"
      return nil
   directory

ensure_directory = (path) ->
   ok, err = gabc_util.ensure_directory path
   unless ok
      SU.error "gabc: cannot create cache directory '" .. path .. "': " .. tostring(err)
   true

file_exists = gabc_util.file_exists

shell_quote = gabc_util.shell_quote
atomic_write = gabc_util.atomic_write
temporary_path = gabc_util.temporary_path

-- Survey cache: "<key>.series" next to the engraved systems. The header
-- records the bounds and budget the series was computed with (both are also
-- in the key); one "lines scale width height" line follows per reachable
-- count, every number written with %.17g so it reads back as the same double
-- (the scale seeds the search and enters its cache key). With bar variants,
-- two fields follow on every line: the number of good breaks and 1 for an
-- extra entry. A malformed or stale file is a miss, never an error.
SERIES_CACHE_VERSION = 2

-- Fields of one series line in the current format: lines, scale, width,
-- height, then with bar variants the number of good breaks and the extra
-- flag (0/1). Nil when the line does not have exactly these fields.
series_line_fields = (line, with_breaks) ->
   if with_breaks
      line\match "^(%d+) (%S+) (%S+) (%S+) (%d+) ([01])$"
   else
      line\match "^(%d+) (%S+) (%S+) (%S+)$"

read_series = (path, lo, hi, budget, with_breaks) ->
   handle = io.open path, "rb"
   return nil unless handle
   content = handle\read "*a"
   handle\close!
   header = content\match "^([^\n]*)"
   version, saved_lo, saved_hi, saved_budget, saved_passes = header\match "^gabc%-series (%d+) (%S+) (%S+) (%d+) (%d+)$"
   return nil unless version and tonumber(version) == SERIES_CACHE_VERSION
   saved_lo, saved_hi = tonumber(saved_lo), tonumber(saved_hi)
   saved_budget, saved_passes = tonumber(saved_budget), tonumber(saved_passes)
   return nil unless saved_lo and saved_hi and saved_budget and saved_passes
   return nil unless saved_lo == lo and saved_hi == hi and saved_budget == budget
   series = {}
   body = content\match "^[^\n]*\n(.*)$" or ""
   for line in body\gmatch "[^\n]+"
      -- A table constructor keeps every value of the match; a failed match
      -- leaves it empty.
      fields = { series_line_fields(line, with_breaks) }
      return nil unless fields[1]
      entry = {
         lines: tonumber fields[1]
         scale: tonumber fields[2]
         width: tonumber fields[3]
         height: tonumber fields[4]
      }
      return nil unless entry.scale and entry.width and entry.height
      if with_breaks
         entry.breaks = tonumber fields[5]
         entry.extra = true if fields[6] == "1"
         return nil unless entry.breaks and entry.breaks >= 0
         -- Only an entry that brings a break can be an extra one.
         return nil if entry.extra and entry.breaks == 0
      return nil unless entry.lines > 0 and entry.scale >= lo - 1e-9 and
         entry.scale <= hi + 1e-9
      series[#series + 1] = entry
   return nil if #series == 0
   series, saved_passes

write_series = (path, series, passes, lo, hi, budget, with_breaks) ->
   values = { string.format "gabc-series %d %.17g %.17g %d %d",
      SERIES_CACHE_VERSION, lo, hi, budget, passes }
   for entry in *series
      if with_breaks
         values[#values + 1] = string.format "%d %.17g %.17g %.17g %d %d",
            entry.lines, entry.scale, entry.width or 0, entry.height or 0,
            entry.breaks or 0, entry.extra and 1 or 0
      else
         values[#values + 1] = string.format "%d %.17g %.17g %.17g",
            entry.lines, entry.scale, entry.width or 0, entry.height or 0
   atomic_write path, table.concat(values, "\n") .. "\n"

run = (command) ->
   result = os.execute command
   if type(result) == "number"
      return result == 0, result
   result == true, result

rsvg_checked = nil

have_rsvg = ->
   if rsvg_checked == nil
      rsvg_checked = run "command -v rsvg-convert >/dev/null 2>&1"
   rsvg_checked

-- ---------------------------------------------------------------------------
-- Drop cap images
-- ---------------------------------------------------------------------------
-- gabc_env.load_image(source) -> { width, height, rows, href }: rows is the
-- binary ink mask (gabc_dropcap.mask_from_coverage) and href the SVG data
-- URI. PNG and the deterministic PDF/JP2 lettrines are decoded here without
-- a heavy dependency: zlib ships with SILE, the chunk and scanline handling
-- is plain Lua. PDF drawing still uses the complete PDF through drawImage.

PNG_SIGNATURE = gabc_util.PNG_SIGNATURE
PDF_SIGNATURE = gabc_pdf_image.SIGNATURE
u32 = gabc_util.u32
png_chunks = gabc_util.png_chunks
paeth = gabc_util.paeth
unfilter_png = gabc_util.unfilter_png
png_sample = gabc_util.png_sample
luminance = gabc_util.luminance
sliding_filter = gabc_util.sliding_filter
open_mask = gabc_util.open_mask
decode_png_mask = gabc_util.decode_png_mask
decode_pdf_mask = gabc_pdf_image.decode
base64 = gabc_util.base64

-- One-entry caches of the drop cap image, shared by every render of the
-- process: the decoded mask (keyed by image data and mask options) and the
-- cache key (keyed by image data).
image_mask_cache = nil
image_key_cache = nil

copy_image = (image) ->
   copy = {}
   for name, value in pairs image
      copy[name] = value
   copy

-- A source is either raw PNG/PDF data or a path, looked up next to the GABC file
-- first, then through SILE's input paths, then the current directory.
read_image_source = (source, base_dir) ->
   if source\sub(1, #PNG_SIGNATURE) == PNG_SIGNATURE or
         source\sub(1, #PDF_SIGNATURE) == PDF_SIGNATURE
      return source
   candidates = {}
   if base_dir and base_dir != ""
      candidates[#candidates + 1] = base_dir .. "/" .. source
   if SILE.resolveFile
      resolved = SILE.resolveFile source
      if resolved
         candidates[#candidates + 1] = resolved
   candidates[#candidates + 1] = source
   for _, path in ipairs candidates
      handle = io.open path, "rb"
      if handle
         data = handle\read "*a"
         handle\close!
         return data, path
   nil

image_loader = (base_dir, options) ->
   (source) ->
      if type(source) != "string"
         return nil
      is_raw = source\sub(1, #PNG_SIGNATURE) == PNG_SIGNATURE or source\sub(1, #PDF_SIGNATURE) == PDF_SIGNATURE
      source = source\match "^%s*(.-)%s*$" unless is_raw
      if source == ""
         return nil
      data = read_image_source source, base_dir
      if not data
         return nil
      options = options or {}
      threshold = number_option options, "initialthreshold", 128
      opening = number_option options, "initialopening", 0
      -- One-entry cache keyed by the image data itself: a file edited on disk
      -- is read again and misses. The engine gets a shallow copy, so it
      -- cannot alter the cached table's fields.
      cached = image_mask_cache
      if cached and cached.data == data and cached.threshold == threshold and
            cached.opening == opening
         return copy_image cached.image
      is_pdf = data\sub(1, #PDF_SIGNATURE) == PDF_SIGNATURE
      decoded, err = if is_pdf
         decode_pdf_mask data, { :threshold, :opening }
      else
         decode_png_mask data, { :threshold, :opening }
      if not decoded
         SU.warn "gabc: lettrine image ignorée : " .. tostring(err)
         return nil
      decoded.href = (if is_pdf then "data:application/pdf;base64," else "data:image/png;base64,") .. base64(data)
      image_mask_cache = { :data, :threshold, :opening, image: decoded }
      copy_image decoded

image_cache_key = (options, base_dir) ->
   source = option options, "initialimage"
   if not source or source == ""
      return ""
   data = read_image_source source, base_dir
   if data
      cached = image_key_cache
      return cached.value if cached and cached.data == data
      value = tostring(source) .. ":" .. gabc_sha1(data)
      image_key_cache = { :data, :value }
      return value
   tostring source

-- Fichier d'impression dessiné à la place de l'image de lettrine
-- (initialprint) : résolu comme initialimage, mais doit être un fichier
-- (SILE dessine un PDF ou une image par son chemin, pas par des données).
-- Introuvable ou données brutes : avertissement, puis initialimage dessinée
-- comme avant.
resolve_initialprint = (options, base_dir) ->
   source = option options, "initialprint"
   return nil unless source and source != ""
   data, path = read_image_source source, base_dir
   unless data and path
      SU.warn "gabc: lettrine d'impression introuvable : " .. tostring(source)
      return nil
   path

-- ---------------------------------------------------------------------------
-- Engraving and system insertion
-- ---------------------------------------------------------------------------

pad_svg_right = gabc_util.pad_svg_right
pad_svg_left = gabc_util.pad_svg_left
extract_dropcap_image = gabc_util.extract_dropcap_image

-- Number of systems the drop cap image is laid beside: its explicit height,
-- else the initial style (option or GABC header), as the engine resolves it.
drop_cap_lines = (options, source) ->
   height = number_option options, "initialheight", nil
   if height
      return math.max 1, math.ceil height
   initial = option options, "initial"
   lines = nil
   if initial == nil or initial == "" or initial == "auto"
      header = split_header source
      lines = tonumber(header\match "initial%-style%s*:%s*(%d+)") or 1
   elseif initial == "none" or initial == "false" or initial == 0
      lines = 0
   else
      lines = tonumber(initial) or 0
   math.max 1, math.ceil lines

-- Text size in SILE points for the score: the document font size by default,
-- an explicit SILE length, or nil for the engine's own 12/18 ("engine").
fontsize_pt = (options) ->
   value = option options, "fontsize"
   return nil if value == "engine"
   if value == nil or value == "" or value == "document"
      value = SILE.settings\get "font.size"
   ok, measurement = pcall SILE.types.measurement, value
   if not ok or not measurement
      SU.error "gabc: invalid fontsize value '" .. tostring(value) ..
         "' (document, engine or a SILE length)"
   measurement\tonumber!

-- Resolve the engine render options shared by engraving and surveying: SILE
-- text provider, sizes, per-block options, drop cap and engraving width.
prepare_engine = (source, width, options, base_dir, dimensions) ->
   gabc_env.set(provider(base_dir, options))
   note_scale = number_option options, "notescale", 1
   text_scale = number_option options, "textscale", 1
   lyric_width_scale = number_option options, "lyricwidthscale", 1
   lyric_letter_spacing = number_option options, "lyricletterspacing", 0
   annotation_scale = number_option options, "annotationscale", 1
   gabc_engine.set_sizes note_scale, text_scale
   -- Base sizes are SVG user units (1 pt = 4/3 unit): convert the text size,
   -- then keep the engine's staff/text ratio (12/18).
   text_size = fontsize_pt options
   if text_size
      text_units = text_size * SVG_PER_PT
      gabc_engine.set_base_sizes text_units * 12 / 18, text_units
   else
      gabc_engine.set_base_sizes nil, nil
   color = option options, "stafflinecolor"
   render_options = {
      text_font: option(options, "textfont")
      orthography_1962: orthography_1962(options)
      dimensions: dimensions
      -- Render options are snake_case; the engine reads this one as
      -- barBreakPreference (0 = historical breaks, 1 = graded by bar).
      bar_break_preference: number_option(options, "barbreakpreference", 1)
      line_breaking: option(options, "linebreaking") or "greedy"
      -- Lyric width: horizontal scaling (condensation below 1, dilation
      -- above) of the lyric glyphs, and letter spacing. The engine clamps
      -- them to 0.9-1.1 and ±0.02, and emits no SVG attribute at the
      -- defaults. See its docs/agents/lyric-width.md.
      lyricWidthScale: lyric_width_scale
      lyricLetterSpacing: lyric_letter_spacing
      -- Échelle de départ de la recherche targetlines pour sa première cible
      -- (la sonde la connaît déjà), nil = recherche normale.
      targetlines_start_scale: number_option(options, "targetlinesscale", nil)
      -- Annotation above the drop cap: font-size factor (default 1).
      annotationScale: annotation_scale
      -- Image drop cap: drawn scale and offsets, resolved once here (the
      -- engine keeps the layout box and only moves the drawn image).
      dropCapImageScale: scale_option options
      dropCapImageX: offset_option options, "initialxoffset"
      dropCapImageY: offset_option options, "initialyoffset"
   }
   -- Implicit rubrics ("Ps.", "T. P.", "ij."...): the engine colours them
   -- like <c> by default, so only an explicit value is forwarded.
   rubric_italics = boolean_option options, "rubricitalics"
   render_options.rubric_italics = rubric_italics if rubric_italics != nil
   -- Above-staff annotations (<alt>): size as a multiple of the lyric size.
   rubric_alt_scale = number_option options, "rubricaltscale", nil
   render_options.rubric_alt_scale = rubric_alt_scale if rubric_alt_scale != nil
   greedy_stretch = boolean_option options, "greedystretchlimit"
   render_options.greedy_stretch_limit = greedy_stretch if greedy_stretch != nil
   -- Justification between syllables: off in the engine, so an explicit true
   -- only.
   between_syllables = justify_between_syllables options
   render_options.justify_between_syllables = between_syllables if between_syllables != nil
   -- Césure intra-syllabe: off in the engine, so an explicit value only.
   hyphenate_within = boolean_option options, "hyphenatewithinsyllables"
   render_options.hyphenate_within_syllables = hyphenate_within if hyphenate_within != nil
   -- The engine's default is already black lines with rubric accents; only
   -- forward an explicit non-black colour so the red accents survive.
   if color and color != "" and color != "#000" and color != "#000000"
      render_options.staff_line_color = color
   -- The annotation (mode number, "Intr.") keeps the engine default (black)
   -- unless a colour is given; it then overrides the staff line colour.
   annotation_color = option options, "annotationcolor"
   if annotation_color and annotation_color != ""
      render_options.annotation_color = annotation_color
   initial = option options, "initial"
   source = force_initial source, initial
   image = option options, "initialimage"
   if image and image != ""
      render_options.dropCapImage = image
      render_options.dropCapImageHeight = number_option options, "initialheight", nil
      render_options.dropCapMargin = number_option options, "initialmargin", nil
   width_svg = width * SVG_PER_PT
   -- The margin is taken from the engraving width, not added to it: the
   -- padded slice is exactly `width_svg` wide, so the image box stays at
   -- `width` points.
   engrave_svg = math.max 1, width_svg - SVG_RIGHT_MARGIN
   pad = width_svg - engrave_svg
   source, render_options, engrave_svg, pad, image

-- The SVG and its lines for the targetlines search: the engine scales the
-- lyrics only, within the bounds, to reach the preferred system count (below
-- 1 condenses, above 1 expands). "-1" asks for one system fewer than the
-- natural rendering, kept only when reached.
engrave_targets = (source, engrave_svg, render_options, options) ->
   svg, lines, err = nil, nil, nil
   target = tostring(option(options, "targetlines") or "")
   lo = number_option options, "targetlinesminscale", TARGETLINES_MIN_SCALE
   hi = number_option options, "targetlinesmaxscale", TARGETLINES_MAX_SCALE
   base_scale = tonumber(render_options.lyricWidthScale) or 1
   -- The search starts from the nominal rendering when the base scale is in
   -- its bounds and in the context's (0.9-1.1); elsewhere it is clamped and
   -- its fallback could differ from the nominal rendering.
   base_in_bounds = base_scale >= lo and base_scale <= hi and
      base_scale >= 0.9 and base_scale <= 1.1
   targets = {}
   if target == "-1"
      -- One system fewer than the natural count: the count is needed first.
      svg, lines, err = gabc_engine.render source, engrave_svg, render_options
      if svg
         count = #(lines or {})
         targets[1] = count - 1 if count > 1
   elseif target != ""
      for n in target\gmatch "%d+"
         targets[#targets + 1] = tonumber n
   -- A numeric target needs no nominal render first: the search does it.
   if not svg and (#targets == 0 or not base_in_bounds)
      svg, lines, err = gabc_engine.render source, engrave_svg, render_options
   if #targets > 0
      render_options.targetlines = targets
      render_options.targetlines_min_scale = lo
      render_options.targetlines_max_scale = hi
      t_svg, t_lines, t_err = gabc_engine.render source, engrave_svg, render_options
      render_options.targetlines = nil
      -- On a miss the engine returns the base rendering: it is exactly the
      -- nominal one when the base scale was in bounds, else engrave it again.
      if t_svg and (gabc_engine.targetlines_achieved or base_in_bounds)
         svg, lines, err = t_svg, t_lines, t_err
      else
         svg, lines, err = gabc_engine.render source, engrave_svg, render_options
   svg, lines, err

-- Systems of the engraved SVG and their metadata: bounds, ending bars, word
-- ends, and the drop cap span (systems occupied, systems merged in the first
-- slice).
engrave_geometry = (svg, lines, source, options, dropcap_svg) ->
   _, height = gabc_engine.parse_size svg
   bounds = gabc_engine.system_bounds lines, height
   -- Bar ending each system, in the same order as bounds; kept for the page
   -- break preference and stored in the cache manifest.
   bars = gabc_bars.ending_bars svg
   -- Whether the last syllable of each system ends a word, in the same order
   -- as bounds: the host may turn the page only there (the next system
   -- starts a new word). Stored in the cache manifest like the bars.
   words = gabc_util.ending_words svg
   -- The drop cap spans the first systems: keep them in one slice. The count
   -- is the drawn geometry (image scale and offsets included) against the
   -- real system bounds, not the declared line count: an image extending into
   -- a fourth system while `initial` says 3 is cut at the page boundary
   -- otherwise. Without a drawn image, the declared lines of the text initial.
   extent = gabc_util.dropcap_extent svg, dropcap_svg
   lettrine_systems = gabc_util.dropcap_systemes bounds, extent, (drop_cap_lines options, source)
   merge = math.min lettrine_systems, #bounds
   bounds, bars, words, lettrine_systems, merge

-- One system slice, right padding added; the first slice merges the systems
-- the drop cap spans. Returns the last system it holds and the slice.
cut_system = (svg, bounds, index, merge, pad) ->
   last = index == 1 and merge or index
   slice = pad_svg_right(
      gabc_engine.svg_for_page(svg, bounds[index][1], bounds[last][2]), pad)
   last, slice

-- The first slice's special layout. For renderer=sile, the svg package
-- ignores <image>: remove it and record where it goes, in points from the
-- slice's top-left corner (the slice is inserted `width` points wide);
-- otherwise keep the drop cap's left overflow in the viewBox.
place_first_slice = (slice, renderer, width, left_overflow, dropcap_svg) ->
   image_page = nil
   if renderer == "sile"
      image_svg = nil
      slice, image_svg = extract_dropcap_image slice, dropcap_svg
      head = slice\match "<svg[^>]*>"
      view_width = head and tonumber(head\match 'width="([%d%.]+)"')
      view_height = head and tonumber(head\match 'height="([%d%.]+)"')
      if image_svg and view_width and view_width > 0 and view_height
         scale = width / view_width
         image_page = {
            x: image_svg.x * scale
            y: image_svg.y * scale
            width: image_svg.width * scale
            height: image_svg.height * scale
            system_height: view_height * scale
         }
   else
      -- insert_system draws that slice offset so the system itself does not
      -- move.
      slice = pad_svg_left slice, left_overflow
   slice, image_page

-- Measure, engrave, and cut the score into one SVG slice per system.
engrave = (source, width, options, base_dir, dimensions, renderer) ->
   source, render_options, engrave_svg, pad, image = prepare_engine(
      source, width, options, base_dir, dimensions)
   svg, lines, err = engrave_targets source, engrave_svg, render_options, options
   -- The scale the engine actually applied (after its bounds), for the PDF
   -- rewrite and the cache: targetlines may have changed it.
   lyric_scale_used = gabc_engine.lyric_width_scale
   -- Drawn drop cap of the last layout ({x, y, width, height}, nil without an
   -- image) and its left overflow, reported by the engine.
   left_overflow = gabc_engine.left_overflow
   dropcap_svg = gabc_engine.dropcap_geometry
   if not svg
      return nil, err
   -- The svg package inserts the slice at the requested width: the slice is
   -- not padded left for it (the drop cap image is drawn separately, see
   -- place_first_slice), so the system keeps the frame's left edge.
   if renderer == "sile"
      left_overflow = 0
   bounds, bars, words, lettrine_systems, merge = engrave_geometry(
      svg, lines, source, options, dropcap_svg)
   slices = {}
   slice_bars = {}
   slice_words = {}
   image_page = nil
   index = 1
   while index <= #bounds
      last, slice = cut_system svg, bounds, index, merge, pad
      if index == 1
         slice, image_page = place_first_slice slice, renderer, width,
            left_overflow, dropcap_svg
      slices[#slices + 1] = slice
      slice_bars[#slice_bars + 1] = bars[last] or ""
      -- Word end of the slice: that of its last system (a drop cap slice
      -- merges several systems). Unknown data counts as a mid-word cut, the
      -- conservative side for a page turn.
      slice_words[#slice_words + 1] = words[last] == true
      index = last + 1
   slices, left_overflow, image_page, slice_bars, slice_words, lyric_scale_used, lettrine_systems, merge

-- Survey the reachable system counts without inserting anything: the engine
-- condenses/expands only the lyrics within the bounds and reports, per count,
-- the scale closest to 1 (and the SVG size). With surveybarvariants > 0 it
-- also reports extra scales per count, chosen for their end-of-line bars, and
-- samples a regular scale grid. The host reads the series from
-- SILE.scratch.gabc.series. Returns the series and the layout count, or nil
-- and the engine error.
survey_gabc = (source, width, options, base_dir, dimensions) ->
   source, render_options, engrave_svg = prepare_engine source, width, options, base_dir, dimensions
   render_options.targetlines_survey = true
   render_options.survey_max_passes = number_option options, "surveymaxpasses", SURVEY_MAX_PASSES
   render_options.targetlines_min_scale, render_options.targetlines_max_scale = targetlines_bounds_options options
   variants, samples = survey_variant_options options
   render_options.survey_bar_variants = variants
   render_options.survey_samples = samples
   -- A good break is a system end after a bar worth a page break, at a word
   -- end: the bar classes belong to this host, not to the engine.
   render_options.survey_breaks = (svg, lines) ->
      gabc_bars.good_breaks (gabc_bars.ending_bars svg), (gabc_util.ending_words svg)
   series, passes = gabc_engine.line_counts source, engrave_svg, render_options
   series, passes

-- One Ghostscript rewrite of a PDF into the flavour libtexpdf can embed.
-- `compress` false keeps the content streams plain, for condense_lyrics.
ghostscript_pdf = (input, output, compress) ->
   command = "gs -q -dNOPAUSE -dBATCH -sDEVICE=pdfwrite -dCompatibilityLevel=" ..
      PDF_COMPATIBILITY
   unless compress
      command = command .. " -dCompressStreams=false -dCompressPages=false"
   command = command .. " -sOutputFile=" .. shell_quote(output) .. " " ..
      shell_quote(input)
   run command

-- Convert one stored SVG slice to a PDF 1.4 file: rsvg-convert renders it
-- (text, <use>, transforms, colours) and Ghostscript rewrites its PDF in a
-- flavour libtexpdf can embed (measured: cairo's PDF 1.7 is rejected by
-- libtexpdf's imagebbox, PDF 1.4 is accepted). 1.4 keeps transparency, so an
-- image with alpha stays a small image + SMask instead of flattening the
-- whole page. With a lyric scale, the first Ghostscript pass keeps the
-- streams plain so condense_lyrics can rewrite the text matrices in place; a
-- second one compresses the result.
convert_pdf = (svg_path, pdf_path, lyric) ->
   raw_pdf = temporary_path (pdf_path\gsub "%.pdf$", ".rsvg.pdf")
   pdf_temporary = temporary_path pdf_path
   condense = lyric and lyric.scale and lyric.scale != 1
   intermediate = condense and temporary_path(pdf_path\gsub "%.pdf$", ".gs.pdf") or pdf_temporary
   cleanup = ->
      os.remove raw_pdf
      os.remove intermediate if condense
      os.remove pdf_temporary
   ok, status = have_rsvg!
   if not ok
      SU.error "gabc: rsvg-convert not found; run SILE inside `nix-shell -p librsvg` " ..
         "or install librsvg"
   command = "rsvg-convert -f pdf -o " .. shell_quote(raw_pdf) .. " " .. shell_quote(svg_path)
   ok, status = run command
   if not ok
      cleanup!
      SU.error "gabc: rsvg-convert failed (" .. tostring(status) .. ") for " .. svg_path
   ok, status = ghostscript_pdf raw_pdf, intermediate, not condense
   os.remove raw_pdf
   if not ok
      cleanup!
      SU.error "gabc: Ghostscript failed (" .. tostring(status) .. ") for " .. svg_path
   if condense
      handle = io.open intermediate, "rb"
      data = handle and handle\read "*a"
      handle\close! if handle
      unless data
         cleanup!
         SU.error "gabc: cannot read " .. intermediate
      rewritten = gabc_pdf.condense_lyrics data, lyric.scale, lyric.sentinel
      handle = io.open intermediate, "wb"
      unless handle
         cleanup!
         SU.error "gabc: cannot write " .. intermediate
      handle\write rewritten
      handle\close!
      ok, status = ghostscript_pdf intermediate, pdf_temporary, true
      os.remove intermediate
      if not ok
         os.remove pdf_temporary
         SU.error "gabc: Ghostscript failed (" .. tostring(status) .. ") for " .. svg_path
   unless os.rename pdf_temporary, pdf_path
      os.remove pdf_temporary
      SU.error "gabc: cannot rename " .. pdf_temporary .. " to " .. pdf_path
   pdf_path

system_pdf = (svg, svg_path, pdf_path, renderer, lyric) ->
   -- Both files are cache entries other profiles read while engraving: write
   -- them under unique temporary names and rename once complete, so a reader
   -- never embeds a truncated SVG or PDF (see gabc_util.atomic_write).
   assert atomic_write svg_path, svg
   if renderer == "sile" or renderer == "direct"
      return svg_path
   convert_pdf svg_path, pdf_path, lyric

-- Glue and penalty after a system. The page builder rates a break by
-- (leftover / stretch)^3 and accepts it only below its inf_bad cap. A system
-- is far taller than a text line, so a paragraph skip's 1pt leaves every
-- break "deplorable" and it piles systems up until the frame overflows
-- (measured: four systems = 1067.5pt in a 1012pt frame). Stretching by the
-- whole frame keeps every break that fits under the cap, whatever the system
-- height; the glue must not justify the systems apart, so its adjustment is
-- dropped.
push_system_break = ->
   stretch = SILE.typesetter.frame\getTargetLength!\tonumber! or 0
   break_glue = SILE.types.node.vglue "0pt plus #{stretch}pt"
   break_glue.adjustGlue = -> nil
   SILE.typesetter\pushVglue break_glue
   SILE.call "penalty", { penalty: 0 }

insert_system = (path, width, renderer, left, dropcap, word_end, lyric_scale, initialprint) ->
   SILE.typesetter\leaveHmode!
   left = left or 0
   direct_done = false
   if renderer == "direct"
      -- left: the slice was widened on the left for a drop cap overflowing
      -- into the margin; the direct renderer shifts its drawing by it but
      -- keeps occupying width only.
      direct_done = gabc_direct.insert_system path, width, lyric_scale, left,
         initialprint
      unless direct_done
         -- The SVG is outside the direct subset: convert it exactly like the
         -- default renderer (lyric condensation included) and embed the PDF.
         fallback = (path\gsub "%.svg$", "") .. ".fallback.pdf"
         unless file_exists fallback
            lyric = nil
            if lyric_scale and lyric_scale != 1
               handle = io.open path, "rb"
               svg_text = handle and handle\read "*a"
               handle\close! if handle
               if svg_text
                  lyric = { scale: lyric_scale, sentinel: gabc_pdf.sentinel_for svg_text }
            convert_pdf path, fallback, lyric
         path = fallback
   if renderer == "sile"
      -- Scale the slice to the frame width, like the default renderer does
      -- through \img (its natural width is in SVG user units, 4/3 of a pt).
      SILE.call "svg", { src: path, width: string.format("%.4fpt", width) }
      if dropcap
         -- The svg package ignored <image>, so the drop cap was removed from
         -- the slice: draw it with SILE's image outputter from a zero-width
         -- box placed after the system. Negative x is the margin overflow.
         SILE.typesetter\pushHbox {
            width: 0
            height: 0
            depth: 0
            outputYourself: (_, typesetter, _) ->
               cursor_x = SU.cast "number", typesetter.frame.state.cursorX
               cursor_y = SU.cast "number", typesetter.frame.state.cursorY
               SILE.outputter\drawImage(dropcap.path,
                  cursor_x - width + dropcap.x,
                  cursor_y - dropcap.system_height + dropcap.y,
                  dropcap.width, dropcap.height, 1)
         }
   elseif not direct_done and left <= 0
      SILE.call "img", { src: path, width: string.format("%.4fpt", width) }
   elseif not direct_done
      -- The slice was widened on the left for the drop cap: draw it at its
      -- natural size shifted left, while claiming only `width` so the system
      -- keeps its place in the frame.
      full_width = width + left
      box_width, box_height = SILE.outputter\getImageSize path, 1
      height = box_height * full_width / box_width
      SILE.typesetter\pushHbox {
         width: width
         height: height
         depth: 0
         value: path
         outputYourself: (node, typesetter, _) ->
            SILE.outputter\drawImage(node.value,
               typesetter.frame.state.cursorX - left,
               typesetter.frame.state.cursorY - node.height,
               full_width, node.height, 1)
            typesetter.frame\advanceWritingDirection node.width
      }
   SILE.typesetter\leaveHmode!
   -- Tag the system box with the word-end information read from the SVG: the
   -- host decides a page turn there without parsing the cache. The last
   -- syllable's trailing hyphen is the engine's own continuation mark.
   queue = SILE.typesetter.state.outputQueue
   for i = #queue, 1, -1
      node = queue[i]
      if node.is_vbox
         node.gabc_word_end = word_end == true
         break
   push_system_break!

-- One placeholder system for a score the async pool is engraving: it keeps
-- the page flow going without waiting, and the next pass replaces it with the
-- cached systems.
insert_provisional = (width, height) ->
   SILE.typesetter\leaveHmode!
   box = SILE.types.node.vbox {
      width: SILE.types.length width
      height: SILE.types.length height
      depth: SILE.types.length 0
   }
   SILE.typesetter\pushVbox box
   push_system_break!

-- ---------------------------------------------------------------------------
-- Asynchronous engraving pool
-- ---------------------------------------------------------------------------
-- With gabc.async, a cache miss is queued for a pool of SILE workers and a
-- provisional box is typeset instead of waiting: one pass fills the cache in
-- parallel and the next pass (async or not) reads it. GABC_ASYNC=1 enables it
-- from the environment (a document Makefile), gabc.jobs sets the worker count.
-- The workers run this same package in a small document (async-worker.sil) and
-- call the same render_gabc synchronously, with the main process's width,
-- dimensions, options and fonts, so text measurement is identical.

async_state = nil
pool_sequence = 0
cpu_count_cache = nil

async_enabled = (options) ->
   value = boolean_option options, "async"
   return value if value != nil
   os.getenv("GABC_ASYNC") == "1"

cpu_count = ->
   unless cpu_count_cache
      handle = io.popen "nproc 2>/dev/null"
      value = handle and tonumber handle\read "*l"
      if handle
         handle\close!
      cpu_count_cache = math.max 1, math.floor value or 1
   cpu_count_cache

jobs_count = (options) ->
   value = number_option options, "jobs", nil
   return math.max 1, math.floor value if value
   cpu_count!

-- Bounds sets the async prewarm also surveys and engraves (asyncvariants):
-- exactly the renders the synchronous host will ask for afterwards.
async_variants = (options) ->
   gabc_async.parse_variants option options, "asyncvariants"

-- The block options plus every gabc setting the block did not override, so
-- the worker's option() fallbacks see the same document state.
snapshot_options = (options) ->
   copy = {}
   for name, value in pairs options
      copy[name] = value
   for name in *setting_names
      if copy[name] == nil
         value = SILE.settings\get "gabc." .. name
         copy[name] = value if value != nil
   copy.async = false
   copy

-- Lyric length of a GABC source: the header and the note groups (which hold
-- the neumes) are dropped, so only the syllables and their punctuation
-- remain. Counting the whole source would be dominated by the neume code.
lyric_length = (source) ->
   _, body = split_header source
   text = body\gsub("%b()", "")\gsub("%b[]", "")\gsub("%b<>", "")
   text = text\gsub "%s+", ""
   -- Count UTF-8 characters: the byte length would count accented lyrics twice.
   #(text\gsub "[\128-\191]", "")

-- Rough height of a score still being engraved: the lyric size the engine
-- uses is the text size times textscale, a lyric character is about half an
-- em wide, and a system is about six text lines tall (staff, lyrics, spacing,
-- annotations; calibrated on the examples, mean estimated/real ~1). Only a
-- placeholder for the async pass: the next pass is exact.
estimate_height = (source, width, options) ->
   text = (fontsize_pt(options) or 12) * number_option(options, "textscale", 1)
   per_system = math.max 1, width / math.max(1, text / 2)
   systems = math.max 1, math.ceil(lyric_length(source) / per_system)
   systems * text * 6

main_pid = ->
   handle = io.popen "sh -c 'echo $PPID'"
   value = handle and tonumber handle\read "*l"
   if handle
      handle\close!
   value

start_pool = (options, directory) ->
   return async_state if async_state
   pid = main_pid!
   pool_sequence += 1
   -- The pid keeps two compilations sharing a cache directory apart.
   run_directory = directory .. "/async-" .. tostring(pid or 0) .. "-" ..
      os.time! .. "-" .. pool_sequence
   gabc_async.ensure_directory run_directory
   jobs = jobs_count options
   async_state = {
      directory: run_directory
      keys: {}
      sent: 0
      jobs: jobs
   }
   if pid
      assert atomic_write run_directory .. "/main.pid", tostring pid
   executable = (arg and arg[0]) or "sile"
   worker_document = root .. "/packages/gabc/async-worker.sil"
   unless file_exists worker_document
      SU.error "gabc: async worker document not found: " .. worker_document
   for id = 1, jobs
      command = table.concat {
         "GABC_TASK_DIR=" .. shell_quote(run_directory)
         "GABC_WORKER_ID=" .. tostring id
         "GABC_ASYNC=0"
         shell_quote(executable)
         "-o " .. shell_quote(run_directory .. "/worker-" .. id .. ".pdf")
         shell_quote(worker_document)
         "> " .. shell_quote(run_directory .. "/worker-" .. id .. ".log") .. " 2>&1 &"
         "echo $! > " .. shell_quote(run_directory .. "/worker-" .. id .. ".pid")
      }, " "
      ok, status = run command
      unless ok
         SU.error "gabc: cannot start async worker: " .. tostring status
   async_state

queue_task = (options, directory, task) ->
   state = start_pool options, directory
   -- One task per key per pass: a repeated piece is already being engraved.
   unless state.keys[task.key]
      if gabc_async.enqueue state.directory, task
         state.keys[task.key] = true
         state.sent += 1
   true

-- Called from the SILE finish hook: wait for the queue, reap the workers,
-- log, clean up, then report a worker error (after the cleanup).
finish_async = ->
   return unless async_state
   state = async_state
   async_state = nil
   wait_started = os.time!
   ok, message = gabc_async.wait_for state.directory, state.keys, nil, (done, total) ->
      SU.warn "gabc: async pool: " .. done .. "/" .. total .. " pieces settled"
   waited = os.time! - wait_started
   stop_started = os.time!
   gabc_async.stop_workers state.directory
   stopped = os.time! - stop_started
   SU.warn "gabc: async pool: " .. state.sent .. " pieces, " ..
      state.jobs .. " workers, " .. waited .. "s wait, " .. stopped .. "s stop"
   os.execute "rm -rf " .. shell_quote(state.directory)
   SU.error message unless ok

-- Resolved inputs of one render: normalised options and source, width,
-- dimensions, renderer, cache directory and whether it has a manifest.
prepare_input = (source, options, dimensions_override, width_override) ->
   options = normalize_options options
   -- Per-render results: never let the host read the previous piece's span
   -- (provisional async box, cache entry without the fields).
   SILE.scratch.gabc = SILE.scratch.gabc or {}
   SILE.scratch.gabc.lettrine_systemes = nil
   SILE.scratch.gabc.lettrine_fusion = nil
   if not source or source\match "^%s*$"
      SU.error "gabc: empty GABC source"
   source = source\gsub("\r\n", "\n")\gsub("\r", "\n")
   if not source\match "\n$"
      source = source .. "\n"
   width = width_override or width_pt options
   dimensions = dimensions_override or dimension_options options
   renderer = option(options, "renderer") or "auto"
   directory = cache_directory options
   use_manifest = directory != nil
   if not directory
      directory = "tmp-gabc"
   ensure_directory directory
   source, options, width, dimensions, renderer, directory, use_manifest

-- System cache key of one render: everything the engraved slices depend on
-- (code digest, source, resolved options, image content, font).
cache_key = (options, source, width, dimensions, base_dir) ->
   font_family = sile_font(option(options, "textfont")).family
   renderer = option(options, "renderer") or "auto"
   -- renderer=direct reuses the default renderer's cache: it draws the same
   -- SVG slices, only the conversion differs (see render_gabc).
   renderer = "auto" if renderer == "direct"
   parts = {
      VERSION
      engine_digest.digest(root)
      source
      string.format("%.6f", width)
      tostring(number_option(options, "notescale", 1))
      tostring(number_option(options, "textscale", 1))
      tostring(number_option(options, "lyricwidthscale", 1))
      tostring(number_option(options, "lyricletterspacing", 0))
      tostring(number_option(options, "annotationscale", 1))
      tostring(option(options, "targetlines") or "")
      tostring(number_option(options, "targetlinesminscale", TARGETLINES_MIN_SCALE))
      tostring(number_option(options, "targetlinesmaxscale", TARGETLINES_MAX_SCALE))
      tostring(number_option(options, "targetlinesscale", nil))
      tostring(boolean_option(options, "survey") == true)
      tostring(number_option(options, "surveymaxpasses", SURVEY_MAX_PASSES))
      tostring(fontsize_pt(options) or "engine")
      tostring(option(options, "stafflinecolor"))
      tostring(option(options, "annotationcolor"))
      tostring(option(options, "initial"))
      tostring(option(options, "initialmargin"))
      tostring(option(options, "initialheight"))
      tostring(option(options, "initialthreshold"))
      tostring(option(options, "initialopening"))
      tostring(option(options, "initialscale"))
      tostring(option(options, "initialxoffset"))
      tostring(option(options, "initialyoffset"))
      image_cache_key(options, base_dir)
      font_family
      renderer
      tostring(orthography_1962(options))
      tostring(number_option(options, "barbreakpreference", 1))
      tostring(option(options, "linebreaking") or "greedy")
      tostring(boolean_option(options, "greedystretchlimit") != false)
      -- Two boolean render options: normalised defaults keep old keys stable
      -- only per value, so a stale SVG is never reused across a flip.
      tostring(boolean_option(options, "rubricitalics") != false)
      tostring(number_option(options, "rubricaltscale", 1))
      tostring(justify_between_syllables(options) == true)
      tostring(boolean_option(options, "hyphenatewithinsyllables") == true)
      dimensions_key(dimensions)
      tostring(SVG_RIGHT_MARGIN)
      PDF_COMPATIBILITY
   }
   -- Survey bar variants change the series themselves, not just its
   -- presentation: they enter the key only for a survey that asks for them,
   -- so the default survey key and every engraving key stay exactly what they
   -- were (an ordinary engraving ignores the option).
   variants, samples = survey_variant_options options
   if boolean_option(options, "survey") == true and variants > 0
      parts[#parts + 1] = tostring variants
      parts[#parts + 1] = tostring samples
   key = gabc_sha1 table.concat parts, "\0"
   key

-- Fields of a manifest file, or nil when it is absent. A manifest may
-- disappear between the check and the open (cache cleanup, concurrent
-- writer): treat it as a miss, never a fatal error.
manifest_fields = (manifest) ->
   return nil unless manifest and file_exists manifest
   handle = io.open manifest, "r"
   content = handle and handle\read "*a" or ""
   handle\close! if handle
   fields = {}
   for field in content\gmatch "%S+"
      fields[#fields + 1] = field
   fields

-- Stored system paths listed by a manifest, or nil when one is missing: a
-- partial cache counts as a miss.
manifest_systems = (count, directory, key, extension) ->
   systems = {}
   for index = 1, count
      path = directory .. "/" .. key .. "-" .. index .. extension
      return nil unless file_exists path
      systems[index] = path
   systems

-- Metadata after the system list, in writing order: left offset image page,
-- bar names, applied lyric scale, targetlines result, word-end flags, drop
-- cap span. `cursor` is the position of the left offset field.
manifest_metadata = (fields, cursor, count) ->
   metadata = { image_pages: {}, bars: {}, words: {} }
   next_field = ->
      cursor += 1
      fields[cursor]
   -- The third field is the image height when a drop cap image was drawn,
   -- a bar name otherwise.
   image_height = tonumber fields[cursor + 1]
   if image_height
      cursor += 1
      metadata.image_pages[1] = {
         system_height: image_height
         x: tonumber(next_field!) or 0
         y: tonumber(next_field!) or 0
         width: tonumber(next_field!) or 0
         height: tonumber(next_field!) or 0
      }
   for index = 1, count
      name = next_field!
      metadata.bars[index] = name if name and name != "-"
   metadata.lyric_scale = tonumber next_field!
   metadata.targetlines_achieved = tonumber(next_field!) == 1
   for index = 1, count
      flag = next_field!
      metadata.words[index] = flag == "1" if flag
   metadata.lettrine_systems = tonumber next_field!
   metadata.lettrine_merge = tonumber next_field!
   metadata

-- Defaults of a miss.
empty_manifest = ->
   {
      systems: {}
      left_offsets: {}
      image_pages: {}
      bars: {}
      words: {}
      lyric_scale: nil
      targetlines_achieved: false
      lettrine_systems: nil
      lettrine_merge: nil
   }

-- Cache-hit manifest read: the stored systems and their metadata, with the
-- defaults of a miss. `manifest` is nil when the cache is off.
read_manifest = (manifest, directory, key, extension) ->
   -- Cache hit: the manifest stores the number of systems, the left
   -- overflow (points) of the first one, and for renderer=sile the geometry
   -- of the drop cap image drawn outside the SVG (system height, then x, y,
   -- width, height, all in points from the slice's top-left corner). One bar
   -- name per system follows, then the lyric scale the engine applied, the
   -- targetlines result, one word-end flag per system, and the systems
   -- occupied by the drop cap and merged in its first slice. Fields are read
   -- in writing order through a cursor.
   fields = manifest_fields manifest
   return empty_manifest! unless fields
   count = tonumber fields[1]
   left = tonumber(fields[2]) or 0
   systems = count and count > 0 and manifest_systems(count, directory, key, extension)
   return empty_manifest! unless systems
   metadata = manifest_metadata fields, 2, count
   {
      :systems
      left_offsets: { left }
      image_pages: metadata.image_pages
      bars: metadata.bars
      words: metadata.words
      lyric_scale: metadata.lyric_scale
      targetlines_achieved: metadata.targetlines_achieved
      lettrine_systems: metadata.lettrine_systems
      lettrine_merge: metadata.lettrine_merge
   }

-- Per-slice SVG rewrite before it is stored: strip exsurge's style template
-- from the CSS family, redraw the versicle signs, mark the lyrics when the
-- PDF rewrite is needed. Returns the slice and the lyric descriptor.
rewrite_slice = (slice, renderer, lyric_scale, text_family) ->
   -- Strip exsurge's "{}" style template from the CSS family names.
   slice = slice\gsub 'font%-family="([^"]*)"', (value) ->
      'font-family="' .. value\gsub("{}", "") .. '"'
   -- ℣/℟ are drawn with exsurge's own font, which we do not ship.
   if slice\find "Exsurge Characters", 1, true
      slice = gabc_util.rewrite_special_chars slice, special_char_family text_family
   lyric = nil
   if lyric_scale != 1 and renderer != "sile"
      sentinel = nil
      slice, sentinel = gabc_pdf.mark_lyrics slice
      lyric = { scale: lyric_scale, sentinel: sentinel }
   slice, lyric

-- Survey: report every reachable system count in the bounds instead of
-- inserting systems. The series is cached by key in "<key>.series" (the key
-- and the file header both carry the bounds and budget); the async pool is
-- bypassed because the host wants the answer now. With bar variants, the key
-- also carries their count and the sample size, and the cache lines keep the
-- good-break count and the extra flag.
render_survey = (render) ->
   lo, hi = targetlines_bounds_options render.options
   budget = number_option render.options, "surveymaxpasses", SURVEY_MAX_PASSES
   variants, samples = survey_variant_options render.options
   with_breaks = variants > 0
   series_path = render.use_manifest and (render.directory .. "/" .. render.key .. ".series") or nil
   series, passes = nil, nil
   if series_path and file_exists series_path
      series, passes = read_series series_path, lo, hi, budget, with_breaks
   unless series
      series, passes = survey_gabc(render.source, render.width, render.options,
         render.base_dir, render.dimensions)
      unless series
         SU.error "gabc: survey failed: " .. tostring passes
      if series_path
         write_series series_path, series, passes, lo, hi, budget, with_breaks
   SILE.scratch.gabc = SILE.scratch.gabc or {}
   SILE.scratch.gabc.series = series
   SILE.scratch.gabc.series_bounds = { lo, hi }
   SILE.scratch.gabc.series_passes = passes

-- Queue this piece for a worker when nothing is cached and the pool is on:
-- the document continues with a provisional box instead of waiting.
queue_render = (render) ->
   queue_task render.options, render.directory, {
      key: render.key
      source: render.source
      options: snapshot_options(render.options)
      -- Bounds sets whose survey series and system counts the worker also
      -- warms, with the same options as the synchronous host.
      variants: async_variants(render.options)
      width: render.width
      dimensions: render.dimensions
      base_dir: render.base_dir
      font: {
         family: SILE.settings\get "font.family"
         size: tostring SILE.settings\get "font.size"
         weight: SILE.settings\get "font.weight"
         style: SILE.settings\get "font.style"
      }
   }

-- Manifest read and write paths. renderer=direct draws the same slices: it
-- reads the default renderer's manifest (so an existing cache is reused) but
-- writes its own, never touching the default one.
resolve_manifest = (render) ->
   manifest = render.use_manifest and (render.directory .. "/" .. render.key .. ".manifest") or nil
   manifest_target = manifest
   if manifest and render.renderer == "direct"
      manifest_target = render.directory .. "/" .. render.key .. ".direct.manifest"
      manifest = manifest_target if file_exists manifest_target
   render.manifest, render.manifest_target = manifest, manifest_target

-- Systems and metadata of the cached render, when the manifest and its
-- slices are there.
load_render_cache = (render) ->
   cached = read_manifest render.manifest, render.directory, render.key, render.extension
   render.systems = cached.systems
   render.left_offsets = cached.left_offsets
   render.image_pages = cached.image_pages
   render.bars = cached.bars
   render.words = cached.words
   render.lyric_scale_used = cached.lyric_scale
   render.targetlines_achieved = cached.targetlines_achieved
   render.lettrine_systems = cached.lettrine_systems
   render.lettrine_merge = cached.lettrine_merge

-- Engrave the piece (no cache entry) and write its systems, recording what
-- the manifest lists and the insertion uses.
engrave_render = (render) ->
   slices, left_overflow, image_page, slice_bars, slice_words, lyric_scale_used, lettrine_systems, lettrine_merge = engrave(
      render.source, render.width, render.options, render.base_dir, render.dimensions, render.renderer)
   if not slices
      SU.error tostring(left_overflow)
   render.bars = slice_bars or {}
   render.words = slice_words or {}
   render.lettrine_systems = lettrine_systems
   render.lettrine_merge = lettrine_merge
   render.left = (left_overflow or 0) / SVG_PER_PT
   render.targetlines_achieved = gabc_engine.targetlines_achieved
   render.lyric_scale_used = lyric_scale_used
   text_family = render.font_family\gsub "{}", ""
   -- The engine scales the lyrics with textLength, which librsvg ignores:
   -- mark them here and scale the text of the PDF instead. The engine
   -- already clamped the value to its bounds (0.9-1.1 by default), so the
   -- rewrite uses the scale it reports; letter spacing alone needs nothing
   -- (librsvg honours it).
   lyric_scale = lyric_scale_used or number_option(render.options, "lyricwidthscale", 1)
   for index, slice in ipairs slices
      slice, lyric = rewrite_slice slice, render.renderer, lyric_scale, text_family
      slice_base = render.directory .. "/" .. render.key .. "-" .. index
      render.systems[index] = system_pdf(slice, slice_base .. ".svg",
         slice_base .. render.extension, render.renderer, lyric)
      render.left_offsets[index] = index == 1 and render.left or 0
   render.image_pages[1] = image_page

-- The manifest of an engraved render: its systems and their metadata.
write_render_manifest = (render) ->
   return unless render.manifest
   values = { tostring(#render.systems), string.format("%.6f", render.left) }
   image_page = render.image_pages[1]
   if image_page
      for _, name in ipairs { "system_height", "x", "y", "width", "height" }
         values[#values + 1] = string.format "%.6f", image_page[name]
   for index = 1, #render.systems
      name = render.bars[index]
      values[#values + 1] = (name and name != "") and name or "-"
   -- Applied lyric scale and targetlines result, for cache hits.
   values[#values + 1] = string.format "%.6f", render.lyric_scale_used or 1
   values[#values + 1] = render.targetlines_achieved and "1" or "0"
   -- Word-end flag per system, for cache hits too.
   for index = 1, #render.systems
      values[#values + 1] = render.words[index] and "1" or "0"
   -- Drop cap span (systems occupied, systems merged in the first slice):
   -- the host keeps them across passes.
   values[#values + 1] = tostring render.lettrine_systems or "1"
   values[#values + 1] = tostring render.lettrine_merge or "1"
   -- Written last and atomically: the systems are already in place when the
   -- manifest appears, and a reader never parses a partial one.
   assert atomic_write render.manifest_target, table.concat values, " "

-- Insert every system, with the page break preference of its ending bar.
insert_render_systems = (render) ->
   -- Each system is a full-width box. Without this, the paragraph indent
   -- shifts it right of the frame's left margin and it overflows the frame.
   SILE.settings\pushState!
   SILE.settings\set "document.parindent", SILE.types.node.glue!
   page_preference = number_option render.options, "pagebreakpreference", 1
   for index, path in ipairs render.systems
      insert_system path, render.width, render.renderer, render.left_offsets[index] or 0,
         index == 1 and render.image_pages[1] or nil, render.words[index],
         render.lyric_scale_used or number_option(render.options, "lyricwidthscale", 1),
         render.dropcap_print
      -- A break after an important bar is slightly preferable. The penalty
      -- never forces a break (SILE's inf_bad is 10000).
      if index < #render.systems
         penalty = gabc_bars.page_penalty render.bars[index], page_preference
         if penalty
            SILE.typesetter\pushVpenalty { penalty: penalty }
   SILE.settings\popState!

-- Host-facing result of this render.
publish_render_scratch = (render) ->
   -- The lyric scale the engine actually applied and whether a targetlines
   -- target was reached. Graduale logs them per piece; nil scale for a cache
   -- entry written before the fields.
   SILE.scratch.gabc = SILE.scratch.gabc or {}
   SILE.scratch.gabc.lyric_width_scale = render.lyric_scale_used
   SILE.scratch.gabc.targetlines_achieved = render.targetlines_achieved
   -- Drop cap span for the host's placement models: systems occupied by the
   -- lettrine and systems merged into its first slice (equal when the whole
   -- span is one unbreakable box).
   SILE.scratch.gabc.lettrine_systemes = render.lettrine_systems
   SILE.scratch.gabc.lettrine_fusion = render.lettrine_merge
   -- System count of this render (slices, drop cap merge included): the async
   -- worker skips the survey entry the synchronous host skips (count equal to
   -- the nominal), so it must know it.
   SILE.scratch.gabc.systemes = #render.systems

-- Render one GABC block and insert every system. `base_dir` is the
-- directory of the GABC file, for relative image paths; nil for inline GABC.
-- `dimensions_override` and `width_override` let an async worker reuse the
-- main process's resolved width and engine dimensions instead of recomputing
-- them from its own settings.
render_gabc = (source, options, self, base_dir, dimensions_override, width_override) ->
   source, options, width, dimensions, renderer, directory, use_manifest = prepare_input(
      source, options, dimensions_override, width_override)
   pdf_initial_image = option options, "initialimage"
   if pdf_initial_image and pdf_initial_image != "" and renderer != "direct" and renderer != "sile"
      pdf_data = read_image_source pdf_initial_image, base_dir
      if pdf_data and pdf_data\sub(1, #PDF_SIGNATURE) == PDF_SIGNATURE
         SU.error "gabc: PDF lettrine avec initialimage nécessite renderer=direct ou renderer=sile"
         return nil
   font_family = sile_font(option(options, "textfont")).family
   key = cache_key options, source, width, dimensions, base_dir
   -- direct caches its SVG slices like sile; the default renderer caches PDFs.
   extension = (renderer == "sile" or renderer == "direct") and ".svg" or ".pdf"
   -- State of this render, filled phase by phase.
   render = {
      :source, :options, :width, :dimensions, :renderer, :directory
      :use_manifest, :base_dir, :key, :extension, :font_family
      systems: {}
      left_offsets: {}
      image_pages: {}
      bars: {}
      words: {}
   }

   if boolean_option options, "survey"
      render_survey render
      return

   self\loadPackage "image"
   if renderer == "sile"
      self\loadPackage "svg"

   -- renderer=sile draws the drop cap image with SILE's image outputter, from
   -- the PNG or PDF file: keep it next to the cached slices.
   render.dropcap_file = nil
   -- Fichier dessiné à la place de l'image de lettrine (initialprint), résolu
   -- à chaque rendu pour que le cache chaud et la relecture du manifeste
   -- suivent l'option de la pièce. Le SVG et la clé du cache n'en dépendent
   -- pas : seule la source passée à drawImage change.
   render.dropcap_print = nil
   initial_image = option options, "initialimage"
   if initial_image and initial_image != ""
      render.dropcap_print = resolve_initialprint options, base_dir
   if renderer == "sile" and initial_image and initial_image != ""
      data = read_image_source initial_image, base_dir
      if data
         extension = if data\sub(1, #PDF_SIGNATURE) == PDF_SIGNATURE then ".pdf" else ".png"
         render.dropcap_file = directory .. "/" .. key .. "-dropcap" .. extension
         assert atomic_write render.dropcap_file, data

   resolve_manifest render
   load_render_cache render

   if #render.systems == 0 and use_manifest and async_enabled(options)
      -- Do not wait: a worker engraves this piece into the cache while the
      -- document continues with a provisional box.
      queue_render render
      insert_provisional width, estimate_height(source, width, options)
      return

   if #render.systems == 0
      engrave_render render
      write_render_manifest render
   if render.image_pages[1]
      if render.dropcap_print
         render.image_pages[1].path = render.dropcap_print
      elseif render.dropcap_file
         render.image_pages[1].path = render.dropcap_file

   insert_render_systems render
   publish_render_scratch render

-- In an async worker, after the nominal render: for every bounds set of the
-- task, survey the reachable system counts and engrave each one, with exactly
-- the options the synchronous host uses for the same calls (survey=true with
-- the bounds and the budget, then targetlines=<count> with the bounds). The
-- host's cache keys are thus already present when its pass runs. The nominal
-- count is skipped, as the host skips it (already engraved). An extra survey
-- entry (chosen for its bars) is engraved at its fixed scale instead, even for
-- the nominal count: it is another layout, not another target of the search.
prewarm_variants = (task, self) ->
   sets = task.variants
   return unless sets and #sets > 0
   nominal = SILE.scratch.gabc and SILE.scratch.gabc.systemes
   -- Counts reached by an earlier bounds set are never engraved again, extra
   -- entries included. Within one set they are kept apart: the extra entries
   -- of a count do not depend on its base entry having been engraved.
   seen = {}
   for bounds in *sets
      survey = {}
      for name, value in pairs task.options
         survey[name] = value
      survey.survey = true
      survey.targetlines = ""
      survey.targetlinesminscale = bounds.min
      survey.targetlinesmaxscale = bounds.max
      survey.surveymaxpasses = bounds.passes if bounds.passes
      render_gabc task.source, survey, self, task.base_dir, task.dimensions, task.width
      series = (SILE.scratch.gabc or {}).series or {}
      reached = {}
      for entry in *series
         continue if seen[entry.lines]
         reached[entry.lines] = true
         variant = {}
         for name, value in pairs task.options
            variant[name] = value
         variant.survey = false
         if entry.extra
            -- Fixed scale: one exact engraving at the scale the survey
            -- chose. The bounds and the start scale stay those of the task.
            variant.targetlines = ""
            variant.lyricwidthscale = entry.scale
         else
            continue if nominal and entry.lines == nominal
            variant.targetlines = tostring entry.lines
            variant.targetlinesminscale = bounds.min
            variant.targetlinesmaxscale = bounds.max
            -- La sonde a déjà l'échelle de ce compte : la recherche la reprend.
            variant.targetlinesscale = entry.scale
         render_gabc task.source, variant, self, task.base_dir, task.dimensions, task.width
         -- The worker document has no use for the typeset systems; drop them
         -- between variants so a long series stays memory-bounded.
         SILE.typesetter.state.outputQueue = {}
         SILE.typesetter.state.nodes = {}
      for count in pairs reached
         seen[count] = true

-- ---------------------------------------------------------------------------
-- Commands
-- ---------------------------------------------------------------------------

content_source = (content) ->
   if not content
      return ""
   SU.ast.contentToString content

package.registerRawHandlers = (self) ->
   self\registerRawHandler "gabc", (options, content) ->
      render_gabc content[1], options, self

package.registerCommands = (self) ->
   self\registerCommand "gabc", ((options, content) ->
      render_gabc content_source(content), options, self
   ), "Engraves inline GABC chant"

   self\registerCommand "gabcfile", ((options, content) ->
      path = content_source(content)\match "^%s*(.-)%s*$"
      if not path or path == ""
         SU.error "gabcfile: missing file name"
      resolved = SILE.resolveFile path
      if not resolved
         SU.error "gabcfile: cannot find '" .. path .. "'"
      handle = io.open resolved, "rb"
      if not handle
         SU.error "gabcfile: cannot read '" .. resolved .. "'"
      source = handle\read "*a"
      handle\close!
      directory = resolved\match "^(.*)/[^/]*$"
      render_gabc source, options, self, directory
   ), "Engraves a GABC file"

   -- Internal: one async worker, spawned with GABC_TASK_DIR and
   -- GABC_WORKER_ID. It drains the task queue, engraving each task through the
   -- same render_gabc as the main process, and exits at end of queue.
   self\registerCommand "gabcworker", ((_, _) ->
      directory = os.getenv "GABC_TASK_DIR"
      id = os.getenv "GABC_WORKER_ID"
      gabc_async.worker directory, id, (task) ->
         SILE.settings\pushState!
         ok, err = pcall ->
            SILE.settings\set "font.family", task.font.family
            SILE.settings\set "font.size", task.font.size
            if task.font.weight
               SILE.settings\set "font.weight", task.font.weight
            if task.font.style
               SILE.settings\set "font.style", task.font.style
            render_gabc task.source, task.options, self, task.base_dir, task.dimensions, task.width
            prewarm_variants task, self
         SILE.settings\popState!
         -- The worker document has no use for the typeset systems: drop them
         -- so its own PDF stays empty and cheap.
         SILE.typesetter.state.outputQueue = {}
         SILE.typesetter.state.nodes = {}
         error err unless ok
   ), "Internal: async engraving worker"

   self\registerCommand "gabcsetup", ((options, _) ->
      options = normalize_options options
      -- Noms acceptés : ceux des réglages déclarés (setting_names), pour
      -- qu'une nouvelle option ne soit déclarée qu'une fois.
      names = {}
      for name in *setting_names
         names[name] = name
      for name, value in pairs options
         if not names[name]
            SU.error "gabcsetup: unknown option '" .. tostring(name) .. "'"
         SILE.settings\set "gabc." .. names[name], value
   ), "Sets global GABC options"

package.documentation = [[
\begin{document}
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

-- End-of-pass hook: the async pool must be drained before SILE finishes the
-- document. Wrapping SILE.finish keeps it independent of the document class.
unless SILE.finish == nil
   real_finish = SILE.finish
   finish_hook = ->
      finish_async!
      real_finish!
   SILE.finish = finish_hook

package
