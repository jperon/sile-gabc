local pdf = require("gabc_pdf")
local stream
stream = function(color, matrix)
  return color .. "\nq\n10 0 0 10 0 0 cm BT\n/R8 9 Tf\n" .. matrix .. " Tm\n(Ab)Tj\nET\nQ\n"
end
local first_stream
first_stream = function(data)
  local start = data:find("stream\n", 1, true)
  local stop = data:find("\nendstream", start + 1, true)
  return data:sub(start + 7, stop - 1)
end
describe("gabc_pdf.hex_rgb", function()
  return it("converts a hex colour to unit components", function()
    assert.are.same({
      1,
      0,
      1
    }, pdf.hex_rgb("#ff00ff"))
    local rgb = pdf.hex_rgb("#010203")
    assert.near(1 / 255, rgb[1], 1e-12)
    assert.near(2 / 255, rgb[2], 1e-12)
    return assert.near(3 / 255, rgb[3], 1e-12)
  end)
end)
describe("gabc_pdf.sentinel_for", function()
  it("returns the first candidate absent from the SVG", function()
    assert.are.equal("#010203", pdf.sentinel_for("<text/>"))
    return assert.are.equal("#020301", pdf.sentinel_for('<text style="fill:#010203"/>'))
  end)
  return it("falls back to the first candidate when every one is used", function()
    local svg = ""
    for _, candidate in ipairs(pdf.SENTINELS) do
      svg = svg .. candidate
    end
    return assert.are.equal(pdf.SENTINELS[1], pdf.sentinel_for(svg))
  end)
end)
describe("gabc_pdf.mark_lyrics", function()
  it("marks a lyric text with an empty style", function()
    local marked, sentinel = pdf.mark_lyrics('<text class="lyric" style="">A</text>', "#010203")
    assert.are.equal("#010203", sentinel)
    return assert.are.equal('<text class="lyric" style="fill:#010203">A</text>', marked)
  end)
  it("marks a combined lyric class (directive lyric)", function()
    local marked = pdf.mark_lyrics('<text class="directive lyric" x="1">ij.</text>', "#010203")
    return assert.are.equal('<text class="directive lyric" x="1" style="fill:#010203">ij.</text>', marked)
  end)
  it("appends to an existing style and leaves other text alone", function()
    local svg = '<text class="annotation" style="fill:#d00">x</text>' .. '<text class="lyric" style="font-style:italic">A</text>'
    local marked = pdf.mark_lyrics(svg, "#010203")
    return assert.are.equal('<text class="annotation" style="fill:#d00">x</text>' .. '<text class="lyric" style="font-style:italic;fill:#010203">A</text>', marked)
  end)
  return it("marks a lyric text without a style attribute", function()
    local marked = pdf.mark_lyrics('<text class="lyric" x="1">A</text>', "#010203")
    return assert.are.equal('<text class="lyric" x="1" style="fill:#010203">A</text>', marked)
  end)
end)
return describe("gabc_pdf.condense_lyrics", function()
  it("returns the PDF unchanged at scale 1 or without a sentinel", function()
    local data = "stream\n" .. stream("0 0 0 rg", "1 0 0 1 10 20") .. "endstream"
    assert.are.equal(data, pdf.condense_lyrics(data, 1, "#010203"))
    return assert.are.equal(data, pdf.condense_lyrics(data, 0.96, nil))
  end)
  it("scales the text of a marked run with Tz and keeps the stream length", function()
    local data = "stream\n" .. stream("0.00392151 0.00784302 0.0117798 rg", "1 0 0 1 10 20") .. "endstream"
    local rewritten = pdf.condense_lyrics(data, 0.96, "#010203")
    assert.are.equal(#data, #rewritten)
    local content = first_stream(rewritten)
    assert.truthy(content:find("q 96 Tz", 1, true))
    assert.truthy(content:find("1 0 0 1 10 20 Tm", 1, true))
    assert.truthy(content:find("0 0 0 rg", 1, true))
    return assert.falsy(content:find("0.00392151", 1, true))
  end)
  it("expands the scale too (1.08)", function()
    local data = "stream\n" .. stream("0.00392151 0.00784302 0.0117798 rg", "1 0 0 1 10 20") .. "endstream"
    local rewritten = pdf.condense_lyrics(data, 1.08, "#010203")
    assert.are.equal(#data, #rewritten)
    assert.truthy(first_stream(rewritten):find("q 108 Tz", 1, true))
    return assert.truthy(first_stream(rewritten):find("1 0 0 1 10 20 Tm", 1, true))
  end)
  it("leaves unmarked text untouched", function()
    local data = "stream\n" .. stream("0 0 0 rg", "1 0 0 1 10 20") .. "endstream"
    return assert.are.equal(data, pdf.condense_lyrics(data, 0.96, "#010203"))
  end)
  it("keeps scaling inside a marked q/Q scope after a colour change", function()
    local content = "q\n10 0 0 10 0 0 cm BT\n" .. "0.00392151 0.00784302 0.0117798 rg\n" .. "1 0 0 1 10 20 Tm\n(A)Tj\n" .. "0.8 0 0 rg\n" .. "1 0 0 1 30 20 Tm\n(B)Tj\n" .. "ET\nQ\n"
    local data = "stream\n" .. content .. "endstream"
    local rewritten = pdf.condense_lyrics(data, 0.96, "#010203")
    local body = first_stream(rewritten)
    assert.truthy(body:find("0 0 0 rg 96 Tz", 1, true))
    assert.truthy(body:find("1 0 0 1 10 20 Tm", 1, true))
    assert.truthy(body:find("1 0 0 1 30 20 Tm", 1, true))
    return assert.are.equal(#data, #rewritten)
  end)
  it("does not scale text outside the marked scope", function()
    local content = "q\n10 0 0 10 0 0 cm BT\n1 0 0 1 5 5 Tm\n(x)Tj\nET\nQ\n" .. "0.00392151 0.00784302 0.0117798 rg\n" .. "q\n10 0 0 10 0 0 cm BT\n1 0 0 1 10 20 Tm\n(A)Tj\nET\nQ\n"
    local data = "stream\n" .. content .. "endstream"
    local body = first_stream(pdf.condense_lyrics(data, 0.96, "#010203"))
    assert.truthy(body:find("1 0 0 1 5 5 Tm", 1, true))
    assert.truthy(body:find("q 96 Tz", 1, true))
    assert.truthy(body:find("1 0 0 1 10 20 Tm", 1, true))
    local _, count = body:gsub("96 Tz", "")
    return assert.are.equal(1, count)
  end)
  it("falls back to the text matrix without a q/Q scope", function()
    local content = "1 0 1 rg\n" .. "BT\n1 0 0 1 10.5 20.25 Tm\n(A)Tj\nET\n"
    local data = "stream\n" .. content .. "endstream"
    local rewritten = pdf.condense_lyrics(data, 1.05, "#ff00ff")
    assert.are.equal(#data, #rewritten)
    return assert.truthy(first_stream(rewritten):find("1.05 0 0 1 10.5 20 Tm", 1, true))
  end)
  return it("rewrites every marked text block of a multi-stream PDF", function()
    local marked = "stream\n" .. stream("0.00392151 0.00784302 0.0117798 rg", "1 0 0 1 10 20") .. "endstream\n"
    local plain = "stream\n" .. stream("0 0 0 rg", "1 0 0 1 5 5") .. "endstream\n"
    local data = marked .. plain .. marked
    local rewritten = pdf.condense_lyrics(data, 0.96, "#010203")
    local _, count = rewritten:gsub("q 96 Tz", "")
    assert.are.equal(2, count)
    assert.truthy(rewritten:find("1 0 0 1 5 5 Tm", 1, true))
    return assert.are.equal(#data, #rewritten)
  end)
end)
