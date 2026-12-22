local musicfont = require("gabc_musicfont")
local u16_at
u16_at = function(data, offset)
  return data:byte(offset + 1) * 256 + data:byte(offset + 2)
end
local i16_at
i16_at = function(data, offset)
  local value = u16_at(data, offset)
  if value > 32767 then
    value = value - 65536
  end
  return value
end
local u32_at
u32_at = function(data, offset)
  return ((data:byte(offset + 1) * 256 + data:byte(offset + 2)) * 256 + data:byte(offset + 3)) * 256 + data:byte(offset + 4)
end
local table_checksum
table_checksum = function(data)
  local padded = data .. string.rep("\0", (4 - #data % 4) % 4)
  local sum = 0
  for index = 1, #padded, 4 do
    local a, b, c, d = padded:byte(index, index + 3)
    sum = (sum + a * 16777216 + b * 65536 + c * 256 + d) % 4294967296
  end
  return sum
end
local directories
directories = function(font)
  local count = u16_at(font, 4)
  local tables = { }
  for index = 0, count - 1 do
    local base = 12 + 16 * index
    local tag = font:sub(base + 1, base + 4)
    tables[tag] = {
      checksum = u32_at(font, base + 4),
      offset = u32_at(font, base + 8),
      length = u32_at(font, base + 12)
    }
  end
  return tables
end
local glyph_header
glyph_header = function(font, gid)
  local tables = directories(font)
  local index_to_loc = i16_at(font, tables.head.offset + 50)
  local loca, glyf = tables.loca.offset, tables.glyf.offset
  local start, stop = nil, nil
  if index_to_loc == 0 then
    start = u16_at(font, loca + 2 * gid) * 2
    stop = u16_at(font, loca + 2 * gid + 2) * 2
  else
    start = u32_at(font, loca + 4 * gid)
    stop = u32_at(font, loca + 4 * gid + 4)
  end
  if stop <= start then
    return nil
  end
  local base = glyf + start
  local count = i16_at(font, base)
  local bbox = {
    i16_at(font, base + 2),
    i16_at(font, base + 4),
    i16_at(font, base + 6),
    i16_at(font, base + 8)
  }
  local ends = { }
  for index = 1, count do
    ends[index] = u16_at(font, base + 10 + 2 * (index - 1))
  end
  return {
    count = count,
    bbox = bbox,
    ends = ends
  }
end
local signed_area
signed_area = function(contour)
  local area = 0
  for index = 1, #contour do
    local a = contour[index]
    local b = contour[index % #contour + 1]
    area = area + (a[1] * b[2] - b[1] * a[2])
  end
  return area / 2
end
describe("gabc_musicfont.cubic_to_quadratics", function()
  it("keeps the cubic's endpoints", function()
    local quadratics = musicfont.cubic_to_quadratics({
      0,
      0
    }, {
      0,
      100
    }, {
      100,
      100
    }, {
      100,
      0
    }, 0.1)
    assert.is_true(#quadratics >= 1)
    return assert.are.same({
      100,
      0
    }, quadratics[#quadratics][2])
  end)
  return it("approximates the cubic within the tolerance", function()
    local p0, p1, p2, p3 = {
      0,
      0
    }, {
      30,
      200
    }, {
      70,
      -150
    }, {
      100,
      20
    }
    local epsilon = 0.05
    local quadratics = musicfont.cubic_to_quadratics(p0, p1, p2, p3, epsilon)
    local samples = { }
    for step = 0, 10000 do
      local t = step / 10000
      local u = 1 - t
      samples[#samples + 1] = {
        u * u * u * p0[1] + 3 * u * u * t * p1[1] + 3 * u * t * t * p2[1] + t * t * t * p3[1],
        u * u * u * p0[2] + 3 * u * u * t * p1[2] + 3 * u * t * t * p2[2] + t * t * t * p3[2]
      }
    end
    local worst = 0
    local origin = p0
    for _, quadratic in ipairs(quadratics) do
      local control, endpoint = quadratic[1], quadratic[2]
      for step = 1, 9 do
        local t = step / 10
        local u = 1 - t
        local point = {
          u * u * origin[1] + 2 * u * t * control[1] + t * t * endpoint[1],
          u * u * origin[2] + 2 * u * t * control[2] + t * t * endpoint[2]
        }
        local best = math.huge
        for _, sample in ipairs(samples) do
          best = math.min(best, musicfont.distance(point, sample))
        end
        worst = math.max(worst, best)
      end
      origin = endpoint
    end
    return assert.is_true(worst < epsilon + 1, "worst distance " .. worst)
  end)
end)
describe("gabc_musicfont.normalize_contour", function()
  it("inserts the implied on-curve midpoint between two off-curve points", function()
    local contour = musicfont.normalize_contour({
      {
        0,
        0,
        true
      },
      {
        10,
        10,
        false
      },
      {
        20,
        0,
        false
      },
      {
        30,
        0,
        true
      }
    })
    assert.are.equal(5, #contour)
    assert.is_true(contour[3][3])
    return assert.are.same({
      15,
      5,
      true
    }, contour[3])
  end)
  return it("starts on an on-curve point", function()
    local contour = musicfont.normalize_contour({
      {
        0,
        0,
        false
      },
      {
        10,
        10,
        true
      },
      {
        20,
        0,
        false
      },
      {
        30,
        0,
        true
      }
    })
    return assert.is_true(contour[1][3])
  end)
end)
describe("gabc_musicfont.subpath_contours", function()
  it("turns a square into one four-point contour", function()
    local subpaths = assert(require("gabc_svg").parse_path("M0 0 L10 0 L10 10 L0 10 Z"))
    local contours = musicfont.subpath_contours(subpaths[1], 1, 0.01)
    assert.are.equal(1, #contours)
    assert.are.equal(4, #contours[1])
    for _, point in ipairs(contours[1]) do
      assert.is_true(point[3])
    end
  end)
  return it("applies the matrix and flips y", function()
    local subpaths = assert(require("gabc_svg").parse_path("M0 0 L10 0 L10 10 Z"))
    local contours = musicfont.subpath_contours(subpaths[1], 1, 0.01, {
      a = 2,
      b = 0,
      c = 0,
      d = 2,
      e = 1,
      f = 3
    })
    assert.are.same({
      1,
      -3,
      true
    }, contours[1][1])
    local found = false
    for _, point in ipairs(contours[1]) do
      if point[1] == 21 and point[2] == -23 then
        found = true
      end
    end
    return assert.is_true(found)
  end)
end)
describe("gabc_musicfont.glyph_contours", function()
  return it("keeps black paths and reverses white ones", function()
    local paths = {
      {
        d = "M0 0 L30 0 L30 30 L0 30 Z",
        fill = "#000"
      },
      {
        d = "M10 10 L20 10 L20 20 L10 20 Z",
        fill = "#fff"
      }
    }
    local contours = musicfont.glyph_contours(paths, {
      a = 1,
      b = 0,
      c = 0,
      d = 1,
      e = 0,
      f = 0
    }, {
      scale = 1
    })
    assert.are.equal(2, #contours)
    local outer, hole = signed_area(contours[1]), signed_area(contours[2])
    return assert.is_true(outer * hole < 0, "hole winds the other way")
  end)
end)
describe("gabc_musicfont.build_ttf", function()
  local glyphs = {
    {
      {
        {
          0,
          0,
          true
        },
        {
          100,
          0,
          true
        },
        {
          100,
          100,
          true
        },
        {
          0,
          100,
          true
        }
      }
    },
    {
      {
        {
          20,
          20,
          true
        },
        {
          60,
          20,
          true
        },
        {
          60,
          60,
          true
        }
      }
    }
  }
  it("writes a font whose tables all check out", function()
    local font = musicfont.build_ttf(glyphs, {
      0xE000,
      0xE001
    })
    assert.are.equal("\0\1\0\0", font:sub(1, 4))
    local tables = directories(font)
    for tag, entry in pairs(tables) do
      local content = font:sub(entry.offset + 1, entry.offset + entry.length)
      if tag == "head" then
        content = content:sub(1, 8) .. "\0\0\0\0" .. content:sub(13)
      end
      assert.are.equal(table_checksum(content), entry.checksum, tag)
    end
    return assert.are.equal(0xB1B0AFBA, table_checksum(font))
  end)
  it("writes the glyph headers of the input contours", function()
    local font = musicfont.build_ttf(glyphs, {
      0xE000,
      0xE001
    })
    assert.are.equal(0x5F0F3CF5, u32_at(font, directories(font).head.offset + 12))
    assert.are.equal(3, u16_at(font, directories(font).maxp.offset + 4))
    local first = glyph_header(font, 1)
    assert.are.equal(1, first.count)
    assert.are.same({
      0,
      0,
      100,
      100
    }, first.bbox)
    assert.are.same({
      3
    }, first.ends)
    local second = glyph_header(font, 2)
    assert.are.same({
      20,
      20,
      60,
      60
    }, second.bbox)
    return assert.are.same({
      2
    }, second.ends)
  end)
  it("maps the codepoints to their glyphs", function()
    local font = musicfont.build_ttf(glyphs, {
      0xE000,
      0xE001
    })
    local cmap = directories(font).cmap.offset
    assert.are.equal(4, u16_at(font, cmap + 12))
    return assert.are.equal(3, u16_at(font, cmap + 12 + 6) / 2)
  end)
  return it("is deterministic", function()
    local first = musicfont.build_ttf(glyphs, {
      0xE000,
      0xE001
    })
    local second = musicfont.build_ttf(glyphs, {
      0xE000,
      0xE001
    })
    return assert.are.equal(first, second)
  end)
end)
return describe("gabc_musicfont.Store", function()
  local new_store
  new_store = function()
    local written = { }
    local store = musicfont.Store.new({
      directory = "cache",
      write = function(path, data)
        written[path] = data
      end,
      exists = function(path)
        return written[path] ~= nil
      end
    })
    return store, written
  end
  it("puts one slice's glyphs in one font and assigns increasing codes", function()
    local store, written = new_store()
    store:register("a", {
      {
        {
          10,
          0,
          true
        },
        {
          20,
          0,
          true
        },
        {
          20,
          10,
          true
        }
      }
    })
    store:register("b", {
      {
        {
          -5,
          0,
          true
        },
        {
          5,
          0,
          true
        },
        {
          5,
          10,
          true
        }
      }
    })
    store:close_batch()
    local path_a, code_a, offset_a = store:lookup("a")
    local path_b, code_b, offset_b = store:lookup("b")
    assert.are.equal(path_a, path_b)
    assert.are.equal(1, code_a)
    assert.are.equal(2, code_b)
    assert.near(10 / musicfont.UNITS_PER_PX, offset_a, 1e-12)
    assert.near(-5 / musicfont.UNITS_PER_PX, offset_b, 1e-12)
    assert.are.equal(1, store:font_count())
    return assert.truthy(written[path_a])
  end)
  it("normalizes every outline to its left edge", function()
    local store, written = new_store()
    store:register("a", {
      {
        {
          10,
          0,
          true
        },
        {
          20,
          0,
          true
        },
        {
          20,
          10,
          true
        }
      }
    })
    store:close_batch()
    local path, code, offset = store:lookup("a")
    local font = written[path]
    local header = glyph_header(font, code)
    assert.are.equal(0, header.bbox[1])
    return assert.near(10 / musicfont.UNITS_PER_PX, offset, 1e-12)
  end)
  it("opens a new font when a new glyph appears later", function()
    local store = new_store()
    store:register("a", {
      {
        {
          0,
          0,
          true
        },
        {
          10,
          0,
          true
        },
        {
          10,
          10,
          true
        }
      }
    })
    store:close_batch()
    store:register("b", {
      {
        {
          0,
          0,
          true
        },
        {
          20,
          0,
          true
        },
        {
          20,
          20,
          true
        }
      }
    })
    store:close_batch()
    local path_a = store:lookup("a")
    local path_b = store:lookup("b")
    assert.are_not.equal(path_a, path_b)
    return assert.are.equal(2, store:font_count())
  end)
  return it("returns the same font for a repeated key", function()
    local store = new_store()
    local contours = {
      {
        {
          0,
          0,
          true
        },
        {
          10,
          0,
          true
        },
        {
          10,
          10,
          true
        }
      }
    }
    store:register("a", contours)
    store:close_batch()
    local first_path, first_code = store:lookup("a")
    assert.are.equal(first_path, select(1, store:register("a", contours)))
    store:close_batch()
    local second_path, second_code = store:lookup("a")
    assert.are.equal(first_path, second_path)
    assert.are.equal(first_code, second_code)
    return assert.are.equal(1, store:font_count())
  end)
end)
