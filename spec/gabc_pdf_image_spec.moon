-- PDF/JP2 lettrine decoder: the fixture is a real graduale lettrine PDF,
-- including its binary JPX stream and FlateDecode SMask.

pdf_image = require "gabc_pdf_image"
dropcap = require "gabc_dropcap"
util = require "gabc_util"

fixture_path = "spec/fixtures/lettrine-jpx-smask.pdf"
read_fixture = ->
   handle = assert io.open fixture_path, "rb"
   data = handle\read "*a"
   handle\close!
   data

W = 713
H = 1033
current_filter = 0

-- Rightmost ink point of each synthetic SMask line: empty, full and partial
-- lines (1 is empty, multiples of 5 are full, multiples of 7 are empty).
rightmost = (y) ->
   if y == 1 or y % 7 == 0
      0
   elseif y % 5 == 0
      W
   else
      (y * 37) % W + 1

-- The synthetic SMask scanlines (255 up to the rightmost point, then 0),
-- encoded with the given PNG filter at bpp 1, as the fake zlib returns them.
encode_pattern = (filter) ->
   previous = {}
   out = {}
   for y = 1, H
      r = rightmost y
      row = {}
      bytes = { filter }
      for x = 1, W
         value = x <= r and 255 or 0
         row[x] = value
         left = x > 1 and row[x - 1] or 0
         up = previous[x] or 0
         upleft = x > 1 and previous[x - 1] or 0
         predictor = 0
         if filter == 1
            predictor = left
         elseif filter == 2
            predictor = up
         elseif filter == 3
            predictor = math.floor((left + up) / 2)
         elseif filter == 4
            predictor = util.paeth left, up, upleft
         bytes[#bytes + 1] = (value - predictor) % 256
      out[#out + 1] = string.char unpack bytes
      previous = row
   table.concat out

-- The old result, built the former way: full coverage through
-- mask_from_coverage, then band_rightmosts on the dense mask.
old_mask = ->
   coverage = {}
   for y = 1, H
      r = rightmost y
      row = {}
      for x = 1, W
         row[x] = x <= r and 255 or 0
      coverage[y] = row
   dropcap.mask_from_coverage(coverage, W, H, 128)

describe "gabc_pdf_image", ->
   it "reads the dimensions of a real JPX/SMask lettrine without zlib", ->
      size, err = pdf_image.size read_fixture!
      assert.is_nil err
      assert.are.equal 713, size.width
      assert.are.equal 1033, size.height

   it "rejects a non-PDF and unsupported PDF structures explicitly", ->
      size, err = pdf_image.size "not a PDF"
      assert.is_nil size
      assert.are.equal "not a PDF", err
      changed = (read_fixture!)\gsub "/Predictor 15", "/Predictor 12", 1
      size, err = pdf_image.size changed
      assert.is_nil size
      assert.is_truthy err\find "unsupported drop-cap PDF", 1, true
      assert.is_truthy err\find "predictor 15", 1, true

   describe "mask decoding", ->
      before_each ->
         package.loaded.zlib = nil
         package.preload.zlib = ->
            inflate: -> (data, mode) ->
               -- The real fixture supplies the structure and dimensions. The
               -- unit tests run without SILE's zlib; return valid scanlines
               -- of the synthetic pattern, encoded with `current_filter`.
               encode_pattern(current_filter), true
      after_each ->
         package.preload.zlib = nil
         package.loaded.zlib = nil

      it "decodes the SMask into sparse rows (rightmost ink point per line)", ->
         current_filter = 0
         mask, err = pdf_image.decode read_fixture!, { threshold: 128, opening: 0 }
         assert.is_nil err
         assert.are.equal 713, mask.width
         assert.are.equal 1033, mask.height
         assert.are.same {}, mask.rows[1]
         assert.are.same { [rightmost(2)]: true }, mask.rows[2]
         assert.are.same { [W]: true }, mask.rows[5]
         assert.are.same { [rightmost(H)]: true }, mask.rows[H]
         assert.are.equal 0, mask.rightmosts[1]
         assert.are.equal rightmost(2), mask.rightmosts[2]
         assert.are.equal W, mask.rightmosts[5]
         assert.are.equal rightmost(H), mask.rightmosts[H]

      it "keeps width, height and band_rightmosts (lines 1 to 4) for every PNG filter", ->
         reference = old_mask!
         for filter = 0, 4
            current_filter = filter
            mask, err = pdf_image.decode read_fixture!, { threshold: 128, opening: 0 }
            assert.is_nil err
            assert.are.equal W, mask.width
            assert.are.equal H, mask.height
            assert.are.same {}, mask.rows[1]
            assert.are.same { [W]: true }, mask.rows[5]
            for lines = 1, 4
               expected_bands = dropcap.band_rightmosts(reference, lines)
               assert.are.same expected_bands, dropcap.band_rightmosts(mask, lines)
