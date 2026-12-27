-- PDF/JP2 lettrine decoder: the fixture is a real graduale lettrine PDF,
-- including its binary JPX stream and FlateDecode SMask.

pdf_image = require "gabc_pdf_image"

fixture_path = "spec/fixtures/lettrine-jpx-smask.pdf"
read_fixture = ->
   handle = assert io.open fixture_path, "rb"
   data = handle\read "*a"
   handle\close!
   data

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
               -- unit tests run without SILE's zlib; return valid predictor-0
               -- scanlines so the shared unfilter/mask code is still exercised.
               raw = {}
               for _ = 1, 1033
                  raw[#raw + 1] = "\0" .. string.rep(string.char(255), 713)
               table.concat(raw), true
      after_each ->
         package.preload.zlib = nil
         package.loaded.zlib = nil

      it "decodes the SMask and applies the ink threshold", ->
         mask, err = pdf_image.decode read_fixture!, { threshold: 128, opening: 0 }
         assert.is_nil err
         assert.are.equal 713, mask.width
         assert.are.equal 1033, mask.height
         assert.is_true mask.rows[1][1]
         assert.is_true mask.rows[1033][713]
