local pdf_image = require("gabc_pdf_image")
local dropcap = require("gabc_dropcap")
local util = require("gabc_util")
local fixture_path = "spec/fixtures/lettrine-jpx-smask.pdf"
local read_fixture
read_fixture = function()
  local handle = assert(io.open(fixture_path, "rb"))
  local data = handle:read("*a")
  handle:close()
  return data
end
local W = 713
local H = 1033
local current_filter = 0
local rightmost
rightmost = function(y)
  if y == 1 or y % 7 == 0 then
    return 0
  elseif y % 5 == 0 then
    return W
  else
    return (y * 37) % W + 1
  end
end
local encode_pattern
encode_pattern = function(filter)
  local previous = { }
  local out = { }
  for y = 1, H do
    local r = rightmost(y)
    local row = { }
    local bytes = {
      filter
    }
    for x = 1, W do
      local value = x <= r and 255 or 0
      row[x] = value
      local left = x > 1 and row[x - 1] or 0
      local up = previous[x] or 0
      local upleft = x > 1 and previous[x - 1] or 0
      local predictor = 0
      if filter == 1 then
        predictor = left
      elseif filter == 2 then
        predictor = up
      elseif filter == 3 then
        predictor = math.floor((left + up) / 2)
      elseif filter == 4 then
        predictor = util.paeth(left, up, upleft)
      end
      bytes[#bytes + 1] = (value - predictor) % 256
    end
    out[#out + 1] = string.char(unpack(bytes))
    previous = row
  end
  return table.concat(out)
end
local old_mask
old_mask = function()
  local coverage = { }
  for y = 1, H do
    local r = rightmost(y)
    local row = { }
    for x = 1, W do
      row[x] = x <= r and 255 or 0
    end
    coverage[y] = row
  end
  return dropcap.mask_from_coverage(coverage, W, H, 128)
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
              return encode_pattern(current_filter), true
            end
          end
        }
      end
    end)
    after_each(function()
      package.preload.zlib = nil
      package.loaded.zlib = nil
    end)
    it("decodes the SMask into sparse rows (rightmost ink point per line)", function()
      current_filter = 0
      local mask, err = pdf_image.decode(read_fixture(), {
        threshold = 128,
        opening = 0
      })
      assert.is_nil(err)
      assert.are.equal(713, mask.width)
      assert.are.equal(1033, mask.height)
      assert.are.same({ }, mask.rows[1])
      assert.are.same({
        [rightmost(2)] = true
      }, mask.rows[2])
      assert.are.same({
        [W] = true
      }, mask.rows[5])
      assert.are.same({
        [rightmost(H)] = true
      }, mask.rows[H])
      assert.are.equal(0, mask.rightmosts[1])
      assert.are.equal(rightmost(2), mask.rightmosts[2])
      assert.are.equal(W, mask.rightmosts[5])
      return assert.are.equal(rightmost(H), mask.rightmosts[H])
    end)
    return it("keeps width, height and band_rightmosts (lines 1 to 4) for every PNG filter", function()
      local reference = old_mask()
      for filter = 0, 4 do
        current_filter = filter
        local mask, err = pdf_image.decode(read_fixture(), {
          threshold = 128,
          opening = 0
        })
        assert.is_nil(err)
        assert.are.equal(W, mask.width)
        assert.are.equal(H, mask.height)
        assert.are.same({ }, mask.rows[1])
        assert.are.same({
          [W] = true
        }, mask.rows[5])
        for lines = 1, 4 do
          local expected_bands = dropcap.band_rightmosts(reference, lines)
          assert.are.same(expected_bands, dropcap.band_rightmosts(mask, lines))
        end
      end
    end)
  end)
end)
