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

local VERSION = "sile-gabc/0.1.0"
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
      { "gabc.initial", "string or nil", nil, "Force the drop cap: auto, none, 1 or 2 lines" },
      { "gabc.textfont", "string", "", "Font family for the lyrics; empty = document font" },
      { "gabc.renderer", "string", "auto", "auto, rsvg or sile (SVG renderer)" },
      { "gabc.orthography", "string", "1962", "Latin orthography: 1962 (default) or original" },
   }
   for _, declaration in ipairs(declarations) do
      SILE.settings:declare({
         parameter = declaration[1],
         type = declaration[2],
         default = declaration[3],
         help = declaration[4],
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

-- The engine gets its dependencies through gabc_env. Everything comes from
-- the vendored pure adapter except the font, which SILE measures, and the
-- log, which goes to SILE's debug output.
local function provider()
   local deps = {}
   for key, value in pairs(gabc_pure) do
      deps[key] = value
   end
   deps.load_font = function(requested)
      return sile_font(requested)
   end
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

-- Force the drop cap style: 0 = none, 1 or 2 = lines. The engine reads the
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
   if not number or number < 0 or number > 2 then
      SU.error("gabc: invalid initial value '" .. tostring(initial) .. "' (auto, none, 0, 1 or 2)")
   end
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

-- Measure, engrave, and cut the score into one SVG slice per system.
local function engrave(source, width, options)
   gabc_env.set(provider())
   local note_scale = number_option(options, "notescale", 1)
   local text_scale = number_option(options, "textscale", 1)
   gabc_engine.set_sizes(note_scale, text_scale)
   local color = option(options, "stafflinecolor")
   local render_options = {
      text_font = option(options, "textfont"),
      orthography_1962 = orthography_1962(options),
   }
   -- The engine's default is already black lines with rubric accents; only
   -- forward an explicit non-black colour so the red accents survive.
   if color and color ~= "" and color ~= "#000" and color ~= "#000000" then
      render_options.staff_line_color = color
   end
   local initial = option(options, "initial")
   source = force_initial(source, initial)
   local width_svg = width * SVG_PER_PT
   -- The margin is taken from the engraving width, not added to it: the
   -- padded slice is exactly `width_svg` wide, so the image box stays at
   -- `width` points.
   local engrave_svg = math.max(1, width_svg - SVG_RIGHT_MARGIN)
   local pad = width_svg - engrave_svg
   local svg, lines, err = gabc_engine.render(source, engrave_svg, render_options)
   if not svg then
      return nil, err
   end
   local _, height = gabc_engine.parse_size(svg)
   local bounds = gabc_engine.system_bounds(lines, height)
   local slices = {}
   for index, bound in ipairs(bounds) do
      slices[index] = pad_svg_right(
         gabc_engine.svg_for_page(svg, bound[1], bound[2]), pad)
   end
   return slices
end

-- Write one system as a PDF 1.2/1.3 file: rsvg-convert renders the SVG
-- (text, <use>, transforms, colours) and Ghostscript rewrites its PDF in a
-- flavour libtexpdf can embed (measured: cairo's PDF 1.7 is rejected by
-- libtexpdf's imagebbox, PDF 1.3 is accepted).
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
   command = "gs -q -dNOPAUSE -dBATCH -sDEVICE=pdfwrite -dCompatibilityLevel=1.3 " ..
      "-sOutputFile=" .. shell_quote(pdf_path) .. " " .. shell_quote(raw_pdf)
   ok, status = run(command)
   if not ok then
      SU.error("gabc: Ghostscript failed (" .. tostring(status) .. ") for " .. raw_pdf)
   end
   os.remove(raw_pdf)
   return pdf_path
end

local function insert_system(path, width, renderer)
   SILE.typesetter:leaveHmode()
   if renderer == "sile" then
      SILE.call("svg", { src = path })
   else
      SILE.call("img", { src = path, width = string.format("%.4fpt", width) })
   end
   SILE.typesetter:leaveHmode()
   -- A little stretch makes an underfull page break worthwhile for the page
   -- builder (with zero stretch it rates such a break as "deplorable" and
   -- keeps piling systems up until the frame overflows).
   SILE.typesetter:pushVglue(SILE.types.node.vglue("0pt plus 1pt"))
   SILE.call("penalty", { penalty = 0 })
end

-- Render one GABC block and insert every system.
local function render_gabc(source, options, self)
   if not source or source:match("^%s*$") then
      SU.error("gabc: empty GABC source")
   end
   source = source:gsub("\r\n", "\n"):gsub("\r", "\n")
   if not source:match("\n$") then
      source = source .. "\n"
   end
   local width = width_pt(options)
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
      source,
      string.format("%.6f", width),
      tostring(number_option(options, "notescale", 1)),
      tostring(number_option(options, "textscale", 1)),
      tostring(option(options, "stafflinecolor")),
      tostring(option(options, "initial")),
      font_family,
      renderer,
      tostring(orthography_1962(options)),
      tostring(SVG_RIGHT_MARGIN),
   }, "\0"))
   local extension = renderer == "sile" and ".svg" or ".pdf"
   self:loadPackage("image")
   if renderer == "sile" then
      self:loadPackage("svg")
   end

   -- Cache hit: the manifest stores the number of systems.
   local manifest = use_manifest and (directory .. "/" .. key .. ".manifest") or nil
   local systems = {}
   if manifest and file_exists(manifest) then
      local handle = io.open(manifest, "r")
      local count = tonumber(handle:read("*a"))
      handle:close()
      local complete = count and count > 0
      for index = 1, count or 0 do
         local path = directory .. "/" .. key .. "-" .. index .. extension
         if not file_exists(path) then
            complete = false
            break
         end
         systems[index] = path
      end
      if not complete then
         systems = {}
      end
   end

   if #systems == 0 then
      local slices, err = engrave(source, width, options)
      if not slices then
         SU.error(tostring(err))
      end
      for index, slice in ipairs(slices) do
         -- Strip exsurge's "{}" style template from the CSS family names.
         slice = slice:gsub('font%-family="([^"]*)"', function(value)
            return 'font-family="' .. value:gsub("{}", "") .. '"'
         end)
         local base = directory .. "/" .. key .. "-" .. index
         systems[index] = system_pdf(slice, base .. ".svg", base .. extension, renderer)
      end
      if manifest then
         local handle = assert(io.open(manifest, "w"))
         handle:write(tostring(#systems))
         handle:close()
      end
   end

   -- Each system is a full-width box. Without this, the paragraph indent
   -- shifts it right of the frame's left margin and it overflows the frame.
   SILE.settings:pushState()
   SILE.settings:set("document.parindent", SILE.types.node.glue())
   for _, path in ipairs(systems) do
      insert_system(path, width, renderer)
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
      render_gabc(source, options, self)
   end, "Engraves a GABC file")

   self:registerCommand("gabcsetup", function (options, _)
      local names = {
         width = "width",
         notescale = "notescale",
         textscale = "textscale",
         stafflinecolor = "stafflinecolor",
         cache = "cache",
         initial = "initial",
         textfont = "textfont",
         renderer = "renderer",
         orthography = "orthography",
      }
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
\autodoc:parameter{initial}, \autodoc:parameter{cache},
\autodoc:parameter{textfont}, \autodoc:parameter{renderer} and
\autodoc:parameter{orthography}.
\end{document}
]]

return package
