-- gabc_musicfont: outline conversion, TrueType writer and font batches.
-- Pure Lua, runs under bare LuaJIT (no SILE).

musicfont = require "gabc_musicfont"

-- Big-endian readers over a byte string.
-- Offsets are 0-based, like the TTF table directory.
u16_at = (data, offset) -> data\byte(offset + 1) * 256 + data\byte(offset + 2)
i16_at = (data, offset) ->
   value = u16_at data, offset
   value = value - 65536 if value > 32767
   value
u32_at = (data, offset) ->
   ((data\byte(offset + 1) * 256 + data\byte(offset + 2)) * 256 +
      data\byte(offset + 3)) * 256 + data\byte(offset + 4)

-- The TTF table checksum: sum of the big-endian 32-bit words, zero padded.
table_checksum = (data) ->
   padded = data .. string.rep "\0", (4 - #data % 4) % 4
   sum = 0
   for index = 1, #padded, 4 do
      a, b, c, d = padded\byte index, index + 3
      sum = (sum + a * 16777216 + b * 65536 + c * 256 + d) % 4294967296
   sum

-- Table directory of a built font: tag -> { offset, length, checksum }.
directories = (font) ->
   count = u16_at font, 4
   tables = {}
   for index = 0, count - 1
      base = 12 + 16 * index
      tag = font\sub base + 1, base + 4
      tables[tag] = {
         checksum: u32_at font, base + 4
         offset: u32_at font, base + 8
         length: u32_at font, base + 12
      }
   tables

-- Header of a simple glyph, read back from glyf/loca (0-based offsets):
-- contour count, bbox and end points of contours.
glyph_header = (font, gid) ->
   tables = directories font
   index_to_loc = i16_at font, tables.head.offset + 50
   loca, glyf = tables.loca.offset, tables.glyf.offset
   -- Declared before the branches: a local declared inside one stays there.
   start, stop = nil, nil
   if index_to_loc == 0
      start = u16_at(font, loca + 2 * gid) * 2
      stop = u16_at(font, loca + 2 * gid + 2) * 2
   else
      start = u32_at font, loca + 4 * gid
      stop = u32_at font, loca + 4 * gid + 4
   return nil if stop <= start
   base = glyf + start
   count = i16_at font, base
   bbox = {
      i16_at(font, base + 2), i16_at(font, base + 4),
      i16_at(font, base + 6), i16_at(font, base + 8)
   }
   ends = {}
   for index = 1, count
      ends[index] = u16_at font, base + 10 + 2 * (index - 1)
   { count: count, bbox: bbox, ends: ends }

-- Signed area (shoelace) of a TrueType contour, on-curve points only for the
-- sign test: a hole of a glyph must wind the other way.
signed_area = (contour) ->
   area = 0
   for index = 1, #contour
      a = contour[index]
      b = contour[index % #contour + 1]
      area += a[1] * b[2] - b[1] * a[2]
   area / 2

describe "gabc_musicfont.cubic_to_quadratics", ->
   it "keeps the cubic's endpoints", ->
      quadratics = musicfont.cubic_to_quadratics { 0, 0 }, { 0, 100 }, { 100, 100 }, { 100, 0 }, 0.1
      assert.is_true #quadratics >= 1
      assert.are.same { 100, 0 }, quadratics[#quadratics][2]

   it "approximates the cubic within the tolerance", ->
      p0, p1, p2, p3 = { 0, 0 }, { 30, 200 }, { 70, -150 }, { 100, 20 }
      epsilon = 0.05
      quadratics = musicfont.cubic_to_quadratics p0, p1, p2, p3, epsilon
      -- dense sampling of the cubic
      samples = {}
      for step = 0, 10000
         t = step / 10000
         u = 1 - t
         samples[#samples + 1] = {
            u * u * u * p0[1] + 3 * u * u * t * p1[1] + 3 * u * t * t * p2[1] + t * t * t * p3[1]
            u * u * u * p0[2] + 3 * u * u * t * p1[2] + 3 * u * t * t * p2[2] + t * t * t * p3[2]
         }
      worst = 0
      origin = p0
      for _, quadratic in ipairs quadratics
         control, endpoint = quadratic[1], quadratic[2]
         for step = 1, 9
            t = step / 10
            u = 1 - t
            point = {
               u * u * origin[1] + 2 * u * t * control[1] + t * t * endpoint[1]
               u * u * origin[2] + 2 * u * t * control[2] + t * t * endpoint[2]
            }
            best = math.huge
            for _, sample in ipairs samples
               best = math.min best, musicfont.distance point, sample
            worst = math.max worst, best
         origin = endpoint
      -- epsilon plus the sampling gap along the curve
      assert.is_true worst < epsilon + 1, "worst distance " .. worst

describe "gabc_musicfont.normalize_contour", ->
   it "inserts the implied on-curve midpoint between two off-curve points", ->
      contour = musicfont.normalize_contour {
         { 0, 0, true }, { 10, 10, false }, { 20, 0, false }, { 30, 0, true }
      }
      assert.are.equal 5, #contour
      assert.is_true contour[3][3]
      assert.are.same { 15, 5, true }, contour[3]

   it "starts on an on-curve point", ->
      contour = musicfont.normalize_contour {
         { 0, 0, false }, { 10, 10, true }, { 20, 0, false }, { 30, 0, true }
      }
      assert.is_true contour[1][3]

describe "gabc_musicfont.subpath_contours", ->
   it "turns a square into one four-point contour", ->
      subpaths = assert require("gabc_svg").parse_path "M0 0 L10 0 L10 10 L0 10 Z"
      contours = musicfont.subpath_contours subpaths[1], 1, 0.01
      assert.are.equal 1, #contours
      assert.are.equal 4, #contours[1]
      for _, point in ipairs contours[1]
         assert.is_true point[3]

   it "applies the matrix and flips y", ->
      subpaths = assert require("gabc_svg").parse_path "M0 0 L10 0 L10 10 Z"
      contours = musicfont.subpath_contours subpaths[1], 1, 0.01,
         { a: 2, b: 0, c: 0, d: 2, e: 1, f: 3 }
      assert.are.same { 1, -3, true }, contours[1][1]
      found = false
      for _, point in ipairs contours[1]
         found = true if point[1] == 21 and point[2] == -23
      assert.is_true found

describe "gabc_musicfont.glyph_contours", ->
   it "keeps black paths and reverses white ones", ->
      paths = {
         { d: "M0 0 L30 0 L30 30 L0 30 Z", fill: "#000" }
         { d: "M10 10 L20 10 L20 20 L10 20 Z", fill: "#fff" }
      }
      contours = musicfont.glyph_contours paths, { a: 1, b: 0, c: 0, d: 1, e: 0, f: 0 }, { scale: 1 }
      assert.are.equal 2, #contours
      outer, hole = signed_area(contours[1]), signed_area(contours[2])
      assert.is_true outer * hole < 0, "hole winds the other way"

describe "gabc_musicfont.build_ttf", ->
   glyphs = {
      { { { 0, 0, true }, { 100, 0, true }, { 100, 100, true }, { 0, 100, true } } }
      { { { 20, 20, true }, { 60, 20, true }, { 60, 60, true } } }
   }

   it "writes a font whose tables all check out", ->
      font = musicfont.build_ttf glyphs, { 0xE000, 0xE001 }
      assert.are.equal "\0\1\0\0", font\sub(1, 4)
      tables = directories font
      -- every directory checksum is the table's own checksum
      for tag, entry in pairs tables
         content = font\sub entry.offset + 1, entry.offset + entry.length
         -- head carries checkSumAdjustment, patched after the directory was
         -- written: its directory checksum is the one with the field at 0.
         if tag == "head"
            content = content\sub(1, 8) .. "\0\0\0\0" .. content\sub(13)
         assert.are.equal table_checksum(content), entry.checksum, tag
      -- the whole-file adjustment makes the file sum to the magic constant
      assert.are.equal 0xB1B0AFBA, table_checksum(font)

   it "writes the glyph headers of the input contours", ->
      font = musicfont.build_ttf glyphs, { 0xE000, 0xE001 }
      assert.are.equal 0x5F0F3CF5, u32_at(font, directories(font).head.offset + 12)
      assert.are.equal 3, u16_at(font, directories(font).maxp.offset + 4)
      first = glyph_header font, 1
      assert.are.equal 1, first.count
      assert.are.same { 0, 0, 100, 100 }, first.bbox
      assert.are.same { 3 }, first.ends
      second = glyph_header font, 2
      assert.are.same { 20, 20, 60, 60 }, second.bbox
      assert.are.same { 2 }, second.ends

   it "maps the codepoints to their glyphs", ->
      font = musicfont.build_ttf glyphs, { 0xE000, 0xE001 }
      cmap = directories(font).cmap.offset
      -- one encoding record, format 4 subtable at offset 12
      assert.are.equal 4, u16_at(font, cmap + 12)
      -- segment count: one segment per codepoint plus the final one
      assert.are.equal 3, u16_at(font, cmap + 12 + 6) / 2

   it "is deterministic", ->
      first = musicfont.build_ttf glyphs, { 0xE000, 0xE001 }
      second = musicfont.build_ttf glyphs, { 0xE000, 0xE001 }
      assert.are.equal first, second

describe "gabc_musicfont.Store", ->
   new_store = ->
      written = {}
      store = musicfont.Store.new {
         directory: "cache"
         write: (path, data) -> written[path] = data
         exists: (path) -> written[path] != nil
      }
      store, written

   it "puts one slice's glyphs in one font and assigns increasing codes", ->
      store, written = new_store!
      store\register "a", { { { 10, 0, true }, { 20, 0, true }, { 20, 10, true } } }
      store\register "b", { { { -5, 0, true }, { 5, 0, true }, { 5, 10, true } } }
      store\close_batch!
      path_a, code_a, offset_a = store\lookup "a"
      path_b, code_b, offset_b = store\lookup "b"
      assert.are.equal path_a, path_b
      assert.are.equal 1, code_a
      assert.are.equal 2, code_b
      assert.near 10 / musicfont.UNITS_PER_PX, offset_a, 1e-12
      assert.near -5 / musicfont.UNITS_PER_PX, offset_b, 1e-12
      assert.are.equal 1, store\font_count!
      assert.truthy written[path_a]

   it "normalizes every outline to its left edge", ->
      store, written = new_store!
      store\register "a", { { { 10, 0, true }, { 20, 0, true }, { 20, 10, true } } }
      store\close_batch!
      path, code, offset = store\lookup "a"
      font = written[path]
      header = glyph_header font, code
      assert.are.equal 0, header.bbox[1]
      assert.near 10 / musicfont.UNITS_PER_PX, offset, 1e-12

   it "opens a new font when a new glyph appears later", ->
      store = new_store!
      store\register "a", { { { 0, 0, true }, { 10, 0, true }, { 10, 10, true } } }
      store\close_batch!
      store\register "b", { { { 0, 0, true }, { 20, 0, true }, { 20, 20, true } } }
      store\close_batch!
      path_a = store\lookup "a"
      path_b = store\lookup "b"
      assert.are_not.equal path_a, path_b
      assert.are.equal 2, store\font_count!

   it "returns the same font for a repeated key", ->
      store = new_store!
      contours = { { { 0, 0, true }, { 10, 0, true }, { 10, 10, true } } }
      store\register "a", contours
      store\close_batch!
      first_path, first_code = store\lookup "a"
      assert.are.equal first_path, select(1, store\register "a", contours)
      store\close_batch!
      second_path, second_code = store\lookup "a"
      assert.are.equal first_path, second_path
      assert.are.equal first_code, second_code
      assert.are.equal 1, store\font_count!
