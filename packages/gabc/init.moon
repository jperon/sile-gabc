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
-- Position/size options of the image drop cap, applied to the vendored
-- engine at runtime (the submodule is never edited).
_G.package.path = root .. "/packages/gabc/?.lua;" .. _G.package.path
dropcap_overlay = require "gabc_dropcap_overlay"
engine_digest = require "gabc_engine_digest"
gabc_bars = require "gabc_bars"
gabc_util = require "gabc_util"

VERSION = "sile-gabc/0.1.7"
-- libtexpdf accepts Ghostscript's PDF 1.4 output. At 1.3 Ghostscript has no
-- transparency and flattens a page containing an image with alpha (the drop
-- cap) into one big raster; 1.4 keeps the vectors and a small image + SMask.
PDF_COMPATIBILITY = "1.4"
SVG_PER_PT = 96 / 72 -- 1 pt = 4/3 SVG user unit
-- Exsurge lays each line out exactly to the requested width: the final bar
-- and the custos sit flush against the right edge of the SVG, where rsvg
-- clips them. Keep one staff space (the staff lines are 12 units apart) of
-- right margin in every system slice.
SVG_RIGHT_MARGIN = 12

-- ---------------------------------------------------------------------------
-- Settings
-- ---------------------------------------------------------------------------

package.declareSettings = (self) ->
   declarations = {
      { "gabc.width", "string or nil", nil, "Engraving width; nil = current frame width" }
      { "gabc.notescale", "number", 1, "Scale factor for the neumes" }
      { "gabc.textscale", "number", 1, "Scale factor for the lyric text" }
      { "gabc.stafflinecolor", "string", "#000000", "Colour of the staff lines" }
      { "gabc.annotationcolor", "string", "", "Colour of the annotation; empty = engine default" }
      { "gabc.cache", "string", "tmp-gabc", "Cache directory for engraved systems" }
      { "gabc.initial", "string or nil", nil, "Drop cap height in lines: auto, none or N" }
      { "gabc.initialimage", "string or nil", nil, "Drop cap image: PNG path or data" }
      { "gabc.initialmargin", "number or nil", nil, "Gap after the image ink, in staff intervals" }
      { "gabc.initialheight", "number or nil", nil, "Drop cap image height in lines; default: initial" }
      { "gabc.initialthreshold", "number or nil", nil, "Ink threshold (0-255) for the drop cap image mask" }
      { "gabc.initialopening", "number or nil", nil, "Drop cap mask opening radius, as a fraction of the image height" }
      { "gabc.initialscale", "string or number or nil", nil, "Scale of the drop cap image, independent of its height in lines" }
      { "gabc.initialxoffset", "string or number or nil", nil, "Horizontal offset of the drop cap image; negative = left" }
      { "gabc.initialyoffset", "string or number or nil", nil, "Vertical offset of the drop cap image; positive = down" }
      { "gabc.textfont", "string", "", "Font family for the lyrics; empty = document font" }
      { "gabc.renderer", "string", "auto", "auto, rsvg or sile (SVG renderer)" }
      { "gabc.orthography", "string", "1962", "Latin orthography: 1962 (default) or original" }
      { "gabc.barbreakpreference", "number", 1, "Line break preference after a bar: 0 = historical, 1 = graded by bar weight" }
      { "gabc.pagebreakpreference", "number", 1, "Page break preference after an important bar: 0 = none, 1 = -50 x (weight - 1)" }
   }
   for _, declaration in ipairs declarations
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
sile_measure = (family, weight, style) ->
   options = SILE.font.loadDefaults {
      family: family
      size: 1000
      weight: weight
      style: style
   }
   -- A document using \font[filename=...] must not replace our family.
   options.family = family
   options.filename = nil
   layout = (text) ->
      items = SILE.shaper\shapeToken text, options
      width = 0
      for i = 1, #items
         width = width + items[i].width
      -- Vertical extents only guide lyric collision spacing; keep the values
      -- of the fake font the engine was designed around.
      { advanceWidth: width, bbox: { minX: 0, maxY: 700, height: 900 } }
   { unitsPerEm: 1000, layout: layout }

resolved_family = (family, weight, style) ->
   options = SILE.font.loadDefaults {
      family: family
      size: 1000
      weight: weight
      style: style
   }
   options.family = family
   options.filename = nil
   face = SILE.font.cache options, SILE.shaper.getFace
   face and face.family or family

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

option = (options, name) ->
   value = options[name]
   return value if value != nil
   SILE.settings\get("gabc." .. name)

number_option = (options, name, default) ->
   value = option options, name
   if value == nil or value == ""
      return default
   tonumber(value) or default

-- initialscale: a plain multiplier, also accepted as a percentage.
scale_option = (options) ->
   value = option options, "initialscale"
   if value == nil or value == ""
      return 1
   scale = nil
   if type(value) == "number"
      scale = value
   else
      text = tostring(value)\match "^%s*(.-)%s*$"
      number, unit = text\match "^([+-]?[%d.,]+)%s*(%%?)$"
      if not number
         SU.error "gabc: invalid initialscale value '" .. text .. "' (number or percentage)"
      scale = tonumber((number\gsub ",", "."))
      if unit == "%"
         scale = scale / 100
   if not scale or scale <= 0
      SU.error "gabc: initialscale must be positive"
   scale

-- initialxoffset / initialyoffset: a bare number is in staff intervals (like
-- the engine dimensions), a percentage is a fraction of the drawn image
-- width/height, and a SILE length (pt, mm, ...) is resolved by SILE and
-- converted to SVG user units (1 pt = 96/72 unit).
offset_option = (options, name) ->
   value = option options, name
   if value == nil or value == ""
      return { value: 0, unit: "staff" }
   if type(value) == "number"
      return { value: value, unit: "staff" }
   text = tostring(value)\match "^%s*(.-)%s*$"
   number, unit = text\match "^([+-]?[%d.,]+)%s*([%a%%]*)$"
   if number
      number = tonumber((number\gsub ",", "."))
      if unit == "%"
         return { value: number / 100, unit: "fraction" }
      elseif unit == "" or unit == "staff" or unit == "si"
         return { value: number, unit: "staff" }
      elseif SILE.types.unit[unit]
         ok, measurement = pcall SU.cast, "measurement", text
         if ok and measurement
            return { value: measurement\tonumber! * SVG_PER_PT, unit: "svg" }
   SU.error "gabc: invalid " .. name .. " value '" .. text ..
      "' (staff intervals, SILE length or percentage)"

-- Engine dimensions take their own units: staff intervals (bare number,
-- staff/si/em), TeX units (pt, mm, ...) or a percentage of the default.
-- SILE lengths are accepted too: for a length dimension, a value carrying a
-- SILE unit (pt, mm, in, %fw, ...) is resolved by SILE and handed to the
-- engine as PostScript points ("bp"), because SILE's pt is 1/72 in (a TeX
-- bp) while the engine's pt is a TeX point (1/72.27 in). Ratio dimensions
-- (staffsize, stafflinethickness, condensingtolerance) are multipliers: only
-- numbers and percentages make sense there.
dimension_value = (name, value, def) ->
   if type(value) == "number"
      return value
   text = tostring(value)\match "^%s*(.-)%s*$"
   if text == ""
      return nil
   number, unit = text\match "^([+-]?[%d.,]+)%s*([%a%%]*)$"
   is_percentage = number != nil and unit == "%"
   is_bare = number != nil and (unit == "" or is_percentage)
   if def.kind == "ratio"
      if is_bare
         return text
      SU.error "gabc: dimension " .. name .. " is a factor (number or percentage), not a length: '" .. text .. "'"
   if is_bare or (number and (unit == "staff" or unit == "si" or unit == "em"))
      return text
   -- Only hand simple SILE measurements to SILE: an unparsable string would
   -- print its own error before the engine gets to give the readable one, and
   -- TeX extended forms ("10 true pt") are the engine's business.
   if number and SILE.types.unit[unit]
      ok, measurement = pcall SU.cast, "measurement", text
      if ok and measurement
         return string.format "%.10gbp", measurement\tonumber!
   -- Not a SILE measurement: leave it to the engine for its readable error.
   text

-- The dimensions explicitly set for this block (nil when none is).
dimension_options = (options) ->
   values = {}
   for name, def in pairs dimension_defs
      value = option options, name
      if value != nil
         converted = dimension_value name, value, def
         if converted != nil
            values[name] = converted
   if next(values) == nil
      return nil
   values

dimensions_key = gabc_util.dimensions_key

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
   lfs = require "lfs"
   attributes = lfs.attributes path
   if attributes and attributes.mode == "directory"
      return true
   ok, err = lfs.mkdir path
   if not ok and not (lfs.attributes(path) and lfs.attributes(path).mode == "directory")
      SU.error "gabc: cannot create cache directory '" .. path .. "': " .. tostring(err)
   true

file_exists = (path) ->
   handle = io.open path, "rb"
   if handle
      handle\close!
      return true
   false

shell_quote = gabc_util.shell_quote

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
-- URI. PNG is decoded here without a heavy dependency: zlib ships with SILE,
-- the chunk and scanline handling is plain Lua.

PNG_SIGNATURE = gabc_util.PNG_SIGNATURE
u32 = gabc_util.u32
png_chunks = gabc_util.png_chunks
paeth = gabc_util.paeth
unfilter_png = gabc_util.unfilter_png
png_sample = gabc_util.png_sample
luminance = gabc_util.luminance
sliding_filter = gabc_util.sliding_filter
open_mask = gabc_util.open_mask
decode_png_mask = gabc_util.decode_png_mask
base64 = gabc_util.base64

-- A source is either raw PNG data or a path, looked up next to the GABC file
-- first, then through SILE's input paths, then the current directory.
read_image_source = (source, base_dir) ->
   if source\sub(1, #PNG_SIGNATURE) == PNG_SIGNATURE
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
      source = source\match "^%s*(.-)%s*$"
      if source == ""
         return nil
      data = read_image_source source, base_dir
      if not data
         return nil
      options = options or {}
      decoded, err = decode_png_mask data, {
         threshold: number_option(options, "initialthreshold", 128)
         opening: number_option(options, "initialopening", 0)
      }
      if not decoded
         SU.warn "gabc: lettrine image ignorée : " .. tostring(err)
         return nil
      decoded.href = "data:image/png;base64," .. base64(data)
      decoded

image_cache_key = (options, base_dir) ->
   source = option options, "initialimage"
   if not source or source == ""
      return ""
   data = read_image_source source, base_dir
   if data
      return tostring(source) .. ":" .. gabc_sha1(data)
   tostring source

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

-- Measure, engrave, and cut the score into one SVG slice per system.
engrave = (source, width, options, base_dir, dimensions, renderer) ->
   gabc_env.set(provider(base_dir, options))
   note_scale = number_option options, "notescale", 1
   text_scale = number_option options, "textscale", 1
   gabc_engine.set_sizes note_scale, text_scale
   color = option options, "stafflinecolor"
   render_options = {
      text_font: option(options, "textfont")
      orthography_1962: orthography_1962(options)
      dimensions: dimensions
      -- Render options are snake_case; the engine reads this one as
      -- barBreakPreference (0 = historical breaks, 1 = graded by bar).
      bar_break_preference: number_option(options, "barbreakpreference", 1)
   }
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
   dropcap_overlay.configure {
      scale: scale_option(options)
      x: offset_option(options, "initialxoffset")
      y: offset_option(options, "initialyoffset")
   }
   svg, lines, err = gabc_engine.render source, engrave_svg, render_options
   left_overflow = dropcap_overlay.left_overflow!
   dropcap_svg = dropcap_overlay.image_geometry!
   dropcap_overlay.reset!
   if not svg
      return nil, err
   -- The svg package inserts the slice at the requested width: the slice is
   -- not padded left for it (the drop cap image is drawn separately, see
   -- below), so the system keeps the frame's left edge.
   if renderer == "sile"
      left_overflow = 0
   _, height = gabc_engine.parse_size svg
   bounds = gabc_engine.system_bounds lines, height
   -- Bar ending each system, in the same order as bounds; kept for the page
   -- break preference and stored in the cache manifest.
   bars = gabc_bars.ending_bars svg
   -- The drop cap image spans the first systems: keep them in one slice.
   -- Sliced one system at a time, the image is cut at every seam (and its
   -- base64 data repeated in each slice).
   merge = 1
   if image and image != ""
      merge = math.min(drop_cap_lines(options, source), #bounds)
   slices = {}
   slice_bars = {}
   image_page = nil
   index = 1
   while index <= #bounds
      last = index == 1 and merge or index
      slice = pad_svg_right(
         gabc_engine.svg_for_page(svg, bounds[index][1], bounds[last][2]), pad)
      if index == 1
         if renderer == "sile"
            -- The svg package ignores <image>: remove it here and record
            -- where it goes, in points from the slice's top-left corner
            -- (the slice is inserted `width` points wide).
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
            -- The drop cap of the first slice may reach left of the frame:
            -- keep it in the viewBox. insert_system draws that slice offset
            -- so the system itself does not move.
            slice = pad_svg_left slice, left_overflow
      slices[#slices + 1] = slice
      slice_bars[#slice_bars + 1] = bars[last] or ""
      index = last + 1
   slices, left_overflow, image_page, slice_bars

-- Write one system as a PDF 1.4 file: rsvg-convert renders the SVG
-- (text, <use>, transforms, colours) and Ghostscript rewrites its PDF in a
-- flavour libtexpdf can embed (measured: cairo's PDF 1.7 is rejected by
-- libtexpdf's imagebbox, PDF 1.4 is accepted). 1.4 keeps transparency, so an
-- image with alpha stays a small image + SMask instead of flattening the
-- whole page.
system_pdf = (svg, svg_path, pdf_path, renderer) ->
   handle = assert io.open svg_path, "wb"
   handle\write svg
   handle\close!
   if renderer == "sile"
      return svg_path
   raw_pdf = pdf_path\gsub "%.pdf$", ".rsvg.pdf"
   ok, status = have_rsvg!
   if not ok
      SU.error "gabc: rsvg-convert not found; run SILE inside `nix-shell -p librsvg` " ..
         "or install librsvg"
   command = "rsvg-convert -f pdf -o " .. shell_quote(raw_pdf) .. " " .. shell_quote(svg_path)
   ok, status = run command
   if not ok
      SU.error "gabc: rsvg-convert failed (" .. tostring(status) .. ") for " .. svg_path
   command = "gs -q -dNOPAUSE -dBATCH -sDEVICE=pdfwrite -dCompatibilityLevel=" ..
      PDF_COMPATIBILITY .. " -sOutputFile=" .. shell_quote(pdf_path) .. " " ..
      shell_quote(raw_pdf)
   ok, status = run command
   if not ok
      SU.error "gabc: Ghostscript failed (" .. tostring(status) .. ") for " .. raw_pdf
   os.remove raw_pdf
   pdf_path

insert_system = (path, width, renderer, left, dropcap) ->
   SILE.typesetter\leaveHmode!
   left = left or 0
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
   elseif left <= 0
      SILE.call "img", { src: path, width: string.format("%.4fpt", width) }
   else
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
   -- A little stretch makes an underfull page break worthwhile for the page
   -- builder (with zero stretch it rates such a break as "deplorable" and
   -- keeps piling systems up until the frame overflows).
   SILE.typesetter\pushVglue SILE.types.node.vglue "0pt plus 1pt"
   SILE.call "penalty", { penalty: 0 }

-- Render one GABC block and insert every system. `base_dir` is the
-- directory of the GABC file, for relative image paths; nil for inline GABC.
render_gabc = (source, options, self, base_dir) ->
   options = normalize_options options
   if not source or source\match "^%s*$"
      SU.error "gabc: empty GABC source"
   source = source\gsub("\r\n", "\n")\gsub("\r", "\n")
   if not source\match "\n$"
      source = source .. "\n"
   width = width_pt options
   dimensions = dimension_options options
   renderer = option(options, "renderer") or "auto"
   directory = cache_directory options
   use_manifest = directory != nil
   if not directory
      directory = "tmp-gabc"
   ensure_directory directory
   font_family = sile_font(option(options, "textfont")).family
   key = gabc_sha1 table.concat {
      VERSION
      engine_digest.digest(root)
      source
      string.format("%.6f", width)
      tostring(number_option(options, "notescale", 1))
      tostring(number_option(options, "textscale", 1))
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
      dimensions_key(dimensions)
      tostring(SVG_RIGHT_MARGIN)
      PDF_COMPATIBILITY
   }, "\0"
   extension = renderer == "sile" and ".svg" or ".pdf"
   self\loadPackage "image"
   if renderer == "sile"
      self\loadPackage "svg"

   -- renderer=sile draws the drop cap image with SILE's image outputter, from
   -- the PNG file: keep it next to the cached slices.
   dropcap_png = nil
   initial_image = option options, "initialimage"
   if renderer == "sile" and initial_image and initial_image != ""
      data = read_image_source initial_image, base_dir
      if data
         dropcap_png = directory .. "/" .. key .. "-dropcap.png"
         handle = assert io.open dropcap_png, "wb"
         handle\write data
         handle\close!

   -- Cache hit: the manifest stores the number of systems, the left
   -- overflow (points) of the first one, and for renderer=sile the geometry
   -- of the drop cap image drawn outside the SVG (system height, then x, y,
   -- width, height, all in points from the slice's top-left corner).
   manifest = use_manifest and (directory .. "/" .. key .. ".manifest") or nil
   systems = {}
   left_offsets = {}
   image_pages = {}
   -- Bar ending each system, for the page break preference.
   bars = {}
   if manifest and file_exists manifest
      handle = io.open manifest, "r"
      content = handle\read "*a"
      handle\close!
      fields = {}
      for field in content\gmatch "%S+"
         fields[#fields + 1] = field
      count = tonumber fields[1]
      left = tonumber(fields[2]) or 0
      complete = count and count > 0
      for index = 1, count or 0
         path = directory .. "/" .. key .. "-" .. index .. extension
         if not file_exists path
            complete = false
            break
         systems[index] = path
      if complete
         left_offsets[1] = left
         has_image = tonumber(fields[3]) != nil
         if has_image
            image_pages[1] = {
               system_height: tonumber(fields[3])
               x: tonumber(fields[4]) or 0
               y: tonumber(fields[5]) or 0
               width: tonumber(fields[6]) or 0
               height: tonumber(fields[7]) or 0
            }
         -- One bar name per system follows the image fields ("-" = none).
         first_bar = has_image and 8 or 3
         for index = 1, count
            name = fields[first_bar + index - 1]
            if name and name != "-"
               bars[index] = name
      else
         systems = {}

   if #systems == 0
      slices, left_overflow, image_page, slice_bars = engrave(
         source, width, options, base_dir, dimensions, renderer)
      if not slices
         SU.error tostring(left_overflow)
      bars = slice_bars or {}
      left = (left_overflow or 0) / SVG_PER_PT
      for index, slice in ipairs slices
         -- Strip exsurge's "{}" style template from the CSS family names.
         slice = slice\gsub 'font%-family="([^"]*)"', (value) ->
            'font-family="' .. value\gsub("{}", "") .. '"'
         slice_base = directory .. "/" .. key .. "-" .. index
         systems[index] = system_pdf slice, slice_base .. ".svg", slice_base .. extension, renderer
         left_offsets[index] = index == 1 and left or 0
      image_pages[1] = image_page
      if manifest
         handle = assert io.open manifest, "w"
         values = { tostring(#systems), string.format("%.6f", left) }
         if image_page
            for _, name in ipairs { "system_height", "x", "y", "width", "height" }
               values[#values + 1] = string.format "%.6f", image_page[name]
         for index = 1, #systems
            name = bars[index]
            values[#values + 1] = (name and name != "") and name or "-"
         handle\write table.concat values, " "
         handle\close!
   if dropcap_png and image_pages[1]
      image_pages[1].path = dropcap_png

   -- Each system is a full-width box. Without this, the paragraph indent
   -- shifts it right of the frame's left margin and it overflows the frame.
   SILE.settings\pushState!
   SILE.settings\set "document.parindent", SILE.types.node.glue!
   page_preference = number_option options, "pagebreakpreference", 1
   for index, path in ipairs systems
      insert_system path, width, renderer, left_offsets[index] or 0,
         index == 1 and image_pages[1] or nil
      -- A break after an important bar is slightly preferable. The penalty
      -- never forces a break (SILE's inf_bad is 10000).
      if index < #systems
         penalty = gabc_bars.page_penalty bars[index], page_preference
         if penalty
            SILE.typesetter\pushVpenalty { penalty: penalty }
   SILE.settings\popState!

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

   self\registerCommand "gabcsetup", ((options, _) ->
      options = normalize_options options
      names = {
         width: "width"
         notescale: "notescale"
         textscale: "textscale"
         stafflinecolor: "stafflinecolor"
         annotationcolor: "annotationcolor"
         cache: "cache"
         initial: "initial"
         initialimage: "initialimage"
         initialmargin: "initialmargin"
         initialheight: "initialheight"
         initialthreshold: "initialthreshold"
         initialopening: "initialopening"
         initialscale: "initialscale"
         initialxoffset: "initialxoffset"
         initialyoffset: "initialyoffset"
         textfont: "textfont"
         renderer: "renderer"
         orthography: "orthography"
         barbreakpreference: "barbreakpreference"
         pagebreakpreference: "pagebreakpreference"
      }
      for name in pairs dimension_defs
         names[name] = name
      for name, value in pairs options
         setting = names[name]
         if not setting
            SU.error "gabcsetup: unknown option '" .. tostring(name) .. "'"
         SILE.settings\set "gabc." .. setting, value
   ), "Sets global GABC options"

package.documentation = [[
\begin{document}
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

package
