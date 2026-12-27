local pdf_image = require("gabc_pdf_image")
local fixture_path = "spec/fixtures/lettrine-jpx-smask.pdf"
local read_fixture
read_fixture = function()
  local handle = assert(io.open(fixture_path, "rb"))
  local data = handle:read("*a")
  handle:close()
  return data
end
return describe("gabc_pdf_image", function()
  it("reads the dimensions of a real JPX/SMask lettrine without zlib", function()
    local size, err = pdf_image.size(read_fixture())
    assert.is_nil(err)
    assert.are.equal(713, size.width)
    return assert.are.equal(1033, size.height)
  end)
  it("rejects a non-PDF and unsupported PDF structures explicitly", function()
    local size, err = pdf_image.size("not a PDF")
    assert.is_nil(size)
    assert.are.equal("not a PDF", err)
    local changed = (read_fixture()):gsub("/Predictor 15", "/Predictor 12", 1)
    size, err = pdf_image.size(changed)
    assert.is_nil(size)
    assert.is_truthy(err:find("unsupported drop-cap PDF", 1, true))
    return assert.is_truthy(err:find("predictor 15", 1, true))
  end)
  return describe("mask decoding", function()
    before_each(function()
      package.loaded.zlib = nil
      package.preload.zlib = function()
        return {
          inflate = function()
            return function(data, mode)
              local raw = { }
              for _ = 1, 1033 do
                raw[#raw + 1] = "\0" .. string.rep(string.char(255), 713)
              end
              return table.concat(raw), true
            end
          end
        }
      end
    end)
    after_each(function()
      package.preload.zlib = nil
      package.loaded.zlib = nil
    end)
    return it("decodes the SMask and applies the ink threshold", function()
      local mask, err = pdf_image.decode(read_fixture(), {
        threshold = 128,
        opening = 0
      })
      assert.is_nil(err)
      assert.are.equal(713, mask.width)
      assert.are.equal(1033, mask.height)
      assert.is_true(mask.rows[1][1])
      return assert.is_true(mask.rows[1033][713])
    end)
  end)
end)
