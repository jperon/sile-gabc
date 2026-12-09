local bit = require("bit")
local rol
rol = function(x, n)
  return bit.bor(bit.lshift(x, n), bit.rshift(x, 32 - n))
end
local K = {
  0x5A827999,
  0x6ED9EBA1,
  0x8F1BBCDC,
  0xCA62C1D6
}
local sha1
sha1 = function(message)
  local msg = tostring(message or "")
  local len = #msg
  local bitlen = len * 8
  local pad = "\128" .. string.rep("\0", (56 - (len + 1) % 64) % 64) .. string.rep("\0", 4) .. string.char(math.floor(bitlen / 0x1000000) % 256, math.floor(bitlen / 0x10000) % 256, math.floor(bitlen / 0x100) % 256, bitlen % 256)
  local padded = msg .. pad
  local h = {
    0x67452301,
    0xEFCDAB89,
    0x98BADCFE,
    0x10325476,
    0xC3D2E1F0
  }
  local w = { }
  local pos = 1
  while pos <= #padded do
    for i = 1, 16 do
      w[i] = padded:byte(pos + (i - 1) * 4) * 0x1000000 + padded:byte(pos + (i - 1) * 4 + 1) * 0x10000 + padded:byte(pos + (i - 1) * 4 + 2) * 0x100 + padded:byte(pos + (i - 1) * 4 + 3)
    end
    for i = 17, 80 do
      w[i] = rol(bit.bxor(w[i - 3], w[i - 8], w[i - 14], w[i - 16]), 1)
    end
    local a, b, c, d, e = h[1], h[2], h[3], h[4], h[5]
    for i = 1, 80 do
      local f = nil
      local k = K[1]
      if i <= 20 then
        f = bit.bor(bit.band(b, c), bit.band(bit.bnot(b), d))
      elseif i <= 40 then
        f = bit.bxor(b, c, d)
        k = K[2]
      elseif i <= 60 then
        f = bit.bor(bit.band(b, c), bit.band(b, d), bit.band(c, d))
        k = K[3]
      else
        f = bit.bxor(b, c, d)
        k = K[4]
      end
      local temp = bit.band(rol(a, 5) + f + e + k + w[i], 0xFFFFFFFF)
      e = d
      d = c
      c = rol(b, 30)
      b = a
      a = temp
    end
    h[1] = bit.band(h[1] + a, 0xFFFFFFFF)
    h[2] = bit.band(h[2] + b, 0xFFFFFFFF)
    h[3] = bit.band(h[3] + c, 0xFFFFFFFF)
    h[4] = bit.band(h[4] + d, 0xFFFFFFFF)
    h[5] = bit.band(h[5] + e, 0xFFFFFFFF)
    pos = pos + 64
  end
  return bit.tohex(h[1], 8) .. bit.tohex(h[2], 8) .. bit.tohex(h[3], 8) .. bit.tohex(h[4], 8) .. bit.tohex(h[5], 8)
end
return sha1
