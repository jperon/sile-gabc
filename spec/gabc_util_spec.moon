-- gabc_util: pure helpers extracted from init.moon. Runs under bare
-- LuaJIT with busted, never loads SILE.

u = require "gabc_util"
dropcap = require "gabc_dropcap"

-- Run a function that is expected to fail, return the error message.
fails = (f) ->
   ok, err = pcall f
   assert.is_false ok
   tostring err

be32 = (n) ->
   string.char(
      math.floor(n / 0x1000000) % 256,
      math.floor(n / 0x10000) % 256,
      math.floor(n / 0x100) % 256,
      n % 256)

-- A PNG chunk: length, type, payload, dummy CRC (png_chunks ignores it).
chunk = (kind, payload) ->
   be32(#payload) .. kind .. payload .. "\0\0\0\0"

ihdr = (width, height, depth=8, color=0, compression=0, filter=0, interlace=0) ->
   be32(width) .. be32(height) ..
      string.char(depth, color, compression, filter, interlace)

png = (...) ->
   u.PNG_SIGNATURE .. table.concat { ... }

describe "gabc_util.split_header", ->
   it "splits at the %% line, keeping the newlines", ->
      header, body = u.split_header "name: test;\n%%\n(c4) A(f)"
      assert.are.equal "name: test;\n", header
      assert.are.equal "\n(c4) A(f)", body

   it "returns the whole source when there is no %% line", ->
      header, body = u.split_header "abc\ndef"
      assert.are.equal "abc\ndef", header
      assert.are.equal "abc\ndef", body

   it "accepts an empty header and a %%-line with blanks or CR", ->
      header, body = u.split_header "%%\nbody"
      assert.are.equal "", header
      assert.are.equal "\nbody", body
      header, body = u.split_header "  %%%\r\nbody"
      assert.are.equal "", header
      assert.are.equal "\nbody", body
      header, body = u.split_header "a;\r\n%%\r\nbody"
      assert.are.equal "a;\r\n", header
      assert.are.equal "\nbody", body

   it "does not split on an inline % or a %% at end of input", ->
      assert.are.equal "a%%b\nbody", (u.split_header "a%%b\nbody")
      header, body = u.split_header "a;\n%%"
      assert.are.equal "a;\n", header
      assert.are.equal "", body

   it "agrees with the engine's implementation on the corpus", ->
      -- The package keeps its copy (loading the engine in every spec is too
      -- slow); this checks the two never drift.
      engine = require "gabc_engine"
      lfs = require "lfs"
      check = (label, source) ->
         expected_header, expected_body = engine.split_header source
         header, body = u.split_header source
         assert.are.equal expected_header, header, label
         assert.are.equal expected_body, body, label
      for directory in *{ "vendor/gabc/test/corpus", "examples" }
         for entry in lfs.dir directory
            if entry\match "%.gabc$"
               path = directory .. "/" .. entry
               handle = assert io.open path, "rb"
               source = handle\read "*a"
               handle\close!
               check path, source
      for source in *{ "", "abc", "%%", "%%\n", "\n%%\n", "a;\r\n%%\r\nb", "x\n  %%%\r\n y" }
         check string.format("%q", source), source

describe "gabc_util.normalize_options", ->
   it "returns the same table when there is no alias", ->
      options = { width: "10pt" }
      assert.are.equal options, u.normalize_options options

   it "maps a dashed engine name to the flat package name", ->
      assert.are.same { initial: 3 }, u.normalize_options { ["initial-style"]: 3 }
      assert.are.same { initialimage: "x.png" },
         u.normalize_options { ["initial-image"]: "x.png" }
      assert.are.same { initialprint: "x.pdf" },
         u.normalize_options { ["initial-print"]: "x.pdf" }

   it "keeps a canonical value over its alias and drops the alias", ->
      assert.are.same { initial: 2 },
         u.normalize_options { ["initial-style"]: 3, initial: 2 }

   it "normalizes several aliases and plain keys together", ->
      normalized = u.normalize_options {
         ["initial-style"]: 3
         ["initial-x-offset"]: -1
         ["initial-y-offset"]: 2
         width: "10pt"
      }
      assert.are.same { initial: 3, initialxoffset: -1, initialyoffset: 2,
         width: "10pt" }, normalized

   it "ignores an alias whose value is nil", ->
      options = { ["initial-style"]: nil, width: "1" }
      assert.are.equal options, u.normalize_options options

describe "gabc_util.force_initial", ->
   it "leaves the source alone for nil, empty or auto", ->
      assert.are.equal "src", u.force_initial "src", nil, error
      for value in *{ "", "auto" }
         assert.are.equal "src", u.force_initial "src", value, error

   it "forces none/false/0 to initial-style: 0", ->
      for value in *{ "none", "false", "0", 0 }
         assert.are.equal "initial-style: 0;\n%%\nsrc",
            u.force_initial "src", value, error

   it "parses a number, floors it and prepends the header", ->
      assert.are.equal "initial-style: 3;\n%%\nsrc", u.force_initial "src", 3, error
      assert.are.equal "initial-style: 2;\n%%\nsrc", u.force_initial "src", "2", error
      assert.are.equal "initial-style: 2;\n%%\nsrc", u.force_initial "src", 2.9, error

   it "inserts before an existing header", ->
      -- split_header keeps the newline of the header and the one after %%.
      assert.are.equal "initial-style: 2;\nname: x;\n%%\n\nbody",
         u.force_initial "name: x;\n%%\nbody", 2, error

   it "reports an invalid value", ->
      err = fails -> u.force_initial "src", "abc", error
      assert.is_truthy err\find("invalid initial value 'abc'", 1, true)
      err = fails -> u.force_initial "src", -1, error
      assert.is_truthy err\find("invalid initial value '-1'", 1, true)

describe "gabc_util.dimensions_key", ->
   it "is empty for nil or an empty table", ->
      assert.are.equal "", u.dimensions_key nil
      assert.are.equal "", u.dimensions_key {}

   it "sorts the names and stringifies the values", ->
      assert.are.equal "a=1,b=2", u.dimensions_key { b: 2, a: 1 }
      assert.are.equal "a=x,z=true", u.dimensions_key { z: true, a: "x" }
      assert.are.equal "only=5", u.dimensions_key { only: 5 }

describe "gabc_util.shell_quote", ->
   it "wraps in single quotes", ->
      assert.are.equal "'abc'", u.shell_quote "abc"
      assert.are.equal "'a b'", u.shell_quote "a b"
      assert.are.equal "''", u.shell_quote ""

   it "escapes an embedded single quote and stringifies numbers", ->
      assert.are.equal "'a'\\''b'", u.shell_quote "a'b"
      assert.are.equal "'42'", u.shell_quote 42

describe "gabc_util.u32", ->
   it "reads a big-endian unsigned 32-bit integer", ->
      assert.are.equal 1, u.u32 "\0\0\0\1", 1
      assert.are.equal 256, u.u32 "\0\0\1\0", 1
      assert.are.equal 4294967295, u.u32 "\255\255\255\255", 1

   it "returns nil when the four bytes are not there", ->
      assert.is_nil u.u32 "\0\0\0", 1
      assert.is_nil u.u32 "", 1

describe "gabc_util.png_chunks", ->
   it "rejects a non-PNG", ->
      chunks, err = u.png_chunks "hello"
      assert.is_nil chunks
      assert.are.equal "not a PNG", err

   it "collects chunks by type, in order", ->
      data = png(
         chunk("IHDR", "abcdefghijklm"),
         chunk("IDAT", "x"),
         chunk("IDAT", "y"),
         chunk("IEND", ""))
      chunks = u.png_chunks data
      assert.are.equal "abcdefghijklm", chunks.IHDR[1]
      assert.are.same { "x", "y" }, chunks.IDAT
      assert.are.same { "" }, chunks.IEND

   it "stops at IEND and ignores a truncated trailing chunk", ->
      data = png(chunk("IEND", ""), chunk("IDAT", "late")) .. "\0\0"
      chunks = u.png_chunks data
      assert.is_nil chunks.IDAT
      assert.is_truthy chunks.IEND

describe "gabc_util.png_size", ->
   it "reads the IHDR dimensions", ->
      data = png(chunk("IHDR", ihdr(7, 5)), chunk("IEND", ""))
      assert.are.same { width: 7, height: 5 }, u.png_size data

   it "rejects a non-PNG, a missing header and an empty image", ->
      size, err = u.png_size "hello"
      assert.is_nil size
      assert.are.equal "not a PNG", err
      size, err = u.png_size png(chunk("IEND", ""))
      assert.is_nil size
      assert.are.equal "missing PNG header", err
      size, err = u.png_size png(chunk("IHDR", ihdr(0, 5)))
      assert.is_nil size
      assert.are.equal "empty PNG", err

describe "gabc_util.paeth", ->
   it "picks a, b or c by the smallest distance", ->
      assert.are.equal 1, u.paeth 1, 2, 3 -- p=0, pa=1
      assert.are.equal 15, u.paeth 10, 20, 15 -- p=15, pc=0
      assert.are.equal 20, u.paeth 10, 20, 0 -- p=30, pb=10
      assert.are.equal 0, u.paeth 0, 0, 0

describe "gabc_util.unfilter_png", ->
   it "keeps filter 0 and undoes Sub (1)", ->
      assert.are.same { { 1, 2, 3 } }, u.unfilter_png "\0" .. string.char(1, 2, 3), 1, 3, 1
      -- Sub: each byte adds the one bpp to its left.
      assert.are.same { { 10, 30, 60 } }, u.unfilter_png "\1" .. string.char(10, 20, 30), 1, 3, 1

   it "undoes Up (2)", ->
      raw = "\0" .. string.char(5, 6) .. "\2" .. string.char(1, 2)
      assert.are.same { { 5, 6 }, { 6, 8 } }, u.unfilter_png raw, 2, 2, 1

   it "undoes Average (3)", ->
      -- row2: i=1 left=0  up=10 -> 5+5=10
      --       i=2 left=10 up=10 -> 5+10=15
      raw = "\0" .. string.char(10, 10) .. "\3" .. string.char(5, 5)
      assert.are.same { { 10, 10 }, { 10, 15 } }, u.unfilter_png raw, 2, 2, 1

   it "undoes Paeth (4)", ->
      -- row2 i=1: paeth(0,10,0)=10  -> 5+10=15
      --      i=2: paeth(15,20,10)=20 -> 5+20=25
      raw = "\0" .. string.char(10, 20) .. "\4" .. string.char(5, 5)
      assert.are.same { { 10, 20 }, { 15, 25 } }, u.unfilter_png raw, 2, 2, 1

   it "rejects an unknown filter or truncated data", ->
      rows, err = u.unfilter_png "\5\0", 1, 1, 1
      assert.is_nil rows
      assert.are.equal "unknown PNG filter 5", err
      rows, err = u.unfilter_png "", 1, 1, 1
      assert.is_nil rows
      assert.are.equal "truncated PNG data", err
      rows, err = u.unfilter_png "\0", 1, 1, 1
      assert.is_nil rows
      assert.are.equal "truncated PNG data", err

describe "gabc_util.png_sample", ->
   it "reads 8-bit samples and pads missing ones with 0", ->
      row = { 10, 20, 30 }
      assert.are.equal 10, u.png_sample row, 0, 8
      assert.are.equal 30, u.png_sample row, 2, 8
      assert.are.equal 0, u.png_sample row, 5, 8

   it "reads the high byte of 16-bit samples", ->
      row = { 0x12, 0x34, 0x56, 0x78 }
      assert.are.equal 0x12, u.png_sample row, 0, 16
      assert.are.equal 0x56, u.png_sample row, 1, 16

   it "unpacks sub-byte samples from their bit position", ->
      -- 0xD8 = 11 01 10 00 at depth 2
      row = { 0xD8 }
      assert.are.equal 3, u.png_sample row, 0, 2
      assert.are.equal 1, u.png_sample row, 1, 2
      assert.are.equal 2, u.png_sample row, 2, 2
      assert.are.equal 0, u.png_sample row, 3, 2
      -- 0xAB at depth 4: high nibble then low nibble
      assert.are.equal 10, u.png_sample { 0xAB }, 0, 4
      assert.are.equal 11, u.png_sample { 0xAB }, 1, 4
      -- 0xA0 at depth 1: 1 0 1 0 0 0 0 0
      assert.are.equal 1, u.png_sample { 0xA0 }, 0, 1
      assert.are.equal 0, u.png_sample { 0xA0 }, 1, 1
      assert.are.equal 1, u.png_sample { 0xA0 }, 2, 1

describe "gabc_util.scaled_sample", ->
   it "keeps 8- and 16-bit values as-is", ->
      assert.are.equal 42, u.scaled_sample { 42 }, 0, 8
      assert.are.equal 0x12, u.scaled_sample { 0x12, 0x34 }, 0, 16

   it "scales sub-byte values to 0-255", ->
      assert.are.equal 170, u.scaled_sample { 0xAB }, 0, 4 -- high nibble 10 -> 10*255/15
      assert.are.equal 255, u.scaled_sample { 0xC0 }, 0, 2 -- top bits 3 -> 3*255/3
      assert.are.equal 0, u.scaled_sample { 0 }, 0, 1
      assert.are.equal 255, u.scaled_sample { 0x80 }, 0, 1

describe "gabc_util.luminance", ->
   it "uses the 299/587/114 weights, rounded", ->
      assert.are.equal 255, u.luminance 255, 255, 255
      assert.are.equal 0, u.luminance 0, 0, 0
      assert.are.equal 76, u.luminance 255, 0, 0
      assert.are.equal 150, u.luminance 0, 255, 0
      assert.are.equal 29, u.luminance 0, 0, 255
      assert.are.equal 2, u.luminance 1, 2, 3

describe "gabc_util.sliding_filter", ->
   full = { { true, true, true }, { true, true, true }, { true, true, true } }
   center = { { false, false, false }, { false, true, false }, { false, false, false } }

   it "erodes a full block (zero border enters the sliding window)", ->
      -- As implemented: the window runs x-2r..x, so the right/bottom zero
      -- border is seen but the left/top one is not inserted before x=1.
      expected = {
         { true, true, false }
         { true, true, false }
         { false, false, false }
      }
      assert.are.same expected, u.sliding_filter full, 3, 3, 1, false

   it "is the identity for radius 0", ->
      rows = { { true, false }, { false, true } }
      assert.are.same rows, u.sliding_filter rows, 2, 2, 0, false
      assert.are.same rows, u.sliding_filter rows, 2, 2, 0, true

   it "dilates a centre pixel over the whole block", ->
      assert.are.same full, u.sliding_filter center, 3, 3, 1, true

describe "gabc_util.open_mask", ->
   it "is the identity for a radius rounding to 0", ->
      rows = { { true, false }, { false, true } }
      assert.are.equal rows, u.open_mask rows, 2, 2, 0
      assert.are.equal rows, u.open_mask rows, 2, 2, 0.4

   it "keeps a thick block and removes an isolated pixel", ->
      full = { { true, true, true }, { true, true, true }, { true, true, true } }
      assert.are.same full, u.open_mask full, 3, 3, 1
      center = { { false, false, false }, { false, true, false }, { false, false, false } }
      empty = { { false, false, false }, { false, false, false }, { false, false, false } }
      assert.are.same empty, u.open_mask center, 3, 3, 1

describe "gabc_util.base64", ->
   it "encodes the RFC 4648 vectors", ->
      assert.are.equal "", u.base64 ""
      assert.are.equal "Zg==", u.base64 "f"
      assert.are.equal "Zm8=", u.base64 "fo"
      assert.are.equal "Zm9v", u.base64 "foo"
      assert.are.equal "Zm9vYg==", u.base64 "foob"
      assert.are.equal "Zm9vYmE=", u.base64 "fooba"
      assert.are.equal "Zm9vYmFy", u.base64 "foobar"

-- Former per-character decoder, kept as the oracle for the block decoder.
reference_base64_decode = (text) ->
   alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
   values = {}
   for index = 1, #alphabet
      values[alphabet\sub index, index] = index - 1
   data = tostring(text or "")\gsub "%s", ""
   data = data\gsub "=+$", ""
   out = {}
   buffer, bits = 0, 0
   for index = 1, #data
      value = values[data\sub index, index]
      return nil, "invalid base64 character" unless value
      buffer = buffer * 64 + value
      bits += 6
      if bits >= 8
         bits -= 8
         out[#out + 1] = string.char math.floor(buffer / 2 ^ bits) % 256
         buffer = buffer % 2 ^ bits
   if bits >= 6
      return nil, "truncated base64"
   if bits > 0 and buffer != 0
      return nil, "non-zero base64 padding"
   table.concat out

describe "gabc_util.base64_decode", ->
   it "decodes the RFC 4648 vectors, padding or not", ->
      assert.are.equal "", u.base64_decode ""
      assert.are.equal "f", u.base64_decode "Zg=="
      assert.are.equal "fo", u.base64_decode "Zm8="
      assert.are.equal "foo", u.base64_decode "Zm9v"
      assert.are.equal "foob", u.base64_decode "Zm9vYg=="
      assert.are.equal "fooba", u.base64_decode "Zm9vYmE="
      assert.are.equal "foobar", u.base64_decode "Zm9vYmFy"
      assert.are.equal "foobar", u.base64_decode "Zm9v YmFy\n"

   it "round-trips every byte value", ->
      data = {}
      for byte = 0, 255
         data[#data + 1] = string.char byte
      data = table.concat data
      assert.are.equal data, u.base64_decode u.base64 data

   it "reports a bad character, a truncated group and bad padding", ->
      value, err = u.base64_decode "Zm9v!"
      assert.is_nil value
      assert.are.equal "invalid base64 character", err
      value, err = u.base64_decode "Zm9vY"
      assert.is_nil value
      assert.are.equal "truncated base64", err
      value, err = u.base64_decode "Zh=="
      assert.is_nil value
      assert.are.equal "non-zero base64 padding", err

   it "matches the former decoder for lengths 0 to 10, padding or not, with whitespace", ->
      for length = 0, 10
         for seed = 0, 2
            data = ""
            for i = 1, length
               data = data .. string.char((i * 37 + seed * 61 + length * 17) % 256)
            encoded = u.base64 data
            candidates = {
               encoded
               encoded\gsub("=+$", "")
               " \n" .. encoded\sub(1, 2) .. " \t" .. encoded\sub(3) .. "\n"
            }
            for candidate in *candidates
               got, got_err = u.base64_decode candidate
               want, want_err = reference_base64_decode candidate
               assert.are.equal want, got
               assert.are.equal want_err, got_err
               assert.are.equal data, got
      -- Several blocks (4096 characters each) against the oracle.
      large = {}
      for i = 1, 10000
         large[#large + 1] = string.char((i * 31) % 256)
      large = table.concat large
      assert.are.equal large, u.base64_decode(u.base64 large)
      assert.are.equal reference_base64_decode(u.base64 large), u.base64_decode(u.base64 large)

   it "matches the former decoder on every error case", ->
      cases = {
         "!", "Zm9v!", "Zm9vY", "Z", "Zh", "Zh==", "Zm9", "Zm9=", "Zm9vYQ",
         "Zm9vYR==", "Zm9=YQ==", "=Zm9v", "Zg==Zg==", "====", "Zg===",
         "Z===", "Zm9v====", "Zm*v", "Zm9v\n!", "Zg = =!", "====!", "A",
         "AB", "AC", "AD", "AAA", "AAB", "AAC", "AAD", "Zm9vYQ==", "Zm9vYR"
      }
      for candidate in *cases
         got, got_err = u.base64_decode candidate
         want, want_err = reference_base64_decode candidate
         assert.are.equal want, got, candidate
         assert.are.equal want_err, got_err, candidate

describe "gabc_util.pad_svg_right", ->
   it "widens the width and the viewBox on the right", ->
      svg = '<svg width="100" height="50" viewBox="0 0 100 50"></svg>'
      assert.are.equal '<svg width="110" height="50" viewBox="0 0 110 50"></svg>',
         u.pad_svg_right svg, 10

   it "keeps the original minx/miny strings and adds the margin to the width", ->
      svg = '<svg width="100" height="40" viewBox="-5 -2 100.5 40"></svg>'
      assert.are.equal '<svg width="112" height="40" viewBox="-5 -2 112.5 40"></svg>',
         u.pad_svg_right svg, 12

   it "returns the SVG unchanged when it cannot parse it", ->
      assert.are.equal "hello", u.pad_svg_right "hello", 10
      assert.are.equal '<svg width="100"></svg>', u.pad_svg_right '<svg width="100"></svg>', 10
      assert.are.equal '<svg viewBox="0 0 10 10"></svg>',
         u.pad_svg_right '<svg viewBox="0 0 10 10"></svg>', 10

   it "keeps the rest of the document", ->
      assert.are.equal '<svg width="12" viewBox="0 0 12 5"><g/></svg>',
         u.pad_svg_right '<svg width="10" viewBox="0 0 10 5"><g/></svg>', 2

describe "gabc_util.pad_svg_left", ->
   it "widens on the left, shifting minx by the margin", ->
      svg = '<svg width="100" height="40" viewBox="0 0 100 40"></svg>'
      assert.are.equal '<svg width="110" height="40" viewBox="-10 0 110 40"></svg>',
         u.pad_svg_left svg, 10
      svg = '<svg width="100" viewBox="-5 2 50 20"></svg>'
      assert.are.equal '<svg width="103" viewBox="-8 2 53 20"></svg>',
         u.pad_svg_left svg, 3

   it "does nothing for a missing or non-positive margin", ->
      svg = '<svg width="100" viewBox="0 0 100 40"></svg>'
      assert.are.equal svg, u.pad_svg_left svg, nil
      assert.are.equal svg, u.pad_svg_left svg, 0
      assert.are.equal svg, u.pad_svg_left svg, -2

   it "returns the SVG unchanged when it cannot parse it", ->
      assert.are.equal "hello", u.pad_svg_left "hello", 10
      assert.are.equal '<svg width="100"></svg>', u.pad_svg_left '<svg width="100"></svg>', 10

describe "gabc_util.extract_dropcap_image", ->
   it "does nothing without geometry or without an image", ->
      svg = '<svg><g class="chantLine"></g></svg>'
      cleaned, image = u.extract_dropcap_image svg, nil
      assert.are.equal svg, cleaned
      assert.is_nil image
      cleaned, image = u.extract_dropcap_image svg, { x: 1, y: 2, width: 3, height: 4 }
      assert.are.equal svg, cleaned
      assert.is_nil image

   it "removes the image and shifts its geometry by the chantLine translate", ->
      svg = '<g class="chantLine" transform="translate(20,30)">' ..
         '<image x="1" y="2" class="dropCapImage" xlink:href="data:x"></image>' ..
         '<g></g></g>'
      cleaned, image = u.extract_dropcap_image svg, { x: 5, y: 6, width: 10, height: 12 }
      assert.are.equal '<g class="chantLine" transform="translate(20,30)"><g></g></g>', cleaned
      assert.are.same { x: 25, y: 36, width: 10, height: 12 }, image

   it "handles a self-closing image and a signed translate", ->
      svg = '<image class="dropCapImage" xlink:href="x"/><g class="chantLine"></g>'
      cleaned, image = u.extract_dropcap_image svg, { x: 1, y: 2, width: 3, height: 4 }
      assert.are.equal '<g class="chantLine"></g>', cleaned
      assert.are.same { x: 1, y: 2, width: 3, height: 4 }, image
      svg = '<g class="chantLine" transform="translate(-5.5, 10)">' ..
         '<image class="dropCapImage"></image></g>'
      _, image = u.extract_dropcap_image svg, { x: 1, y: 2, width: 3, height: 4 }
      assert.are.same { x: -4.5, y: 12, width: 3, height: 4 }, image

describe "gabc_util.rewrite_special_chars", ->
   it "recomposes ℣/℟ in the given family, keeping the rubric colour and period", ->
      svg = '<text><tspan class="rubric" style="font-family: \'Exsurge Characters\';fill: #d00;" >V.</tspan>' ..
         '<tspan style="font-family: \'Exsurge Characters\';fill: #d00;" >r.</tspan></text>'
      assert.are.equal '<text><tspan class="rubric" style="font-family: \'FreeSerif\';fill: #d00;" >℣.</tspan>' ..
         '<tspan style="font-family: \'FreeSerif\';fill: #d00;" >℟.</tspan></text>',
         u.rewrite_special_chars svg, "FreeSerif"

   it "leaves other families and spans alone", ->
      svg = '<text font-family="FreeSerif">A</text>'
      assert.are.equal svg, u.rewrite_special_chars svg, "FreeSerif"

   it "keeps the Exsurge family for a sign it does not map", ->
      svg = '<tspan style="font-family: \'Exsurge Characters\';fill: #d00;" >a.</tspan>'
      assert.are.equal svg, u.rewrite_special_chars svg, "FreeSerif"

   it "does nothing without a family", ->
      svg = '<tspan style="font-family: \'Exsurge Characters\';fill: #d00;" >V.</tspan>'
      assert.are.equal svg, u.rewrite_special_chars svg, nil

describe "gabc_util.choose_special_family", ->
   faces = { ["/fonts/signs.otf"]: true }
   face_of = { Text: "/fonts/text.otf", Fallback: "/fonts/signs.otf" }
   lookup = (name) -> face_of[name]

   it "keeps the text family when its own face has the signs", ->
      assert.are.equal "Text", u.choose_special_family "Text", { "Fallback" },
         { ["/fonts/text.otf"]: true }, lookup

   it "takes the first candidate whose face has the signs", ->
      assert.are.equal "Fallback", u.choose_special_family "Text", { "Other", "Fallback" }, faces, lookup

   it "skips a candidate with no resolved face", ->
      assert.are.equal "Fallback", u.choose_special_family "Text", { "Missing", "Fallback" }, faces, lookup

   it "keeps the text family when no candidate has the signs", ->
      assert.are.equal "Text", u.choose_special_family "Text", { "Other" }, {}, lookup

describe "gabc_util.decode_png_mask", ->
   it "rejects a non-PNG and a missing or short header", ->
      mask, err = u.decode_png_mask "hello"
      assert.is_nil mask
      assert.are.equal "not a PNG", err
      mask, err = u.decode_png_mask u.PNG_SIGNATURE
      assert.is_nil mask
      assert.are.equal "missing PNG header", err
      mask, err = u.decode_png_mask png(chunk("IHDR", "short"))
      assert.is_nil mask
      assert.are.equal "missing PNG header", err

   it "rejects an empty image", ->
      mask, err = u.decode_png_mask png(chunk("IHDR", ihdr(0, 1)))
      assert.is_nil mask
      assert.are.equal "empty PNG", err
      mask, err = u.decode_png_mask png(chunk("IHDR", ihdr(1, 0)))
      assert.is_nil mask
      assert.are.equal "empty PNG", err

   it "rejects unsupported compression, filter and interlace", ->
      mask, err = u.decode_png_mask png(chunk("IHDR", ihdr(1, 1, 8, 0, 1)))
      assert.is_nil mask
      assert.are.equal "unsupported PNG compression", err
      mask, err = u.decode_png_mask png(chunk("IHDR", ihdr(1, 1, 8, 0, 0, 1)))
      assert.is_nil mask
      assert.are.equal "unsupported PNG compression", err
      mask, err = u.decode_png_mask png(chunk("IHDR", ihdr(1, 1, 8, 0, 0, 0, 1)))
      assert.is_nil mask
      assert.are.equal "interlaced PNG unsupported", err

   it "rejects an unsupported colour type and bit depth", ->
      mask, err = u.decode_png_mask png(chunk("IHDR", ihdr(1, 1, 8, 1)))
      assert.is_nil mask
      assert.are.equal "unsupported PNG colour type 1", err
      mask, err = u.decode_png_mask png(chunk("IHDR", ihdr(1, 1, 4, 2)))
      assert.is_nil mask
      assert.are.equal "unsupported PNG bit depth 4", err

   it "rejects a header without image data", ->
      mask, err = u.decode_png_mask png(chunk("IHDR", ihdr(1, 1)))
      assert.is_nil mask
      assert.are.equal "missing PNG image data", err

-- Fake zlib for the nominal decode path: decode_png_mask only needs an
-- inflate stream, so the IDAT of the test PNGs holds the raw scanlines and
-- the fake returns them unchanged.
install_zlib = ->
   package.loaded.zlib = nil
   package.preload.zlib = ->
      inflate: -> (data, mode) -> data, true

remove_zlib = ->
   package.preload.zlib = nil
   package.loaded.zlib = nil

-- Encode raw scanline bytes with one PNG filter (0-4), as an encoder would.
-- bpp is the byte distance between two pixels (the channel count at 8 bits).
filter_rows = (rows, bpp, filter) ->
   previous = {}
   out = {}
   for y, row in ipairs rows
      bytes = { filter }
      for i, value in ipairs row
         left = i > bpp and row[i - bpp] or 0
         up = previous[i] or 0
         upleft = i > bpp and previous[i - bpp] or 0
         predictor = 0
         if filter == 1
            predictor = left
         elseif filter == 2
            predictor = up
         elseif filter == 3
            predictor = math.floor((left + up) / 2)
         elseif filter == 4
            predictor = u.paeth left, up, upleft
         bytes[#bytes + 1] = (value - predictor) % 256
      out[#out + 1] = string.char unpack bytes
      previous = row
   table.concat out

-- A PNG whose IDAT is the filtered scanlines themselves, for the fake zlib.
png_mask = (width, height, color, rows, filter, mask_options) ->
   bpp = if color == 6 then 4 elseif color == 4 then 2 elseif color == 2 then 3 else 1
   data = png(
      chunk("IHDR", ihdr(width, height, 8, color)),
      chunk("IDAT", filter_rows(rows, bpp, filter)),
      chunk("IEND", ""))
   u.decode_png_mask data, mask_options

describe "gabc_util.decode_png_mask (nominal)", ->
   before_each install_zlib
   after_each remove_zlib

   it "decodes 8-bit grey through every filter", ->
      grey = {
         { 0, 128, 255 }
         { 10, 200, 100 }
      }
      expected = {
         { true, false, false }
         { true, false, true }
      }
      for filter = 0, 4
         mask, err = png_mask 3, 2, 0, grey, filter
         assert.is_nil err
         assert.are.equal 3, mask.width
         assert.are.equal 2, mask.height
         assert.are.same expected, mask.rows

   it "decodes 8-bit RGB through every filter", ->
      rgb = {
         { 0, 0, 0, 255, 255, 255, 255, 0, 0 }
         { 0, 255, 0, 0, 0, 255, 128, 128, 128 }
      }
      expected = {
         { true, false, true }
         { false, true, false }
      }
      for filter = 0, 4
         mask, err = png_mask 3, 2, 2, rgb, filter
         assert.is_nil err
         assert.are.same expected, mask.rows

   it "applies the threshold and the morphological opening", ->
      grey = {
         { 255, 255, 255 }
         { 255, 0, 255 }
         { 255, 255, 255 }
      }
      assert.are.same {
         { false, false, false }
         { false, true, false }
         { false, false, false }
      }, (png_mask 3, 3, 0, grey, 0).rows
      opened = png_mask 3, 3, 0, grey, 0, { threshold: 128, opening: 0.34 }
      assert.are.same {
         { false, false, false }
         { false, false, false }
         { false, false, false }
      }, opened.rows

   it "unfilter_png keeps bpp 3 and 4 through every filter", ->
      rows3 = {
         { 10, 20, 30, 40, 50, 60 }
         { 255, 0, 128, 7, 99, 3 }
      }
      rows4 = {
         { 10, 20, 30, 40, 50, 60, 70, 80 }
         { 255, 0, 128, 7, 99, 3, 200, 42 }
      }
      for filter = 0, 4
         assert.are.same rows3, u.unfilter_png(filter_rows(rows3, 3, filter), 2, 6, 3)
         assert.are.same rows4, u.unfilter_png(filter_rows(rows4, 4, filter), 2, 8, 4)

   it "streams 8-bit alpha without opening into sparse rows, keeping the old bands", ->
      -- Alpha per pixel: empty, full, partial, below threshold, full.
      alphas = {
         { 0, 0, 0, 0 }
         { 255, 255, 255, 255 }
         { 255, 0, 200, 10 }
         { 0, 0, 0, 127 }
         { 10, 20, 30, 255 }
      }
      old_mask = dropcap.mask_from_coverage(alphas, 4, 5, 128)
      sparse = { {}, { [4]: true }, { [3]: true }, {}, { [4]: true } }
      for color in *{ 6, 4 }
         rows = {}
         for _, line in ipairs alphas
            bytes = {}
            for _, alpha in ipairs line
               if color == 6
                  bytes[#bytes + 1] = 10
                  bytes[#bytes + 1] = 20
                  bytes[#bytes + 1] = 30
                  bytes[#bytes + 1] = alpha
               else
                  bytes[#bytes + 1] = 128
                  bytes[#bytes + 1] = alpha
            rows[#rows + 1] = bytes
         for filter = 0, 4
            mask, err = png_mask 4, 5, color, rows, filter
            assert.is_nil err
            assert.are.same sparse, mask.rows
            assert.are.same { 0, 4, 3, 0, 4 }, mask.rightmosts
            for lines = 1, 4
               expected_bands = dropcap.band_rightmosts(old_mask, lines)
               assert.are.same expected_bands, dropcap.band_rightmosts(mask, lines)

   it "decodes palette, alpha and 16-bit variants", ->
      -- Palette with tRNS: entry 1 opaque black, entry 2 fully transparent.
      data = png(
         chunk("IHDR", ihdr(2, 1, 8, 3)),
         chunk("PLTE", string.char(0, 0, 0, 255, 255, 255)),
         chunk("tRNS", string.char(255, 0)),
         chunk("IDAT", "\0" .. string.char(0, 1)),
         chunk("IEND", ""))
      mask, err = u.decode_png_mask data
      assert.is_nil err
      assert.are.same { { true, false } }, mask.rows
      -- RGBA: the alpha channel is the coverage. 8-bit alpha without
      -- opening streams into sparse rows (rightmost ink point only).
      data = png(
         chunk("IHDR", ihdr(2, 1, 8, 6)),
         chunk("IDAT", "\0" .. string.char(255, 0, 0, 255, 0, 255, 0, 10)),
         chunk("IEND", ""))
      mask, err = u.decode_png_mask data
      assert.is_nil err
      assert.are.same { { [1]: true } }, mask.rows
      -- Grey + alpha.
      data = png(
         chunk("IHDR", ihdr(2, 1, 8, 4)),
         chunk("IDAT", "\0" .. string.char(0, 255, 200, 10)),
         chunk("IEND", ""))
      mask, err = u.decode_png_mask data
      assert.is_nil err
      assert.are.same { { [1]: true } }, mask.rows
      -- 16-bit grey: the high byte is the sample.
      data = png(
         chunk("IHDR", ihdr(2, 1, 16, 0)),
         chunk("IDAT", "\0" .. string.char(10, 0, 200, 0)),
         chunk("IEND", ""))
      mask, err = u.decode_png_mask data
      assert.is_nil err
      assert.are.same { { true, false } }, mask.rows

   it "falls back to white for a palette index out of range", ->
      -- One red palette entry, two pixels: index 0 is red, index 1 is past
      -- the palette end and must be treated as opaque white (no ink).
      data = png(
         chunk("IHDR", ihdr(2, 1, 8, 3)),
         chunk("PLTE", string.char(255, 0, 0)),
         chunk("IDAT", "\0" .. string.char(0, 1)),
         chunk("IEND", ""))
      mask, err = u.decode_png_mask data
      assert.is_nil err
      assert.are.same { { true, false } }, mask.rows

   it "reports corrupt or truncated image data", ->
      package.preload.zlib = -> inflate: -> (data, mode) -> nil, false
      mask, err = u.decode_png_mask png(
         chunk("IHDR", ihdr(1, 1)), chunk("IDAT", "x"))
      assert.is_nil mask
      assert.are.equal "corrupt PNG image data", err
      install_zlib!
      data = png(
         chunk("IHDR", ihdr(2, 2)),
         chunk("IDAT", "\0" .. string.char(1, 2)))
      mask, err = u.decode_png_mask data
      assert.is_nil mask
      assert.are.equal "truncated PNG data", err

   it "reports a missing zlib", ->
      package.preload.zlib = nil
      package.loaded.zlib = nil
      mask, err = u.decode_png_mask png(
         chunk("IHDR", ihdr(1, 1)), chunk("IDAT", "x"))
      assert.is_nil mask
      assert.is_truthy err\find("zlib unavailable", 1, true)

describe "gabc_util.ending_words", ->
   it "returns nothing for an empty or nil SVG", ->
      assert.are.same {}, u.ending_words nil
      assert.are.same {}, u.ending_words ""

   it "marks a trailing hyphen as a continuing word", ->
      svg = '<g class="chantLine"><text class="lyric">Ky-</text>' ..
         '<text class="lyric">ri-</text></g>' ..
         '<g class="chantLine"><text class="lyric">e</text></g>'
      assert.are.same { false, true }, u.ending_words svg

   it "reads the last real lyric, ignoring rubric directives", ->
      svg = '<g class="chantLine"><text class="lyric">a</text>' ..
         '<text class="directive lyric">*</text></g>'
      assert.are.same { true }, u.ending_words svg

   it "strips nested tspan tags", ->
      svg = '<g class="chantLine"><text class="lyric"><tspan>pec</tspan>-</text></g>'
      assert.are.same { false }, u.ending_words svg

   it "counts a system without lyric text as a word end", ->
      svg = '<g class="chantLine"></g><g class="chantLine">' ..
         '<text class="lyric">a</text></g>'
      assert.are.same { true, true }, u.ending_words svg

   it "ignores text before the first group", ->
      svg = '<text class="lyric">x-</text><g class="chantLine">' ..
         '<text class="lyric">y</text></g>'
      assert.are.same { true }, u.ending_words svg

describe "gabc_util.dropcap_extent", ->
   it "is nil without a drawn drop cap", ->
      assert.is_nil u.dropcap_extent "<svg></svg>", nil
      assert.is_nil u.dropcap_extent "<svg></svg>", { y: 10, height: 0 }

   it "shifts the local geometry by the first chant line translate", ->
      svg = '<svg><g class="chantLine" transform="translate(4,20)">' ..
         '<image class="dropCapImage"/></g></svg>'
      extent = u.dropcap_extent svg, { x: 5, y: -30, width: 40, height: 100 }
      assert.are.same { top: -10, bottom: 90 }, extent

   it "defaults a missing translate to zero", ->
      extent = u.dropcap_extent '<svg></svg>', { y: 3, height: 7 }
      assert.are.same { top: 3, bottom: 10 }, extent

describe "gabc_util.dropcap_systemes", ->
   bounds = { { 0, 100 }, { 100, 250 }, { 250, 400 }, { 400, 500 } }

   it "is 1 without bounds", ->
      assert.are.equal 1, u.dropcap_systemes nil, { top: 0, bottom: 300 }, 3
      assert.are.equal 1, u.dropcap_systemes {}, { top: 0, bottom: 300 }, 3

   it "counts the systems the extent reaches", ->
      assert.are.equal 1, u.dropcap_systemes bounds, { top: 0, bottom: 100 }, 1
      assert.are.equal 1, u.dropcap_systemes bounds, { top: 0, bottom: 99 }, 1
      assert.are.equal 2, u.dropcap_systemes bounds, { top: 0, bottom: 101 }, 1
      assert.are.equal 3, u.dropcap_systemes bounds, { top: 20, bottom: 260 }, 1
      assert.are.equal 4, u.dropcap_systemes bounds, { top: 0, bottom: 480 }, 1

   it "never exceeds the bounds", ->
      assert.are.equal 4, u.dropcap_systemes bounds, { top: 0, bottom: 900 }, 1

   it "falls back to the declared lines without an extent", ->
      assert.are.equal 1, u.dropcap_systemes bounds, nil, nil
      assert.are.equal 1, u.dropcap_systemes bounds, nil, 0
      assert.are.equal 3, u.dropcap_systemes bounds, nil, 2.2
      assert.are.equal 4, u.dropcap_systemes bounds, nil, 9
