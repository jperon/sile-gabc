local svg = require("gabc_svg")
local read_slice
read_slice = function(source)
  local document, err = svg.parse_document(source)
  if not (document) then
    return nil, err
  end
  local window = svg.viewbox(source)
  return {
    width = document.width,
    height = document.height,
    defs = document.defs,
    ops = svg.select(document, window.minx, window.miny, window.width, window.height)
  }
end
describe("gabc_svg.parse_transform", function()
  it("composes translate and scale in order", function()
    local m = svg.parse_transform("translate(10,20) scale(3)")
    assert.are.equal(3, m.a)
    assert.are.equal(3, m.d)
    assert.are.equal(10, m.e)
    return assert.are.equal(20, m.f)
  end)
  it("keeps a single scale argument square", function()
    local m = svg.parse_transform("scale(2)")
    assert.are.equal(2, m.a)
    return assert.are.equal(2, m.d)
  end)
  it("reads a matrix", function()
    local m = svg.parse_transform("matrix(1 2 3 4 5 6)")
    return assert.are.same({
      a = 1,
      b = 2,
      c = 3,
      d = 4,
      e = 5,
      f = 6
    }, m)
  end)
  it("rotates around the origin", function()
    local m = svg.parse_transform("rotate(90)")
    assert.near(0, m.a, 1e-12)
    assert.near(1, m.b, 1e-12)
    assert.near(-1, m.c, 1e-12)
    return assert.near(0, m.d, 1e-12)
  end)
  it("returns the identity for no transform", function()
    return assert.are.same({
      a = 1,
      b = 0,
      c = 0,
      d = 1,
      e = 0,
      f = 0
    }, svg.parse_transform(""))
  end)
  return it("rejects an unknown function", function()
    return assert.is_nil(svg.parse_transform("skewX(10)"))
  end)
end)
describe("gabc_svg.parse_path", function()
  it("reads absolute moves, lines and closes", function()
    local subpaths = assert(svg.parse_path("M10 20 L30 40 Z"))
    assert.are.equal(1, #subpaths)
    assert.are.same({
      cmd = "M",
      x = 10,
      y = 20
    }, subpaths[1][1])
    assert.are.same({
      cmd = "L",
      x = 30,
      y = 40
    }, subpaths[1][2])
    return assert.are.same({
      cmd = "Z"
    }, subpaths[1][3])
  end)
  it("reads relative commands and implicit repeats", function()
    local subpaths = assert(svg.parse_path("m10 20 l5 -5 1 1"))
    assert.are.same({
      cmd = "L",
      x = 15,
      y = 15
    }, subpaths[1][2])
    return assert.are.same({
      cmd = "L",
      x = 16,
      y = 16
    }, subpaths[1][3])
  end)
  it("expands H and V", function()
    local subpaths = assert(svg.parse_path("M10 20 H30 V5"))
    assert.are.same({
      cmd = "L",
      x = 30,
      y = 20
    }, subpaths[1][2])
    return assert.are.same({
      cmd = "L",
      x = 30,
      y = 5
    }, subpaths[1][3])
  end)
  it("reads cubics and reflects the control point of S", function()
    local subpaths = assert(svg.parse_path("M0 0 C1 2 3 4 5 6 S 9 8 7 10"))
    local cubic = subpaths[1][2]
    assert.are.same({
      cmd = "C",
      x1 = 1,
      y1 = 2,
      x2 = 3,
      y2 = 4,
      x = 5,
      y = 6
    }, cubic)
    local smooth = subpaths[1][3]
    assert.are.equal(7, smooth.x1)
    assert.are.equal(8, smooth.y1)
    assert.are.equal(9, smooth.x2)
    return assert.are.equal(8, smooth.y2)
  end)
  it("reads quadratics and reflects the control point of T", function()
    local subpaths = assert(svg.parse_path("M0 0 Q 2 4 6 0 T 12 0"))
    assert.are.same({
      cmd = "Q",
      x1 = 2,
      y1 = 4,
      x = 6,
      y = 0
    }, subpaths[1][2])
    return assert.are.same({
      cmd = "Q",
      x1 = 10,
      y1 = -4,
      x = 12,
      y = 0
    }, subpaths[1][3])
  end)
  it("turns an arc into cubics", function()
    local subpaths = assert(svg.parse_path("M0 0 A10 10 0 0 1 20 0"))
    assert.are.equal("C", subpaths[1][2].cmd)
    assert.near(20, subpaths[1][#subpaths[1]].x, 1e-9)
    return assert.near(0, subpaths[1][#subpaths[1]].y, 1e-9)
  end)
  it("reads numbers without separators", function()
    local subpaths = assert(svg.parse_path("M1-2L-3.5.5"))
    assert.are.same({
      cmd = "M",
      x = 1,
      y = -2
    }, subpaths[1][1])
    return assert.are.same({
      cmd = "L",
      x = -3.5,
      y = 0.5
    }, subpaths[1][2])
  end)
  return it("reports a malformed number", function()
    local result, err = svg.parse_path("M0 0 X")
    assert.is_nil(result)
    return assert.truthy(err:match("bad path number"))
  end)
end)
describe("gabc_svg.parse_xml", function()
  it("reads elements, attributes, children and text", function()
    local root = assert(svg.parse_xml('<svg width="10"><g class="a">hi<tspan x="1">x</tspan></g></svg>'))
    assert.are.equal("svg", root.tag)
    assert.are.equal("10", root.attrs.width)
    assert.are.equal("g", root.children[1].tag)
    assert.are.equal("hi", root.children[1].text)
    return assert.are.equal("x", root.children[1].children[1].text)
  end)
  it("decodes entities in text and attributes", function()
    local root = assert(svg.parse_xml('<t a="a&amp;b">x&lt;y&#65;&#x42;</t>'))
    assert.are.equal("a&b", root.attrs.a)
    return assert.are.equal("x<yAB", root.text)
  end)
  it("skips comments and the XML declaration", function()
    local root = assert(svg.parse_xml('<?xml version="1.0"?><!-- c --><svg/>'))
    return assert.are.equal("svg", root.tag)
  end)
  it("reports a mismatched closing tag", function()
    local result, err = svg.parse_xml("<a><b></a></b>")
    assert.is_nil(result)
    return assert.truthy(err:match("mismatched"))
  end)
  it("reports an unterminated comment", function()
    local result, err = svg.parse_xml("<a><!-- open")
    assert.is_nil(result)
    return assert.truthy(err:match("unterminated comment"))
  end)
  it("reports an unterminated declaration", function()
    local result, err = svg.parse_xml('<?xml version="1.0"')
    assert.is_nil(result)
    return assert.truthy(err:match("unterminated declaration"))
  end)
  it("reports an unterminated tag", function()
    local result, err = svg.parse_xml("<svg width='1'")
    assert.is_nil(result)
    return assert.truthy(err:match("unterminated tag"))
  end)
  it("reports an unterminated quoted value", function()
    local result, err = svg.parse_xml('<svg width="1>')
    assert.is_nil(result)
    return assert.truthy(err:match("unterminated tag"))
  end)
  it("reports a document without a root element", function()
    local result, err = svg.parse_xml("just text")
    assert.is_nil(result)
    return assert.truthy(err:match("no root element"))
  end)
  return it("admits '>' inside a quoted value", function()
    local root = assert(svg.parse_xml('<t a="1>2" b=\'3>4\'>x</t>'))
    assert.are.equal("1>2", root.attrs.a)
    return assert.are.equal("3>4", root.attrs.b)
  end)
end)
describe("gabc_svg.parse", function()
  local slice = [[<svg xmlns="http://www.w3.org/2000/svg" width="100" height="50" viewBox="0 0 100 50">
      <defs><g id="Punctum" class="glyph" transform="scale(0.5)"><path d="M0 0 L10 0 L10 10 Z"/></g></defs>
      <g transform="translate(5,6)">
         <line x1="1" y1="2" x2="3" y2="2" stroke="#000" stroke-width="0.6"/>
         <rect x="1" y="1" width="2" height="3" fill="#000"/>
         <use xlink:href="#Punctum" x="7" y="8"/>
         <text x="10" y="20" text-anchor="middle" font-family="FreeSerif" font-size="12" class="lyric" style="fill: #d00;"><tspan style="">A</tspan></text>
      </g>
   </svg>]]
  it("flattens the slice into drawing operations with their transforms", function()
    local parsed = assert(read_slice(slice))
    assert.are.equal(100, parsed.width)
    assert.are.equal(50, parsed.height)
    local kinds = { }
    for _, op in ipairs(parsed.ops) do
      kinds[#kinds + 1] = op.kind
    end
    assert.are.same({
      "line",
      "rect",
      "use",
      "text"
    }, kinds)
    local use = parsed.ops[3]
    assert.are.equal(5, use.ctm.e)
    assert.are.equal(6, use.ctm.f)
    assert.are.equal(7, use.x)
    assert.are.equal(8, use.y)
    local text = parsed.ops[4]
    assert.are.equal("middle", text.anchor)
    assert.are.equal("A", text.spans[1].text)
    return assert.truthy(parsed.defs.Punctum)
  end)
  it("reports an unsupported element", function()
    local result, err = read_slice('<svg><circle cx="1"/></svg>')
    assert.is_nil(result)
    return assert.truthy(err:match("circle"))
  end)
  it("reports an image that is not a PNG or PDF data URI", function()
    local result, err = read_slice('<svg><image href="x.png" width="1" height="1"/></svg>')
    assert.is_nil(result)
    return assert.truthy(err:match("image"))
  end)
  it("reports text under a scaling transform", function()
    local result, err = read_slice('<svg><g transform="scale(2)"><text x="1">A</text></g></svg>')
    assert.is_nil(result)
    return assert.truthy(err:match("text"))
  end)
  it("accepts a PNG data URI image", function()
    local parsed = assert(read_slice('<svg><image xlink:href="data:image/png;base64,AAAA" x="1" y="2" width="3" height="4"/></svg>'))
    return assert.are.equal("image", parsed.ops[1].kind)
  end)
  return it("accepts the PDF lettrine data URI", function()
    local parsed = assert(read_slice('<svg><image xlink:href="data:application/pdf;base64,AAAA" x="1" y="2" width="3" height="4"/></svg>'))
    return assert.are.equal("image", parsed.ops[1].kind)
  end)
end)
describe("gabc_svg.select", function()
  it("keeps only the operations touching the slice window", function()
    local source = '<svg width="100" height="50" viewBox="0 0 100 50">' .. '<g transform="translate(0,10)"><rect x="1" y="1" width="5" height="5"/></g>' .. '<g transform="translate(0,200)"><rect x="1" y="1" width="5" height="5"/></g>' .. '<g transform="translate(0,300)"><text x="1" y="1">loin</text></g>' .. '</svg>'
    local parsed = assert(read_slice(source))
    assert.are.equal(1, #parsed.ops)
    assert.are.equal("rect", parsed.ops[1].kind)
    return assert.are.equal(10, parsed.ops[1].ctm.f)
  end)
  it("keeps an element straddling the window edge", function()
    local source = '<svg width="100" height="50" viewBox="0 0 100 50">' .. '<rect x="1" y="-8" width="5" height="20"/></svg>'
    local parsed = assert(read_slice(source))
    return assert.are.equal(1, #parsed.ops)
  end)
  it("leaves a note touching the window bottom to the next slice", function()
    local glyph = '<defs><g id="N"><path d="M1 10 L5 10 L5 20 L1 20 Z"/></g></defs>' .. '<use xlink:href="#N"/>'
    local first = assert(read_slice('<svg width="100" height="10" viewBox="0 0 100 10">' .. glyph .. '</svg>'))
    assert.are.equal(0, #first.ops)
    local second = assert(read_slice('<svg width="100" height="10" viewBox="0 10 100 10">' .. glyph .. '</svg>'))
    assert.are.equal(1, #second.ops)
    return assert.are.equal("use", second.ops[1].kind)
  end)
  it("leaves a rect touching the window top to the previous slice", function()
    local source = '<svg width="100" height="10" viewBox="0 0 100 10">' .. '<rect x="1" y="-5" width="5" height="5"/></svg>'
    local parsed = assert(read_slice(source))
    return assert.are.equal(0, #parsed.ops)
  end)
  it("keeps a line whose stroke width reaches into the window", function()
    local source = '<svg width="100" height="10" viewBox="0 0 100 10">' .. '<line x1="1" y1="10.4" x2="50" y2="10.4" stroke-width="1"/></svg>'
    local parsed = assert(read_slice(source))
    assert.are.equal(1, #parsed.ops)
    return assert.are.equal("line", parsed.ops[1].kind)
  end)
  it("keeps an element straddling a window edge in both slices", function()
    local rect = '<rect x="1" y="5" width="5" height="10"/>'
    local first = assert(read_slice('<svg width="100" height="10" viewBox="0 0 100 10">' .. rect .. '</svg>'))
    local second = assert(read_slice('<svg width="100" height="10" viewBox="0 4 100 10">' .. rect .. '</svg>'))
    assert.are.equal(1, #first.ops)
    return assert.are.equal(1, #second.ops)
  end)
  return it("reads the viewBox window", function()
    local window = svg.viewbox('<svg width="400" height="65" viewBox="0 120 400 65">')
    assert.are.equal(0, window.minx)
    assert.are.equal(120, window.miny)
    assert.are.equal(400, window.width)
    return assert.are.equal(65, window.height)
  end)
end)
describe("gabc_svg.decode_entities", function()
  it("encodes code points as UTF-8", function()
    assert.are.equal("é", svg.decode_entities("&#233;"))
    assert.are.equal("é", svg.decode_entities("&#xE9;"))
    assert.are.equal("€", svg.decode_entities("&#8364;"))
    return assert.are.equal(4, #svg.decode_entities("&#x1F600;"))
  end)
  return it("keeps the named entities and leaves unknown ones alone", function()
    assert.are.equal("a&b<c>", svg.decode_entities("a&amp;b&lt;c&gt;"))
    return assert.are.equal("&nope;", svg.decode_entities("&nope;"))
  end)
end)
describe("gabc_svg.parse_color", function()
  it("draws a lyric sentinel as pure black", function()
    local color, known = svg.parse_color("#010203")
    assert.is_true(known)
    return assert.are.same({
      0,
      0,
      0
    }, color)
  end)
  it("reads hex and rgb colours", function()
    assert.are.same({
      221,
      0,
      0
    }, svg.parse_color("#d00"))
    assert.are.same({
      0,
      0,
      255
    }, svg.parse_color("#0000ff"))
    return assert.are.same({
      1,
      2,
      3
    }, svg.parse_color("rgb(1, 2, 3)"))
  end)
  return it("reports no paint and unknown colours", function()
    local color, known = svg.parse_color("none")
    assert.is_nil(color)
    assert.is_true(known)
    color, known = svg.parse_color("chartreuse")
    assert.is_nil(color)
    return assert.is_false(known)
  end)
end)
describe("gabc_svg.parse_document", function()
  it("refuses a piece with an unreadable path", function()
    local result, err = svg.parse_document('<svg width="10" height="10"><path d="M0 0 X"/></svg>')
    assert.is_nil(result)
    return assert.truthy(err:match("bad path number"))
  end)
  return it("refuses a piece whose glyph definition has an unreadable path", function()
    local result, err = svg.parse_document('<svg width="10" height="10">' .. '<defs><g id="A"><path d="M0 0 X"/></g></defs><use xlink:href="#A"/></svg>')
    assert.is_nil(result)
    return assert.truthy(err:match("bad path number"))
  end)
end)
return describe("gabc_svg.is_nabc", function()
  return it("recognizes the NABC glyph corpus", function()
    assert.is_true(svg.is_nabc("Nabc-gregall-ta"))
    assert.is_false(svg.is_nabc("PunctumQuadratum"))
    return assert.is_false(svg.is_nabc(nil))
  end)
end)
