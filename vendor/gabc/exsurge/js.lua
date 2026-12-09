local numstr
numstr = function(x)
  if x ~= x then
    return "NaN"
  end
  if x == math.huge then
    return "Infinity"
  end
  if x == -math.huge then
    return "-Infinity"
  end
  if x == 0 then
    return "0"
  end
  if x < 0 then
    return "-" .. numstr(-x)
  end
  local mant = ""
  local exp10 = 0
  for p = 1, 17 do
    local s = string.format("%." .. tostring(p) .. "g", x)
    if tonumber(s) == x then
      local epos = s:find("[eE]")
      if epos then
        mant = s:sub(1, epos - 1)
        exp10 = tonumber(s:sub(epos + 1))
      else
        mant = s
        exp10 = 0
      end
      break
    end
  end
  local intpart = ""
  local frac = ""
  local dot = mant:find(".", 1, true)
  if dot then
    intpart = mant:sub(1, dot - 1)
    frac = mant:sub(dot + 1)
  else
    intpart = mant
    frac = ""
  end
  local ds = intpart .. frac
  local lz = 0
  while lz < #ds and ds:sub(lz + 1, lz + 1) == "0" do
    lz = lz + 1
  end
  ds = ds:sub(lz + 1)
  while #ds > 0 and ds:sub(#ds, #ds) == "0" do
    ds = ds:sub(1, #ds - 1)
  end
  if #ds == 0 then
    return "0"
  end
  local n = #intpart - lz + exp10
  local k = #ds
  if k <= n and n <= 21 then
    return ds .. string.rep("0", n - k)
  elseif 0 < n and n <= 21 then
    return ds:sub(1, n) .. "." .. ds:sub(n + 1)
  elseif -6 < n and n <= 0 then
    return "0." .. string.rep("0", -n) .. ds
  else
    local e = n - 1
    local esign = e >= 0 and "+" or "-"
    local mantissa
    if k > 1 then
      mantissa = ds:sub(1, 1) .. "." .. ds:sub(2)
    else
      mantissa = ds
    end
    return mantissa .. "e" .. esign .. tostring(math.abs(e))
  end
end
local exact_decimal
exact_decimal = function(x)
  local m, e = math.frexp(x)
  local mant = m * 2 ^ 53
  local exp = e - 53
  local limbs = {
    mant % 10000000
  }
  local carry = math.floor(mant / 10000000)
  while carry > 0 do
    limbs[#limbs + 1] = carry % 10000000
    carry = math.floor(carry / 10000000)
  end
  local scale = 0
  if exp >= 0 then
    for _ = 1, exp do
      local c = 0
      for i = 1, #limbs do
        local v = limbs[i] * 2 + c
        limbs[i] = v % 10000000
        c = math.floor(v / 10000000)
      end
      if c > 0 then
        limbs[#limbs + 1] = c
      end
    end
  else
    for _ = 1, -exp do
      local c = 0
      for i = 1, #limbs do
        local v = limbs[i] * 5 + c
        limbs[i] = v % 10000000
        c = math.floor(v / 10000000)
      end
      if c > 0 then
        limbs[#limbs + 1] = c
      end
      scale = scale + 1
    end
  end
  local ds = tostring(limbs[#limbs])
  for i = #limbs - 1, 1, -1 do
    local part = tostring(limbs[i])
    ds = ds .. string.rep("0", 7 - #part) .. part
  end
  local lz = 0
  while lz < #ds - 1 and ds:sub(lz + 1, lz + 1) == "0" do
    lz = lz + 1
  end
  return {
    ds:sub(lz + 1),
    scale
  }
end
local tofixed
tofixed = function(x, d)
  if x ~= x then
    return "NaN"
  end
  if x == math.huge or x == -math.huge then
    return numstr(x)
  end
  if math.abs(x) >= 1e21 then
    return numstr(x)
  end
  local neg = x < 0
  if neg then
    x = -x
  end
  local digits = nil
  local out = nil
  local ds, scale
  do
    local _obj_0 = exact_decimal(x)
    ds, scale = _obj_0[1], _obj_0[2]
  end
  local keep = #ds - scale + d
  if keep <= 0 then
    local up = false
    if keep == 0 and #ds > 0 then
      local c = ds:sub(1, 1)
      local rest = ds:sub(2)
      up = c >= "5"
    end
    digits = up and "1" or "0"
  elseif keep >= #ds then
    digits = ds .. string.rep("0", keep - #ds)
  else
    local kept = ds:sub(1, keep)
    local nextc = ds:sub(keep + 1, keep + 1)
    local rest = ds:sub(keep + 2)
    local up = nextc > "5" or (nextc == "5")
    if up then
      local i = #kept
      local carry = 1
      local arr = { }
      for j = 1, #kept do
        arr[j] = kept:sub(j, j)
      end
      while i >= 1 and carry > 0 do
        local v = tonumber(arr[i]) + carry
        if v == 10 then
          arr[i] = "0"
          carry = 1
        else
          arr[i] = tostring(v)
          carry = 0
        end
        i = i - 1
      end
      kept = table.concat(arr)
      if carry > 0 then
        kept = "1" .. kept
        keep = keep + 1
      end
    end
    digits = kept
  end
  if d == 0 then
    out = digits
  elseif #digits <= d then
    out = "0." .. string.rep("0", d - #digits) .. digits
  else
    out = digits:sub(1, #digits - d) .. "." .. digits:sub(#digits - d + 1)
  end
  if neg then
    out = "-" .. out
  end
  return out
end
local jsround
jsround = function(x)
  if x ~= x or x == math.huge or x == -math.huge then
    return x
  end
  local f = math.floor(x)
  if x - f >= 0.5 then
    return f + 1
  else
    return f
  end
end
local jstrunc
jstrunc = function(x)
  if x ~= x or x == math.huge or x == -math.huge then
    return x
  end
  if x < 0 then
    return math.ceil(x)
  else
    return math.floor(x)
  end
end
local jsstring
jsstring = function(v)
  if v == nil then
    return "undefined"
  end
  if v == true then
    return "true"
  end
  if v == false then
    return "false"
  end
  local t = type(v)
  if t == "number" then
    return numstr(v)
  end
  if t == "string" then
    return v
  end
  return "[object Object]"
end
local jsmod
jsmod = function(a, b)
  return a - jstrunc(a / b) * b
end
local parseint
parseint = function(v)
  if type(v) == "number" then
    if v == v then
      return jstrunc(v)
    end
    return nil
  end
  local str = jsstring(v)
  local m = str:match("^%s*([+-]?%d+)")
  if not (m) then
    return nil
  end
  return tonumber(m)
end
local jssign
jssign = function(x)
  if x ~= x then
    return x
  end
  if x > 0 then
    return 1
  elseif x < 0 then
    return -1
  else
    return x
  end
end
local jshypot
jshypot = function(a, b)
  return math.sqrt(a * a + b * b)
end
local jscbrt
jscbrt = function(x)
  if x == 0 or x ~= x or x == math.huge or x == -math.huge then
    return x
  end
  local s
  if x < 0 then
    s = -1
  else
    s = 1
  end
  local a = math.abs(x)
  local y = a ^ (1 / 3)
  for _ = 1, 6 do
    y = (2 * y + a / (y * y)) / 3
  end
  return s * y
end
local jsmin
jsmin = function(...)
  local r = math.huge
  for i = 1, select("#", ...) do
    local v = select(i, ...)
    if v ~= v then
      return 0 / 0
    end
    if v < r then
      r = v
    end
  end
  return r
end
local jsmax
jsmax = function(...)
  local r = -math.huge
  for i = 1, select("#", ...) do
    local v = select(i, ...)
    if v ~= v then
      return 0 / 0
    end
    if v > r then
      r = v
    end
  end
  return r
end
local truthy
truthy = function(x)
  if x == nil or x == false then
    return false
  end
  if type(x) == "number" then
    return x ~= 0 and x == x
  end
  if type(x) == "string" then
    return #x > 0
  end
  return true
end
local jsor
jsor = function(a, b)
  if truthy(a) then
    return a
  else
    return b
  end
end
local to_u16
to_u16 = function(s)
  local units = { }
  local i = 1
  local n = #s
  local b = 0
  local c = 0
  while i <= n do
    b = s:byte(i)
    if b < 0x80 then
      c = b
      i = i + 1
    elseif b < 0xE0 then
      c = (b - 0xC0) * 0x40 + (s:byte(i + 1) - 0x80)
      i = i + 2
    elseif b < 0xF0 then
      c = (b - 0xE0) * 0x1000 + (s:byte(i + 1) - 0x80) * 0x40 + (s:byte(i + 2) - 0x80)
      i = i + 3
    else
      c = (b - 0xF0) * 0x40000 + (s:byte(i + 1) - 0x80) * 0x1000 + (s:byte(i + 2) - 0x80) * 0x40 + (s:byte(i + 3) - 0x80)
      i = i + 4
    end
    if c > 0xFFFF then
      c = c - 0x10000
      units[#units + 1] = 0xD800 + math.floor(c / 0x400)
      units[#units + 1] = 0xDC00 + c % 0x400
    else
      units[#units + 1] = c
    end
  end
  return units
end
local from_u16
from_u16 = function(units)
  local out = { }
  local i = 1
  local n = #units
  while i <= n do
    local c = units[i]
    if c >= 0xD800 and c <= 0xDBFF and i < n and units[i + 1] >= 0xDC00 and units[i + 1] <= 0xDFFF then
      c = 0x10000 + (c - 0xD800) * 0x400 + (units[i + 1] - 0xDC00)
      i = i + 2
    else
      i = i + 1
    end
    if c < 0x80 then
      out[#out + 1] = string.char(c)
    elseif c < 0x800 then
      out[#out + 1] = string.char(0xC0 + math.floor(c / 0x40), 0x80 + c % 0x40)
    elseif c < 0x10000 then
      out[#out + 1] = string.char(0xE0 + math.floor(c / 0x1000), 0x80 + math.floor(c / 0x40) % 0x40, 0x80 + c % 0x40)
    else
      out[#out + 1] = string.char(0xF0 + math.floor(c / 0x40000), 0x80 + math.floor(c / 0x1000) % 0x40, 0x80 + math.floor(c / 0x40) % 0x40, 0x80 + c % 0x40)
    end
  end
  return table.concat(out)
end
local length16
length16 = function(s)
  local n = 0
  local i = 1
  local b = 0
  while i <= #s do
    b = s:byte(i)
    if b < 0x80 then
      n = n + 1
      i = i + 1
    elseif b < 0xE0 then
      n = n + 1
      i = i + 2
    elseif b < 0xF0 then
      n = n + 1
      i = i + 3
    else
      n = n + 2
      i = i + 4
    end
  end
  return n
end
local substring16
substring16 = function(s, a, b)
  local u = to_u16(s)
  local n = #u
  if a < 0 then
    a = 0
  end
  if a > n then
    a = n
  end
  if b == nil then
    b = n
  else
    if b < 0 then
      b = 0
    end
    if b > n then
      b = n
    end
  end
  if a > b then
    a, b = b, a
  end
  local out = { }
  for i = a + 1, b do
    out[#out + 1] = u[i]
  end
  return from_u16(out)
end
local slice16
slice16 = function(s, a, b)
  local u = to_u16(s)
  local n = #u
  if a == nil then
    a = 0
  elseif a < 0 then
    a = math.max(n + a, 0)
  else
    a = math.min(a, n)
  end
  if b == nil then
    b = n
  elseif b < 0 then
    b = math.max(n + b, 0)
  else
    b = math.min(b, n)
  end
  local out = { }
  for i = a + 1, b do
    out[#out + 1] = u[i]
  end
  return from_u16(out)
end
local charat16
charat16 = function(s, i)
  local u = to_u16(s)
  if i < 0 or i >= #u then
    return ""
  end
  return from_u16({
    u[i + 1]
  })
end
local char_code_at16
char_code_at16 = function(s, i)
  local u = to_u16(s)
  if i < 0 or i >= #u then
    return nil
  end
  return u[i + 1]
end
local indexof16
indexof16 = function(s, needle, pos0)
  if pos0 == nil then
    pos0 = 0
  end
  local u = to_u16(s)
  local v = to_u16(needle)
  local n, m = #u, #v
  if m == 0 and pos0 > n then
    return -1
  end
  if m == 0 then
    return math.min(pos0, n)
  end
  local start = math.max(0, pos0)
  local i = start + 1
  while i <= n - m + 1 do
    local ok = true
    for j = 1, m do
      if u[i + j - 1] ~= v[j] then
        ok = false
        break
      end
    end
    if ok then
      return i - 1
    end
    i = i + 1
  end
  return -1
end
local lastindexof16
lastindexof16 = function(s, needle, pos0)
  local u = to_u16(s)
  local v = to_u16(needle)
  local n, m = #u, #v
  local start
  if pos0 == nil then
    start = n
  else
    start = math.min(pos0, n)
  end
  local i = math.min(start, n - m) + 1
  while i >= 1 do
    local ok = true
    for j = 1, m do
      if u[i + j - 1] ~= v[j] then
        ok = false
        break
      end
    end
    if ok then
      return i - 1
    end
    i = i - 1
  end
  return -1
end
local is_space_cp
is_space_cp = function(c)
  return c == 0x09 or c == 0x0A or c == 0x0B or c == 0x0C or c == 0x0D or c == 0x20 or c == 0xA0 or c == 0x1680 or (c >= 0x2000 and c <= 0x200A) or c == 0x2028 or c == 0x2029 or c == 0x202F or c == 0x205F or c == 0x3000 or c == 0xFEFF
end
local trim16
trim16 = function(s)
  local u = to_u16(s)
  local a, b = 1, #u
  while a <= b and is_space_cp(u[a]) do
    a = a + 1
  end
  while b >= a and is_space_cp(u[b]) do
    b = b - 1
  end
  local out = { }
  for i = a, b do
    out[#out + 1] = u[i]
  end
  return from_u16(out)
end
local trimstart16
trimstart16 = function(s)
  local u = to_u16(s)
  local a = 1
  while a <= #u and is_space_cp(u[a]) do
    a = a + 1
  end
  local out = { }
  for i = a, #u do
    out[#out + 1] = u[i]
  end
  return from_u16(out)
end
local trimend16
trimend16 = function(s)
  local u = to_u16(s)
  local b = #u
  while b >= 1 and is_space_cp(u[b]) do
    b = b - 1
  end
  local out = { }
  for i = 1, b do
    out[#out + 1] = u[i]
  end
  return from_u16(out)
end
local lower
lower = function(s)
  return s:gsub("[A-Z]", function(c)
    return c:lower()
  end)
end
local upper
upper = function(s)
  return s:gsub("[a-z]", function(c)
    return c:upper()
  end)
end
local repeat16
repeat16 = function(s, n)
  return string.rep(s, n)
end
local padstart16
padstart16 = function(s, target, pad)
  if pad == nil then
    pad = " "
  end
  local l = length16(s)
  if l >= target then
    return s
  end
  local p
  if #pad > 0 then
    p = pad
  else
    p = " "
  end
  local out = ""
  while length16(out) < target - l do
    out = out .. p
  end
  out = slice16(out, 0, target - l)
  return out .. s
end
local includes16
includes16 = function(s, needle, pos0)
  return indexof16(s, needle, pos0) >= 0
end
local startswith16
startswith16 = function(s, prefix, pos)
  if pos == nil then
    pos = 0
  end
  local u = to_u16(s)
  local v = to_u16(prefix)
  if pos < 0 or pos + #v > #u then
    return false
  end
  for j = 1, #v do
    if u[pos + j] ~= v[j] then
      return false
    end
  end
  return true
end
local endswith16
endswith16 = function(s, suffix, endpos)
  local u = to_u16(s)
  local v = to_u16(suffix)
  local e
  if endpos == nil then
    e = #u
  else
    e = math.min(endpos, #u)
  end
  if e - #v < 0 then
    return false
  end
  for j = 1, #v do
    if u[e - #v + j] ~= v[j] then
      return false
    end
  end
  return true
end
local chars
chars = function(s)
  local out = { }
  local i = 1
  while i <= #s do
    local b = s:byte(i)
    local len
    if b < 0x80 then
      len = 1
    elseif b < 0xE0 then
      len = 2
    elseif b < 0xF0 then
      len = 3
    else
      len = 4
    end
    out[#out + 1] = s:sub(i, i + len - 1)
    i = i + len
  end
  return out
end
local arr_includes
arr_includes = function(arr, v)
  for _index_0 = 1, #arr do
    local x = arr[_index_0]
    if x == v then
      return true
    end
  end
  return false
end
local arr_indexof
arr_indexof = function(arr, v)
  for i = 1, #arr do
    if arr[i] == v then
      return i - 1
    end
  end
  return -1
end
local split16
split16 = function(s, sep)
  if s == "" then
    return { }
  end
  if sep == nil or sep == "" then
    local u = to_u16(s)
    local out = { }
    for i = 1, #u do
      out[i] = from_u16({
        u[i]
      })
    end
    return out
  end
  local out = { }
  local pos = 0
  while true do
    local i = indexof16(s, sep, pos)
    if i < 0 then
      out[#out + 1] = substring16(s, pos)
      break
    end
    out[#out + 1] = substring16(s, pos, i)
    pos = i + length16(sep)
  end
  return out
end
local replace_literal
replace_literal = function(s, oldstr, newstr, all)
  if all == nil then
    all = false
  end
  if oldstr == "" then
    return s
  end
  if not all then
    local i = indexof16(s, oldstr)
    if i < 0 then
      return s
    end
    return substring16(s, 0, i) .. newstr .. substring16(s, i + length16(oldstr))
  end
  local out = { }
  local pos = 0
  while true do
    local i = indexof16(s, oldstr, pos)
    if i < 0 then
      out[#out + 1] = substring16(s, pos)
      break
    end
    out[#out + 1] = substring16(s, pos, i)
    out[#out + 1] = newstr
    pos = i + length16(oldstr)
  end
  return table.concat(out)
end
local parsefloat
parsefloat = function(v)
  if type(v) == "number" then
    return v
  end
  local str = jsstring(v)
  local m = str:match("^%s*([+-]?%d*%.?%d*[eE]?[+-]?%d*)")
  if not (m and m ~= "" and m ~= "+" and m ~= "-" and m ~= ".") then
    return nil
  end
  return tonumber(m)
end
local is_callable
is_callable = function(x)
  if type(x) == "function" then
    return true
  end
  return type(x) == "table" and getmetatable(x) ~= nil and getmetatable(x).__call ~= nil
end
local isa
isa = function(obj, cls)
  if type(obj) ~= "table" then
    return false
  end
  local mt = getmetatable(obj)
  while mt do
    if mt == cls then
      return true
    end
    local meta = getmetatable(mt)
    mt = meta and meta.__index
  end
  return false
end
local copy
copy = function(t)
  local out = { }
  for k, v in pairs(t) do
    out[k] = v
  end
  return out
end
local order_entries
order_entries = function(t)
  return t
end
return {
  numstr = numstr,
  exact_decimal = exact_decimal,
  tofixed = tofixed,
  jsmod = jsmod,
  jsround = jsround,
  jstrunc = jstrunc,
  parseint = parseint,
  parsefloat = parsefloat,
  jssign = jssign,
  jshypot = jshypot,
  jscbrt = jscbrt,
  jsmin = jsmin,
  jsmax = jsmax,
  truthy = truthy,
  jsor = jsor,
  to_u16 = to_u16,
  from_u16 = from_u16,
  length16 = length16,
  substring16 = substring16,
  slice16 = slice16,
  charat16 = charat16,
  char_code_at16 = char_code_at16,
  indexof16 = indexof16,
  lastindexof16 = lastindexof16,
  is_space_cp = is_space_cp,
  trim16 = trim16,
  trimstart16 = trimstart16,
  trimend16 = trimend16,
  lower = lower,
  upper = upper,
  repeat16 = repeat16,
  padstart16 = padstart16,
  includes16 = includes16,
  startswith16 = startswith16,
  endswith16 = endswith16,
  split16 = split16,
  replace_literal = replace_literal,
  isa = isa,
  copy = copy,
  jsstring = jsstring,
  is_callable = is_callable,
  chars = chars,
  arr_includes = arr_includes,
  arr_indexof = arr_indexof
}
