-- gabc_svg: the SVG slice reader of the direct renderer.
-- Pure Lua, runs under bare LuaJIT (no SILE).

svg = require "gabc_svg"

-- What the package uses: the whole document, its window and the operations
-- of that window.
read_slice = (source) ->
   document, err = svg.parse_document source
   return nil, err unless document
   window = svg.viewbox source
   {
      width: document.width
      height: document.height
      defs: document.defs
      ops: svg.select document, window.minx, window.miny, window.width, window.height
   }

describe "gabc_svg.parse_transform", ->
   it "composes translate and scale in order", ->
      m = svg.parse_transform "translate(10,20) scale(3)"
      assert.are.equal 3, m.a
      assert.are.equal 3, m.d
      assert.are.equal 10, m.e
      assert.are.equal 20, m.f

   it "keeps a single scale argument square", ->
      m = svg.parse_transform "scale(2)"
      assert.are.equal 2, m.a
      assert.are.equal 2, m.d

   it "reads a matrix", ->
      m = svg.parse_transform "matrix(1 2 3 4 5 6)"
      assert.are.same { a: 1, b: 2, c: 3, d: 4, e: 5, f: 6 }, m

   it "rotates around the origin", ->
      m = svg.parse_transform "rotate(90)"
      assert.near 0, m.a, 1e-12
      assert.near 1, m.b, 1e-12
      assert.near -1, m.c, 1e-12
      assert.near 0, m.d, 1e-12

   it "returns the identity for no transform", ->
      assert.are.same { a: 1, b: 0, c: 0, d: 1, e: 0, f: 0 }, svg.parse_transform ""

   it "rejects an unknown function", ->
      assert.is_nil svg.parse_transform "skewX(10)"

describe "gabc_svg.parse_path", ->
   it "reads absolute moves, lines and closes", ->
      subpaths = assert svg.parse_path "M10 20 L30 40 Z"
      assert.are.equal 1, #subpaths
      assert.are.same { cmd: "M", x: 10, y: 20 }, subpaths[1][1]
      assert.are.same { cmd: "L", x: 30, y: 40 }, subpaths[1][2]
      assert.are.same { cmd: "Z" }, subpaths[1][3]

   it "reads relative commands and implicit repeats", ->
      subpaths = assert svg.parse_path "m10 20 l5 -5 1 1"
      assert.are.same { cmd: "L", x: 15, y: 15 }, subpaths[1][2]
      assert.are.same { cmd: "L", x: 16, y: 16 }, subpaths[1][3]

   it "expands H and V", ->
      subpaths = assert svg.parse_path "M10 20 H30 V5"
      assert.are.same { cmd: "L", x: 30, y: 20 }, subpaths[1][2]
      assert.are.same { cmd: "L", x: 30, y: 5 }, subpaths[1][3]

   it "reads cubics and reflects the control point of S", ->
      subpaths = assert svg.parse_path "M0 0 C1 2 3 4 5 6 S 9 8 7 10"
      cubic = subpaths[1][2]
      assert.are.same { cmd: "C", x1: 1, y1: 2, x2: 3, y2: 4, x: 5, y: 6 }, cubic
      smooth = subpaths[1][3]
      assert.are.equal 7, smooth.x1
      assert.are.equal 8, smooth.y1
      assert.are.equal 9, smooth.x2
      assert.are.equal 8, smooth.y2

   it "reads quadratics and reflects the control point of T", ->
      subpaths = assert svg.parse_path "M0 0 Q 2 4 6 0 T 12 0"
      assert.are.same { cmd: "Q", x1: 2, y1: 4, x: 6, y: 0 }, subpaths[1][2]
      assert.are.same { cmd: "Q", x1: 10, y1: -4, x: 12, y: 0 }, subpaths[1][3]

   it "turns an arc into cubics", ->
      subpaths = assert svg.parse_path "M0 0 A10 10 0 0 1 20 0"
      assert.are.equal "C", subpaths[1][2].cmd
      -- the arc ends at the requested point
      assert.near 20, subpaths[1][#subpaths[1]].x, 1e-9
      assert.near 0, subpaths[1][#subpaths[1]].y, 1e-9

   it "reads numbers without separators", ->
      subpaths = assert svg.parse_path "M1-2L-3.5.5"
      assert.are.same { cmd: "M", x: 1, y: -2 }, subpaths[1][1]
      assert.are.same { cmd: "L", x: -3.5, y: 0.5 }, subpaths[1][2]

   it "reports a malformed number", ->
      result, err = svg.parse_path "M0 0 X"
      assert.is_nil result
      assert.truthy err\match "bad path number"

describe "gabc_svg.parse_xml", ->
   it "reads elements, attributes, children and text", ->
      root = assert svg.parse_xml '<svg width="10"><g class="a">hi<tspan x="1">x</tspan></g></svg>'
      assert.are.equal "svg", root.tag
      assert.are.equal "10", root.attrs.width
      assert.are.equal "g", root.children[1].tag
      assert.are.equal "hi", root.children[1].text
      assert.are.equal "x", root.children[1].children[1].text

   it "decodes entities in text and attributes", ->
      root = assert svg.parse_xml '<t a="a&amp;b">x&lt;y&#65;&#x42;</t>'
      assert.are.equal "a&b", root.attrs.a
      assert.are.equal "x<yAB", root.text

   it "skips comments and the XML declaration", ->
      root = assert svg.parse_xml '<?xml version="1.0"?><!-- c --><svg/>'
      assert.are.equal "svg", root.tag

   it "reports a mismatched closing tag", ->
      result, err = svg.parse_xml "<a><b></a></b>"
      assert.is_nil result
      assert.truthy err\match "mismatched"

   it "reports an unterminated comment", ->
      result, err = svg.parse_xml "<a><!-- open"
      assert.is_nil result
      assert.truthy err\match "unterminated comment"

   it "reports an unterminated declaration", ->
      result, err = svg.parse_xml '<?xml version="1.0"'
      assert.is_nil result
      assert.truthy err\match "unterminated declaration"

   it "reports an unterminated tag", ->
      result, err = svg.parse_xml "<svg width='1'"
      assert.is_nil result
      assert.truthy err\match "unterminated tag"

   it "reports an unterminated quoted value", ->
      result, err = svg.parse_xml '<svg width="1>'
      assert.is_nil result
      assert.truthy err\match "unterminated tag"

   it "reports a document without a root element", ->
      result, err = svg.parse_xml "just text"
      assert.is_nil result
      assert.truthy err\match "no root element"

   it "admits '>' inside a quoted value", ->
      root = assert svg.parse_xml '<t a="1>2" b=\'3>4\'>x</t>'
      assert.are.equal "1>2", root.attrs.a
      assert.are.equal "3>4", root.attrs.b

describe "gabc_svg.parse", ->
   slice = [[<svg xmlns="http://www.w3.org/2000/svg" width="100" height="50" viewBox="0 0 100 50">
      <defs><g id="Punctum" class="glyph" transform="scale(0.5)"><path d="M0 0 L10 0 L10 10 Z"/></g></defs>
      <g transform="translate(5,6)">
         <line x1="1" y1="2" x2="3" y2="2" stroke="#000" stroke-width="0.6"/>
         <rect x="1" y="1" width="2" height="3" fill="#000"/>
         <use xlink:href="#Punctum" x="7" y="8"/>
         <text x="10" y="20" text-anchor="middle" font-family="FreeSerif" font-size="12" class="lyric" style="fill: #d00;"><tspan style="">A</tspan></text>
      </g>
   </svg>]]

   it "flattens the slice into drawing operations with their transforms", ->
      parsed = assert read_slice slice
      assert.are.equal 100, parsed.width
      assert.are.equal 50, parsed.height
      kinds = {}
      for _, op in ipairs parsed.ops
         kinds[#kinds + 1] = op.kind
      assert.are.same { "line", "rect", "use", "text" }, kinds
      use = parsed.ops[3]
      assert.are.equal 5, use.ctm.e
      assert.are.equal 6, use.ctm.f
      assert.are.equal 7, use.x
      assert.are.equal 8, use.y
      text = parsed.ops[4]
      assert.are.equal "middle", text.anchor
      assert.are.equal "A", text.spans[1].text
      assert.truthy parsed.defs.Punctum

   it "reports an unsupported element", ->
      result, err = read_slice '<svg><circle cx="1"/></svg>'
      assert.is_nil result
      assert.truthy err\match "circle"

   it "reports an image that is not a PNG or PDF data URI", ->
      result, err = read_slice '<svg><image href="x.png" width="1" height="1"/></svg>'
      assert.is_nil result
      assert.truthy err\match "image"

   it "reports text under a scaling transform", ->
      result, err = read_slice '<svg><g transform="scale(2)"><text x="1">A</text></g></svg>'
      assert.is_nil result
      assert.truthy err\match "text"

   it "accepts a PNG data URI image", ->
      parsed = assert read_slice '<svg><image xlink:href="data:image/png;base64,AAAA" x="1" y="2" width="3" height="4"/></svg>'
      assert.are.equal "image", parsed.ops[1].kind

   it "accepts the PDF lettrine data URI", ->
      parsed = assert read_slice '<svg><image xlink:href="data:application/pdf;base64,AAAA" x="1" y="2" width="3" height="4"/></svg>'
      assert.are.equal "image", parsed.ops[1].kind

describe "gabc_svg.select", ->
   it "keeps only the operations touching the slice window", ->
      source = '<svg width="100" height="50" viewBox="0 0 100 50">' ..
         '<g transform="translate(0,10)"><rect x="1" y="1" width="5" height="5"/></g>' ..
         '<g transform="translate(0,200)"><rect x="1" y="1" width="5" height="5"/></g>' ..
         '<g transform="translate(0,300)"><text x="1" y="1">loin</text></g>' ..
         '</svg>'
      parsed = assert read_slice source
      assert.are.equal 1, #parsed.ops
      assert.are.equal "rect", parsed.ops[1].kind
      assert.are.equal 10, parsed.ops[1].ctm.f

   it "keeps an element straddling the window edge", ->
      -- starts above the window and reaches into it
      source = '<svg width="100" height="50" viewBox="0 0 100 50">' ..
         '<rect x="1" y="-8" width="5" height="20"/></svg>'
      parsed = assert read_slice source
      assert.are.equal 1, #parsed.ops

   it "leaves a note touching the window bottom to the next slice", ->
      -- the glyph spans y 10..20: its top only touches the end of the first slice
      glyph = '<defs><g id="N"><path d="M1 10 L5 10 L5 20 L1 20 Z"/></g></defs>' ..
         '<use xlink:href="#N"/>'
      first = assert read_slice '<svg width="100" height="10" viewBox="0 0 100 10">' .. glyph .. '</svg>'
      assert.are.equal 0, #first.ops
      second = assert read_slice '<svg width="100" height="10" viewBox="0 10 100 10">' .. glyph .. '</svg>'
      assert.are.equal 1, #second.ops
      assert.are.equal "use", second.ops[1].kind

   it "leaves a rect touching the window top to the previous slice", ->
      source = '<svg width="100" height="10" viewBox="0 0 100 10">' ..
         '<rect x="1" y="-5" width="5" height="5"/></svg>'
      parsed = assert read_slice source
      assert.are.equal 0, #parsed.ops

   it "keeps a line whose stroke width reaches into the window", ->
      -- the segment sits at y=10.4, outside; half of its 1-wide stroke enters
      source = '<svg width="100" height="10" viewBox="0 0 100 10">' ..
         '<line x1="1" y1="10.4" x2="50" y2="10.4" stroke-width="1"/></svg>'
      parsed = assert read_slice source
      assert.are.equal 1, #parsed.ops
      assert.are.equal "line", parsed.ops[1].kind

   it "keeps an element straddling a window edge in both slices", ->
      rect = '<rect x="1" y="5" width="5" height="10"/>'
      first = assert read_slice '<svg width="100" height="10" viewBox="0 0 100 10">' .. rect .. '</svg>'
      second = assert read_slice '<svg width="100" height="10" viewBox="0 4 100 10">' .. rect .. '</svg>'
      assert.are.equal 1, #first.ops
      assert.are.equal 1, #second.ops

   it "reads the viewBox window", ->
      window = svg.viewbox '<svg width="400" height="65" viewBox="0 120 400 65">'
      assert.are.equal 0, window.minx
      assert.are.equal 120, window.miny
      assert.are.equal 400, window.width
      assert.are.equal 65, window.height

describe "gabc_svg.decode_entities", ->
   it "encodes code points as UTF-8", ->
      assert.are.equal "é", svg.decode_entities "&#233;"
      assert.are.equal "é", svg.decode_entities "&#xE9;"
      assert.are.equal "€", svg.decode_entities "&#8364;"
      assert.are.equal 4, #svg.decode_entities "&#x1F600;"

   it "keeps the named entities and leaves unknown ones alone", ->
      assert.are.equal "a&b<c>", svg.decode_entities "a&amp;b&lt;c&gt;"
      assert.are.equal "&nope;", svg.decode_entities "&nope;"

describe "gabc_svg.parse_color", ->
   it "draws a lyric sentinel as pure black", ->
      color, known = svg.parse_color "#010203"
      assert.is_true known
      assert.are.same { 0, 0, 0 }, color

   it "reads hex and rgb colours", ->
      assert.are.same { 221, 0, 0 }, svg.parse_color "#d00"
      assert.are.same { 0, 0, 255 }, svg.parse_color "#0000ff"
      assert.are.same { 1, 2, 3 }, svg.parse_color "rgb(1, 2, 3)"

   it "reports no paint and unknown colours", ->
      color, known = svg.parse_color "none"
      assert.is_nil color
      assert.is_true known
      color, known = svg.parse_color "chartreuse"
      assert.is_nil color
      assert.is_false known

describe "gabc_svg.parse_document", ->
   it "refuses a piece with an unreadable path", ->
      result, err = svg.parse_document '<svg width="10" height="10"><path d="M0 0 X"/></svg>'
      assert.is_nil result
      assert.truthy err\match "bad path number"

   it "refuses a piece whose glyph definition has an unreadable path", ->
      result, err = svg.parse_document '<svg width="10" height="10">' ..
         '<defs><g id="A"><path d="M0 0 X"/></g></defs><use xlink:href="#A"/></svg>'
      assert.is_nil result
      assert.truthy err\match "bad path number"

describe "gabc_svg.is_nabc", ->
   it "recognizes the NABC glyph corpus", ->
      assert.is_true svg.is_nabc "Nabc-gregall-ta"
      assert.is_false svg.is_nabc "PunctumQuadratum"
      assert.is_false svg.is_nabc nil
