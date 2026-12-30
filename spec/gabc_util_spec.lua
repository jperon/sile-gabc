local u = require("gabc_util")
local dropcap = require("gabc_dropcap")
local fails
fails = function(f)
  local ok, err = pcall(f)
  assert.is_false(ok)
  return tostring(err)
end
local be32
be32 = function(n)
  return string.char(math.floor(n / 0x1000000) % 256, math.floor(n / 0x10000) % 256, math.floor(n / 0x100) % 256, n % 256)
end
local chunk
chunk = function(kind, payload)
  return be32(#payload) .. kind .. payload .. "\0\0\0\0"
end
local ihdr
ihdr = function(width, height, depth, color, compression, filter, interlace)
  if depth == nil then
    depth = 8
  end
  if color == nil then
    color = 0
  end
  if compression == nil then
    compression = 0
  end
  if filter == nil then
    filter = 0
  end
  if interlace == nil then
    interlace = 0
  end
  return be32(width) .. be32(height) .. string.char(depth, color, compression, filter, interlace)
end
local png
png = function(...)
  return u.PNG_SIGNATURE .. table.concat({
    ...
  })
end
describe("gabc_util.split_header", function()
  it("splits at the %% line, keeping the newlines", function()
    local header, body = u.split_header("name: test;\n%%\n(c4) A(f)")
    assert.are.equal("name: test;\n", header)
    return assert.are.equal("\n(c4) A(f)", body)
  end)
  it("returns the whole source when there is no %% line", function()
    local header, body = u.split_header("abc\ndef")
    assert.are.equal("abc\ndef", header)
    return assert.are.equal("abc\ndef", body)
  end)
  it("accepts an empty header and a %%-line with blanks or CR", function()
    local header, body = u.split_header("%%\nbody")
    assert.are.equal("", header)
    assert.are.equal("\nbody", body)
    header, body = u.split_header("  %%%\r\nbody")
    assert.are.equal("", header)
    assert.are.equal("\nbody", body)
    header, body = u.split_header("a;\r\n%%\r\nbody")
    assert.are.equal("a;\r\n", header)
    return assert.are.equal("\nbody", body)
  end)
  it("does not split on an inline % or a %% at end of input", function()
    assert.are.equal("a%%b\nbody", (u.split_header("a%%b\nbody")))
    local header, body = u.split_header("a;\n%%")
    assert.are.equal("a;\n", header)
    return assert.are.equal("", body)
  end)
  return it("agrees with the engine's implementation on the corpus", function()
    local engine = require("gabc_engine")
    local lfs = require("lfs")
    local check
    check = function(label, source)
      local expected_header, expected_body = engine.split_header(source)
      local header, body = u.split_header(source)
      assert.are.equal(expected_header, header, label)
      return assert.are.equal(expected_body, body, label)
    end
    local _list_0 = {
      "vendor/gabc/test/corpus",
      "examples"
    }
    for _index_0 = 1, #_list_0 do
      local directory = _list_0[_index_0]
      for entry in lfs.dir(directory) do
        if entry:match("%.gabc$") then
          local path = directory .. "/" .. entry
          local handle = assert(io.open(path, "rb"))
          local source = handle:read("*a")
          handle:close()
          check(path, source)
        end
      end
    end
    local _list_1 = {
      "",
      "abc",
      "%%",
      "%%\n",
      "\n%%\n",
      "a;\r\n%%\r\nb",
      "x\n  %%%\r\n y"
    }
    for _index_0 = 1, #_list_1 do
      local source = _list_1[_index_0]
      check(string.format("%q", source), source)
    end
  end)
end)
describe("gabc_util.normalize_options", function()
  it("returns the same table when there is no alias", function()
    local options = {
      width = "10pt"
    }
    return assert.are.equal(options, u.normalize_options(options))
  end)
  it("maps a dashed engine name to the flat package name", function()
    assert.are.same({
      initial = 3
    }, u.normalize_options({
      ["initial-style"] = 3
    }))
    assert.are.same({
      initialimage = "x.png"
    }, u.normalize_options({
      ["initial-image"] = "x.png"
    }))
    return assert.are.same({
      initialprint = "x.pdf"
    }, u.normalize_options({
      ["initial-print"] = "x.pdf"
    }))
  end)
  it("keeps a canonical value over its alias and drops the alias", function()
    return assert.are.same({
      initial = 2
    }, u.normalize_options({
      ["initial-style"] = 3,
      initial = 2
    }))
  end)
  it("normalizes several aliases and plain keys together", function()
    local normalized = u.normalize_options({
      ["initial-style"] = 3,
      ["initial-x-offset"] = -1,
      ["initial-y-offset"] = 2,
      width = "10pt"
    })
    return assert.are.same({
      initial = 3,
      initialxoffset = -1,
      initialyoffset = 2,
      width = "10pt"
    }, normalized)
  end)
  return it("ignores an alias whose value is nil", function()
    local options = {
      ["initial-style"] = nil,
      width = "1"
    }
    return assert.are.equal(options, u.normalize_options(options))
  end)
end)
describe("gabc_util.force_initial", function()
  it("leaves the source alone for nil, empty or auto", function()
    assert.are.equal("src", u.force_initial("src", nil, error))
    local _list_0 = {
      "",
      "auto"
    }
    for _index_0 = 1, #_list_0 do
      local value = _list_0[_index_0]
      assert.are.equal("src", u.force_initial("src", value, error))
    end
  end)
  it("forces none/false/0 to initial-style: 0", function()
    local _list_0 = {
      "none",
      "false",
      "0",
      0
    }
    for _index_0 = 1, #_list_0 do
      local value = _list_0[_index_0]
      assert.are.equal("initial-style: 0;\n%%\nsrc", u.force_initial("src", value, error))
    end
  end)
  it("parses a number, floors it and prepends the header", function()
    assert.are.equal("initial-style: 3;\n%%\nsrc", u.force_initial("src", 3, error))
    assert.are.equal("initial-style: 2;\n%%\nsrc", u.force_initial("src", "2", error))
    return assert.are.equal("initial-style: 2;\n%%\nsrc", u.force_initial("src", 2.9, error))
  end)
  it("inserts before an existing header", function()
    return assert.are.equal("initial-style: 2;\nname: x;\n%%\n\nbody", u.force_initial("name: x;\n%%\nbody", 2, error))
  end)
  return it("reports an invalid value", function()
    local err = fails(function()
      return u.force_initial("src", "abc", error)
    end)
    assert.is_truthy(err:find("invalid initial value 'abc'", 1, true))
    err = fails(function()
      return u.force_initial("src", -1, error)
    end)
    return assert.is_truthy(err:find("invalid initial value '-1'", 1, true))
  end)
end)
describe("gabc_util.dimensions_key", function()
  it("is empty for nil or an empty table", function()
    assert.are.equal("", u.dimensions_key(nil))
    return assert.are.equal("", u.dimensions_key({ }))
  end)
  return it("sorts the names and stringifies the values", function()
    assert.are.equal("a=1,b=2", u.dimensions_key({
      b = 2,
      a = 1
    }))
    assert.are.equal("a=x,z=true", u.dimensions_key({
      z = true,
      a = "x"
    }))
    return assert.are.equal("only=5", u.dimensions_key({
      only = 5
    }))
  end)
end)
describe("gabc_util.shell_quote", function()
  it("wraps in single quotes", function()
    assert.are.equal("'abc'", u.shell_quote("abc"))
    assert.are.equal("'a b'", u.shell_quote("a b"))
    return assert.are.equal("''", u.shell_quote(""))
  end)
  return it("escapes an embedded single quote and stringifies numbers", function()
    assert.are.equal("'a'\\''b'", u.shell_quote("a'b"))
    return assert.are.equal("'42'", u.shell_quote(42))
  end)
end)
describe("gabc_util.u32", function()
  it("reads a big-endian unsigned 32-bit integer", function()
    assert.are.equal(1, u.u32("\0\0\0\1", 1))
    assert.are.equal(256, u.u32("\0\0\1\0", 1))
    return assert.are.equal(4294967295, u.u32("\255\255\255\255", 1))
  end)
  return it("returns nil when the four bytes are not there", function()
    assert.is_nil(u.u32("\0\0\0", 1))
    return assert.is_nil(u.u32("", 1))
  end)
end)
describe("gabc_util.png_chunks", function()
  it("rejects a non-PNG", function()
    local chunks, err = u.png_chunks("hello")
    assert.is_nil(chunks)
    return assert.are.equal("not a PNG", err)
  end)
  it("collects chunks by type, in order", function()
    local data = png(chunk("IHDR", "abcdefghijklm"), chunk("IDAT", "x"), chunk("IDAT", "y"), chunk("IEND", ""))
    local chunks = u.png_chunks(data)
    assert.are.equal("abcdefghijklm", chunks.IHDR[1])
    assert.are.same({
      "x",
      "y"
    }, chunks.IDAT)
    return assert.are.same({
      ""
    }, chunks.IEND)
  end)
  return it("stops at IEND and ignores a truncated trailing chunk", function()
    local data = png(chunk("IEND", ""), chunk("IDAT", "late")) .. "\0\0"
    local chunks = u.png_chunks(data)
    assert.is_nil(chunks.IDAT)
    return assert.is_truthy(chunks.IEND)
  end)
end)
describe("gabc_util.png_size", function()
  it("reads the IHDR dimensions", function()
    local data = png(chunk("IHDR", ihdr(7, 5)), chunk("IEND", ""))
    return assert.are.same({
      width = 7,
      height = 5
    }, u.png_size(data))
  end)
  return it("rejects a non-PNG, a missing header and an empty image", function()
    local size, err = u.png_size("hello")
    assert.is_nil(size)
    assert.are.equal("not a PNG", err)
    size, err = u.png_size(png(chunk("IEND", "")))
    assert.is_nil(size)
    assert.are.equal("missing PNG header", err)
    size, err = u.png_size(png(chunk("IHDR", ihdr(0, 5))))
    assert.is_nil(size)
    return assert.are.equal("empty PNG", err)
  end)
end)
describe("gabc_util.paeth", function()
  return it("picks a, b or c by the smallest distance", function()
    assert.are.equal(1, u.paeth(1, 2, 3))
    assert.are.equal(15, u.paeth(10, 20, 15))
    assert.are.equal(20, u.paeth(10, 20, 0))
    return assert.are.equal(0, u.paeth(0, 0, 0))
  end)
end)
describe("gabc_util.unfilter_png", function()
  it("keeps filter 0 and undoes Sub (1)", function()
    assert.are.same({
      {
        1,
        2,
        3
      }
    }, u.unfilter_png("\0" .. string.char(1, 2, 3), 1, 3, 1))
    return assert.are.same({
      {
        10,
        30,
        60
      }
    }, u.unfilter_png("\1" .. string.char(10, 20, 30), 1, 3, 1))
  end)
  it("undoes Up (2)", function()
    local raw = "\0" .. string.char(5, 6) .. "\2" .. string.char(1, 2)
    return assert.are.same({
      {
        5,
        6
      },
      {
        6,
        8
      }
    }, u.unfilter_png(raw, 2, 2, 1))
  end)
  it("undoes Average (3)", function()
    local raw = "\0" .. string.char(10, 10) .. "\3" .. string.char(5, 5)
    return assert.are.same({
      {
        10,
        10
      },
      {
        10,
        15
      }
    }, u.unfilter_png(raw, 2, 2, 1))
  end)
  it("undoes Paeth (4)", function()
    local raw = "\0" .. string.char(10, 20) .. "\4" .. string.char(5, 5)
    return assert.are.same({
      {
        10,
        20
      },
      {
        15,
        25
      }
    }, u.unfilter_png(raw, 2, 2, 1))
  end)
  return it("rejects an unknown filter or truncated data", function()
    local rows, err = u.unfilter_png("\5\0", 1, 1, 1)
    assert.is_nil(rows)
    assert.are.equal("unknown PNG filter 5", err)
    rows, err = u.unfilter_png("", 1, 1, 1)
    assert.is_nil(rows)
    assert.are.equal("truncated PNG data", err)
    rows, err = u.unfilter_png("\0", 1, 1, 1)
    assert.is_nil(rows)
    return assert.are.equal("truncated PNG data", err)
  end)
end)
describe("gabc_util.png_sample", function()
  it("reads 8-bit samples and pads missing ones with 0", function()
    local row = {
      10,
      20,
      30
    }
    assert.are.equal(10, u.png_sample(row, 0, 8))
    assert.are.equal(30, u.png_sample(row, 2, 8))
    return assert.are.equal(0, u.png_sample(row, 5, 8))
  end)
  it("reads the high byte of 16-bit samples", function()
    local row = {
      0x12,
      0x34,
      0x56,
      0x78
    }
    assert.are.equal(0x12, u.png_sample(row, 0, 16))
    return assert.are.equal(0x56, u.png_sample(row, 1, 16))
  end)
  return it("unpacks sub-byte samples from their bit position", function()
    local row = {
      0xD8
    }
    assert.are.equal(3, u.png_sample(row, 0, 2))
    assert.are.equal(1, u.png_sample(row, 1, 2))
    assert.are.equal(2, u.png_sample(row, 2, 2))
    assert.are.equal(0, u.png_sample(row, 3, 2))
    assert.are.equal(10, u.png_sample({
      0xAB
    }, 0, 4))
    assert.are.equal(11, u.png_sample({
      0xAB
    }, 1, 4))
    assert.are.equal(1, u.png_sample({
      0xA0
    }, 0, 1))
    assert.are.equal(0, u.png_sample({
      0xA0
    }, 1, 1))
    return assert.are.equal(1, u.png_sample({
      0xA0
    }, 2, 1))
  end)
end)
describe("gabc_util.scaled_sample", function()
  it("keeps 8- and 16-bit values as-is", function()
    assert.are.equal(42, u.scaled_sample({
      42
    }, 0, 8))
    return assert.are.equal(0x12, u.scaled_sample({
      0x12,
      0x34
    }, 0, 16))
  end)
  return it("scales sub-byte values to 0-255", function()
    assert.are.equal(170, u.scaled_sample({
      0xAB
    }, 0, 4))
    assert.are.equal(255, u.scaled_sample({
      0xC0
    }, 0, 2))
    assert.are.equal(0, u.scaled_sample({
      0
    }, 0, 1))
    return assert.are.equal(255, u.scaled_sample({
      0x80
    }, 0, 1))
  end)
end)
describe("gabc_util.luminance", function()
  return it("uses the 299/587/114 weights, rounded", function()
    assert.are.equal(255, u.luminance(255, 255, 255))
    assert.are.equal(0, u.luminance(0, 0, 0))
    assert.are.equal(76, u.luminance(255, 0, 0))
    assert.are.equal(150, u.luminance(0, 255, 0))
    assert.are.equal(29, u.luminance(0, 0, 255))
    return assert.are.equal(2, u.luminance(1, 2, 3))
  end)
end)
describe("gabc_util.sliding_filter", function()
  local full = {
    {
      true,
      true,
      true
    },
    {
      true,
      true,
      true
    },
    {
      true,
      true,
      true
    }
  }
  local center = {
    {
      false,
      false,
      false
    },
    {
      false,
      true,
      false
    },
    {
      false,
      false,
      false
    }
  }
  it("erodes a full block (zero border enters the sliding window)", function()
    local expected = {
      {
        true,
        true,
        false
      },
      {
        true,
        true,
        false
      },
      {
        false,
        false,
        false
      }
    }
    return assert.are.same(expected, u.sliding_filter(full, 3, 3, 1, false))
  end)
  it("is the identity for radius 0", function()
    local rows = {
      {
        true,
        false
      },
      {
        false,
        true
      }
    }
    assert.are.same(rows, u.sliding_filter(rows, 2, 2, 0, false))
    return assert.are.same(rows, u.sliding_filter(rows, 2, 2, 0, true))
  end)
  return it("dilates a centre pixel over the whole block", function()
    return assert.are.same(full, u.sliding_filter(center, 3, 3, 1, true))
  end)
end)
describe("gabc_util.open_mask", function()
  it("is the identity for a radius rounding to 0", function()
    local rows = {
      {
        true,
        false
      },
      {
        false,
        true
      }
    }
    assert.are.equal(rows, u.open_mask(rows, 2, 2, 0))
    return assert.are.equal(rows, u.open_mask(rows, 2, 2, 0.4))
  end)
  return it("keeps a thick block and removes an isolated pixel", function()
    local full = {
      {
        true,
        true,
        true
      },
      {
        true,
        true,
        true
      },
      {
        true,
        true,
        true
      }
    }
    assert.are.same(full, u.open_mask(full, 3, 3, 1))
    local center = {
      {
        false,
        false,
        false
      },
      {
        false,
        true,
        false
      },
      {
        false,
        false,
        false
      }
    }
    local empty = {
      {
        false,
        false,
        false
      },
      {
        false,
        false,
        false
      },
      {
        false,
        false,
        false
      }
    }
    return assert.are.same(empty, u.open_mask(center, 3, 3, 1))
  end)
end)
describe("gabc_util.base64", function()
  return it("encodes the RFC 4648 vectors", function()
    assert.are.equal("", u.base64(""))
    assert.are.equal("Zg==", u.base64("f"))
    assert.are.equal("Zm8=", u.base64("fo"))
    assert.are.equal("Zm9v", u.base64("foo"))
    assert.are.equal("Zm9vYg==", u.base64("foob"))
    assert.are.equal("Zm9vYmE=", u.base64("fooba"))
    return assert.are.equal("Zm9vYmFy", u.base64("foobar"))
  end)
end)
local reference_base64_decode
reference_base64_decode = function(text)
  local alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
  local values = { }
  for index = 1, #alphabet do
    values[alphabet:sub(index, index)] = index - 1
  end
  local data = tostring(text or ""):gsub("%s", "")
  data = data:gsub("=+$", "")
  local out = { }
  local buffer, bits = 0, 0
  for index = 1, #data do
    local value = values[data:sub(index, index)]
    if not (value) then
      return nil, "invalid base64 character"
    end
    buffer = buffer * 64 + value
    bits = bits + 6
    if bits >= 8 then
      bits = bits - 8
      out[#out + 1] = string.char(math.floor(buffer / 2 ^ bits) % 256)
      buffer = buffer % 2 ^ bits
    end
  end
  if bits >= 6 then
    return nil, "truncated base64"
  end
  if bits > 0 and buffer ~= 0 then
    return nil, "non-zero base64 padding"
  end
  return table.concat(out)
end
describe("gabc_util.base64_decode", function()
  it("decodes the RFC 4648 vectors, padding or not", function()
    assert.are.equal("", u.base64_decode(""))
    assert.are.equal("f", u.base64_decode("Zg=="))
    assert.are.equal("fo", u.base64_decode("Zm8="))
    assert.are.equal("foo", u.base64_decode("Zm9v"))
    assert.are.equal("foob", u.base64_decode("Zm9vYg=="))
    assert.are.equal("fooba", u.base64_decode("Zm9vYmE="))
    assert.are.equal("foobar", u.base64_decode("Zm9vYmFy"))
    return assert.are.equal("foobar", u.base64_decode("Zm9v YmFy\n"))
  end)
  it("round-trips every byte value", function()
    local data = { }
    for byte = 0, 255 do
      data[#data + 1] = string.char(byte)
    end
    data = table.concat(data)
    return assert.are.equal(data, u.base64_decode(u.base64(data)))
  end)
  it("reports a bad character, a truncated group and bad padding", function()
    local value, err = u.base64_decode("Zm9v!")
    assert.is_nil(value)
    assert.are.equal("invalid base64 character", err)
    value, err = u.base64_decode("Zm9vY")
    assert.is_nil(value)
    assert.are.equal("truncated base64", err)
    value, err = u.base64_decode("Zh==")
    assert.is_nil(value)
    return assert.are.equal("non-zero base64 padding", err)
  end)
  it("matches the former decoder for lengths 0 to 10, padding or not, with whitespace", function()
    for length = 0, 10 do
      for seed = 0, 2 do
        local data = ""
        for i = 1, length do
          data = data .. string.char((i * 37 + seed * 61 + length * 17) % 256)
        end
        local encoded = u.base64(data)
        local candidates = {
          encoded,
          encoded:gsub("=+$", ""),
          " \n" .. encoded:sub(1, 2) .. " \t" .. encoded:sub(3) .. "\n"
        }
        for _index_0 = 1, #candidates do
          local candidate = candidates[_index_0]
          local got, got_err = u.base64_decode(candidate)
          local want, want_err = reference_base64_decode(candidate)
          assert.are.equal(want, got)
          assert.are.equal(want_err, got_err)
          assert.are.equal(data, got)
        end
      end
    end
    local large = { }
    for i = 1, 10000 do
      large[#large + 1] = string.char((i * 31) % 256)
    end
    large = table.concat(large)
    assert.are.equal(large, u.base64_decode(u.base64(large)))
    return assert.are.equal(reference_base64_decode(u.base64(large)), u.base64_decode(u.base64(large)))
  end)
  return it("matches the former decoder on every error case", function()
    local cases = {
      "!",
      "Zm9v!",
      "Zm9vY",
      "Z",
      "Zh",
      "Zh==",
      "Zm9",
      "Zm9=",
      "Zm9vYQ",
      "Zm9vYR==",
      "Zm9=YQ==",
      "=Zm9v",
      "Zg==Zg==",
      "====",
      "Zg===",
      "Z===",
      "Zm9v====",
      "Zm*v",
      "Zm9v\n!",
      "Zg = =!",
      "====!",
      "A",
      "AB",
      "AC",
      "AD",
      "AAA",
      "AAB",
      "AAC",
      "AAD",
      "Zm9vYQ==",
      "Zm9vYR"
    }
    for _index_0 = 1, #cases do
      local candidate = cases[_index_0]
      local got, got_err = u.base64_decode(candidate)
      local want, want_err = reference_base64_decode(candidate)
      assert.are.equal(want, got, candidate)
      assert.are.equal(want_err, got_err, candidate)
    end
  end)
end)
describe("gabc_util.pad_svg_right", function()
  it("widens the width and the viewBox on the right", function()
    local svg = '<svg width="100" height="50" viewBox="0 0 100 50"></svg>'
    return assert.are.equal('<svg width="110" height="50" viewBox="0 0 110 50"></svg>', u.pad_svg_right(svg, 10))
  end)
  it("keeps the original minx/miny strings and adds the margin to the width", function()
    local svg = '<svg width="100" height="40" viewBox="-5 -2 100.5 40"></svg>'
    return assert.are.equal('<svg width="112" height="40" viewBox="-5 -2 112.5 40"></svg>', u.pad_svg_right(svg, 12))
  end)
  it("returns the SVG unchanged when it cannot parse it", function()
    assert.are.equal("hello", u.pad_svg_right("hello", 10))
    assert.are.equal('<svg width="100"></svg>', u.pad_svg_right('<svg width="100"></svg>', 10))
    return assert.are.equal('<svg viewBox="0 0 10 10"></svg>', u.pad_svg_right('<svg viewBox="0 0 10 10"></svg>', 10))
  end)
  return it("keeps the rest of the document", function()
    return assert.are.equal('<svg width="12" viewBox="0 0 12 5"><g/></svg>', u.pad_svg_right('<svg width="10" viewBox="0 0 10 5"><g/></svg>', 2))
  end)
end)
describe("gabc_util.pad_svg_left", function()
  it("widens on the left, shifting minx by the margin", function()
    local svg = '<svg width="100" height="40" viewBox="0 0 100 40"></svg>'
    assert.are.equal('<svg width="110" height="40" viewBox="-10 0 110 40"></svg>', u.pad_svg_left(svg, 10))
    svg = '<svg width="100" viewBox="-5 2 50 20"></svg>'
    return assert.are.equal('<svg width="103" viewBox="-8 2 53 20"></svg>', u.pad_svg_left(svg, 3))
  end)
  it("does nothing for a missing or non-positive margin", function()
    local svg = '<svg width="100" viewBox="0 0 100 40"></svg>'
    assert.are.equal(svg, u.pad_svg_left(svg, nil))
    assert.are.equal(svg, u.pad_svg_left(svg, 0))
    return assert.are.equal(svg, u.pad_svg_left(svg, -2))
  end)
  return it("returns the SVG unchanged when it cannot parse it", function()
    assert.are.equal("hello", u.pad_svg_left("hello", 10))
    return assert.are.equal('<svg width="100"></svg>', u.pad_svg_left('<svg width="100"></svg>', 10))
  end)
end)
describe("gabc_util.extract_dropcap_image", function()
  it("does nothing without geometry or without an image", function()
    local svg = '<svg><g class="chantLine"></g></svg>'
    local cleaned, image = u.extract_dropcap_image(svg, nil)
    assert.are.equal(svg, cleaned)
    assert.is_nil(image)
    cleaned, image = u.extract_dropcap_image(svg, {
      x = 1,
      y = 2,
      width = 3,
      height = 4
    })
    assert.are.equal(svg, cleaned)
    return assert.is_nil(image)
  end)
  it("removes the image and shifts its geometry by the chantLine translate", function()
    local svg = '<g class="chantLine" transform="translate(20,30)">' .. '<image x="1" y="2" class="dropCapImage" xlink:href="data:x"></image>' .. '<g></g></g>'
    local cleaned, image = u.extract_dropcap_image(svg, {
      x = 5,
      y = 6,
      width = 10,
      height = 12
    })
    assert.are.equal('<g class="chantLine" transform="translate(20,30)"><g></g></g>', cleaned)
    return assert.are.same({
      x = 25,
      y = 36,
      width = 10,
      height = 12
    }, image)
  end)
  return it("handles a self-closing image and a signed translate", function()
    local svg = '<image class="dropCapImage" xlink:href="x"/><g class="chantLine"></g>'
    local cleaned, image = u.extract_dropcap_image(svg, {
      x = 1,
      y = 2,
      width = 3,
      height = 4
    })
    assert.are.equal('<g class="chantLine"></g>', cleaned)
    assert.are.same({
      x = 1,
      y = 2,
      width = 3,
      height = 4
    }, image)
    svg = '<g class="chantLine" transform="translate(-5.5, 10)">' .. '<image class="dropCapImage"></image></g>'
    local _
    _, image = u.extract_dropcap_image(svg, {
      x = 1,
      y = 2,
      width = 3,
      height = 4
    })
    return assert.are.same({
      x = -4.5,
      y = 12,
      width = 3,
      height = 4
    }, image)
  end)
end)
describe("gabc_util.rewrite_special_chars", function()
  it("recomposes ℣/℟ in the given family, keeping the rubric colour and period", function()
    local svg = '<text><tspan class="rubric" style="font-family: \'Exsurge Characters\';fill: #d00;" >V.</tspan>' .. '<tspan style="font-family: \'Exsurge Characters\';fill: #d00;" >r.</tspan></text>'
    return assert.are.equal('<text><tspan class="rubric" style="font-family: \'FreeSerif\';fill: #d00;" >℣.</tspan>' .. '<tspan style="font-family: \'FreeSerif\';fill: #d00;" >℟.</tspan></text>', u.rewrite_special_chars(svg, "FreeSerif"))
  end)
  it("leaves other families and spans alone", function()
    local svg = '<text font-family="FreeSerif">A</text>'
    return assert.are.equal(svg, u.rewrite_special_chars(svg, "FreeSerif"))
  end)
  it("keeps the Exsurge family for a sign it does not map", function()
    local svg = '<tspan style="font-family: \'Exsurge Characters\';fill: #d00;" >a.</tspan>'
    return assert.are.equal(svg, u.rewrite_special_chars(svg, "FreeSerif"))
  end)
  return it("does nothing without a family", function()
    local svg = '<tspan style="font-family: \'Exsurge Characters\';fill: #d00;" >V.</tspan>'
    return assert.are.equal(svg, u.rewrite_special_chars(svg, nil))
  end)
end)
describe("gabc_util.choose_special_family", function()
  local faces = {
    ["/fonts/signs.otf"] = true
  }
  local face_of = {
    Text = "/fonts/text.otf",
    Fallback = "/fonts/signs.otf"
  }
  local lookup
  lookup = function(name)
    return face_of[name]
  end
  it("keeps the text family when its own face has the signs", function()
    return assert.are.equal("Text", u.choose_special_family("Text", {
      "Fallback"
    }, {
      ["/fonts/text.otf"] = true
    }, lookup))
  end)
  it("takes the first candidate whose face has the signs", function()
    return assert.are.equal("Fallback", u.choose_special_family("Text", {
      "Other",
      "Fallback"
    }, faces, lookup))
  end)
  it("skips a candidate with no resolved face", function()
    return assert.are.equal("Fallback", u.choose_special_family("Text", {
      "Missing",
      "Fallback"
    }, faces, lookup))
  end)
  return it("keeps the text family when no candidate has the signs", function()
    return assert.are.equal("Text", u.choose_special_family("Text", {
      "Other"
    }, { }, lookup))
  end)
end)
describe("gabc_util.decode_png_mask", function()
  it("rejects a non-PNG and a missing or short header", function()
    local mask, err = u.decode_png_mask("hello")
    assert.is_nil(mask)
    assert.are.equal("not a PNG", err)
    mask, err = u.decode_png_mask(u.PNG_SIGNATURE)
    assert.is_nil(mask)
    assert.are.equal("missing PNG header", err)
    mask, err = u.decode_png_mask(png(chunk("IHDR", "short")))
    assert.is_nil(mask)
    return assert.are.equal("missing PNG header", err)
  end)
  it("rejects an empty image", function()
    local mask, err = u.decode_png_mask(png(chunk("IHDR", ihdr(0, 1))))
    assert.is_nil(mask)
    assert.are.equal("empty PNG", err)
    mask, err = u.decode_png_mask(png(chunk("IHDR", ihdr(1, 0))))
    assert.is_nil(mask)
    return assert.are.equal("empty PNG", err)
  end)
  it("rejects unsupported compression, filter and interlace", function()
    local mask, err = u.decode_png_mask(png(chunk("IHDR", ihdr(1, 1, 8, 0, 1))))
    assert.is_nil(mask)
    assert.are.equal("unsupported PNG compression", err)
    mask, err = u.decode_png_mask(png(chunk("IHDR", ihdr(1, 1, 8, 0, 0, 1))))
    assert.is_nil(mask)
    assert.are.equal("unsupported PNG compression", err)
    mask, err = u.decode_png_mask(png(chunk("IHDR", ihdr(1, 1, 8, 0, 0, 0, 1))))
    assert.is_nil(mask)
    return assert.are.equal("interlaced PNG unsupported", err)
  end)
  it("rejects an unsupported colour type and bit depth", function()
    local mask, err = u.decode_png_mask(png(chunk("IHDR", ihdr(1, 1, 8, 1))))
    assert.is_nil(mask)
    assert.are.equal("unsupported PNG colour type 1", err)
    mask, err = u.decode_png_mask(png(chunk("IHDR", ihdr(1, 1, 4, 2))))
    assert.is_nil(mask)
    return assert.are.equal("unsupported PNG bit depth 4", err)
  end)
  return it("rejects a header without image data", function()
    local mask, err = u.decode_png_mask(png(chunk("IHDR", ihdr(1, 1))))
    assert.is_nil(mask)
    return assert.are.equal("missing PNG image data", err)
  end)
end)
local install_zlib
install_zlib = function()
  package.loaded.zlib = nil
  package.preload.zlib = function()
    return {
      inflate = function()
        return function(data, mode)
          return data, true
        end
      end
    }
  end
end
local remove_zlib
remove_zlib = function()
  package.preload.zlib = nil
  package.loaded.zlib = nil
end
local filter_rows
filter_rows = function(rows, bpp, filter)
  local previous = { }
  local out = { }
  for y, row in ipairs(rows) do
    local bytes = {
      filter
    }
    for i, value in ipairs(row) do
      local left = i > bpp and row[i - bpp] or 0
      local up = previous[i] or 0
      local upleft = i > bpp and previous[i - bpp] or 0
      local predictor = 0
      if filter == 1 then
        predictor = left
      elseif filter == 2 then
        predictor = up
      elseif filter == 3 then
        predictor = math.floor((left + up) / 2)
      elseif filter == 4 then
        predictor = u.paeth(left, up, upleft)
      end
      bytes[#bytes + 1] = (value - predictor) % 256
    end
    out[#out + 1] = string.char(unpack(bytes))
    previous = row
  end
  return table.concat(out)
end
local png_mask
png_mask = function(width, height, color, rows, filter, mask_options)
  local bpp
  if color == 6 then
    bpp = 4
  elseif color == 4 then
    bpp = 2
  elseif color == 2 then
    bpp = 3
  else
    bpp = 1
  end
  local data = png(chunk("IHDR", ihdr(width, height, 8, color)), chunk("IDAT", filter_rows(rows, bpp, filter)), chunk("IEND", ""))
  return u.decode_png_mask(data, mask_options)
end
describe("gabc_util.decode_png_mask (nominal)", function()
  before_each(install_zlib)
  after_each(remove_zlib)
  it("decodes 8-bit grey through every filter", function()
    local grey = {
      {
        0,
        128,
        255
      },
      {
        10,
        200,
        100
      }
    }
    local expected = {
      {
        true,
        false,
        false
      },
      {
        true,
        false,
        true
      }
    }
    for filter = 0, 4 do
      local mask, err = png_mask(3, 2, 0, grey, filter)
      assert.is_nil(err)
      assert.are.equal(3, mask.width)
      assert.are.equal(2, mask.height)
      assert.are.same(expected, mask.rows)
    end
  end)
  it("decodes 8-bit RGB through every filter", function()
    local rgb = {
      {
        0,
        0,
        0,
        255,
        255,
        255,
        255,
        0,
        0
      },
      {
        0,
        255,
        0,
        0,
        0,
        255,
        128,
        128,
        128
      }
    }
    local expected = {
      {
        true,
        false,
        true
      },
      {
        false,
        true,
        false
      }
    }
    for filter = 0, 4 do
      local mask, err = png_mask(3, 2, 2, rgb, filter)
      assert.is_nil(err)
      assert.are.same(expected, mask.rows)
    end
  end)
  it("applies the threshold and the morphological opening", function()
    local grey = {
      {
        255,
        255,
        255
      },
      {
        255,
        0,
        255
      },
      {
        255,
        255,
        255
      }
    }
    assert.are.same({
      {
        false,
        false,
        false
      },
      {
        false,
        true,
        false
      },
      {
        false,
        false,
        false
      }
    }, (png_mask(3, 3, 0, grey, 0)).rows)
    local opened = png_mask(3, 3, 0, grey, 0, {
      threshold = 128,
      opening = 0.34
    })
    return assert.are.same({
      {
        false,
        false,
        false
      },
      {
        false,
        false,
        false
      },
      {
        false,
        false,
        false
      }
    }, opened.rows)
  end)
  it("unfilter_png keeps bpp 3 and 4 through every filter", function()
    local rows3 = {
      {
        10,
        20,
        30,
        40,
        50,
        60
      },
      {
        255,
        0,
        128,
        7,
        99,
        3
      }
    }
    local rows4 = {
      {
        10,
        20,
        30,
        40,
        50,
        60,
        70,
        80
      },
      {
        255,
        0,
        128,
        7,
        99,
        3,
        200,
        42
      }
    }
    for filter = 0, 4 do
      assert.are.same(rows3, u.unfilter_png(filter_rows(rows3, 3, filter), 2, 6, 3))
      assert.are.same(rows4, u.unfilter_png(filter_rows(rows4, 4, filter), 2, 8, 4))
    end
  end)
  it("streams 8-bit alpha without opening into sparse rows, keeping the old bands", function()
    local alphas = {
      {
        0,
        0,
        0,
        0
      },
      {
        255,
        255,
        255,
        255
      },
      {
        255,
        0,
        200,
        10
      },
      {
        0,
        0,
        0,
        127
      },
      {
        10,
        20,
        30,
        255
      }
    }
    local old_mask = dropcap.mask_from_coverage(alphas, 4, 5, 128)
    local sparse = {
      { },
      {
        [4] = true
      },
      {
        [3] = true
      },
      { },
      {
        [4] = true
      }
    }
    local _list_0 = {
      6,
      4
    }
    for _index_0 = 1, #_list_0 do
      local color = _list_0[_index_0]
      local rows = { }
      for _, line in ipairs(alphas) do
        local bytes = { }
        for _, alpha in ipairs(line) do
          if color == 6 then
            bytes[#bytes + 1] = 10
            bytes[#bytes + 1] = 20
            bytes[#bytes + 1] = 30
            bytes[#bytes + 1] = alpha
          else
            bytes[#bytes + 1] = 128
            bytes[#bytes + 1] = alpha
          end
        end
        rows[#rows + 1] = bytes
      end
      for filter = 0, 4 do
        local mask, err = png_mask(4, 5, color, rows, filter)
        assert.is_nil(err)
        assert.are.same(sparse, mask.rows)
        assert.are.same({
          0,
          4,
          3,
          0,
          4
        }, mask.rightmosts)
        for lines = 1, 4 do
          local expected_bands = dropcap.band_rightmosts(old_mask, lines)
          assert.are.same(expected_bands, dropcap.band_rightmosts(mask, lines))
        end
      end
    end
  end)
  it("decodes palette, alpha and 16-bit variants", function()
    local data = png(chunk("IHDR", ihdr(2, 1, 8, 3)), chunk("PLTE", string.char(0, 0, 0, 255, 255, 255)), chunk("tRNS", string.char(255, 0)), chunk("IDAT", "\0" .. string.char(0, 1)), chunk("IEND", ""))
    local mask, err = u.decode_png_mask(data)
    assert.is_nil(err)
    assert.are.same({
      {
        true,
        false
      }
    }, mask.rows)
    data = png(chunk("IHDR", ihdr(2, 1, 8, 6)), chunk("IDAT", "\0" .. string.char(255, 0, 0, 255, 0, 255, 0, 10)), chunk("IEND", ""))
    mask, err = u.decode_png_mask(data)
    assert.is_nil(err)
    assert.are.same({
      {
        [1] = true
      }
    }, mask.rows)
    data = png(chunk("IHDR", ihdr(2, 1, 8, 4)), chunk("IDAT", "\0" .. string.char(0, 255, 200, 10)), chunk("IEND", ""))
    mask, err = u.decode_png_mask(data)
    assert.is_nil(err)
    assert.are.same({
      {
        [1] = true
      }
    }, mask.rows)
    data = png(chunk("IHDR", ihdr(2, 1, 16, 0)), chunk("IDAT", "\0" .. string.char(10, 0, 200, 0)), chunk("IEND", ""))
    mask, err = u.decode_png_mask(data)
    assert.is_nil(err)
    return assert.are.same({
      {
        true,
        false
      }
    }, mask.rows)
  end)
  it("falls back to white for a palette index out of range", function()
    local data = png(chunk("IHDR", ihdr(2, 1, 8, 3)), chunk("PLTE", string.char(255, 0, 0)), chunk("IDAT", "\0" .. string.char(0, 1)), chunk("IEND", ""))
    local mask, err = u.decode_png_mask(data)
    assert.is_nil(err)
    return assert.are.same({
      {
        true,
        false
      }
    }, mask.rows)
  end)
  it("reports corrupt or truncated image data", function()
    package.preload.zlib = function()
      return {
        inflate = function()
          return function(data, mode)
            return nil, false
          end
        end
      }
    end
    local mask, err = u.decode_png_mask(png(chunk("IHDR", ihdr(1, 1)), chunk("IDAT", "x")))
    assert.is_nil(mask)
    assert.are.equal("corrupt PNG image data", err)
    install_zlib()
    local data = png(chunk("IHDR", ihdr(2, 2)), chunk("IDAT", "\0" .. string.char(1, 2)))
    mask, err = u.decode_png_mask(data)
    assert.is_nil(mask)
    return assert.are.equal("truncated PNG data", err)
  end)
  return it("reports a missing zlib", function()
    package.preload.zlib = nil
    package.loaded.zlib = nil
    local mask, err = u.decode_png_mask(png(chunk("IHDR", ihdr(1, 1)), chunk("IDAT", "x")))
    assert.is_nil(mask)
    return assert.is_truthy(err:find("zlib unavailable", 1, true))
  end)
end)
describe("gabc_util.ending_words", function()
  it("returns nothing for an empty or nil SVG", function()
    assert.are.same({ }, u.ending_words(nil))
    return assert.are.same({ }, u.ending_words(""))
  end)
  it("marks a trailing hyphen as a continuing word", function()
    local svg = '<g class="chantLine"><text class="lyric">Ky-</text>' .. '<text class="lyric">ri-</text></g>' .. '<g class="chantLine"><text class="lyric">e</text></g>'
    return assert.are.same({
      false,
      true
    }, u.ending_words(svg))
  end)
  it("reads the last real lyric, ignoring rubric directives", function()
    local svg = '<g class="chantLine"><text class="lyric">a</text>' .. '<text class="directive lyric">*</text></g>'
    return assert.are.same({
      true
    }, u.ending_words(svg))
  end)
  it("strips nested tspan tags", function()
    local svg = '<g class="chantLine"><text class="lyric"><tspan>pec</tspan>-</text></g>'
    return assert.are.same({
      false
    }, u.ending_words(svg))
  end)
  it("counts a system without lyric text as a word end", function()
    local svg = '<g class="chantLine"></g><g class="chantLine">' .. '<text class="lyric">a</text></g>'
    return assert.are.same({
      true,
      true
    }, u.ending_words(svg))
  end)
  return it("ignores text before the first group", function()
    local svg = '<text class="lyric">x-</text><g class="chantLine">' .. '<text class="lyric">y</text></g>'
    return assert.are.same({
      true
    }, u.ending_words(svg))
  end)
end)
describe("gabc_util.dropcap_extent", function()
  it("is nil without a drawn drop cap", function()
    assert.is_nil(u.dropcap_extent("<svg></svg>", nil))
    return assert.is_nil(u.dropcap_extent("<svg></svg>", {
      y = 10,
      height = 0
    }))
  end)
  it("shifts the local geometry by the first chant line translate", function()
    local svg = '<svg><g class="chantLine" transform="translate(4,20)">' .. '<image class="dropCapImage"/></g></svg>'
    local extent = u.dropcap_extent(svg, {
      x = 5,
      y = -30,
      width = 40,
      height = 100
    })
    return assert.are.same({
      top = -10,
      bottom = 90
    }, extent)
  end)
  return it("defaults a missing translate to zero", function()
    local extent = u.dropcap_extent('<svg></svg>', {
      y = 3,
      height = 7
    })
    return assert.are.same({
      top = 3,
      bottom = 10
    }, extent)
  end)
end)
return describe("gabc_util.dropcap_systemes", function()
  local bounds = {
    {
      0,
      100
    },
    {
      100,
      250
    },
    {
      250,
      400
    },
    {
      400,
      500
    }
  }
  it("is 1 without bounds", function()
    assert.are.equal(1, u.dropcap_systemes(nil, {
      top = 0,
      bottom = 300
    }, 3))
    return assert.are.equal(1, u.dropcap_systemes({ }, {
      top = 0,
      bottom = 300
    }, 3))
  end)
  it("counts the systems the extent reaches", function()
    assert.are.equal(1, u.dropcap_systemes(bounds, {
      top = 0,
      bottom = 100
    }, 1))
    assert.are.equal(1, u.dropcap_systemes(bounds, {
      top = 0,
      bottom = 99
    }, 1))
    assert.are.equal(2, u.dropcap_systemes(bounds, {
      top = 0,
      bottom = 101
    }, 1))
    assert.are.equal(3, u.dropcap_systemes(bounds, {
      top = 20,
      bottom = 260
    }, 1))
    return assert.are.equal(4, u.dropcap_systemes(bounds, {
      top = 0,
      bottom = 480
    }, 1))
  end)
  it("never exceeds the bounds", function()
    return assert.are.equal(4, u.dropcap_systemes(bounds, {
      top = 0,
      bottom = 900
    }, 1))
  end)
  return it("falls back to the declared lines without an extent", function()
    assert.are.equal(1, u.dropcap_systemes(bounds, nil, nil))
    assert.are.equal(1, u.dropcap_systemes(bounds, nil, 0))
    assert.are.equal(3, u.dropcap_systemes(bounds, nil, 2.2))
    return assert.are.equal(4, u.dropcap_systemes(bounds, nil, 9))
  end)
end)
