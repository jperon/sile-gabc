local base = require("packages.base")
local package = pl.class(base)
package._name = "gabc_spec"
local fail
fail = function(message)
  return SU.error("init spec: " .. message)
end
local assert_equal
assert_equal = function(expected, actual, label)
  if expected ~= actual then
    return fail(tostring(label) .. ": expected " .. tostring(tostring(expected)) .. ", got " .. tostring(tostring(actual)))
  end
end
local assert_close
assert_close = function(expected, actual, label)
  if not actual or math.abs(expected - actual) > 1e-9 then
    return fail(tostring(label) .. ": expected " .. tostring(tostring(expected)) .. ", got " .. tostring(tostring(actual)))
  end
end
local assert_near
assert_near = function(expected, actual, tolerance, label)
  if not actual or math.abs(expected - actual) > tolerance then
    return fail(tostring(label) .. ": expected " .. tostring(tostring(expected)) .. " ± " .. tostring(tolerance) .. ", got " .. tostring(tostring(actual)))
  end
end
local assert_match
assert_match = function(pattern, text, label)
  if not tostring(text):match(pattern) then
    return fail(tostring(label) .. ": " .. tostring(tostring(text)) .. " does not match " .. tostring(pattern))
  end
end
local assert_truthy
assert_truthy = function(value, label)
  if not (value) then
    return fail(tostring(label) .. ": expected a truthy value, got " .. tostring(tostring(value)))
  end
end
local expect_error
expect_error = function(pattern, label, fn)
  local captured = nil
  local real_error = SU.error
  local real_abort = SILE.outputter.abort
  SU.error = function(message, isbug)
    captured = tostring(message)
    return real_error(message, isbug)
  end
  SILE.outputter.abort = function()
    return nil
  end
  local depth = #SILE.traceStack
  local ok, err = pcall(fn)
  while #SILE.traceStack > depth do
    SILE.traceStack[#SILE.traceStack] = nil
  end
  SU.error = real_error
  SILE.outputter.abort = real_abort
  if ok then
    fail(tostring(label) .. ": expected an error, none raised")
  end
  local text = captured or tostring(err)
  if not text:match(pattern) then
    return fail(tostring(label) .. ": error " .. tostring(text) .. " does not match " .. tostring(pattern))
  end
end
local collect_internals
collect_internals = function(root)
  local found = { }
  local seen = { }
  local walk = nil
  walk = function(value, depth)
    local kind = type(value)
    if kind == "function" then
      if seen[value] then
        return 
      end
      seen[value] = true
      local index = 1
      while true do
        local name, val = debug.getupvalue(value, index)
        if not (name) then
          break
        end
        if name ~= "" and found[name] == nil then
          found[name] = val
        end
        walk(val, depth + 1)
        index = index + 1
      end
    elseif kind == "table" and depth < 3 then
      if seen[value] then
        return 
      end
      seen[value] = true
      for key, val in pairs(value) do
        if type(key) == "string" then
          walk(val, depth + 1)
        end
      end
    end
  end
  walk(root, 0)
  return found
end
local upvalue_index
upvalue_index = function(fn, name)
  local index = 1
  while true do
    local found, _ = debug.getupvalue(fn, index)
    if not (found) then
      break
    end
    if found == name then
      return index
    end
    index = index + 1
  end
  return fail("upvalue " .. tostring(name) .. " not found")
end
local I = { }
local gabc_self = nil
local scenarios = { }
local scenario
scenario = function(name, fn)
  scenarios[#scenarios + 1] = {
    name = name,
    fn = fn
  }
end
local run_scenarios
run_scenarios = function()
  local only = os.getenv("GABC_SPEC_ONLY")
  for _index_0 = 1, #scenarios do
    local entry = scenarios[_index_0]
    if not only or only == entry.name then
      local ok, err = pcall(entry.fn)
      if not (ok) then
        fail(tostring(entry.name) .. ": " .. tostring(tostring(err)))
      end
    end
  end
end
local engrave
engrave = function(options, source)
  return SILE.call("gabc", options or { }, {
    source
  })
end
local read_file
read_file = function(path)
  local handle = assert(io.open(path, "rb"))
  local data = handle:read("*a")
  handle:close()
  return data
end
local write_file
write_file = function(path, data)
  local handle = assert(io.open(path, "wb"))
  handle:write(data)
  return handle:close()
end
local dropcap_path_in_node = nil
dropcap_path_in_node = function(node)
  if not (node) then
    return nil
  end
  if node.outputYourself then
    local i = 1
    while true do
      local name, value = debug.getupvalue(node.outputYourself, i)
      if not (name) then
        break
      end
      if name == "dropcap" and type(value) == "table" and value.path then
        return value.path
      end
      i = i + 1
    end
  end
  if type(node.nodes) == "table" then
    for index = #node.nodes, 1, -1 do
      local found = dropcap_path_in_node(node.nodes[index])
      if found then
        return found
      end
    end
  end
  return nil
end
local dropcap_path_in_queue
dropcap_path_in_queue = function()
  local queue = SILE.typesetter.state.outputQueue
  for index = #queue, 1, -1 do
    local found = dropcap_path_in_node(queue[index])
    if found then
      return found
    end
  end
  return nil
end
local break_glue_in_queue
break_glue_in_queue = function()
  local queue = SILE.typesetter.state.outputQueue
  local found = nil
  for index = 2, #queue do
    if queue[index].is_vglue and queue[index - 1].is_vbox then
      found = queue[index]
    end
  end
  return found
end
local tall_vbox
tall_vbox = function(height)
  local box = SILE.types.node.vbox()
  box.height = SILE.types.length(height)
  box.depth = SILE.types.length(0)
  return box
end
local only_manifest
only_manifest = function(directory)
  local lfs = require("lfs")
  local found = nil
  for entry in lfs.dir(directory) do
    if entry:match("%.manifest$") then
      if found then
        fail("more than one manifest in " .. tostring(directory))
      end
      found = directory .. "/" .. entry
    end
  end
  if not (found) then
    fail("no manifest in " .. tostring(directory))
  end
  return found
end
local tiny_png_path = "tmp/spec-sile/tiny.png"
local tiny_png = nil
local make_tiny_png
make_tiny_png = function()
  local zlib = require("zlib")
  local u32be
  u32be = function(n)
    n = n % 0x100000000
    return string.char(math.floor(n / 0x1000000) % 256, math.floor(n / 0x10000) % 256, math.floor(n / 0x100) % 256, n % 256)
  end
  local chunk
  chunk = function(kind, data)
    local body = kind .. data
    return u32be(#data) .. body .. u32be(zlib.crc32(0, body))
  end
  local width, height = 8, 8
  local rows = { }
  for y = 1, height do
    local row = {
      0
    }
    for x = 1, width do
      row[#row + 1] = 0
      row[#row + 1] = 0
      row[#row + 1] = 0
      if x <= 4 and y <= 4 then
        row[#row + 1] = 255
      else
        row[#row + 1] = 0
      end
    end
    rows[#rows + 1] = string.char(unpack(row))
  end
  local header = u32be(width) .. u32be(height) .. string.char(8, 6, 0, 0, 0)
  return "\137PNG\r\n\26\n" .. chunk("IHDR", header) .. chunk("IDAT", zlib.compress(table.concat(rows))) .. chunk("IEND", "")
end
local tiny_image_data
tiny_image_data = function()
  tiny_png = tiny_png or make_tiny_png()
  return tiny_png
end
local tiny_image_path
tiny_image_path = function()
  local data = tiny_image_data()
  if not (I.file_exists(tiny_png_path)) then
    write_file(tiny_png_path, data)
  end
  return tiny_png_path
end
local STUB_SVG = table.concat({
  '<svg xmlns="http://www.w3.org/2000/svg" width="200" height="100" viewBox="0 0 200 100">',
  '<g class="chantLine" transform="translate(10,20)">',
  '<path class="ChantNotationElement HalfBar" d="M0 0 L1 1"/>',
  '<image x="0" y="0" width="4" height="4" xlink:href="data:image/png;base64,AAAA" class="dropCapImage"></image>',
  '<text font-family="FreeSerif{}"><tspan class="rubric" style="font-family: \'Exsurge Characters\';fill: #d00;" >V. R.</tspan>A</text>',
  '</g>',
  '<g class="chantLine" transform="translate(10,60)">',
  '<path class="ChantNotationElement DoubleBar" d="M0 0 L1 1"/>',
  '</g>',
  '</svg>'
})
local STUB_LINES = {
  {
    top = 0,
    bottom = 40
  },
  {
    top = 50,
    bottom = 90
  }
}
local DIRECT_SVG = table.concat({
  '<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="200" height="100" viewBox="0 0 200 100">',
  '<defs><g id="PunctumQuadratum" class="glyph" transform="scale(0.044444444444444446)">',
  '<path d="M0 0 L50 0 L50 50 L0 50 Z"></path></g></defs>',
  '<g class="chantLine" transform="translate(10,20)">',
  '<line x1="0" y1="0" x2="180" y2="0" stroke="#000" stroke-width="0.6"></line>',
  '<use xlink:href="#PunctumQuadratum" class=" note" x="20" y="-10"></use>',
  '<text x="1" y="30" class="lyric" text-anchor="start" font-family="FreeSerif" font-size="12">',
  '<tspan>A</tspan></text>',
  '</g>',
  '<g class="chantLine" transform="translate(10,60)">',
  '<use xlink:href="#PunctumQuadratum" class=" note" x="40" y="-10"></use>',
  '<text x="1" y="20" class="lyric" text-anchor="start" font-family="FreeSerif" font-size="12">',
  '<tspan>B</tspan></text>',
  '</g>',
  '</svg>'
})
local DIRECT_TEXT_SVG = table.concat({
  '<svg xmlns="http://www.w3.org/2000/svg" width="200" height="200" viewBox="0 0 200 200">',
  '<g class="chantLine" transform="translate(10,20)">',
  '<line x1="0" y1="0" x2="180" y2="0" stroke="#000" stroke-width="0.6"></line>',
  '<text x="1" y="30" class="lyric" text-anchor="start" font-family="FreeMono" font-size="12">',
  '<tspan style="font-family: \'FreeSerif\';fill: #c00000;">℣.</tspan></text>',
  '<text x="1" y="50" class="lyric" text-anchor="start" font-family="FreeSerif" style="font-style: italic;font-weight: bold;font-size: 20px;font-variant: small-caps;">',
  '<tspan>B</tspan></text>',
  '<text x="1" y="70" class="lyric" text-anchor="start" font-family="FreeSerif" font-size="12">',
  '<tspan> C </tspan></text>',
  '<text x="1" y="90" class="lyric" text-anchor="start" font-family="FreeSerif" font-size="12">',
  '<tspan>son. </tspan><tspan>ii.</tspan></text>',
  '<text x="1" y="110" class="lyric" text-anchor="start" font-family="FreeSerif" font-size="12">',
  '<tspan>son. </tspan><tspan> ii.</tspan></text>',
  '<text x="1" y="130" class="lyric" text-anchor="start" font-family="FreeSerif" font-size="12">',
  '<tspan>son.</tspan><tspan>ii.</tspan></text>',
  '</g></svg>'
})
local DIRECT_MISSING_SVG = table.concat({
  '<svg xmlns="http://www.w3.org/2000/svg" width="200" height="100" viewBox="0 0 200 100">',
  '<g class="chantLine" transform="translate(10,20)">',
  '<line x1="0" y1="0" x2="180" y2="0" stroke="#000" stroke-width="0.6"></line>',
  '<text x="1" y="30" class="lyric" text-anchor="start" font-family="FreeSerif" font-size="12">',
  '<tspan style="font-family: \'FreeMono\';">℣.</tspan></text>',
  '</g></svg>'
})
local STUB_SERIES = {
  {
    lines = 2,
    scale = 1,
    width = 200,
    height = 100
  },
  {
    lines = 3,
    scale = 0.96328125,
    width = 200,
    height = 140
  }
}
local stub_calls = { }
local stub_surveys = { }
local with_stub_engine
with_stub_engine = function(fn, svg, lines, err)
  if svg == nil then
    svg = STUB_SVG
  end
  if lines == nil then
    lines = STUB_LINES
  end
  if err == nil then
    err = nil
  end
  local engine = require("gabc_engine")
  local real = engine.render
  local real_line_counts = engine.line_counts
  stub_calls = { }
  stub_surveys = { }
  engine.render = function(source, width, options)
    engine.dropcap_geometry = nil
    engine.left_overflow = 0
    local recorded = { }
    for name, value in pairs(options or { }) do
      recorded[name] = value
    end
    stub_calls[#stub_calls + 1] = {
      source = source,
      width = width,
      options = recorded
    }
    return svg, lines, err
  end
  engine.line_counts = function(source, width, options)
    engine.dropcap_geometry = nil
    engine.left_overflow = 0
    local recorded = { }
    for name, value in pairs(options or { }) do
      recorded[name] = value
    end
    stub_surveys[#stub_surveys + 1] = {
      source = source,
      width = width,
      options = recorded
    }
    return STUB_SERIES, 7
  end
  local ok, failure = pcall(fn)
  engine.render = real
  engine.line_counts = real_line_counts
  if not (ok) then
    error(failure)
  end
  return stub_calls
end
local render_with_engine
render_with_engine = function(options, source, base_dir)
  return I.render_gabc(source, options, gabc_self, base_dir)
end
local render_with_stub
render_with_stub = function(options, source, base_dir)
  return with_stub_engine(function()
    return I.render_gabc(source, options, gabc_self, base_dir)
  end)
end
local engrave_with_stub
engrave_with_stub = function(options, renderer, source)
  if source == nil then
    source = "(c4) A(f) (::)\n"
  end
  local dimensions = I.dimension_options(options)
  return with_stub_engine(function()
    return I.engrave(source, 200, options, ".", dimensions, renderer)
  end)
end
scenario("commands", function()
  engrave({ }, "(c4) A(f) (::)")
  engrave({ }, "(c4) A(f) (::)")
  SILE.call("gabc", { }, {
    {
      "(c4) A(f) (::)"
    }
  })
  SILE.rawHandlers.gabc({ }, {
    "(c4) A(f) (::)"
  })
  write_file("tmp/spec-sile/spec.gabc", "(c4) A(f) (::)\n")
  SILE.call("gabcfile", { }, {
    "tmp/spec-sile/spec.gabc"
  })
  SILE.settings:pushState()
  SILE.call("gabcsetup", {
    notescale = 0.95
  }, nil)
  assert_equal(0.95, SILE.settings:get("gabc.notescale"), "gabcsetup notescale")
  SILE.call("gabcsetup", {
    staffsize = 0.9
  }, nil)
  assert_equal(0.9, SILE.settings:get("gabc.staffsize"), "gabcsetup staffsize")
  SILE.call("gabcsetup", {
    lyricwidthscale = 0.96,
    lyricletterspacing = 0.01
  }, nil)
  assert_equal(0.96, SILE.settings:get("gabc.lyricwidthscale"), "gabcsetup lyricwidthscale")
  assert_equal(0.01, SILE.settings:get("gabc.lyricletterspacing"), "gabcsetup lyricletterspacing")
  SILE.settings:popState()
  return expect_error("unknown option", "gabcsetup unknown option", function()
    return SILE.call("gabcsetup", {
      bogus = 1
    }, nil)
  end)
end)
scenario("gabcfile-errors", function()
  expect_error("missing file name", "gabcfile missing name", function()
    return SILE.call("gabcfile", { }, {
      "   "
    })
  end)
  expect_error("cannot find", "gabcfile missing file", function()
    return SILE.call("gabcfile", { }, {
      "no-such-file.gabc"
    })
  end)
  local real_resolve = SILE.resolveFile
  SILE.resolveFile = function()
    return "tmp/spec-sile/unreadable.gabc"
  end
  expect_error("cannot read", "gabcfile unreadable", function()
    return SILE.call("gabcfile", { }, {
      "unreadable.gabc"
    })
  end)
  SILE.resolveFile = real_resolve
end)
scenario("gabcfile-examples", function()
  local renderer
  if os.getenv("GABC_LINECOV") then
    renderer = "auto"
  else
    renderer = "sile"
  end
  return SILE.call("gabcfile", {
    width = "500pt",
    renderer = renderer
  }, {
    "examples/kyrie-iii.gabc"
  })
end)
scenario("image-real", function()
  local source
  if os.getenv("GABC_LINECOV") then
    source = tiny_image_path()
  else
    source = "examples/lettrine-puer-natus.png"
  end
  engrave({
    renderer = "sile",
    width = "220pt",
    initial = "2",
    initialimage = source,
    initialxoffset = "-2"
  }, "(c4) O(t) (::)")
  assert_equal(1, SILE.scratch.gabc.lettrine_systemes, "single-system span")
  return assert_equal(SILE.scratch.gabc.lettrine_systemes, SILE.scratch.gabc.lettrine_fusion, "drop cap span merged")
end)
scenario("pdf-lettrine-renderers", function()
  local lfs = require("lfs")
  local _list_0 = {
    "direct",
    "sile"
  }
  for _index_0 = 1, #_list_0 do
    local renderer = _list_0[_index_0]
    local directory = "tmp/spec-sile/cache-pdf-" .. renderer
    os.execute("rm -rf " .. directory)
    local options = {
      renderer = renderer,
      cache = directory,
      width = "200pt",
      initial = "2",
      initialopening = 0,
      initialthreshold = 128,
      initialimage = "spec/fixtures/lettrine-jpx-smask.pdf"
    }
    engrave(options, "(c4) P(t)uer(f) (::)")
    engrave(options, "(c4) P(t)uer(f) (::)")
    only_manifest(directory)
    local found_pdf = false
    local found_png = false
    for entry in lfs.dir(directory) do
      if entry:match("image%-%x+%.pdf$") or entry:match("%-dropcap%.pdf$") then
        found_pdf = true
      end
      if entry:match("image%-%x+%.png$") then
        found_png = true
      end
    end
    assert_truthy(found_pdf, "PDF lettrine cached for " .. renderer)
    assert_equal(false, found_png, "no temporary PNG for " .. renderer)
  end
end)
scenario("dropcap-merge", function()
  local resultat = nil
  with_stub_engine(function()
    resultat = {
      I.engrave("(c4) A(f) (::)\n", 200, {
        initial = "2",
        initialimage = tiny_image_path()
      }, ".", I.dimension_options({ }), "sile")
    }
  end)
  local slices = resultat[1]
  assert_equal(2, resultat[7], "declared span")
  assert_equal(2, resultat[8], "both systems merged")
  assert_equal(1, #slices, "one slice")
  with_stub_engine(function()
    resultat = {
      I.engrave("(c4) A(f) (::)\n", 200, {
        initial = "1"
      }, ".", I.dimension_options({ }), "sile")
    }
  end)
  assert_equal(1, resultat[7], "one-line span")
  assert_equal(1, resultat[8], "no merge")
  return assert_equal(2, #resultat[1], "two slices")
end)
scenario("renderer-sile", function()
  local calls = render_with_stub({
    renderer = "sile",
    width = "200pt"
  }, "(c4) U(z) (::)\n")
  return assert_equal(1, #calls, "engine called")
end)
scenario("renderer-sile-image", function()
  local directory = "tmp/spec-sile/cache-sile-image"
  os.execute("rm -rf " .. directory)
  local options = {
    renderer = "sile",
    cache = directory,
    width = "200pt",
    initial = "2",
    initialimage = tiny_image_path(),
    initialxoffset = "-1"
  }
  render_with_engine(options, "(c4) V(a) (::)\n")
  local manifest = only_manifest(directory)
  local fields = { }
  for field in read_file(manifest):gmatch("%S+") do
    fields[#fields + 1] = field
  end
  assert_equal(13, #fields, "image manifest fields")
  return render_with_engine(options, "(c4) V(a) (::)\n")
end)
scenario("initialprint", function()
  local directory = "tmp/spec-sile/cache-initialprint"
  os.execute("rm -rf " .. directory)
  local print_path = "tmp/spec-sile/lettrine-print.png"
  write_file(print_path, tiny_image_data())
  local options = {
    renderer = "sile",
    cache = directory,
    width = "200pt",
    initial = "2",
    initialimage = tiny_image_path(),
    initialprint = print_path
  }
  render_with_engine(options, "(c4) V(a) (::)\n")
  assert_equal(print_path, dropcap_path_in_queue(), "initialprint cold")
  local other_print = "tmp/spec-sile/lettrine-print2.png"
  write_file(other_print, tiny_image_data())
  options.initialprint = other_print
  render_with_engine(options, "(c4) V(a) (::)\n")
  assert_equal(other_print, dropcap_path_in_queue(), "initialprint warm")
  only_manifest(directory)
  local warnings = { }
  local real_warn = SU.warn
  SU.warn = function(message)
    warnings[#warnings + 1] = tostring(message)
  end
  local ok, failure = pcall(function()
    options.initialprint = "tmp/spec-sile/absent.pdf"
    return render_with_engine(options, "(c4) V(a) (::)\n")
  end)
  SU.warn = real_warn
  if not (ok) then
    error(failure)
  end
  assert_match("lettrine d'impression introuvable", warnings[1] or "", "missing print warning")
  assert_match("%-dropcap%.png$", dropcap_path_in_queue() or "", "fallback to initialimage")
  assert_match("lettrine%-print%.png$", I.resolve_initialprint({
    initialprint = print_path
  }, ".") or "", "resolve initialprint")
  warnings = { }
  SU.warn = function(message)
    warnings[#warnings + 1] = tostring(message)
  end
  ok, failure = pcall(function()
    return assert_equal(nil, I.resolve_initialprint({
      initialprint = tiny_image_data()
    }, "."), "raw data refused")
  end)
  SU.warn = real_warn
  if not (ok) then
    error(failure)
  end
  return assert_match("introuvable", warnings[1] or "", "raw data warning")
end)
scenario("renderer-direct", function()
  local directory = "tmp/spec-sile/cache-direct"
  os.execute("rm -rf " .. directory)
  local svg = DIRECT_SVG
  with_stub_engine((function()
    return I.render_gabc("(c4) A(f) (::)\n", {
      renderer = "direct",
      cache = directory,
      width = "200pt",
      async = false
    }, gabc_self)
  end), svg, {
    {
      top = 0,
      bottom = 40
    }
  })
  local files = { }
  local lfs = require("lfs")
  for entry in lfs.dir(directory) do
    files[#files + 1] = entry
  end
  local has
  has = function(pattern)
    for _index_0 = 1, #files do
      local entry = files[_index_0]
      if entry:match(pattern) then
        return true
      end
    end
    return false
  end
  assert_truthy(has("%-1%.svg"), "SVG slice cached")
  assert_truthy(has("%.direct%.manifest$"), "direct manifest")
  assert_truthy(has("^music%-%x+%.ttf$"), "music font")
  return assert_equal(false, has("%-1%.pdf"), "no system PDF")
end)
scenario("renderer-direct-fallback", function()
  local directory = "tmp/spec-sile/cache-direct-fallback"
  os.execute("rm -rf " .. directory)
  local svg = '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="50">' .. '<g class="chantLine" transform="translate(0,10)"><circle cx="5" cy="5" r="3"/></g></svg>'
  with_stub_engine((function()
    return I.render_gabc("(c4) A(f) (::)\n", {
      renderer = "direct",
      cache = directory,
      width = "200pt",
      async = false
    }, gabc_self)
  end), svg, {
    {
      top = 0,
      bottom = 40
    }
  })
  local found = false
  for entry in lfs.dir(directory) do
    if entry:match("%.fallback%.pdf$") then
      found = true
    end
  end
  return assert_truthy(found, "fallback PDF")
end)
scenario("renderer-direct-text", function()
  local directory = "tmp/spec-sile/cache-direct-text"
  os.execute("rm -rf " .. directory)
  local shaped = { }
  local real_shape = SILE.shaper.shapeToken
  SILE.shaper.shapeToken = function(self, text, options)
    shaped[#shaped + 1] = {
      text = text,
      family = options.family,
      style = options.style,
      weight = options.weight,
      size = options.size,
      features = options.features
    }
    return real_shape(self, text, options)
  end
  local ok, failure = pcall(function()
    return with_stub_engine((function()
      return I.render_gabc("(c4) A(f) (::)\n", {
        renderer = "direct",
        cache = directory,
        width = "200pt",
        async = false
      }, gabc_self)
    end), DIRECT_TEXT_SVG, {
      {
        top = 0,
        bottom = 40
      }
    })
  end)
  SILE.shaper.shapeToken = real_shape
  if not (ok) then
    error(failure)
  end
  local sign = nil
  for _index_0 = 1, #shaped do
    local entry = shaped[_index_0]
    if entry.text:find("℣", 1, true) then
      sign = entry
    end
  end
  assert_truthy(sign, "versicle shaped")
  assert_equal("FreeSerif", sign.family, "tspan family used")
  local letter = nil
  for _index_0 = 1, #shaped do
    local entry = shaped[_index_0]
    if entry.text == "B" then
      letter = entry
    end
  end
  assert_truthy(letter, "styled text shaped")
  assert_equal("FreeSerif", letter.family, "text family inherited")
  assert_equal("italic", letter.style, "text style inherited")
  assert_equal(700, letter.weight, "bold text weight")
  assert_close(15, letter.size, "text style size")
  assert_match("%+smcp", letter.features, "small caps feature")
  local spaced = nil
  for _index_0 = 1, #shaped do
    local entry = shaped[_index_0]
    if entry.text:find("C", 1, true) then
      spaced = entry
    end
  end
  assert_truthy(spaced, "spaced text shaped")
  assert_equal("C", spaced.text, "span text trimmed")
  local joined = { }
  for _index_0 = 1, #shaped do
    local entry = shaped[_index_0]
    joined[entry.text] = true
  end
  assert_truthy(joined["son. ii."], "one space between tspans")
  assert_truthy(joined["son.ii."], "no space without whitespace")
  local lfs = require("lfs")
  local fallback = false
  for entry in lfs.dir(directory) do
    if entry:match("%.fallback%.pdf$") then
      fallback = true
    end
  end
  return assert_equal(false, fallback, "no fallback with a full font")
end)
scenario("renderer-direct-missing-glyph", function()
  local directory = "tmp/spec-sile/cache-direct-missing"
  os.execute("rm -rf " .. directory)
  local warnings = { }
  local real_warn = SU.warn
  SU.warn = function(message)
    warnings[#warnings + 1] = tostring(message)
  end
  local ok, failure = pcall(function()
    return with_stub_engine((function()
      return I.render_gabc("(c4) A(f) (::)\n", {
        renderer = "direct",
        cache = directory,
        width = "200pt",
        async = false
      }, gabc_self)
    end), DIRECT_MISSING_SVG, {
      {
        top = 0,
        bottom = 40
      }
    })
  end)
  SU.warn = real_warn
  if not (ok) then
    error(failure)
  end
  local lfs = require("lfs")
  local fallback = false
  for entry in lfs.dir(directory) do
    if entry:match("%.fallback%.pdf$") then
      fallback = true
    end
  end
  assert_truthy(fallback, "missing glyph falls back")
  local named = false
  for _index_0 = 1, #warnings do
    local message = warnings[_index_0]
    if message:match("missing glyph") and message:find("℣", 1, true) and message:find("FreeMono", 1, true) then
      named = true
    end
  end
  return assert_truthy(named, "warning names the character and the font")
end)
scenario("renderer-default-image", function()
  local directory = "tmp/spec-sile/cache-default-image"
  os.execute("rm -rf " .. directory)
  local options = {
    cache = directory,
    width = "200pt",
    initial = "2",
    initialimage = tiny_image_path(),
    initialxoffset = "-10"
  }
  render_with_engine(options, "(c4) W(b) (::)\n")
  options.initialxoffset = 0
  return render_with_engine(options, "(c4) W(b) (::)\n")
end)
scenario("options-engrave", function()
  local options = {
    notescale = 0.9,
    textscale = 1.1,
    lyricwidthscale = 0.96,
    lyricletterspacing = 0.01,
    stafflinecolor = "#e5352c",
    annotationcolor = "#0055aa",
    initial = "3",
    orthography = "original",
    barbreakpreference = 0,
    textfont = "FreeSerif",
    staffsize = 0.9,
    interwordspacenotes = "1mm"
  }
  local calls = engrave_with_stub(options, "sile")
  local render = calls[1].options
  assert_equal("#e5352c", render.staff_line_color, "staff line colour")
  assert_equal("#0055aa", render.annotation_color, "annotation colour")
  assert_equal(false, render.orthography_1962, "original orthography")
  assert_equal(0, render.bar_break_preference, "bar break preference")
  assert_equal("FreeSerif", render.text_font, "text font")
  assert_equal(0.96, render.lyricWidthScale, "lyric width scale")
  assert_equal(0.01, render.lyricLetterSpacing, "lyric letter spacing")
  assert_truthy(render.dimensions, "dimensions")
  assert_truthy(render.dimensions.staffsize, "staffsize dimension")
  calls = engrave_with_stub({
    stafflinecolor = "#000000",
    annotationcolor = ""
  }, "sile")
  render = calls[1].options
  assert_equal(nil, render.staff_line_color, "black not forwarded")
  assert_equal(nil, render.annotation_color, "empty annotation not forwarded")
  assert_equal(true, render.orthography_1962, "1962 orthography")
  assert_equal(1, render.bar_break_preference, "default bar preference")
  assert_equal(1, render.lyricWidthScale, "default lyric width scale")
  assert_equal(0, render.lyricLetterSpacing, "default lyric letter spacing")
  calls = engrave_with_stub({
    stafflinecolor = "#000"
  }, "sile")
  assert_equal(nil, calls[1].options.staff_line_color, "short black not forwarded")
  calls = engrave_with_stub({
    initial = "2",
    initialimage = tiny_image_path(),
    initialheight = 3,
    initialmargin = 1
  }, "sile")
  render = calls[1].options
  assert_truthy(render.dropCapImage, "drop cap image")
  assert_equal(3, render.dropCapImageHeight, "drop cap height")
  return assert_equal(1, render.dropCapMargin, "drop cap margin")
end)
scenario("lyric-width", function()
  local directory = "tmp/spec-sile/cache-lyric"
  os.execute("rm -rf " .. directory)
  render_with_engine({
    renderer = "sile",
    cache = directory,
    width = "240pt",
    lyricwidthscale = 0.96,
    lyricletterspacing = 0.01
  }, "(c4) Ký(f)ri(g)e. (::)\n")
  local svg = nil
  for entry in require("lfs").dir(directory) do
    if entry:match("%-1%.svg$") then
      svg = read_file(directory .. "/" .. entry)
    end
  end
  assert_truthy(svg, "cached slice")
  assert_truthy(svg:find('textLength=', 1, true), "textLength emitted")
  assert_truthy(svg:find('lengthAdjust="spacingAndGlyphs"', 1, true), "lengthAdjust emitted")
  assert_truthy(svg:find('letter-spacing=', 1, true), "letter-spacing emitted")
  directory = "tmp/spec-sile/cache-lyric-default"
  os.execute("rm -rf " .. directory)
  render_with_engine({
    renderer = "sile",
    cache = directory
  }, "(c4) Ký(f)ri(g)e. (::)\n")
  svg = nil
  for entry in require("lfs").dir(directory) do
    if entry:match("%-1%.svg$") then
      svg = read_file(directory .. "/" .. entry)
    end
  end
  assert_truthy(svg, "default cached slice")
  assert_equal(nil, svg:find('textLength=', 1, true), "no textLength at the default")
  return assert_equal(nil, svg:find('letter-spacing=', 1, true), "no letter-spacing at the default")
end)
scenario("targetlines", function()
  assert_equal(0.9, SILE.settings:get("gabc.targetlinesminscale"), "default min scale")
  assert_equal(1.1, SILE.settings:get("gabc.targetlinesmaxscale"), "default max scale")
  local engine = require("gabc_engine")
  engine.targetlines_achieved = false
  local calls = with_stub_engine(function()
    return I.render_gabc("(c4) A(f) (::)", {
      targetlines = "-1",
      renderer = "sile"
    }, gabc_self)
  end)
  assert_equal(2, #calls, "targetlines: base, trial")
  assert_equal(1, calls[2].options.targetlines[1], "target -1 = natural - 1")
  assert_equal(0.9, calls[2].options.targetlines_min_scale, "default min bound")
  assert_equal(1.1, calls[2].options.targetlines_max_scale, "default max bound")
  assert_equal(false, SILE.scratch.gabc.targetlines_achieved, "not achieved")
  calls = with_stub_engine(function()
    return I.render_gabc("(c4) A(f) (::)", {
      targetlines = 3,
      targetlinesscale = 0.95,
      renderer = "sile"
    }, gabc_self)
  end)
  return assert_equal(0.95, calls[1].options.targetlines_start_scale, "start scale forwarded")
end)
scenario("survey", function()
  assert_equal(false, SILE.settings:get("gabc.survey"), "default survey")
  assert_equal(24, SILE.settings:get("gabc.surveymaxpasses"), "default survey budget")
  local directory = "tmp/spec-sile/cache-survey"
  os.execute("rm -rf " .. directory)
  local options = {
    survey = true,
    cache = directory,
    width = "200pt",
    targetlinesminscale = 0.95,
    targetlinesmaxscale = 1.05,
    surveymaxpasses = 9
  }
  SILE.typesetter:chuck()
  local queue_before = #SILE.typesetter.state.outputQueue
  local calls = with_stub_engine(function()
    return I.render_gabc("(c4) A(f) (::)\n", options, gabc_self)
  end)
  assert_equal(0, #calls, "survey must not engrave systems")
  assert_equal(1, #stub_surveys, "one survey call")
  local survey = stub_surveys[1]
  assert_equal(true, survey.options.targetlines_survey, "survey option forwarded")
  assert_equal(0.95, survey.options.targetlines_min_scale, "survey min bound")
  assert_equal(1.05, survey.options.targetlines_max_scale, "survey max bound")
  assert_equal(9, survey.options.survey_max_passes, "survey budget")
  assert_equal(2, #SILE.scratch.gabc.series, "series exposed")
  assert_equal(0.96328125, SILE.scratch.gabc.series[2].scale, "series scale")
  assert_equal(7, SILE.scratch.gabc.series_passes, "passes exposed")
  assert_equal(queue_before, #SILE.typesetter.state.outputQueue, "survey inserted a node")
  with_stub_engine(function()
    return I.render_gabc("(c4) A(f) (::)\n", options, gabc_self)
  end)
  assert_equal(0, #stub_surveys, "cached survey recomputed")
  assert_equal(2, #SILE.scratch.gabc.series, "cached series")
  assert_equal(0.96328125, SILE.scratch.gabc.series[2].scale, "cached scale")
  options.targetlinesmaxscale = 1.06
  with_stub_engine(function()
    return I.render_gabc("(c4) A(f) (::)\n", options, gabc_self)
  end)
  return assert_equal(1, #stub_surveys, "bounds not in the cache key")
end)
scenario("targetlines scale", function()
  local directory = "tmp/spec-sile/cache-targetlines-scale"
  os.execute("rm -rf " .. directory)
  local options = {
    renderer = "sile",
    cache = directory
  }
  local calls = with_stub_engine(function()
    return I.render_gabc("(c4) A(f) (::)\n", options, gabc_self)
  end)
  assert_equal(1, #calls, "first engrave")
  local count
  count = function()
    local total = 0
    for entry in require("lfs").dir(directory) do
      if entry:match("%.manifest$") then
        total = total + 1
      end
    end
    return total
  end
  assert_equal(1, count(), "one manifest after the first engrave")
  calls = with_stub_engine(function()
    return I.render_gabc("(c4) A(f) (::)\n", {
      renderer = "sile",
      cache = directory
    }, gabc_self)
  end)
  assert_equal(0, #calls, "same key hits the cache")
  assert_equal(1, count(), "still one manifest")
  options.targetlinesscale = 0.96328125
  calls = with_stub_engine(function()
    return I.render_gabc("(c4) A(f) (::)\n", options, gabc_self)
  end)
  assert_equal(1, #calls, "targetlinesscale enters the key")
  local survey_options = {
    survey = true,
    cache = directory,
    width = "200pt"
  }
  with_stub_engine(function()
    return I.render_gabc("(c4) A(f) (::)\n", survey_options, gabc_self)
  end)
  local computed = SILE.scratch.gabc.series[2].scale
  with_stub_engine(function()
    return I.render_gabc("(c4) A(f) (::)\n", survey_options, gabc_self)
  end)
  local reread = SILE.scratch.gabc.series[2].scale
  assert_equal(computed, reread, "series scale round-trips exactly")
  local seeded = {
    renderer = "sile",
    cache = directory,
    width = "200pt",
    targetlinesscale = computed
  }
  with_stub_engine(function()
    return I.render_gabc("(c4) A(f) (::)\n", seeded, gabc_self)
  end)
  seeded.targetlinesscale = reread
  calls = with_stub_engine(function()
    return I.render_gabc("(c4) A(f) (::)\n", seeded, gabc_self)
  end)
  return assert_equal(0, #calls, "computed and re-read series share the key")
end)
scenario("async-variants", function()
  local directory = "tmp/spec-sile/cache-variants"
  os.execute("rm -rf " .. directory)
  SILE.typesetter:chuck()
  local task = {
    source = "(c4) V(f)ar(::)\n",
    options = {
      renderer = "sile",
      cache = directory,
      async = false
    },
    variants = {
      {
        min = 0.95,
        max = 1.05,
        passes = 9
      },
      {
        min = 0.92,
        max = 1.08
      }
    },
    width = 200
  }
  SILE.scratch.gabc = {
    systemes = 2
  }
  local calls = with_stub_engine(function()
    return I.prewarm_variants(task, gabc_self)
  end)
  assert_equal(2, #stub_surveys, "one survey per bounds set")
  assert_equal(true, stub_surveys[1].options.targetlines_survey, "survey mode")
  assert_equal(0.95, stub_surveys[1].options.targetlines_min_scale, "survey min")
  assert_equal(1.05, stub_surveys[1].options.targetlines_max_scale, "survey max")
  assert_equal(9, stub_surveys[1].options.survey_max_passes, "survey budget")
  assert_equal(0.92, stub_surveys[2].options.targetlines_min_scale, "extended min")
  assert_equal(1.08, stub_surveys[2].options.targetlines_max_scale, "extended max")
  assert_equal(24, stub_surveys[2].options.survey_max_passes, "default budget")
  assert_equal(1, #calls, "one variant, one engine render")
  assert_equal(3, calls[1].options.targetlines[1], "variant target")
  assert_equal(0.95, calls[1].options.targetlines_min_scale, "variant min")
  assert_equal(1.05, calls[1].options.targetlines_max_scale, "variant max")
  assert_equal(0.96328125, calls[1].options.targetlines_start_scale, "variant start scale")
  task.variants = { }
  calls = with_stub_engine(function()
    return I.prewarm_variants(task, gabc_self)
  end)
  assert_equal(0, #stub_surveys, "no survey without variants")
  return assert_equal(0, #calls, "no engraving without variants")
end)
scenario("survey-real", function()
  SILE.typesetter:chuck()
  engrave({
    survey = true,
    surveymaxpasses = 4,
    cache = "none",
    width = "120pt"
  }, "(c4) A(f) (::)\n")
  local series = SILE.scratch.gabc.series
  assert_truthy(series and #series > 0, "real survey series")
  local entry = series[1]
  assert_truthy(entry.lines and entry.scale and entry.width and entry.height, "real survey entry fields")
  return assert_equal(0, #SILE.typesetter.state.outputQueue, "real survey inserted nodes")
end)
scenario("lyric-scale-report", function()
  local directory = "tmp/spec-sile/cache-lyric-report"
  os.execute("rm -rf " .. directory)
  local options = {
    renderer = "sile",
    cache = directory,
    width = "240pt",
    lyricwidthscale = 0.96
  }
  render_with_engine(options, "(c4) M(i) (::)\n")
  assert_near(0.96, SILE.scratch.gabc.lyric_width_scale, 1e-9, "reported lyric scale")
  assert_equal(false, SILE.scratch.gabc.targetlines_achieved, "no targetlines")
  local manifest = only_manifest(directory)
  local fields = { }
  for field in read_file(manifest):gmatch("%S+") do
    fields[#fields + 1] = field
  end
  assert_equal("0.960000", fields[#fields - 4], "manifest lyric scale")
  assert_equal("0", fields[#fields - 3], "manifest targetlines result")
  assert_equal("1", fields[#fields - 2], "manifest word-end flag")
  assert_equal("1", fields[#fields - 1], "manifest drop cap systems")
  assert_equal("1", fields[#fields], "manifest drop cap merge")
  SILE.scratch.gabc.lyric_width_scale = nil
  render_with_engine(options, "(c4) M(i) (::)\n")
  return assert_near(0.96, SILE.scratch.gabc.lyric_width_scale, 1e-9, "reported scale on a cache hit")
end)
scenario("fontsize", function()
  local engine = require("gabc_engine")
  engrave_with_stub({
    fontsize = "engine"
  }, "sile")
  assert_equal(nil, engine.base_staff, "engine fontsize: base staff")
  assert_equal(nil, engine.base_text, "engine fontsize: base text")
  SILE.settings:pushState()
  SILE.settings:set("font.size", SU.cast("measurement", "20pt"))
  engrave_with_stub({ }, "sile")
  SILE.settings:popState()
  assert_close(160 / 9, engine.base_staff, "document fontsize: base staff")
  assert_close(80 / 3, engine.base_text, "document fontsize: base text")
  engrave_with_stub({
    fontsize = "12pt"
  }, "sile")
  assert_close(32 / 3, engine.base_staff, "explicit fontsize: base staff")
  assert_close(16, engine.base_text, "explicit fontsize: base text")
  return expect_error("invalid fontsize", "invalid fontsize", function()
    return engrave_with_stub({
      fontsize = "nimporte"
    }, "sile")
  end)
end)
scenario("options-render-gabc", function()
  local directory = "tmp/spec-sile/cache-options"
  os.execute("rm -rf " .. directory)
  render_with_stub({
    renderer = "sile",
    cache = directory,
    width = "60%"
  }, "(c4) H(m) (::)\n")
  render_with_stub({
    renderer = "sile",
    width = "",
    stafflinecolor = "",
    annotationcolor = "",
    initial = "",
    initialimage = "",
    textfont = ""
  }, "(c4) G(l) (::)\n")
  render_with_stub({
    renderer = "sile",
    initial = "auto"
  }, "initial-style: 2;\n%%\n(c4) J(o) (::)\n")
  render_with_stub({
    renderer = "sile",
    initial = "none"
  }, "(c4) K(p) (::)\n")
  render_with_stub({
    renderer = "sile",
    initial = 0
  }, "(c4) L(q) (::)\n")
  return render_with_stub({
    renderer = "sile",
    initial = 2
  }, "(c4) M(r) (::)\n")
end)
scenario("multi-system", function()
  local directory = "tmp/spec-sile/cache-multi"
  os.execute("rm -rf " .. directory)
  local source = "(c4) Ký(f)ri(g)e(gh) e(f)lé(hg)i(g)son.(f) (::)\n"
  render_with_stub({
    renderer = "sile",
    cache = directory,
    pagebreakpreference = 0
  }, source)
  return render_with_stub({
    renderer = "sile",
    cache = directory,
    pagebreakpreference = 1
  }, source)
end)
scenario("page-break-glue", function()
  SILE.typesetter:chuck()
  engrave({
    renderer = "sile"
  }, "(c4) A(f) (::)\n")
  local target = SILE.typesetter.frame:getTargetLength():tonumber()
  local glue = break_glue_in_queue()
  assert_truthy(glue, "glue after a system")
  assert_close(target, glue.height.stretch:tonumber(), "break glue stretch")
  glue:adjustGlue(50)
  return assert_equal(0, glue.adjustment:tonumber(), "break glue is not adjusted")
end)
scenario("page-break-fills-frame", function()
  SILE.typesetter:chuck()
  engrave({
    renderer = "sile"
  }, "(c4) A(f) (::)\n")
  local target = SILE.typesetter.frame:getTargetLength():tonumber()
  local glue = break_glue_in_queue()
  local vboxlist = {
    tall_vbox(target * 0.6),
    glue,
    SILE.types.node.penalty({
      penalty = 0
    }),
    tall_vbox(target * 0.5),
    glue,
    SILE.types.node.penalty({
      penalty = 0
    })
  }
  local page = SILE.pagebuilder:findBestBreak({
    vboxlist = vboxlist,
    target = SILE.types.length(target)
  })
  assert_truthy(page, "page break accepted")
  local height = 0
  for _index_0 = 1, #page do
    local node = page[_index_0]
    if node.is_vbox then
      height = height + (node.height:tonumber() + node.depth:tonumber())
    end
  end
  return assert_truthy((height <= target), "page fits the frame")
end)
scenario("cache-hit", function()
  local directory = "tmp/spec-sile/cache-hit"
  os.execute("rm -rf " .. directory)
  render_with_stub({
    renderer = "sile",
    cache = directory
  }, "(c4) X(c) (::)\n")
  return render_with_stub({
    renderer = "sile",
    cache = directory
  }, "(c4) X(c) (::)\n")
end)
scenario("cache-lyric-key", function()
  local directory = "tmp/spec-sile/cache-lyric-key"
  os.execute("rm -rf " .. directory)
  local count
  count = function()
    local total = 0
    for entry in require("lfs").dir(directory) do
      if entry:match("%.manifest$") then
        total = total + 1
      end
    end
    return total
  end
  local options = {
    renderer = "sile",
    cache = directory
  }
  render_with_stub(options, "(c4) Ak(q) (::)\n")
  render_with_stub(options, "(c4) Ak(q) (::)\n")
  assert_equal(1, count(), "same options, cache hit")
  options.lyricwidthscale = 0.96
  render_with_stub(options, "(c4) Ak(q) (::)\n")
  assert_equal(2, count(), "lyric width scale in the key")
  options.lyricletterspacing = 0.01
  render_with_stub(options, "(c4) Ak(q) (::)\n")
  return assert_equal(3, count(), "lyric letter spacing in the key")
end)
scenario("cache-engine-digest", function()
  local directory = "tmp/spec-sile/cache-digest"
  os.execute("rm -rf " .. directory)
  local options = {
    renderer = "sile",
    cache = directory
  }
  local fingerprint = require("gabc_engine_digest")
  local real_digest = fingerprint.digest
  fingerprint.digest = function()
    return "digest-a"
  end
  render_with_stub(options, "(c4) W(k) (::)\n")
  local first = only_manifest(directory)
  render_with_stub(options, "(c4) W(k) (::)\n")
  local same_key = only_manifest(directory) == first
  fingerprint.digest = function()
    return "digest-b"
  end
  render_with_stub(options, "(c4) W(k) (::)\n")
  fingerprint.digest = real_digest
  local manifests = 0
  for entry in require("lfs").dir(directory) do
    if entry:match("%.manifest$") then
      manifests = manifests + 1
    end
  end
  assert_equal(true, same_key, "same digest, same key")
  return assert_equal(2, manifests, "different digest, different key")
end)
scenario("cache-incomplete", function()
  local directory = "tmp/spec-sile/cache-incomplete"
  os.execute("rm -rf " .. directory)
  local options = {
    renderer = "sile",
    cache = directory
  }
  render_with_stub(options, "(c4) Y(d) (::)\n")
  os.execute("rm -f " .. directory .. "/*-1.svg")
  return render_with_stub(options, "(c4) Y(d) (::)\n")
end)
scenario("cache-empty-manifest", function()
  local directory = "tmp/spec-sile/cache-empty"
  os.execute("rm -rf " .. directory)
  local options = {
    renderer = "sile",
    cache = directory
  }
  render_with_stub(options, "(c4) Z(e) (::)\n")
  write_file(only_manifest(directory), "")
  return render_with_stub(options, "(c4) Z(e) (::)\n")
end)
scenario("cache-missing-fields", function()
  local directory = "tmp/spec-sile/cache-fields"
  os.execute("rm -rf " .. directory)
  local options = {
    renderer = "sile",
    cache = directory
  }
  render_with_stub(options, "(c4) Aa(f) (::)\n")
  local manifest = only_manifest(directory)
  local fields = { }
  for field in read_file(manifest):gmatch("%S+") do
    fields[#fields + 1] = field
  end
  write_file(manifest, tostring(fields[1]) .. " -")
  render_with_stub(options, "(c4) Aa(f) (::)\n")
  directory = "tmp/spec-sile/cache-fields-image"
  os.execute("rm -rf " .. directory)
  options = {
    renderer = "sile",
    cache = directory,
    initial = "2",
    initialimage = tiny_image_path()
  }
  render_with_engine(options, "(c4) Ab(g) (::)\n")
  manifest = only_manifest(directory)
  fields = { }
  for field in read_file(manifest):gmatch("%S+") do
    fields[#fields + 1] = field
  end
  write_file(manifest, tostring(fields[1]) .. " 0 " .. tostring(fields[3]))
  return render_with_engine(options, "(c4) Ab(g) (::)\n")
end)
scenario("cache-none", function()
  return render_with_stub({
    renderer = "sile",
    cache = "none"
  }, "(c4) Ac(h) (::)\n")
end)
scenario("cache-directory", function()
  assert_equal(true, I.ensure_directory("tmp/spec-sile"), "existing directory")
  assert_equal(true, I.ensure_directory("tmp/spec-sile/newdir"), "created directory")
  assert_equal(true, I.ensure_directory("tmp/spec-sile/newdir/deep"), "created subdirectory")
  return expect_error("cannot create cache directory", "uncreatable directory", function()
    return I.ensure_directory("tmp/spec-sile/no-parent/dir")
  end)
end)
scenario("async-options", function()
  assert_equal(true, I.async_enabled({
    async = true
  }), "async true")
  assert_equal(true, I.async_enabled({
    async = "1"
  }), "async string")
  assert_equal(false, I.async_enabled({
    async = false
  }), "async false")
  assert_equal(2, I.jobs_count({
    jobs = 2
  }), "jobs")
  assert_equal(9, I.lyric_length("(c4) Al(f)le(g)lú(h)ia.(g) (::)\n"), "lyric length")
  local real_getenv = os.getenv
  os.getenv = function(name)
    if name == "GABC_ASYNC" then
      return "1"
    else
      return real_getenv(name)
    end
  end
  local from_env = I.async_enabled({ })
  os.getenv = real_getenv
  return assert_equal(true, from_env, "async from GABC_ASYNC")
end)
scenario("async-provisional", function()
  local directory = "tmp/spec-sile/cache-async"
  os.execute("rm -rf " .. directory)
  local async = require("gabc_async")
  local queued = { }
  local real_enqueue = async.enqueue
  async.enqueue = function(dir, task)
    queued[#queued + 1] = task
    return true
  end
  local real_execute = os.execute
  os.execute = function()
    return 0
  end
  render_with_stub({
    renderer = "sile",
    cache = directory,
    async = true,
    initialprint = "lettrine.pdf",
    asyncvariants = "0.95:1.05 0.92:1.08:7"
  }, "(c4) As(y)nc(::)\n")
  os.execute = real_execute
  async.enqueue = real_enqueue
  local index = upvalue_index(I.start_pool, "async_state")
  debug.setupvalue(I.start_pool, index, nil)
  assert_equal(1, #queued, "one task queued")
  assert_match("^%x+$", queued[1].key, "task key")
  assert_equal(false, queued[1].options.async, "worker stays synchronous")
  assert_equal("sile", queued[1].options.renderer, "options transmitted")
  assert_equal("lettrine.pdf", queued[1].options.initialprint, "initialprint transmitted")
  assert_equal("FreeSerif", queued[1].font.family, "font family transmitted")
  assert_equal(2, #queued[1].variants, "variants transmitted")
  assert_equal(0.95, queued[1].variants[1].min, "variant min")
  assert_equal(1.05, queued[1].variants[1].max, "variant max")
  return assert_equal(7, queued[1].variants[2].passes, "variant budget")
end)
local SVG = '<svg xmlns="http://www.w3.org/2000/svg" width="10" height="10" viewBox="0 0 10 10"><path d="M0 0 L1 1"/></svg>'
scenario("errors-source", function()
  expect_error("empty GABC source", "nil content", function()
    return SILE.Commands["gabc"]({ }, nil)
  end)
  expect_error("empty GABC source", "blank content", function()
    return engrave({ }, "   \n")
  end)
  expect_error("bad gabc", "engine error", function()
    return with_stub_engine((function()
      return I.render_gabc("(c4) Err(f) (::)\n", { }, gabc_self, nil)
    end), false, nil, "bad gabc")
  end)
  expect_error("invalid orthography", "bad orthography", function()
    return render_with_stub({
      renderer = "sile",
      orthography = "bogus"
    }, "(c4) T(y) (::)\n")
  end)
  return expect_error("invalid initial value", "invalid initial", function()
    return render_with_stub({
      renderer = "sile",
      initial = "abc"
    }, "(c4) N(s) (::)\n")
  end)
end)
scenario("errors-rsvg", function()
  local real_execute = os.execute
  local index = upvalue_index(I.have_rsvg, "rsvg_checked")
  debug.setupvalue(I.have_rsvg, index, nil)
  os.execute = function()
    return false
  end
  expect_error("rsvg%-convert not found", "missing rsvg", function()
    return I.system_pdf(SVG, "tmp/spec-sile/x.svg", "tmp/spec-sile/x.pdf", "auto")
  end)
  assert_equal(false, I.have_rsvg(), "cached missing rsvg")
  debug.setupvalue(I.have_rsvg, index, true)
  os.execute = function(command)
    if tostring(command):match("rsvg%-convert") then
      return 1
    end
    return real_execute(command)
  end
  expect_error("rsvg%-convert failed", "failing rsvg", function()
    return I.system_pdf(SVG, "tmp/spec-sile/x.svg", "tmp/spec-sile/x.pdf", "auto")
  end)
  os.execute = real_execute
  return debug.setupvalue(I.have_rsvg, index, nil)
end)
scenario("errors-gs", function()
  local real_execute = os.execute
  local index = upvalue_index(I.have_rsvg, "rsvg_checked")
  debug.setupvalue(I.have_rsvg, index, true)
  os.execute = function(command)
    if tostring(command):match("^gs ") then
      return 1
    end
    return real_execute(command)
  end
  expect_error("Ghostscript failed", "failing gs", function()
    return I.system_pdf(SVG, "tmp/spec-sile/x.svg", "tmp/spec-sile/x.pdf", "auto")
  end)
  os.execute = real_execute
  return debug.setupvalue(I.have_rsvg, index, nil)
end)
scenario("run-branches", function()
  local real_execute = os.execute
  os.execute = function()
    return true
  end
  local ok, status = I.run("true")
  assert_equal(true, ok, "run true result")
  assert_equal(true, status, "run true status")
  os.execute = function()
    return false
  end
  ok, status = I.run("false")
  assert_equal(false, ok, "run false result")
  assert_equal(false, status, "run false status")
  os.execute = real_execute
end)
scenario("helpers-width", function()
  SILE.settings:pushState()
  SILE.settings:set("gabc.width", nil)
  local frame = I.frame_width_pt()
  assert_equal(frame, I.width_pt({ }), "frame width")
  SILE.settings:set("gabc.width", "120pt")
  assert_equal(120, I.width_pt({ }), "width from setting")
  SILE.settings:set("gabc.width", "")
  assert_equal(frame, I.width_pt({ }), "empty width")
  SILE.settings:set("gabc.width", nil)
  assert_equal(frame, I.width_pt({ }), "nil width")
  SILE.settings:popState()
  assert_equal(100, I.width_pt({
    width = "100pt"
  }), "explicit width")
  local expected = SU.cast("measurement", "60%fw"):tonumber()
  return assert_equal(expected, I.width_pt({
    width = "60%"
  }), "percentage width")
end)
scenario("helpers-cache", function()
  assert_equal(nil, I.cache_directory({
    cache = "none"
  }), "cache none")
  assert_equal(nil, I.cache_directory({
    cache = ""
  }), "cache empty")
  assert_equal(nil, I.cache_directory({
    cache = "false"
  }), "cache false")
  assert_equal("somewhere", I.cache_directory({
    cache = "somewhere"
  }), "cache path")
  assert_equal(true, I.file_exists("tmp/spec-sile"), "file exists")
  return assert_equal(false, I.file_exists("tmp/spec-sile/nope"), "file missing")
end)
scenario("helpers-sources", function()
  local source_path = tiny_image_path()
  local data = tiny_image_data()
  local base_dir = source_path:match("^(.*)/[^/]*$")
  local file_name = source_path:match("([^/]*)$")
  assert_equal(data, I.read_image_source(data, nil), "raw image data")
  local from_base, path = I.read_image_source(file_name, base_dir)
  assert_equal(data, from_base, "image next to the GABC")
  assert_equal(source_path, path, "image path")
  local from_sile = I.read_image_source(source_path, nil)
  assert_equal(data, from_sile, "image resolved by SILE")
  assert_equal(nil, I.read_image_source("nope.png", nil), "missing image")
  local real_resolve = SILE.resolveFile
  SILE.resolveFile = function()
    return nil
  end
  local from_cwd = I.read_image_source(source_path, "")
  SILE.resolveFile = real_resolve
  return assert_equal(data, from_cwd, "image from the current directory")
end)
scenario("helpers-image-loader", function()
  local source_path = tiny_image_path()
  local base_dir = source_path:match("^(.*)/[^/]*$")
  local file_name = source_path:match("([^/]*)$")
  local loader = I.image_loader(base_dir, { })
  assert_equal(nil, loader(42), "non-string image")
  assert_equal(nil, loader("   "), "blank image")
  assert_equal(nil, loader("nope.png"), "missing image")
  assert_equal(nil, loader("examples/P.webp"), "undecodable image")
  local image = loader(file_name)
  assert_truthy(image, "decoded image")
  assert_match("^data:image/png;base64,", image.href, "image href")
  local plain = I.image_loader(base_dir, nil)
  assert_truthy(plain(tiny_image_data()), "raw image")
  local tuned = I.image_loader(base_dir, {
    initialthreshold = 200,
    initialopening = 0.05
  })
  assert_truthy(tuned(file_name), "tuned image")
  assert_equal("", I.image_cache_key({ }, nil), "no image key")
  local key = I.image_cache_key({
    initialimage = source_path
  }, ".")
  local escaped_path = source_path:gsub("%p", "%%%0")
  assert_match("^" .. escaped_path .. ":", key, "image key")
  return assert_equal("nope.png", I.image_cache_key({
    initialimage = "nope.png"
  }, "."), "missing image key")
end)
scenario("helpers-pdf-image-loader", function()
  local path = "spec/fixtures/lettrine-jpx-smask.pdf"
  local loader = I.image_loader("", { })
  local image = loader(path)
  assert_truthy(image, "decoded PDF lettrine")
  assert_equal(713, image.width, "PDF width")
  assert_equal(1033, image.height, "PDF height")
  assert_match("^data:application/pdf;base64,", image.href, "PDF href")
  local raw_image = loader(read_file(path))
  assert_truthy(raw_image, "raw PDF data")
  return assert_equal(image.href, raw_image.href, "raw PDF href")
end)
scenario("special-chars", function()
  local directory = "tmp/spec-sile/cache-special"
  os.execute("rm -rf " .. directory)
  render_with_stub({
    renderer = "sile",
    cache = directory
  }, "(c4) <sp>V/</sp> Dó(f)mi(g)nus.(h) (::)\n")
  local svg = nil
  for entry in require("lfs").dir(directory) do
    if entry:match("%-1%.svg$") then
      svg = read_file(directory .. "/" .. entry)
    end
  end
  assert_truthy(svg, "cached slice")
  assert_truthy(svg:find("℣.", 1, true), "versicle sign recomposed")
  assert_truthy(svg:find("℟.", 1, true), "response sign recomposed")
  assert_truthy(svg:find("font-family: 'FreeSerif'", 1, true), "text family kept")
  assert_truthy((not svg:find("Exsurge Characters", 1, true)), "Exsurge family dropped")
  return assert_truthy(svg:find("fill: #d00", 1, true), "rubric colour kept")
end)
local text_advance
text_advance = function(family, size, text)
  local options = SILE.font.loadDefaults({
    family = family,
    size = size,
    weight = 400,
    style = "normal"
  })
  options.family = family
  options.filename = nil
  local width = 0
  local _list_0 = SILE.shaper:shapeToken(text, options)
  for _index_0 = 1, #_list_0 do
    local item = _list_0[_index_0]
    width = width + item.width
  end
  return width
end
scenario("special-chars-measure", function()
  local directory = "tmp/spec-sile/cache-special-measure"
  os.execute("rm -rf " .. directory)
  render_with_engine({
    renderer = "sile",
    cache = directory,
    textfont = "FreeMono",
    width = "240pt"
  }, "(c4) <sp>V/</sp>. Ut(d) <sp>R/</sp>. Ut(d) (::)\n")
  local svg = nil
  for entry in require("lfs").dir(directory) do
    if entry:match("%-1%.svg$") then
      svg = read_file(directory .. "/" .. entry)
    end
  end
  assert_truthy(svg, "cached slice")
  local checked = 0
  local previous_end = nil
  local offsets = { }
  local pos = 1
  while true do
    local start, stop, closing, tag = svg:find("<(/?)(%a+)[^>]*>", pos)
    if not (start) then
      break
    end
    local next_pos = stop + 1
    if tag == "g" then
      if closing == "/" then
        table.remove(offsets)
      else
        local x = svg:sub(start, stop):match('transform="translate%(([^,]+),')
        offsets[#offsets + 1] = tonumber(x) or 0
      end
    elseif tag == "text" and closing ~= "/" then
      local close_start = assert(svg:find("</text>", stop + 1, true))
      local attrs = svg:sub(start, stop)
      local body = svg:sub(stop + 1, close_start - 1)
      next_pos = close_start + 7
      local relative_x = tonumber(attrs:match(' x="([^"]+)"'))
      local offset = 0
      for _index_0 = 1, #offsets do
        local value = offsets[_index_0]
        offset = offset + value
      end
      local text_x = offset + relative_x
      local size = tonumber(attrs:match('font%-size="([^"]+)"'))
      local text_family = attrs:match('font%-family="([^"]+)"')
      local sign = body:match("([℣℟])%.")
      if sign then
        local first_attrs, first_text = body:match("<tspan([^>]*)>(.-)</tspan>")
        local next_attrs = body:match("<tspan[^>]*>.-</tspan><tspan([^>]*)>")
        local next_x = next_attrs and tonumber(next_attrs:match(' x="([^"]+)"'))
        local drawn_family = first_attrs:match("font%-family: '([^']+)'")
        assert_truthy(next_x, "explicit x after " .. tostring(sign))
        assert_truthy(drawn_family, "drawn family of " .. tostring(sign))
        local reserved = next_x - relative_x
        local drawn = text_advance(drawn_family, size, first_text) + text_advance(text_family, size, " ")
        assert_near(drawn, reserved, 0.01, "reserved advance of " .. tostring(sign))
        assert_truthy(next_x >= relative_x + text_advance(drawn_family, size, first_text) - 0.01, "text after " .. tostring(sign) .. " does not overlap it")
        if previous_end then
          assert_truthy(text_x >= previous_end - 0.01, tostring(sign) .. " starts after the previous lyric")
        end
        checked = checked + 1
      end
      previous_end = text_x
      for span_attrs, span_text in body:gmatch("<tspan([^>]*)>(.-)</tspan>") do
        local family = span_attrs:match("font%-family: '([^']+)'" or text_family)
        previous_end = previous_end + text_advance(family, size, span_text)
      end
    end
    pos = next_pos
  end
  return assert_equal(2, checked, "both signs checked")
end)
scenario("lyric-word-gap", function()
  local directory = "tmp/spec-sile/cache-word-gap"
  os.execute("rm -rf " .. directory)
  render_with_engine({
    cache = directory,
    width = "300pt",
    fontsize = "engine",
    staffsize = 0.643,
    textscale = 0.857,
    spacelinestext = 1.6,
    spacebetweensystems = 0.4,
    orthography = "1962",
    textfont = "FreeSerif"
  }, read_file("spec/sile/gaudete-1225-11.gabc"))
  local svg = nil
  for entry in require("lfs").dir(directory) do
    if entry:match("%.svg$") then
      local slice = read_file(directory .. "/" .. entry)
      if slice:find(">co,<", 1, true) and slice:find(">gau<", 1, true) then
        svg = slice
      end
    end
  end
  assert_truthy(svg, "système contenant « co, » et « gau »")
  local positions = { }
  local offsets = { }
  local pos = 1
  while true do
    local start, stop, closing, tag = svg:find("<(/?)(%a+)[^>]*>", pos)
    if not (start) then
      break
    end
    local next_pos = stop + 1
    if tag == "g" then
      if closing == "/" then
        table.remove(offsets)
      else
        local x = svg:sub(start, stop):match('transform="translate%(([^,]+),')
        offsets[#offsets + 1] = tonumber(x) or 0
      end
    elseif tag == "text" and closing ~= "/" then
      local close_start = assert(svg:find("</text>", stop + 1, true))
      local attrs = svg:sub(start, stop)
      local body = svg:sub(stop + 1, close_start - 1)
      next_pos = close_start + 7
      local relative_x = tonumber(attrs:match(' x="([^"]+)"'))
      local offset = 0
      for _index_0 = 1, #offsets do
        local value = offsets[_index_0]
        offset = offset + value
      end
      local family = attrs:match('font%-family="([^"]+)"')
      local size = tonumber(attrs:match('font%-size="([^"]+)"'))
      local first = body:match("<tspan[^>]*>(.-)</tspan>")
      if first == "co," or first == "gau" then
        positions[first] = {
          x = offset + relative_x,
          size = size,
          family = family
        }
      end
    end
    pos = next_pos
  end
  assert_truthy(positions["co,"], "« co, » introuvable")
  assert_truthy(positions["gau"], "« gau » introuvable")
  local co = positions["co,"]
  local gau = positions["gau"]
  local space = text_advance(gau.family, gau.size, " ")
  local gap = gau.x - co.x - text_advance(co.family, co.size, "co,")
  return assert_truthy(gap + 0.01 >= space, "mots soudés : écart " .. tostring(gap) .. " < espace " .. tostring(space))
end)
scenario("helpers-font", function()
  local font = I.sile_font("FreeSerif")
  assert_match("FreeSerif", font.family, "font family")
  assert_equal(font, I.sile_font("FreeSerif"), "font cache")
  SILE.settings:pushState()
  SILE.settings:set("gabc.textfont", "")
  assert_truthy(I.sile_font(""), "document font")
  SILE.settings:set("gabc.textfont", "FreeSerif")
  assert_truthy(I.sile_font(nil), "textfont setting")
  return SILE.settings:popState()
end)
scenario("helpers-orthography-initial", function()
  assert_equal(true, I.orthography_1962({ }), "default orthography")
  assert_equal(true, I.orthography_1962({
    orthography = "1962"
  }), "1962")
  assert_equal(false, I.orthography_1962({
    orthography = "original"
  }), "original")
  expect_error("invalid orthography", "bad orthography helper", function()
    return I.orthography_1962({
      orthography = "x"
    })
  end)
  assert_equal(3, I.drop_cap_lines({
    initialheight = 2.5
  }, ""), "explicit height")
  assert_equal(1, I.drop_cap_lines({
    initial = "auto"
  }, ""), "auto, no header")
  assert_equal(2, I.drop_cap_lines({
    initial = "auto"
  }, "initial-style: 2;\n%%\n"), "auto, header")
  assert_equal(1, I.drop_cap_lines({
    initial = "none"
  }, ""), "none")
  assert_equal(1, I.drop_cap_lines({
    initial = "false"
  }, ""), "false")
  assert_equal(1, I.drop_cap_lines({
    initial = 0
  }, ""), "zero")
  assert_equal(3, I.drop_cap_lines({
    initial = "3"
  }, ""), "number")
  return assert_equal(1, I.drop_cap_lines({
    initial = "abc"
  }, ""), "invalid number")
end)
scenario("provider", function()
  local deps = I.provider(".", { })
  assert_truthy(deps.load_font, "provider font")
  assert_truthy(deps.load_image, "provider image")
  assert_equal("text", deps.tr("text"), "provider tr")
  deps.log.warn("warned")
  return deps.log.info("informed")
end)
local run_tests
run_tests = function()
  I = collect_internals(SILE.packages.gabc.registerCommands)
  gabc_self = SILE.documentState.documentClass.packages.gabc
  run_scenarios()
  SILE.typesetter:chuck()
  local handle = _G.GABC_LINECOV_HANDLE
  if handle then
    _G.GABC_LINECOV_HANDLE = nil
    handle.stop()
    return handle.write(os.getenv("GABC_LINECOV_STATS") or "luacov.stats.out")
  end
end
package.registerCommands = function(self)
  return self:registerCommand("runinitspec", (function(_, _)
    return run_tests()
  end), "Runs the init.moon SILE spec")
end
return package
