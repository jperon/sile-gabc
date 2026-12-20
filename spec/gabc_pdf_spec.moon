-- gabc_pdf: lyric marking and PDF text scaling.
-- Pure Lua, runs under bare LuaJIT (no SILE).

pdf = require "gabc_pdf"

-- A minimal content stream shaped like Ghostscript's output: a fill colour
-- before a q/Q scope, a text matrix inside it.
stream = (color, matrix) ->
   color .. "\nq\n10 0 0 10 0 0 cm BT\n/R8 9 Tf\n" .. matrix .. " Tm\n(Ab)Tj\nET\nQ\n"

-- The content between the first stream/endstream pair.
first_stream = (data) ->
   start = data\find "stream\n", 1, true
   stop = data\find "\nendstream", start + 1, true
   data\sub start + 7, stop - 1

describe "gabc_pdf.hex_rgb", ->
   it "converts a hex colour to unit components", ->
      assert.are.same { 1, 0, 1 }, pdf.hex_rgb "#ff00ff"
      rgb = pdf.hex_rgb "#010203"
      assert.near(1 / 255, rgb[1], 1e-12)
      assert.near(2 / 255, rgb[2], 1e-12)
      assert.near(3 / 255, rgb[3], 1e-12)

describe "gabc_pdf.sentinel_for", ->
   it "returns the first candidate absent from the SVG", ->
      assert.are.equal "#010203", pdf.sentinel_for "<text/>"
      assert.are.equal "#020301", pdf.sentinel_for '<text style="fill:#010203"/>'

   it "falls back to the first candidate when every one is used", ->
      svg = ""
      for _, candidate in ipairs pdf.SENTINELS
         svg = svg .. candidate
      assert.are.equal pdf.SENTINELS[1], pdf.sentinel_for svg

describe "gabc_pdf.mark_lyrics", ->
   it "marks a lyric text with an empty style", ->
      marked, sentinel = pdf.mark_lyrics '<text class="lyric" style="">A</text>', "#010203"
      assert.are.equal "#010203", sentinel
      assert.are.equal '<text class="lyric" style="fill:#010203">A</text>', marked

   it "marks a combined lyric class (directive lyric)", ->
      marked = pdf.mark_lyrics '<text class="directive lyric" x="1">ij.</text>', "#010203"
      assert.are.equal '<text class="directive lyric" x="1" style="fill:#010203">ij.</text>',
         marked

   it "appends to an existing style and leaves other text alone", ->
      svg = '<text class="annotation" style="fill:#d00">x</text>' ..
         '<text class="lyric" style="font-style:italic">A</text>'
      marked = pdf.mark_lyrics svg, "#010203"
      assert.are.equal '<text class="annotation" style="fill:#d00">x</text>' ..
         '<text class="lyric" style="font-style:italic;fill:#010203">A</text>', marked

   it "marks a lyric text without a style attribute", ->
      marked = pdf.mark_lyrics '<text class="lyric" x="1">A</text>', "#010203"
      assert.are.equal '<text class="lyric" x="1" style="fill:#010203">A</text>', marked

describe "gabc_pdf.condense_lyrics", ->
   it "returns the PDF unchanged at scale 1 or without a sentinel", ->
      data = "stream\n" .. stream("0 0 0 rg", "1 0 0 1 10 20") .. "endstream"
      assert.are.equal data, pdf.condense_lyrics data, 1, "#010203"
      assert.are.equal data, pdf.condense_lyrics data, 0.96, nil

   it "scales the text of a marked run with Tz and keeps the stream length", ->
      data = "stream\n" .. stream("0.00392151 0.00784302 0.0117798 rg", "1 0 0 1 10 20") ..
         "endstream"
      rewritten = pdf.condense_lyrics data, 0.96, "#010203"
      assert.are.equal #data, #rewritten
      content = first_stream rewritten
      assert.truthy content\find "q 96 Tz", 1, true
      assert.truthy content\find "1 0 0 1 10 20 Tm", 1, true
      assert.truthy content\find "0 0 0 rg", 1, true
      assert.falsy content\find "0.00392151", 1, true

   it "expands the scale too (1.08)", ->
      data = "stream\n" .. stream("0.00392151 0.00784302 0.0117798 rg", "1 0 0 1 10 20") ..
         "endstream"
      rewritten = pdf.condense_lyrics data, 1.08, "#010203"
      assert.are.equal #data, #rewritten
      assert.truthy first_stream(rewritten)\find "q 108 Tz", 1, true
      assert.truthy first_stream(rewritten)\find "1 0 0 1 10 20 Tm", 1, true

   it "leaves unmarked text untouched", ->
      data = "stream\n" .. stream("0 0 0 rg", "1 0 0 1 10 20") .. "endstream"
      assert.are.equal data, pdf.condense_lyrics data, 0.96, "#010203"

   it "keeps scaling inside a marked q/Q scope after a colour change", ->
      -- A rubric tspan of the same lyric line: its own colour, same scope.
      content = "q\n10 0 0 10 0 0 cm BT\n" ..
         "0.00392151 0.00784302 0.0117798 rg\n" ..
         "1 0 0 1 10 20 Tm\n(A)Tj\n" ..
         "0.8 0 0 rg\n" ..
         "1 0 0 1 30 20 Tm\n(B)Tj\n" ..
         "ET\nQ\n"
      data = "stream\n" .. content .. "endstream"
      rewritten = pdf.condense_lyrics data, 0.96, "#010203"
      body = first_stream rewritten
      assert.truthy body\find "0 0 0 rg 96 Tz", 1, true
      assert.truthy body\find "1 0 0 1 10 20 Tm", 1, true
      assert.truthy body\find "1 0 0 1 30 20 Tm", 1, true
      assert.are.equal #data, #rewritten

   it "does not scale text outside the marked scope", ->
      content = "q\n10 0 0 10 0 0 cm BT\n1 0 0 1 5 5 Tm\n(x)Tj\nET\nQ\n" ..
         "0.00392151 0.00784302 0.0117798 rg\n" ..
         "q\n10 0 0 10 0 0 cm BT\n1 0 0 1 10 20 Tm\n(A)Tj\nET\nQ\n"
      data = "stream\n" .. content .. "endstream"
      body = first_stream pdf.condense_lyrics(data, 0.96, "#010203")
      assert.truthy body\find "1 0 0 1 5 5 Tm", 1, true
      assert.truthy body\find "q 96 Tz", 1, true
      assert.truthy body\find "1 0 0 1 10 20 Tm", 1, true
      -- One Tz only: the unmarked run got none.
      _, count = body\gsub "96 Tz", ""
      assert.are.equal 1, count

   it "falls back to the text matrix without a q/Q scope", ->
      -- The colour line saves one character, the scale costs three: the
      -- matrix keeps the stream at its length by rounding y.
      content = "1 0 1 rg\n" ..
         "BT\n1 0 0 1 10.5 20.25 Tm\n(A)Tj\nET\n"
      data = "stream\n" .. content .. "endstream"
      rewritten = pdf.condense_lyrics data, 1.05, "#ff00ff"
      assert.are.equal #data, #rewritten
      assert.truthy first_stream(rewritten)\find "1.05 0 0 1 10.5 20 Tm", 1, true

   it "rewrites every marked text block of a multi-stream PDF", ->
      marked = "stream\n" .. stream("0.00392151 0.00784302 0.0117798 rg", "1 0 0 1 10 20") ..
         "endstream\n"
      plain = "stream\n" .. stream("0 0 0 rg", "1 0 0 1 5 5") .. "endstream\n"
      data = marked .. plain .. marked
      rewritten = pdf.condense_lyrics data, 0.96, "#010203"
      _, count = rewritten\gsub "q 96 Tz", ""
      assert.are.equal 2, count
      assert.truthy rewritten\find "1 0 0 1 5 5 Tm", 1, true
      assert.are.equal #data, #rewritten
