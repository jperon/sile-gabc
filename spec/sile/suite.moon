-- SILE-level spec of packages/gabc/init.moon.
--
-- One SILE run (spec/sile/suite.sil) exercises the commands, the options
-- and the branches of init.moon; this module holds the scenarios and their
-- assertions. A failed assertion raises through SU.error, so SILE exits
-- nonzero with a readable message.
--
-- Most option/branch scenarios call the package's own render_gabc/engrave
-- helpers with a stub engine: the engine is not what is measured, its SVG is
-- a fixed two-system document, and the stub records the render options so
-- the assertions check what init.moon handed over. A few end-to-end
-- engravings keep the real engine in the loop.
--
-- `make coverage-sile` loads spec/sile/coverage.lua before the document:
-- tools/linecov then records the lines of init.lua during the same run and
-- merges them into a luacov stats file.
base = require "packages.base"
package = pl.class base
package._name = "gabc_spec"

-- ---------------------------------------------------------------------------
-- Assertions
-- ---------------------------------------------------------------------------

fail = (message) ->
   SU.error "init spec: " .. message

assert_equal = (expected, actual, label) ->
   if expected != actual
      fail "#{label}: expected #{tostring expected}, got #{tostring actual}"

assert_close = (expected, actual, label) ->
   if not actual or math.abs(expected - actual) > 1e-9
      fail "#{label}: expected #{tostring expected}, got #{tostring actual}"

assert_near = (expected, actual, tolerance, label) ->
   if not actual or math.abs(expected - actual) > tolerance
      fail "#{label}: expected #{tostring expected} ± #{tolerance}, got #{tostring actual}"

assert_match = (pattern, text, label) ->
   if not tostring(text)\match pattern
      fail "#{label}: #{tostring text} does not match #{pattern}"

assert_truthy = (value, label) ->
   fail "#{label}: expected a truthy value, got #{tostring value}" unless value

-- Runs `fn` expecting an error. The real SU.error path is used (so the
-- message is the package's), but the outputter is not aborted and the
-- message is captured: SU.error raises an empty error after printing it.
expect_error = (pattern, label, fn) ->
   captured = nil
   real_error = SU.error
   real_abort = SILE.outputter.abort
   SU.error = (message, isbug) ->
      captured = tostring message
      real_error message, isbug
   SILE.outputter.abort = -> nil
   depth = #SILE.traceStack
   ok, err = pcall fn
   -- A command that errored never popped its trace frame: trim them so the
   -- document's own push/pop stays balanced.
   while #SILE.traceStack > depth
      SILE.traceStack[#SILE.traceStack] = nil
   SU.error = real_error
   SILE.outputter.abort = real_abort
   fail "#{label}: expected an error, none raised" if ok
   text = captured or tostring(err)
   if not text\match pattern
      fail "#{label}: error #{text} does not match #{pattern}"

-- ---------------------------------------------------------------------------
-- Access to the module's locals
-- ---------------------------------------------------------------------------
-- init.moon is a chunk of locals; the registered commands close over them.
-- Walking the upvalues of the command registrar reaches every helper without
-- touching the production code (a test-only view, never used by the package).
-- Nil-valued upvalues (the rsvg cache flag) are scanned on their function.

collect_internals = (root) ->
   found = {}
   seen = {}
   walk = nil
   walk = (value, depth) ->
      kind = type value
      if kind == "function"
         return if seen[value]
         seen[value] = true
         index = 1
         while true
            name, val = debug.getupvalue value, index
            break unless name
            if name != "" and found[name] == nil
               found[name] = val
            walk val, depth + 1
            index += 1
      elseif kind == "table" and depth < 3
         return if seen[value]
         seen[value] = true
         for key, val in pairs value
            walk val, depth + 1 if type(key) == "string"
   walk root, 0
   found

upvalue_index = (fn, name) ->
   index = 1
   while true
      found, _ = debug.getupvalue fn, index
      break unless found
      return index if found == name
      index += 1
   fail "upvalue #{name} not found"

I = {}
gabc_self = nil

-- ---------------------------------------------------------------------------
-- Scenario machinery
-- ---------------------------------------------------------------------------

scenarios = {}

scenario = (name, fn) ->
   scenarios[#scenarios + 1] = { name: name, fn: fn }

run_scenarios = ->
   only = os.getenv "GABC_SPEC_ONLY"
   for entry in *scenarios
      if not only or only == entry.name
         ok, err = pcall entry.fn
         unless ok
            fail "#{entry.name}: #{tostring err}"

-- ---------------------------------------------------------------------------
-- Small helpers
-- ---------------------------------------------------------------------------

engrave = (options, source) ->
   SILE.call "gabc", options or {}, { source }

read_file = (path) ->
   handle = assert io.open path, "rb"
   data = handle\read "*a"
   handle\close!
   data

write_file = (path, data) ->
   handle = assert io.open path, "wb"
   handle\write data
   handle\close!

-- Chemin de la lettrine du dernier nœud de file qui en dessine une : le
-- renderer=sile place la sienne dans une boîte de largeur nulle dont la
-- fermeture capture `dropcap` (chemin substitué ou PNG du cache).
-- Cherche la boîte de la lettrine dans les nœuds de la file, y compris dans
-- les boîtes verticales (SILE range ceux d'une ligne dans `nodes`).
dropcap_path_in_node = nil
dropcap_path_in_node = (node) ->
   return nil unless node
   if node.outputYourself
      i = 1
      while true
         name, value = debug.getupvalue node.outputYourself, i
         break unless name
         if name == "dropcap" and type(value) == "table" and value.path
            return value.path
         i += 1
   if type(node.nodes) == "table"
      for index = #node.nodes, 1, -1
         found = dropcap_path_in_node node.nodes[index]
         return found if found
   nil

dropcap_path_in_queue = ->
   queue = SILE.typesetter.state.outputQueue
   for index = #queue, 1, -1
      found = dropcap_path_in_node queue[index]
      return found if found
   nil

-- The vglue the package inserts right after a system.
break_glue_in_queue = ->
   queue = SILE.typesetter.state.outputQueue
   found = nil
   for index = 2, #queue
      if queue[index].is_vglue and queue[index - 1].is_vbox
         found = queue[index]
   found

-- A vbox of the given height in points, as the page builder sees one.
tall_vbox = (height) ->
   box = SILE.types.node.vbox!
   box.height = SILE.types.length height
   box.depth = SILE.types.length 0
   box

-- The single manifest of a dedicated cache directory (cleared by the caller).
only_manifest = (directory) ->
   lfs = require "lfs"
   found = nil
   for entry in lfs.dir directory
      if entry\match "%.manifest$"
         fail "more than one manifest in #{directory}" if found
         found = directory .. "/" .. entry
   fail "no manifest in #{directory}" unless found
   found

-- A tiny valid 8x8 RGBA PNG: decoding, hashing and laying out the real
-- examples/ image (all outside init.lua) would dominate the measurement.
tiny_png_path = "tmp/spec-sile/tiny.png"
tiny_png = nil
make_tiny_png = ->
   zlib = require "zlib"
   u32be = (n) ->
      n = n % 0x100000000
      string.char(math.floor(n / 0x1000000) % 256, math.floor(n / 0x10000) % 256,
         math.floor(n / 0x100) % 256, n % 256)
   chunk = (kind, data) ->
      body = kind .. data
      u32be(#data) .. body .. u32be(zlib.crc32(0, body))
   width, height = 8, 8
   rows = {}
   for y = 1, height
      row = { 0 }
      for x = 1, width
         row[#row + 1] = 0
         row[#row + 1] = 0
         row[#row + 1] = 0
         row[#row + 1] = if x <= 4 and y <= 4 then 255 else 0
      rows[#rows + 1] = string.char(unpack row)
   header = u32be(width) .. u32be(height) .. string.char 8, 6, 0, 0, 0
   "\137PNG\r\n\26\n" .. chunk("IHDR", header) ..
      chunk("IDAT", zlib.compress(table.concat rows)) .. chunk("IEND", "")

tiny_image_data = ->
   tiny_png = tiny_png or make_tiny_png!
   tiny_png

tiny_image_path = ->
   data = tiny_image_data!
   write_file tiny_png_path, data unless I.file_exists tiny_png_path
   tiny_png_path

-- ---------------------------------------------------------------------------
-- Stub engine
-- ---------------------------------------------------------------------------
-- A valid two-system SVG: chantLine groups with bars (gabc_bars), an image
-- element (drop cap extraction), a translate (drop cap position) and a font
-- family template (the "{}" rewrite of render_gabc).

STUB_SVG = table.concat {
   '<svg xmlns="http://www.w3.org/2000/svg" width="200" height="100" viewBox="0 0 200 100">'
   '<g class="chantLine" transform="translate(10,20)">'
   '<path class="ChantNotationElement HalfBar" d="M0 0 L1 1"/>'
   '<image x="0" y="0" width="4" height="4" xlink:href="data:image/png;base64,AAAA" class="dropCapImage"></image>'
   '<text font-family="FreeSerif{}"><tspan class="rubric" style="font-family: \'Exsurge Characters\';fill: #d00;" >V. R.</tspan>A</text>'
   '</g>'
   '<g class="chantLine" transform="translate(10,60)">'
   '<path class="ChantNotationElement DoubleBar" d="M0 0 L1 1"/>'
   '</g>'
   '</svg>'
}

STUB_LINES = { { top: 0, bottom: 40 }, { top: 50, bottom: 90 } }

-- A stub SVG the direct renderer can draw completely: a glyph definition
-- used by a note, a staff line, a lyric text and a second system.
DIRECT_SVG = table.concat {
   '<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="200" height="100" viewBox="0 0 200 100">'
   '<defs><g id="PunctumQuadratum" class="glyph" transform="scale(0.044444444444444446)">'
   '<path d="M0 0 L50 0 L50 50 L0 50 Z"></path></g></defs>'
   '<g class="chantLine" transform="translate(10,20)">'
   '<line x1="0" y1="0" x2="180" y2="0" stroke="#000" stroke-width="0.6"></line>'
   '<use xlink:href="#PunctumQuadratum" class=" note" x="20" y="-10"></use>'
   '<text x="1" y="30" class="lyric" text-anchor="start" font-family="FreeSerif" font-size="12">'
   '<tspan>A</tspan></text>'
   '</g>'
   '<g class="chantLine" transform="translate(10,60)">'
   '<use xlink:href="#PunctumQuadratum" class=" note" x="40" y="-10"></use>'
   '<text x="1" y="20" class="lyric" text-anchor="start" font-family="FreeSerif" font-size="12">'
   '<tspan>B</tspan></text>'
   '</g>'
   '</svg>'
}

-- Text slices for the direct renderer. The first has a tspan whose own family
-- (FreeSerif, which has ℣) differs from the <text> attribute (FreeMono, which
-- lacks it), and a second <text> whose style (italic, bold, 20px) must be
-- inherited by its span. The second slice puts ℣ in a family without it.
DIRECT_TEXT_SVG = table.concat {
   '<svg xmlns="http://www.w3.org/2000/svg" width="200" height="200" viewBox="0 0 200 200">'
   '<g class="chantLine" transform="translate(10,20)">'
   '<line x1="0" y1="0" x2="180" y2="0" stroke="#000" stroke-width="0.6"></line>'
   '<text x="1" y="30" class="lyric" text-anchor="start" font-family="FreeMono" font-size="12">'
   '<tspan style="font-family: \'FreeSerif\';fill: #c00000;">℣.</tspan></text>'
   '<text x="1" y="50" class="lyric" text-anchor="start" font-family="FreeSerif" style="font-style: italic;font-weight: bold;font-size: 20px;font-variant: small-caps;">'
   '<tspan>B</tspan></text>'
   '<text x="1" y="70" class="lyric" text-anchor="start" font-family="FreeSerif" font-size="12">'
   '<tspan> C </tspan></text>'
   -- The space between two tspans belongs to the whole <text>: one space
   -- when either side carries it, none when neither does.
   '<text x="1" y="90" class="lyric" text-anchor="start" font-family="FreeSerif" font-size="12">'
   '<tspan>son. </tspan><tspan>ii.</tspan></text>'
   '<text x="1" y="110" class="lyric" text-anchor="start" font-family="FreeSerif" font-size="12">'
   '<tspan>son. </tspan><tspan> ii.</tspan></text>'
   '<text x="1" y="130" class="lyric" text-anchor="start" font-family="FreeSerif" font-size="12">'
   '<tspan>son.</tspan><tspan>ii.</tspan></text>'
   '</g></svg>'
}

DIRECT_MISSING_SVG = table.concat {
   '<svg xmlns="http://www.w3.org/2000/svg" width="200" height="100" viewBox="0 0 200 100">'
   '<g class="chantLine" transform="translate(10,20)">'
   '<line x1="0" y1="0" x2="180" y2="0" stroke="#000" stroke-width="0.6"></line>'
   '<text x="1" y="30" class="lyric" text-anchor="start" font-family="FreeSerif" font-size="12">'
   '<tspan style="font-family: \'FreeMono\';">℣.</tspan></text>'
   '</g></svg>'
}

STUB_SERIES = {
   { lines: 2, scale: 1, width: 200, height: 100 }
   { lines: 3, scale: 0.96328125, width: 200, height: 140 }
}

stub_calls = {}
stub_surveys = {}

-- Runs `fn` with gabc_engine.render and gabc_engine.line_counts replaced by
-- recorders (render returns `svg`, `lines` and `err`; line_counts returns
-- STUB_SERIES and 7 passes); restores the engine afterwards.
with_stub_engine = (fn, svg = STUB_SVG, lines = STUB_LINES, err = nil) ->
   engine = require "gabc_engine"
   real = engine.render
   real_line_counts = engine.line_counts
   stub_calls = {}
   stub_surveys = {}
   engine.render = (source, width, options) ->
      -- Un rendu réel remet à zéro la géométrie de lettrine et le débordement
      -- (gabc_engine.render_score) : le stub en fait autant.
      engine.dropcap_geometry = nil
      engine.left_overflow = 0
      -- Shallow copy: the caller mutates its options table after the call
      -- (targetlines is cleared once tried), the recording must not follow.
      recorded = {}
      for name, value in pairs options or {}
         recorded[name] = value
      stub_calls[#stub_calls + 1] = { source: source, width: width, options: recorded }
      svg, lines, err
   engine.line_counts = (source, width, options) ->
      engine.dropcap_geometry = nil
      engine.left_overflow = 0
      recorded = {}
      for name, value in pairs options or {}
         recorded[name] = value
      stub_surveys[#stub_surveys + 1] = { source: source, width: width, options: recorded }
      STUB_SERIES, 7
   ok, failure = pcall fn
   engine.render = real
   engine.line_counts = real_line_counts
   error failure unless ok
   stub_calls

-- render_gabc through the real engine (tiny images keep it cheap).
render_with_engine = (options, source, base_dir) ->
   I.render_gabc source, options, gabc_self, base_dir

-- render_gabc through the stub (the package's own entry point).
render_with_stub = (options, source, base_dir) ->
   with_stub_engine ->
      I.render_gabc source, options, gabc_self, base_dir

-- engrave through the stub, with the same arguments render_gabc computes.
engrave_with_stub = (options, renderer, source = "(c4) A(f) (::)\n") ->
   dimensions = I.dimension_options options
   with_stub_engine ->
      I.engrave source, 200, options, ".", dimensions, renderer

-- ---------------------------------------------------------------------------
-- Scenarios: commands (real engine)
-- ---------------------------------------------------------------------------

scenario "commands", ->
   -- Inline \gabc, then the same source: cache hit.
   engrave {}, "(c4) A(f) (::)"
   engrave {}, "(c4) A(f) (::)"

   -- Environment content: an AST-shaped table (content_source path).
   SILE.call "gabc", {}, { { "(c4) A(f) (::)" } }

   -- Raw handler (same source, cache hit).
   SILE.rawHandlers.gabc {}, { "(c4) A(f) (::)" }

   -- \gabcfile: a file next to its base directory.
   write_file "tmp/spec-sile/spec.gabc", "(c4) A(f) (::)\n"
   SILE.call "gabcfile", {}, { "tmp/spec-sile/spec.gabc" }

   -- \gabcsetup maps explicit names and engine dimensions.
   SILE.settings\pushState!
   SILE.call "gabcsetup", { notescale: 0.95 }, nil
   assert_equal 0.95, SILE.settings\get("gabc.notescale"), "gabcsetup notescale"
   SILE.call "gabcsetup", { staffsize: 0.9 }, nil
   assert_equal 0.9, SILE.settings\get("gabc.staffsize"), "gabcsetup staffsize"
   SILE.call "gabcsetup", { lyricwidthscale: 0.96, lyricletterspacing: 0.01 }, nil
   assert_equal 0.96, SILE.settings\get("gabc.lyricwidthscale"), "gabcsetup lyricwidthscale"
   assert_equal 0.01, SILE.settings\get("gabc.lyricletterspacing"), "gabcsetup lyricletterspacing"
   SILE.settings\popState!

   -- Unknown option.
   expect_error "unknown option", "gabcsetup unknown option", ->
      SILE.call "gabcsetup", { bogus: 1 }, nil

scenario "gabcfile-errors", ->
   expect_error "missing file name", "gabcfile missing name", ->
      SILE.call "gabcfile", {}, { "   " }
   expect_error "cannot find", "gabcfile missing file", ->
      SILE.call "gabcfile", {}, { "no-such-file.gabc" }
   -- A resolved file that cannot be opened (here injected: the real resolver
   -- only returns readable paths).
   real_resolve = SILE.resolveFile
   SILE.resolveFile = -> "tmp/spec-sile/unreadable.gabc"
   expect_error "cannot read", "gabcfile unreadable", ->
      SILE.call "gabcfile", {}, { "unreadable.gabc" }
   SILE.resolveFile = real_resolve

scenario "gabcfile-examples", ->
   -- renderer=sile keeps the normal run fast; under the coverage hook the svg
   -- package's per-path Lua work is traced too, so use the default renderer
   -- there (its external converters cost nothing to the hook).
   renderer = if os.getenv "GABC_LINECOV" then "auto" else "sile"
   SILE.call "gabcfile", { width: "500pt", renderer: renderer }, { "examples/kyrie-iii.gabc" }

scenario "image-real", ->
   -- The real examples/ PNG once, end to end (the tiny one under the
   -- coverage hook: the decode and layout would dominate the measurement).
   source = if os.getenv "GABC_LINECOV" then tiny_image_path() else "examples/lettrine-puer-natus.png"
   engrave {
      renderer: "sile"
      width: "220pt"
      initial: "2"
      initialimage: source
      initialxoffset: "-2"
   }, "(c4) O(t) (::)"
   -- The real geometry is reported and the whole reported span is merged
   -- into the first slice (one unbreakable box).
   assert_equal 1, SILE.scratch.gabc.lettrine_systemes, "single-system span"
   assert_equal SILE.scratch.gabc.lettrine_systemes, SILE.scratch.gabc.lettrine_fusion,
      "drop cap span merged"

scenario "pdf-lettrine-renderers", ->
   lfs = require "lfs"
   for renderer in *{ "direct", "sile" }
      directory = "tmp/spec-sile/cache-pdf-" .. renderer
      os.execute "rm -rf " .. directory
      options = {
         renderer: renderer
         cache: directory
         width: "200pt"
         initial: "2"
         initialopening: 0
         initialthreshold: 128
         initialimage: "spec/fixtures/lettrine-jpx-smask.pdf"
      }
      engrave options, "(c4) P(t)uer(f) (::)"
      -- A warm cache must keep the complete PDF as the drawing source too.
      engrave options, "(c4) P(t)uer(f) (::)"
      only_manifest directory
      found_pdf = false
      found_png = false
      for entry in lfs.dir directory
         if entry\match("image%-%x+%.pdf$") or entry\match("%-dropcap%.pdf$")
            found_pdf = true
         found_png = true if entry\match "image%-%x+%.png$"
      assert_truthy found_pdf, "PDF lettrine cached for " .. renderer
      assert_equal false, found_png, "no temporary PNG for " .. renderer

scenario "dropcap-merge", ->
   -- Without a drawn image geometry (stub engine), the declared lines span
   -- the systems, and they are merged in one slice.
   resultat = nil
   with_stub_engine ->
      resultat = { I.engrave "(c4) A(f) (::)\n", 200,
         { initial: "2", initialimage: tiny_image_path() }, ".", I.dimension_options({}), "sile" }
   slices = resultat[1]
   assert_equal 2, resultat[7], "declared span"
   assert_equal 2, resultat[8], "both systems merged"
   assert_equal 1, #slices, "one slice"
   -- A single-line initial keeps every system a slice.
   with_stub_engine ->
      resultat = { I.engrave "(c4) A(f) (::)\n", 200,
         { initial: "1" }, ".", I.dimension_options({}), "sile" }
   assert_equal 1, resultat[7], "one-line span"
   assert_equal 1, resultat[8], "no merge"
   assert_equal 2, #resultat[1], "two slices"

-- ---------------------------------------------------------------------------
-- Scenarios: commands and options through the stub
-- ---------------------------------------------------------------------------

scenario "renderer-sile", ->
   calls = render_with_stub { renderer: "sile", width: "200pt" }, "(c4) U(z) (::)\n"
   assert_equal 1, #calls, "engine called"

scenario "renderer-sile-image", ->
   directory = "tmp/spec-sile/cache-sile-image"
   os.execute "rm -rf " .. directory
   options = {
      renderer: "sile"
      cache: directory
      width: "200pt"
      initial: "2"
      initialimage: tiny_image_path()
      initialxoffset: "-1"
   }
   render_with_engine options, "(c4) V(a) (::)\n"
   manifest = only_manifest directory
   fields = {}
   for field in read_file(manifest)\gmatch "%S+"
      fields[#fields + 1] = field
   assert_equal 13, #fields, "image manifest fields"
   -- Second run: manifest with image geometry (cache hit).
   render_with_engine options, "(c4) V(a) (::)\n"

scenario "initialprint", ->
   directory = "tmp/spec-sile/cache-initialprint"
   os.execute "rm -rf " .. directory
   print_path = "tmp/spec-sile/lettrine-print.png"
   write_file print_path, tiny_image_data!
   options = {
      renderer: "sile"
      cache: directory
      width: "200pt"
      initial: "2"
      initialimage: tiny_image_path()
      initialprint: print_path
   }
   -- Cache froid : le fichier d'impression est dessiné.
   render_with_engine options, "(c4) V(a) (::)\n"
   assert_equal print_path, dropcap_path_in_queue(), "initialprint cold"
   -- Cache chaud relu : il l'est encore, et changer initialprint ne change
   -- pas la clé du cache (un seul manifeste).
   other_print = "tmp/spec-sile/lettrine-print2.png"
   write_file other_print, tiny_image_data!
   options.initialprint = other_print
   render_with_engine options, "(c4) V(a) (::)\n"
   assert_equal other_print, dropcap_path_in_queue(), "initialprint warm"
   only_manifest directory
   -- Fichier introuvable : avertissement, puis repli sur initialimage.
   warnings = {}
   real_warn = SU.warn
   SU.warn = (message) -> warnings[#warnings + 1] = tostring message
   ok, failure = pcall ->
      options.initialprint = "tmp/spec-sile/absent.pdf"
      render_with_engine options, "(c4) V(a) (::)\n"
   SU.warn = real_warn
   error failure unless ok
   assert_match "lettrine d'impression introuvable", warnings[1] or "", "missing print warning"
   assert_match "%-dropcap%.png$", dropcap_path_in_queue() or "", "fallback to initialimage"
   -- Résolution à côté du GABC et données brutes refusées avec avertissement.
   assert_match "lettrine%-print%.png$",
      I.resolve_initialprint({ initialprint: print_path }, ".") or "",
      "resolve initialprint"
   warnings = {}
   SU.warn = (message) -> warnings[#warnings + 1] = tostring message
   ok, failure = pcall ->
      assert_equal nil, I.resolve_initialprint({ initialprint: tiny_image_data! }, "."),
         "raw data refused"
   SU.warn = real_warn
   error failure unless ok
   assert_match "introuvable", warnings[1] or "", "raw data warning"

scenario "renderer-direct", ->
   directory = "tmp/spec-sile/cache-direct"
   os.execute "rm -rf " .. directory
   svg = DIRECT_SVG
   with_stub_engine ( ->
      I.render_gabc "(c4) A(f) (::)\n",
         { renderer: "direct", cache: directory, width: "200pt", async: false }, gabc_self
   ), svg, { { top: 0, bottom: 40 } }
   -- The SVG slice is cached like the default renderer's, the manifest is
   -- direct's own, and the music font sits next to them: no per-system PDF.
   files = {}
   lfs = require "lfs"
   for entry in lfs.dir directory
      files[#files + 1] = entry
   has = (pattern) ->
      for entry in *files
         return true if entry\match pattern
      false
   assert_truthy has("%-1%.svg"), "SVG slice cached"
   assert_truthy has("%.direct%.manifest$"), "direct manifest"
   assert_truthy has("^music%-%x+%.ttf$"), "music font"
   assert_equal false, has("%-1%.pdf"), "no system PDF"

scenario "renderer-direct-fallback", ->
   directory = "tmp/spec-sile/cache-direct-fallback"
   os.execute "rm -rf " .. directory
   svg = '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="50">' ..
      '<g class="chantLine" transform="translate(0,10)"><circle cx="5" cy="5" r="3"/></g></svg>'
   with_stub_engine ( ->
      I.render_gabc "(c4) A(f) (::)\n",
         { renderer: "direct", cache: directory, width: "200pt", async: false }, gabc_self
   ), svg, { { top: 0, bottom: 40 } }
   -- An unsupported element falls back to the external renderer (rsvg).
   found = false
   for entry in lfs.dir directory
      found = true if entry\match "%.fallback%.pdf$"
   assert_truthy found, "fallback PDF"

scenario "renderer-direct-text", ->
   directory = "tmp/spec-sile/cache-direct-text"
   os.execute "rm -rf " .. directory
   shaped = {}
   real_shape = SILE.shaper.shapeToken
   SILE.shaper.shapeToken = (self, text, options) ->
      shaped[#shaped + 1] = {
         text: text
         family: options.family
         style: options.style
         weight: options.weight
         size: options.size
         features: options.features
      }
      real_shape self, text, options
   ok, failure = pcall ->
      with_stub_engine ( ->
         I.render_gabc "(c4) A(f) (::)\n",
            { renderer: "direct", cache: directory, width: "200pt", async: false }, gabc_self
      ), DIRECT_TEXT_SVG, { { top: 0, bottom: 40 } }
   SILE.shaper.shapeToken = real_shape
   error failure unless ok
   -- The tspan's own family wins over the <text> attribute.
   sign = nil
   for entry in *shaped
      sign = entry if entry.text\find "℣", 1, true
   assert_truthy sign, "versicle shaped"
   assert_equal "FreeSerif", sign.family, "tspan family used"
   -- A span without its own style inherits the <text> style.
   letter = nil
   for entry in *shaped
      letter = entry if entry.text == "B"
   assert_truthy letter, "styled text shaped"
   assert_equal "FreeSerif", letter.family, "text family inherited"
   assert_equal "italic", letter.style, "text style inherited"
   assert_equal 700, letter.weight, "bold text weight"
   assert_close 15, letter.size, "text style size"
   assert_match "%+smcp", letter.features, "small caps feature"
   -- Default SVG whitespace handling trims the edges of the <text>; the
   -- parser keeps what it is given and the direct renderer applies the rule.
   spaced = nil
   for entry in *shaped
      spaced = entry if entry.text\find "C", 1, true
   assert_truthy spaced, "spaced text shaped"
   assert_equal "C", spaced.text, "span text trimmed"
   -- The space between tspans is processed over the whole <text>, as the
   -- SVG spec says (librsvg trims each tspan and would glue them).
   joined = {}
   for entry in *shaped
      joined[entry.text] = true
   assert_truthy joined["son. ii."], "one space between tspans"
   assert_truthy joined["son.ii."], "no space without whitespace"
   -- A family that has the sign needs no fallback.
   lfs = require "lfs"
   fallback = false
   for entry in lfs.dir directory
      fallback = true if entry\match "%.fallback%.pdf$"
   assert_equal false, fallback, "no fallback with a full font"

scenario "renderer-direct-missing-glyph", ->
   directory = "tmp/spec-sile/cache-direct-missing"
   os.execute "rm -rf " .. directory
   warnings = {}
   real_warn = SU.warn
   SU.warn = (message) -> warnings[#warnings + 1] = tostring message
   ok, failure = pcall ->
      with_stub_engine ( ->
         I.render_gabc "(c4) A(f) (::)\n",
            { renderer: "direct", cache: directory, width: "200pt", async: false }, gabc_self
      ), DIRECT_MISSING_SVG, { { top: 0, bottom: 40 } }
   SU.warn = real_warn
   error failure unless ok
   -- ℣ has no glyph in FreeMono: the slice goes back to the external renderer.
   lfs = require "lfs"
   fallback = false
   for entry in lfs.dir directory
      fallback = true if entry\match "%.fallback%.pdf$"
   assert_truthy fallback, "missing glyph falls back"
   named = false
   for message in *warnings
      if message\match("missing glyph") and message\find("℣", 1, true) and
            message\find("FreeMono", 1, true)
         named = true
   assert_truthy named, "warning names the character and the font"

scenario "renderer-default-image", ->
   directory = "tmp/spec-sile/cache-default-image"
   os.execute "rm -rf " .. directory
   -- Strong negative offset: left overflow, the slice is widened on the left.
   options = {
      cache: directory
      width: "200pt"
      initial: "2"
      initialimage: tiny_image_path()
      initialxoffset: "-10"
   }
   render_with_engine options, "(c4) W(b) (::)\n"
   -- No overflow: the plain image branch.
   options.initialxoffset = 0
   render_with_engine options, "(c4) W(b) (::)\n"

scenario "options-engrave", ->
   -- Every non-image option at once; the stub records what the engine got.
   options = {
      notescale: 0.9
      textscale: 1.1
      lyricwidthscale: 0.96
      lyricletterspacing: 0.01
      stafflinecolor: "#e5352c"
      annotationcolor: "#0055aa"
      initial: "3"
      orthography: "original"
      barbreakpreference: 0
      textfont: "FreeSerif"
      staffsize: 0.9
      interwordspacenotes: "1mm"
   }
   calls = engrave_with_stub options, "sile"
   render = calls[1].options
   assert_equal "#e5352c", render.staff_line_color, "staff line colour"
   assert_equal "#0055aa", render.annotation_color, "annotation colour"
   assert_equal false, render.orthography_1962, "original orthography"
   assert_equal 0, render.bar_break_preference, "bar break preference"
   assert_equal "FreeSerif", render.text_font, "text font"
   assert_equal 0.96, render.lyricWidthScale, "lyric width scale"
   assert_equal 0.01, render.lyricLetterSpacing, "lyric letter spacing"
   assert_truthy render.dimensions, "dimensions"
   assert_truthy render.dimensions.staffsize, "staffsize dimension"
   -- Black and empty colours are not forwarded; defaults stay.
   calls = engrave_with_stub { stafflinecolor: "#000000", annotationcolor: "" }, "sile"
   render = calls[1].options
   assert_equal nil, render.staff_line_color, "black not forwarded"
   assert_equal nil, render.annotation_color, "empty annotation not forwarded"
   assert_equal true, render.orthography_1962, "1962 orthography"
   assert_equal 1, render.bar_break_preference, "default bar preference"
   assert_equal 1, render.lyricWidthScale, "default lyric width scale"
   assert_equal 0, render.lyricLetterSpacing, "default lyric letter spacing"
   calls = engrave_with_stub { stafflinecolor: "#000" }, "sile"
   assert_equal nil, calls[1].options.staff_line_color, "short black not forwarded"
   -- Image options reach the engine.
   calls = engrave_with_stub {
      initial: "2"
      initialimage: tiny_image_path()
      initialheight: 3
      initialmargin: 1
   }, "sile"
   render = calls[1].options
   assert_truthy render.dropCapImage, "drop cap image"
   assert_equal 3, render.dropCapImageHeight, "drop cap height"
   assert_equal 1, render.dropCapMargin, "drop cap margin"

scenario "lyric-width", ->
   -- The engine gets the scale and emits textLength/lengthAdjust on the lyric
   -- tspans (its own spec covers the geometry); the PDF rewrite is tested in
   -- spec/gabc_pdf_spec. Renderer=sile keeps the SVG readable and cheap.
   directory = "tmp/spec-sile/cache-lyric"
   os.execute "rm -rf " .. directory
   render_with_engine {
      renderer: "sile"
      cache: directory
      width: "240pt"
      lyricwidthscale: 0.96
      lyricletterspacing: 0.01
   }, "(c4) Ký(f)ri(g)e. (::)\n"
   svg = nil
   for entry in require("lfs").dir directory
      if entry\match "%-1%.svg$"
         svg = read_file directory .. "/" .. entry
   assert_truthy svg, "cached slice"
   assert_truthy svg\find('textLength=', 1, true), "textLength emitted"
   assert_truthy svg\find('lengthAdjust="spacingAndGlyphs"', 1, true), "lengthAdjust emitted"
   assert_truthy svg\find('letter-spacing=', 1, true), "letter-spacing emitted"
   -- At the defaults the engine emits neither attribute.
   directory = "tmp/spec-sile/cache-lyric-default"
   os.execute "rm -rf " .. directory
   render_with_engine { renderer: "sile", cache: directory }, "(c4) Ký(f)ri(g)e. (::)\n"
   svg = nil
   for entry in require("lfs").dir directory
      if entry\match "%-1%.svg$"
         svg = read_file directory .. "/" .. entry
   assert_truthy svg, "default cached slice"
   assert_equal nil, svg\find('textLength=', 1, true), "no textLength at the default"
   assert_equal nil, svg\find('letter-spacing=', 1, true), "no letter-spacing at the default"

scenario "targetlines", ->
   -- The bounds default to the engine's lyric width range: both directions
   -- are open, unlike the old 0.96/1 defaults.
   assert_equal 0.9, SILE.settings\get("gabc.targetlinesminscale"), "default min scale"
   assert_equal 1.1, SILE.settings\get("gabc.targetlinesmaxscale"), "default max scale"
   -- "-1" asks for one fewer than the natural count (the stub has 2). The
   -- stub never reaches a target, but the search starts from the nominal
   -- rendering and hands it back: no third render.
   engine = require "gabc_engine"
   engine.targetlines_achieved = false
   calls = with_stub_engine ->
      I.render_gabc "(c4) A(f) (::)", { targetlines: "-1", renderer: "sile" }, gabc_self
   assert_equal 2, #calls, "targetlines: base, trial"
   assert_equal 1, calls[2].options.targetlines[1], "target -1 = natural - 1"
   assert_equal 0.9, calls[2].options.targetlines_min_scale, "default min bound"
   assert_equal 1.1, calls[2].options.targetlines_max_scale, "default max bound"
   assert_equal false, SILE.scratch.gabc.targetlines_achieved, "not achieved"
   -- L'échelle de départ passe au moteur quand elle est demandée.
   calls = with_stub_engine ->
      I.render_gabc "(c4) A(f) (::)", { targetlines: 3, targetlinesscale: 0.95, renderer: "sile" }, gabc_self
   assert_equal 0.95, calls[1].options.targetlines_start_scale, "start scale forwarded"

scenario "survey", ->
   -- survey=true fills SILE.scratch.gabc.series from the engine and inserts
   -- nothing; the series is cached by key, bounds included.
   assert_equal false, SILE.settings\get("gabc.survey"), "default survey"
   assert_equal 24, SILE.settings\get("gabc.surveymaxpasses"), "default survey budget"
   directory = "tmp/spec-sile/cache-survey"
   os.execute "rm -rf " .. directory
   options = {
      survey: true
      cache: directory
      width: "200pt"
      targetlinesminscale: 0.95
      targetlinesmaxscale: 1.05
      surveymaxpasses: 9
   }
   SILE.typesetter\chuck!
   queue_before = #SILE.typesetter.state.outputQueue
   calls = with_stub_engine ->
      I.render_gabc "(c4) A(f) (::)\n", options, gabc_self
   assert_equal 0, #calls, "survey must not engrave systems"
   assert_equal 1, #stub_surveys, "one survey call"
   survey = stub_surveys[1]
   assert_equal true, survey.options.targetlines_survey, "survey option forwarded"
   assert_equal 0.95, survey.options.targetlines_min_scale, "survey min bound"
   assert_equal 1.05, survey.options.targetlines_max_scale, "survey max bound"
   assert_equal 9, survey.options.survey_max_passes, "survey budget"
   assert_equal 2, #SILE.scratch.gabc.series, "series exposed"
   assert_equal 0.96328125, SILE.scratch.gabc.series[2].scale, "series scale"
   assert_equal 7, SILE.scratch.gabc.series_passes, "passes exposed"
   assert_equal queue_before, #SILE.typesetter.state.outputQueue,
      "survey inserted a node"
   -- Cache hit: same key, series read back from the .series file.
   with_stub_engine ->
      I.render_gabc "(c4) A(f) (::)\n", options, gabc_self
   assert_equal 0, #stub_surveys, "cached survey recomputed"
   assert_equal 2, #SILE.scratch.gabc.series, "cached series"
   assert_equal 0.96328125, SILE.scratch.gabc.series[2].scale, "cached scale"
   -- The bounds are part of the key: new bounds survey again.
   options.targetlinesmaxscale = 1.06
   with_stub_engine ->
      I.render_gabc "(c4) A(f) (::)\n", options, gabc_self
   assert_equal 1, #stub_surveys, "bounds not in the cache key"

scenario "targetlines scale", ->
   -- targetlinesscale enters the cache key like the other numeric options,
   -- and the series file round-trips the number exactly: the host reads the
   -- scale from SILE.scratch.gabc.series whatever its origin.
   directory = "tmp/spec-sile/cache-targetlines-scale"
   os.execute "rm -rf " .. directory
   options = { renderer: "sile", cache: directory }
   calls = with_stub_engine ->
      I.render_gabc "(c4) A(f) (::)\n", options, gabc_self
   assert_equal 1, #calls, "first engrave"
   count = ->
      total = 0
      for entry in require("lfs").dir directory
         total += 1 if entry\match "%.manifest$"
      total
   assert_equal 1, count!, "one manifest after the first engrave"
   calls = with_stub_engine ->
      I.render_gabc "(c4) A(f) (::)\n", { renderer: "sile", cache: directory }, gabc_self
   assert_equal 0, #calls, "same key hits the cache"
   assert_equal 1, count!, "still one manifest"
   options.targetlinesscale = 0.96328125
   calls = with_stub_engine ->
      I.render_gabc "(c4) A(f) (::)\n", options, gabc_self
   assert_equal 1, #calls, "targetlinesscale enters the key"
   -- A survey writes the series; read back, it must give the same doubles so
   -- that a render seeded from either one shares its cache key.
   survey_options = { survey: true, cache: directory, width: "200pt" }
   with_stub_engine ->
      I.render_gabc "(c4) A(f) (::)\n", survey_options, gabc_self
   computed = SILE.scratch.gabc.series[2].scale
   with_stub_engine ->
      I.render_gabc "(c4) A(f) (::)\n", survey_options, gabc_self
   reread = SILE.scratch.gabc.series[2].scale
   assert_equal computed, reread, "series scale round-trips exactly"
   seeded = { renderer: "sile", cache: directory, width: "200pt", targetlinesscale: computed }
   with_stub_engine ->
      I.render_gabc "(c4) A(f) (::)\n", seeded, gabc_self
   seeded.targetlinesscale = reread
   calls = with_stub_engine ->
      I.render_gabc "(c4) A(f) (::)\n", seeded, gabc_self
   assert_equal 0, #calls, "computed and re-read series share the key"

scenario "async-variants", ->
   -- The worker prewarm surveys each bounds set and engraves every reachable
   -- count but the nominal, with the same bounds and budget the synchronous
   -- host uses.
   directory = "tmp/spec-sile/cache-variants"
   os.execute "rm -rf " .. directory
   SILE.typesetter\chuck!
   task = {
      source: "(c4) V(f)ar(::)\n"
      options: { renderer: "sile", cache: directory, async: false }
      variants: {
         { min: 0.95, max: 1.05, passes: 9 }
         { min: 0.92, max: 1.08 }
      }
      width: 200
   }
   SILE.scratch.gabc = { systemes: 2 }
   calls = with_stub_engine ->
      I.prewarm_variants task, gabc_self
   assert_equal 2, #stub_surveys, "one survey per bounds set"
   assert_equal true, stub_surveys[1].options.targetlines_survey, "survey mode"
   assert_equal 0.95, stub_surveys[1].options.targetlines_min_scale, "survey min"
   assert_equal 1.05, stub_surveys[1].options.targetlines_max_scale, "survey max"
   assert_equal 9, stub_surveys[1].options.survey_max_passes, "survey budget"
   assert_equal 0.92, stub_surveys[2].options.targetlines_min_scale, "extended min"
   assert_equal 1.08, stub_surveys[2].options.targetlines_max_scale, "extended max"
   assert_equal 24, stub_surveys[2].options.survey_max_passes, "default budget"
   -- STUB_SERIES = { 2, 3 }: the nominal (2) is skipped, 3 is engraved with
   -- the bounds of its set (the targetlines trial alone: it starts from the
   -- nominal rendering and the stub does not report the target as achieved,
   -- so its base render is kept). The extended set repeats the same counts
   -- and renders none of them again.
   assert_equal 1, #calls, "one variant, one engine render"
   assert_equal 3, calls[1].options.targetlines[1], "variant target"
   assert_equal 0.95, calls[1].options.targetlines_min_scale, "variant min"
   assert_equal 1.05, calls[1].options.targetlines_max_scale, "variant max"
   -- La série de la sonde donne l'échelle de départ de la recherche.
   assert_equal 0.96328125, calls[1].options.targetlines_start_scale, "variant start scale"
   -- No asyncvariants: nothing to warm.
   task.variants = {}
   calls = with_stub_engine ->
      I.prewarm_variants task, gabc_self
   assert_equal 0, #stub_surveys, "no survey without variants"
   assert_equal 0, #calls, "no engraving without variants"

scenario "survey-real", ->
   -- End to end with the real engine: the series reaches the host and
   -- nothing is typeset. A small budget keeps the extra layouts cheap.
   SILE.typesetter\chuck!
   engrave {
      survey: true
      surveymaxpasses: 4
      cache: "none"
      width: "120pt"
   }, "(c4) A(f) (::)\n"
   series = SILE.scratch.gabc.series
   assert_truthy series and #series > 0, "real survey series"
   entry = series[1]
   assert_truthy entry.lines and entry.scale and entry.width and entry.height,
      "real survey entry fields"
   assert_equal 0, #SILE.typesetter.state.outputQueue, "real survey inserted nodes"

scenario "lyric-scale-report", ->
   -- The applied scale and the targetlines result are reported to the host
   -- and kept in the manifest, so a cache hit reports them too.
   directory = "tmp/spec-sile/cache-lyric-report"
   os.execute "rm -rf " .. directory
   options = { renderer: "sile", cache: directory, width: "240pt", lyricwidthscale: 0.96 }
   render_with_engine options, "(c4) M(i) (::)\n"
   assert_near 0.96, SILE.scratch.gabc.lyric_width_scale, 1e-9, "reported lyric scale"
   assert_equal false, SILE.scratch.gabc.targetlines_achieved, "no targetlines"
   manifest = only_manifest directory
   fields = {}
   for field in read_file(manifest)\gmatch "%S+"
      fields[#fields + 1] = field
   assert_equal "0.960000", fields[#fields - 4], "manifest lyric scale"
   assert_equal "0", fields[#fields - 3], "manifest targetlines result"
   assert_equal "1", fields[#fields - 2], "manifest word-end flag"
   assert_equal "1", fields[#fields - 1], "manifest drop cap systems"
   assert_equal "1", fields[#fields], "manifest drop cap merge"
   SILE.scratch.gabc.lyric_width_scale = nil
   render_with_engine options, "(c4) M(i) (::)\n"
   assert_near 0.96, SILE.scratch.gabc.lyric_width_scale, 1e-9,
      "reported scale on a cache hit"

scenario "fontsize", ->
   engine = require "gabc_engine"
   -- engine: the engine's own base sizes (12/18).
   engrave_with_stub { fontsize: "engine" }, "sile"
   assert_equal nil, engine.base_staff, "engine fontsize: base staff"
   assert_equal nil, engine.base_text, "engine fontsize: base text"
   -- document (default): follows font.size, here 20pt (as \font[size=20pt]).
   SILE.settings\pushState!
   SILE.settings\set "font.size", SU.cast("measurement", "20pt")
   engrave_with_stub {}, "sile"
   SILE.settings\popState!
   assert_close 160 / 9, engine.base_staff, "document fontsize: base staff"
   assert_close 80 / 3, engine.base_text, "document fontsize: base text"
   -- An explicit SILE length: 12pt text, staff at 12/18 of it.
   engrave_with_stub { fontsize: "12pt" }, "sile"
   assert_close 32 / 3, engine.base_staff, "explicit fontsize: base staff"
   assert_close 16, engine.base_text, "explicit fontsize: base text"
   -- An invalid value is reported, not silently ignored.
   expect_error "invalid fontsize", "invalid fontsize", ->
      engrave_with_stub { fontsize: "nimporte" }, "sile"

scenario "options-render-gabc", ->
   directory = "tmp/spec-sile/cache-options"
   os.execute "rm -rf " .. directory
   -- Width as a number, then as a percentage (the "%" -> "%fw" branch).
   render_with_stub { renderer: "sile", cache: directory, width: "60%" }, "(c4) H(m) (::)\n"
   -- Empty values fall back or disable.
   render_with_stub {
      renderer: "sile"
      width: ""
      stafflinecolor: ""
      annotationcolor: ""
      initial: ""
      initialimage: ""
      textfont: ""
   }, "(c4) G(l) (::)\n"
   -- initial forms and the header fallback.
   render_with_stub { renderer: "sile", initial: "auto" }, "initial-style: 2;\n%%\n(c4) J(o) (::)\n"
   render_with_stub { renderer: "sile", initial: "none" }, "(c4) K(p) (::)\n"
   render_with_stub { renderer: "sile", initial: 0 }, "(c4) L(q) (::)\n"
   render_with_stub { renderer: "sile", initial: 2 }, "(c4) M(r) (::)\n"

scenario "multi-system", ->
   directory = "tmp/spec-sile/cache-multi"
   os.execute "rm -rf " .. directory
   source = "(c4) Ký(f)ri(g)e(gh) e(f)lé(hg)i(g)son.(f) (::)\n"
   -- Two systems; preference 0 gives no penalty, preference 1 grades the bar.
   render_with_stub { renderer: "sile", cache: directory, pagebreakpreference: 0 }, source
   render_with_stub { renderer: "sile", cache: directory, pagebreakpreference: 1 }, source

scenario "page-break-glue", ->
   -- The glue after a system must stretch the whole frame: any break that
   -- fits is then cheap for the page builder (1pt left every break
   -- "deplorable" and the frame overflowed), without justifying the systems
   -- apart.
   SILE.typesetter\chuck!
   engrave { renderer: "sile" }, "(c4) A(f) (::)\n"
   target = SILE.typesetter.frame\getTargetLength!\tonumber!
   glue = break_glue_in_queue!
   assert_truthy glue, "glue after a system"
   assert_close target, glue.height.stretch\tonumber!, "break glue stretch"
   glue\adjustGlue 50
   assert_equal 0, glue.adjustment\tonumber!, "break glue is not adjusted"

scenario "page-break-fills-frame", ->
   -- A page 60% full followed by a system that cannot fit must break after
   -- the first system instead of overflowing the frame.
   SILE.typesetter\chuck!
   engrave { renderer: "sile" }, "(c4) A(f) (::)\n"
   target = SILE.typesetter.frame\getTargetLength!\tonumber!
   glue = break_glue_in_queue!
   vboxlist = {
      tall_vbox target * 0.6
      glue
      SILE.types.node.penalty { penalty: 0 }
      tall_vbox target * 0.5
      glue
      SILE.types.node.penalty { penalty: 0 }
   }
   page = SILE.pagebuilder\findBestBreak {
      vboxlist: vboxlist
      target: SILE.types.length target
   }
   assert_truthy page, "page break accepted"
   height = 0
   for node in *page
      if node.is_vbox
         height += node.height\tonumber! + node.depth\tonumber!
   assert_truthy (height <= target), "page fits the frame"

-- ---------------------------------------------------------------------------
-- Scenarios: cache
-- ---------------------------------------------------------------------------

scenario "cache-hit", ->
   directory = "tmp/spec-sile/cache-hit"
   os.execute "rm -rf " .. directory
   render_with_stub { renderer: "sile", cache: directory }, "(c4) X(c) (::)\n"
   render_with_stub { renderer: "sile", cache: directory }, "(c4) X(c) (::)\n"

scenario "cache-lyric-key", ->
   directory = "tmp/spec-sile/cache-lyric-key"
   os.execute "rm -rf " .. directory
   count = ->
      total = 0
      for entry in require("lfs").dir directory
         total += 1 if entry\match "%.manifest$"
      total
   options = { renderer: "sile", cache: directory }
   render_with_stub options, "(c4) Ak(q) (::)\n"
   render_with_stub options, "(c4) Ak(q) (::)\n"
   assert_equal 1, count!, "same options, cache hit"
   options.lyricwidthscale = 0.96
   render_with_stub options, "(c4) Ak(q) (::)\n"
   assert_equal 2, count!, "lyric width scale in the key"
   options.lyricletterspacing = 0.01
   render_with_stub options, "(c4) Ak(q) (::)\n"
   assert_equal 3, count!, "lyric letter spacing in the key"

scenario "cache-engine-digest", ->   -- The engine/package fingerprint is part of the key: the same digest
   -- hits the cache, a different one misses it.
   directory = "tmp/spec-sile/cache-digest"
   os.execute "rm -rf " .. directory
   options = { renderer: "sile", cache: directory }
   fingerprint = require "gabc_engine_digest"
   real_digest = fingerprint.digest
   fingerprint.digest = -> "digest-a"
   render_with_stub options, "(c4) W(k) (::)\n"
   first = only_manifest directory
   render_with_stub options, "(c4) W(k) (::)\n"
   same_key = only_manifest(directory) == first
   fingerprint.digest = -> "digest-b"
   render_with_stub options, "(c4) W(k) (::)\n"
   fingerprint.digest = real_digest
   manifests = 0
   for entry in require("lfs").dir directory
      manifests += 1 if entry\match "%.manifest$"
   assert_equal true, same_key, "same digest, same key"
   assert_equal 2, manifests, "different digest, different key"

scenario "cache-incomplete", ->
   directory = "tmp/spec-sile/cache-incomplete"
   os.execute "rm -rf " .. directory
   options = { renderer: "sile", cache: directory }
   render_with_stub options, "(c4) Y(d) (::)\n"
   -- Remove one system file: the manifest is no longer complete.
   os.execute "rm -f " .. directory .. "/*-1.svg"
   render_with_stub options, "(c4) Y(d) (::)\n"

scenario "cache-empty-manifest", ->
   directory = "tmp/spec-sile/cache-empty"
   os.execute "rm -rf " .. directory
   options = { renderer: "sile", cache: directory }
   render_with_stub options, "(c4) Z(e) (::)\n"
   write_file only_manifest(directory), ""
   render_with_stub options, "(c4) Z(e) (::)\n"

scenario "cache-missing-fields", ->
   directory = "tmp/spec-sile/cache-fields"
   os.execute "rm -rf " .. directory
   options = { renderer: "sile", cache: directory }
   render_with_stub options, "(c4) Aa(f) (::)\n"
   manifest = only_manifest directory
   fields = {}
   for field in read_file(manifest)\gmatch "%S+"
      fields[#fields + 1] = field
   -- Drop the left overflow: it falls back to 0.
   write_file manifest, "#{fields[1]} -"
   render_with_stub options, "(c4) Aa(f) (::)\n"
   -- Image fields partly missing: the defaults are 0.
   directory = "tmp/spec-sile/cache-fields-image"
   os.execute "rm -rf " .. directory
   options = { renderer: "sile", cache: directory, initial: "2", initialimage: tiny_image_path() }
   render_with_engine options, "(c4) Ab(g) (::)\n"
   manifest = only_manifest directory
   fields = {}
   for field in read_file(manifest)\gmatch "%S+"
      fields[#fields + 1] = field
   write_file manifest, "#{fields[1]} 0 #{fields[3]}"
   render_with_engine options, "(c4) Ab(g) (::)\n"

scenario "cache-none", ->
   -- No manifest: the default tmp-gabc directory is used.
   render_with_stub { renderer: "sile", cache: "none" }, "(c4) Ac(h) (::)\n"

scenario "cache-directory", ->
   assert_equal true, I.ensure_directory("tmp/spec-sile"), "existing directory"
   assert_equal true, I.ensure_directory("tmp/spec-sile/newdir"), "created directory"
   assert_equal true, I.ensure_directory("tmp/spec-sile/newdir/deep"), "created subdirectory"
   expect_error "cannot create cache directory", "uncreatable directory", ->
      I.ensure_directory "tmp/spec-sile/no-parent/dir"

scenario "async-options", ->
   assert_equal true, I.async_enabled({ async: true }), "async true"
   assert_equal true, I.async_enabled({ async: "1" }), "async string"
   assert_equal false, I.async_enabled({ async: false }), "async false"
   assert_equal 2, I.jobs_count({ jobs: 2 }), "jobs"
   assert_equal 9, I.lyric_length("(c4) Al(f)le(g)lú(h)ia.(g) (::)\n"), "lyric length"
   real_getenv = os.getenv
   os.getenv = (name) -> if name == "GABC_ASYNC" then "1" else real_getenv name
   from_env = I.async_enabled {}
   os.getenv = real_getenv
   assert_equal true, from_env, "async from GABC_ASYNC"

scenario "async-provisional", ->
   -- A cache miss is queued instead of engraved, and a provisional box is
   -- inserted. Workers are not spawned: the queue and os.execute are faked.
   directory = "tmp/spec-sile/cache-async"
   os.execute "rm -rf " .. directory
   async = require "gabc_async"
   queued = {}
   real_enqueue = async.enqueue
   async.enqueue = (dir, task) ->
      queued[#queued + 1] = task
      true
   real_execute = os.execute
   os.execute = -> 0
   render_with_stub { renderer: "sile", cache: directory, async: true,
      initialprint: "lettrine.pdf", asyncvariants: "0.95:1.05 0.92:1.08:7" },
      "(c4) As(y)nc(::)\n"
   os.execute = real_execute
   async.enqueue = real_enqueue
   -- Drop the pool state so the finish hook does not wait for the fake pool.
   index = upvalue_index I.start_pool, "async_state"
   debug.setupvalue I.start_pool, index, nil
   assert_equal 1, #queued, "one task queued"
   assert_match "^%x+$", queued[1].key, "task key"
   assert_equal false, queued[1].options.async, "worker stays synchronous"
   assert_equal "sile", queued[1].options.renderer, "options transmitted"
   assert_equal "lettrine.pdf", queued[1].options.initialprint,
      "initialprint transmitted"
   assert_equal "FreeSerif", queued[1].font.family, "font family transmitted"
   assert_equal 2, #queued[1].variants, "variants transmitted"
   assert_equal 0.95, queued[1].variants[1].min, "variant min"
   assert_equal 1.05, queued[1].variants[1].max, "variant max"
   assert_equal 7, queued[1].variants[2].passes, "variant budget"

-- ---------------------------------------------------------------------------
-- Scenarios: expected errors
-- ---------------------------------------------------------------------------

SVG = '<svg xmlns="http://www.w3.org/2000/svg" width="10" height="10" viewBox="0 0 10 10"><path d="M0 0 L1 1"/></svg>'

scenario "errors-source", ->
   -- SILE.call turns a nil content into {}, so call the command directly.
   expect_error "empty GABC source", "nil content", ->
      SILE.Commands["gabc"] {}, nil
   expect_error "empty GABC source", "blank content", ->
      engrave {}, "   \n"
   expect_error "bad gabc", "engine error", ->
      with_stub_engine (-> I.render_gabc "(c4) Err(f) (::)\n", {}, gabc_self, nil), false, nil, "bad gabc"
   expect_error "invalid orthography", "bad orthography", ->
      render_with_stub { renderer: "sile", orthography: "bogus" }, "(c4) T(y) (::)\n"
   expect_error "invalid initial value", "invalid initial", ->
      render_with_stub { renderer: "sile", initial: "abc" }, "(c4) N(s) (::)\n"

scenario "errors-rsvg", ->
   -- No rsvg-convert: the cached check is reset and os.execute says no.
   real_execute = os.execute
   index = upvalue_index I.have_rsvg, "rsvg_checked"
   debug.setupvalue I.have_rsvg, index, nil
   os.execute = -> false
   expect_error "rsvg%-convert not found", "missing rsvg", ->
      I.system_pdf SVG, "tmp/spec-sile/x.svg", "tmp/spec-sile/x.pdf", "auto"
   -- Cached negative answer.
   assert_equal false, I.have_rsvg!, "cached missing rsvg"
   -- rsvg-convert fails.
   debug.setupvalue I.have_rsvg, index, true
   os.execute = (command) ->
      return 1 if tostring(command)\match "rsvg%-convert"
      real_execute command
   expect_error "rsvg%-convert failed", "failing rsvg", ->
      I.system_pdf SVG, "tmp/spec-sile/x.svg", "tmp/spec-sile/x.pdf", "auto"
   os.execute = real_execute
   debug.setupvalue I.have_rsvg, index, nil

scenario "errors-gs", ->
   real_execute = os.execute
   index = upvalue_index I.have_rsvg, "rsvg_checked"
   debug.setupvalue I.have_rsvg, index, true
   os.execute = (command) ->
      return 1 if tostring(command)\match "^gs "
      real_execute command
   expect_error "Ghostscript failed", "failing gs", ->
      I.system_pdf SVG, "tmp/spec-sile/x.svg", "tmp/spec-sile/x.pdf", "auto"
   os.execute = real_execute
   debug.setupvalue I.have_rsvg, index, nil

scenario "run-branches", ->
   real_execute = os.execute
   os.execute = -> true
   ok, status = I.run "true"
   assert_equal true, ok, "run true result"
   assert_equal true, status, "run true status"
   os.execute = -> false
   ok, status = I.run "false"
   assert_equal false, ok, "run false result"
   assert_equal false, status, "run false status"
   os.execute = real_execute

-- ---------------------------------------------------------------------------
-- Scenarios: helpers
-- ---------------------------------------------------------------------------

scenario "helpers-width", ->
   SILE.settings\pushState!
   SILE.settings\set "gabc.width", nil
   frame = I.frame_width_pt!
   assert_equal frame, I.width_pt({}), "frame width"
   SILE.settings\set "gabc.width", "120pt"
   assert_equal 120, I.width_pt({}), "width from setting"
   SILE.settings\set "gabc.width", ""
   assert_equal frame, I.width_pt({}), "empty width"
   SILE.settings\set "gabc.width", nil
   assert_equal frame, I.width_pt({}), "nil width"
   SILE.settings\popState!
   assert_equal 100, I.width_pt({ width: "100pt" }), "explicit width"
   expected = SU.cast("measurement", "60%fw")\tonumber!
   assert_equal expected, I.width_pt({ width: "60%" }), "percentage width"

scenario "helpers-cache", ->
   assert_equal nil, I.cache_directory({ cache: "none" }), "cache none"
   assert_equal nil, I.cache_directory({ cache: "" }), "cache empty"
   assert_equal nil, I.cache_directory({ cache: "false" }), "cache false"
   assert_equal "somewhere", I.cache_directory({ cache: "somewhere" }), "cache path"
   assert_equal true, I.file_exists("tmp/spec-sile"), "file exists"
   assert_equal false, I.file_exists("tmp/spec-sile/nope"), "file missing"

scenario "helpers-sources", ->
   source_path = tiny_image_path()
   data = tiny_image_data!
   base_dir = source_path\match "^(.*)/[^/]*$"
   file_name = source_path\match "([^/]*)$"
   assert_equal data, I.read_image_source(data, nil), "raw image data"
   from_base, path = I.read_image_source file_name, base_dir
   assert_equal data, from_base, "image next to the GABC"
   assert_equal source_path, path, "image path"
   from_sile = I.read_image_source source_path, nil
   assert_equal data, from_sile, "image resolved by SILE"
   assert_equal nil, I.read_image_source("nope.png", nil), "missing image"
   -- Base directory empty and SILE resolving nothing: the bare path is read.
   real_resolve = SILE.resolveFile
   SILE.resolveFile = -> nil
   from_cwd = I.read_image_source source_path, ""
   SILE.resolveFile = real_resolve
   assert_equal data, from_cwd, "image from the current directory"

scenario "helpers-image-loader", ->
   source_path = tiny_image_path()
   base_dir = source_path\match "^(.*)/[^/]*$"
   file_name = source_path\match "([^/]*)$"
   loader = I.image_loader base_dir, {}
   assert_equal nil, loader(42), "non-string image"
   assert_equal nil, loader("   "), "blank image"
   assert_equal nil, loader("nope.png"), "missing image"
   assert_equal nil, loader("examples/P.webp"), "undecodable image"
   image = loader file_name
   assert_truthy image, "decoded image"
   assert_match "^data:image/png;base64,", image.href, "image href"
   -- Default options (nil), raw data and mask options.
   plain = I.image_loader base_dir, nil
   assert_truthy plain(tiny_image_data!), "raw image"
   tuned = I.image_loader base_dir, { initialthreshold: 200, initialopening: 0.05 }
   assert_truthy tuned(file_name), "tuned image"
   assert_equal "", I.image_cache_key({}, nil), "no image key"
   key = I.image_cache_key { initialimage: source_path }, "."
   escaped_path = source_path\gsub "%p", "%%%0"
   assert_match "^" .. escaped_path .. ":", key, "image key"
   assert_equal "nope.png", I.image_cache_key({ initialimage: "nope.png" }, "."), "missing image key"

scenario "helpers-pdf-image-loader", ->
   path = "spec/fixtures/lettrine-jpx-smask.pdf"
   loader = I.image_loader "", {}
   image = loader path
   assert_truthy image, "decoded PDF lettrine"
   assert_equal 713, image.width, "PDF width"
   assert_equal 1033, image.height, "PDF height"
   assert_match "^data:application/pdf;base64,", image.href, "PDF href"
   raw_image = loader read_file path
   assert_truthy raw_image, "raw PDF data"
   assert_equal image.href, raw_image.href, "raw PDF href"

scenario "special-chars", ->
   directory = "tmp/spec-sile/cache-special"
   os.execute "rm -rf " .. directory
   render_with_stub { renderer: "sile", cache: directory }, "(c4) <sp>V/</sp> Dó(f)mi(g)nus.(h) (::)\n"
   svg = nil
   for entry in require("lfs").dir directory
      if entry\match "%-1%.svg$"
         svg = read_file directory .. "/" .. entry
   assert_truthy svg, "cached slice"
   assert_truthy svg\find("℣.", 1, true), "versicle sign recomposed"
   assert_truthy svg\find("℟.", 1, true), "response sign recomposed"
   assert_truthy svg\find("font-family: 'FreeSerif'", 1, true), "text family kept"
   assert_truthy (not svg\find("Exsurge Characters", 1, true)), "Exsurge family dropped"
   assert_truthy svg\find("fill: #d00", 1, true), "rubric colour kept"

-- Advance of `text` shaped in `family` at `size`, as init.moon measures it.
text_advance = (family, size, text) ->
   options = SILE.font.loadDefaults { family: family, size: size, weight: 400, style: "normal" }
   options.family = family
   options.filename = nil
   width = 0
   for item in *SILE.shaper\shapeToken text, options
      width += item.width
   width

-- The versicle/response span is laid out as "V."/"R." under the engine's own
-- sign family but drawn as ℣/℟ in the family fontconfig picks: the advance
-- reserved for it must be the advance of what is drawn, or the next syllable
-- (spaced from the reserved width) overlaps the sign.
scenario "special-chars-measure", ->
   directory = "tmp/spec-sile/cache-special-measure"
   os.execute "rm -rf " .. directory
   render_with_engine { renderer: "sile", cache: directory, textfont: "FreeMono", width: "240pt" },
      "(c4) <sp>V/</sp>. Ut(d) <sp>R/</sp>. Ut(d) (::)\n"
   svg = nil
   for entry in require("lfs").dir directory
      if entry\match "%-1%.svg$"
         svg = read_file directory .. "/" .. entry
   assert_truthy svg, "cached slice"
   checked = 0
   previous_end = nil
   -- Walk the tags in order to know the translate of the notation group that
   -- holds each text element: the x attributes are relative to it.
   offsets = {}
   pos = 1
   while true
      start, stop, closing, tag = svg\find "<(/?)(%a+)[^>]*>", pos
      break unless start
      next_pos = stop + 1
      if tag == "g"
         if closing == "/"
            table.remove offsets
         else
            x = svg\sub(start, stop)\match 'transform="translate%(([^,]+),'
            offsets[#offsets + 1] = tonumber(x) or 0
      elseif tag == "text" and closing != "/"
         close_start = assert svg\find("</text>", stop + 1, true)
         attrs = svg\sub start, stop
         body = svg\sub stop + 1, close_start - 1
         next_pos = close_start + 7
         relative_x = tonumber attrs\match ' x="([^"]+)"'
         offset = 0
         for value in *offsets
            offset += value
         text_x = offset + relative_x
         size = tonumber attrs\match 'font%-size="([^"]+)"'
         text_family = attrs\match 'font%-family="([^"]+)"'
         sign = body\match "([℣℟])%."
         if sign
            first_attrs, first_text = body\match "<tspan([^>]*)>(.-)</tspan>"
            next_attrs = body\match "<tspan[^>]*>.-</tspan><tspan([^>]*)>"
            next_x = next_attrs and tonumber next_attrs\match ' x="([^"]+)"'
            drawn_family = first_attrs\match "font%-family: '([^']+)'"
            assert_truthy next_x, "explicit x after #{sign}"
            assert_truthy drawn_family, "drawn family of #{sign}"
            -- Reserved: sign + the leading space of the next span, measured
            -- in its own (text) family. Drawn: the same, recomposed.
            reserved = next_x - relative_x
            drawn = text_advance(drawn_family, size, first_text) +
               text_advance(text_family, size, " ")
            assert_near drawn, reserved, 0.01, "reserved advance of #{sign}"
            assert_truthy next_x >= relative_x + text_advance(drawn_family, size, first_text) - 0.01,
               "text after #{sign} does not overlap it"
            if previous_end
               assert_truthy text_x >= previous_end - 0.01,
                  "#{sign} starts after the previous lyric"
            checked += 1
         -- End of this text element, in absolute coordinates, for the next.
         previous_end = text_x
         for span_attrs, span_text in body\gmatch "<tspan([^>]*)>(.-)</tspan>" do
            family = span_attrs\match "font%-family: '([^']+)'" or text_family
            previous_end += text_advance family, size, span_text
      pos = next_pos
   assert_equal 2, checked, "both signs checked"

-- Ligne réelle de l'Introït Gaudete : « co, » et « gau » sont séparés par une
-- barre sans parole. keepWithinStaffRight reprenait l'espace de cette barre et
-- soudait les deux mots dans le vrai rendu SILE, alors que l'espace mesurée
-- par le moteur était correcte. On lit les positions dans le SVG gravé et on
-- mesure l'écart avec la police réelle.
scenario "lyric-word-gap", ->
   directory = "tmp/spec-sile/cache-word-gap"
   os.execute "rm -rf " .. directory
   render_with_engine {
      cache: directory
      width: "300pt"
      fontsize: "engine"
      staffsize: 0.643
      textscale: 0.857
      spacelinestext: 1.6
      spacebetweensystems: 0.4
      orthography: "1962"
      textfont: "FreeSerif"
   }, read_file "spec/sile/gaudete-1225-11.gabc"
   svg = nil
   for entry in require("lfs").dir directory
      if entry\match "%.svg$"
         slice = read_file directory .. "/" .. entry
         if slice\find(">co,<", 1, true) and slice\find(">gau<", 1, true)
            svg = slice
   assert_truthy svg, "système contenant « co, » et « gau »"
   positions = {}
   offsets = {}
   pos = 1
   while true
      start, stop, closing, tag = svg\find "<(/?)(%a+)[^>]*>", pos
      break unless start
      next_pos = stop + 1
      if tag == "g"
         if closing == "/"
            table.remove offsets
         else
            x = svg\sub(start, stop)\match 'transform="translate%(([^,]+),'
            offsets[#offsets + 1] = tonumber(x) or 0
      elseif tag == "text" and closing != "/"
         close_start = assert svg\find("</text>", stop + 1, true)
         attrs = svg\sub start, stop
         body = svg\sub stop + 1, close_start - 1
         next_pos = close_start + 7
         relative_x = tonumber attrs\match ' x="([^"]+)"'
         offset = 0
         for value in *offsets
            offset += value
         family = attrs\match 'font%-family="([^"]+)"'
         size = tonumber attrs\match 'font%-size="([^"]+)"'
         first = body\match "<tspan[^>]*>(.-)</tspan>"
         if first == "co," or first == "gau"
            positions[first] = { x: offset + relative_x, size: size, family: family }
      pos = next_pos
   assert_truthy positions["co,"], "« co, » introuvable"
   assert_truthy positions["gau"], "« gau » introuvable"
   co = positions["co,"]
   gau = positions["gau"]
   space = text_advance gau.family, gau.size, " "
   gap = gau.x - co.x - text_advance(co.family, co.size, "co,")
   assert_truthy gap + 0.01 >= space, "mots soudés : écart #{gap} < espace #{space}"

scenario "helpers-font", ->
   font = I.sile_font "FreeSerif"
   assert_match "FreeSerif", font.family, "font family"
   assert_equal font, I.sile_font("FreeSerif"), "font cache"
   -- Empty request: gabc.textfont, then the document font.
   SILE.settings\pushState!
   SILE.settings\set "gabc.textfont", ""
   assert_truthy I.sile_font(""), "document font"
   SILE.settings\set "gabc.textfont", "FreeSerif"
   assert_truthy I.sile_font(nil), "textfont setting"
   SILE.settings\popState!

scenario "helpers-orthography-initial", ->
   assert_equal true, I.orthography_1962({}), "default orthography"
   assert_equal true, I.orthography_1962({ orthography: "1962" }), "1962"
   assert_equal false, I.orthography_1962({ orthography: "original" }), "original"
   expect_error "invalid orthography", "bad orthography helper", ->
      I.orthography_1962 { orthography: "x" }
   assert_equal 3, I.drop_cap_lines({ initialheight: 2.5 }, ""), "explicit height"
   assert_equal 1, I.drop_cap_lines({ initial: "auto" }, ""), "auto, no header"
   assert_equal 2, I.drop_cap_lines({ initial: "auto" }, "initial-style: 2;\n%%\n"), "auto, header"
   assert_equal 1, I.drop_cap_lines({ initial: "none" }, ""), "none"
   assert_equal 1, I.drop_cap_lines({ initial: "false" }, ""), "false"
   assert_equal 1, I.drop_cap_lines({ initial: 0 }, ""), "zero"
   assert_equal 3, I.drop_cap_lines({ initial: "3" }, ""), "number"
   assert_equal 1, I.drop_cap_lines({ initial: "abc" }, ""), "invalid number"

scenario "provider", ->
   deps = I.provider ".", {}
   assert_truthy deps.load_font, "provider font"
   assert_truthy deps.load_image, "provider image"
   assert_equal "text", deps.tr("text"), "provider tr"
   deps.log.warn "warned"
   deps.log.info "informed"

-- ---------------------------------------------------------------------------
-- Entry point
-- ---------------------------------------------------------------------------

run_tests = ->
   I = collect_internals SILE.packages.gabc.registerCommands
   gabc_self = SILE.documentState.documentClass.packages.gabc
   run_scenarios!
   -- Ship the pending lines so the outputYourself closures of insert_system
   -- run now, while the coverage hook may still be active.
   SILE.typesetter\chuck!
   handle = _G.GABC_LINECOV_HANDLE
   if handle
      _G.GABC_LINECOV_HANDLE = nil
      handle.stop!
      handle.write os.getenv("GABC_LINECOV_STATS") or "luacov.stats.out"

package.registerCommands = (self) ->
   self\registerCommand "runinitspec", ((_, _) -> run_tests!), "Runs the init.moon SILE spec"

package
