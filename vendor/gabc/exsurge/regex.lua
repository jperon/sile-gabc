local js = require("exsurge.js")
local R = { }
local latin_fold = {
  0xC0,
  0xE0,
  0xC1,
  0xE1,
  0xC2,
  0xE2,
  0xC3,
  0xE3,
  0xC4,
  0xE4,
  0xC5,
  0xE5,
  0xC6,
  0xE6,
  0xC7,
  0xE7,
  0xC8,
  0xE8,
  0xC9,
  0xE9,
  0xCA,
  0xEA,
  0xCB,
  0xEB,
  0xCC,
  0xEC,
  0xCD,
  0xED,
  0xCE,
  0xEE,
  0xCF,
  0xEF,
  0xD0,
  0xF0,
  0xD1,
  0xF1,
  0xD2,
  0xF2,
  0xD3,
  0xF3,
  0xD4,
  0xF4,
  0xD5,
  0xF5,
  0xD6,
  0xF6,
  0xD8,
  0xF8,
  0xD9,
  0xF9,
  0xDA,
  0xFA,
  0xDB,
  0xFB,
  0xDC,
  0xFC,
  0xDD,
  0xFD,
  0xDE,
  0xFE,
  0x178,
  0xFF,
  0x152,
  0x153,
  0x160,
  0x161,
  0x17D,
  0x17E,
  0x130,
  0x131,
  0x14A,
  0x14B,
  0x1E80,
  0x1E81,
  0x1E82,
  0x1E83,
  0x1EA0,
  0x1EA1
}
local latin_lower_map = { }
local latin_upper_map = { }
local i = 1
while i <= #latin_fold do
  local a = latin_fold[i]
  local b = latin_fold[i + 1]
  latin_lower_map[a] = b
  latin_upper_map[b] = a
  i = i + 2
end
local lower_char
lower_char = function(c)
  if c >= 0x41 and c <= 0x5A then
    return c + 32
  end
  return latin_lower_map[c] or c
end
local upper_char
upper_char = function(c)
  if c >= 0x61 and c <= 0x7A then
    return c - 32
  end
  return latin_upper_map[c] or c
end
local same_char
same_char = function(a, b, icase)
  if a == b then
    return true
  end
  if not (icase) then
    return false
  end
  return lower_char(a) == lower_char(b)
end
local hexval
hexval = function(c)
  if c >= 0x30 and c <= 0x39 then
    return c - 0x30
  elseif c >= 0x41 and c <= 0x46 then
    return c - 0x41 + 10
  elseif c >= 0x61 and c <= 0x66 then
    return c - 0x61 + 10
  else
    return nil
  end
end
local is_word_cp
is_word_cp = function(c)
  return (c >= 0x30 and c <= 0x39) or (c >= 0x41 and c <= 0x5A) or (c >= 0x61 and c <= 0x7A) or c == 0x5F
end
local is_digit_cp
is_digit_cp = function(c)
  return c >= 0x30 and c <= 0x39
end
local space_ranges = {
  {
    0x09,
    0x0D
  },
  {
    0x20,
    0x20
  },
  {
    0xA0,
    0xA0
  },
  {
    0x1680,
    0x1680
  },
  {
    0x2000,
    0x200A
  },
  {
    0x2028,
    0x2029
  },
  {
    0x202F,
    0x202F
  },
  {
    0x205F,
    0x205F
  },
  {
    0x3000,
    0x3000
  },
  {
    0xFEFF,
    0xFEFF
  }
}
local in_ranges
in_ranges = function(ranges, c)
  for _index_0 = 1, #ranges do
    local r = ranges[_index_0]
    if c >= r[1] and c <= r[2] then
      return true
    end
  end
  return false
end
local shorthand_match
shorthand_match = function(sh, c)
  local name = sh.name
  local inv = sh.inv
  local ok = false
  if name == "d" then
    ok = is_digit_cp(c)
  elseif name == "w" then
    ok = is_word_cp(c)
  elseif name == "s" then
    ok = in_ranges(space_ranges, c)
  end
  if inv then
    return not ok
  else
    return ok
  end
end
local class_match
class_match = function(nd, c, icase)
  local test
  test = function(x)
    if in_ranges(nd.ranges, x) then
      return true
    end
    local _list_0 = nd.shorthands
    for _index_0 = 1, #_list_0 do
      local sh = _list_0[_index_0]
      if shorthand_match(sh, x) then
        return true
      end
    end
    return false
  end
  local ok = test(c)
  if not ok and icase then
    ok = test(lower_char(c)) or test(upper_char(c))
  end
  if nd.neg then
    return not ok
  else
    return ok
  end
end
local P = { }
P.peek = function(ps)
  return ps.u[ps.i]
end
P.peek_at = function(ps, k)
  return ps.u[ps.i + k]
end
P.parse = function(source, flags)
  local u = js.to_u16(source)
  local ngroups = P.count_groups(u)
  local ps = {
    u = u,
    i = 1,
    n = #u,
    ngroups = ngroups,
    capindex = 0
  }
  local ast = P.parse_alt(ps)
  return {
    ast = ast,
    ngroups = ngroups,
    ignorecase = flags and flags:find("i", 1, true) ~= nil
  }
end
P.count_groups = function(u)
  local n = 0
  i = 1
  local inclass = false
  while i <= #u do
    local _continue_0 = false
    repeat
      local c = u[i]
      if c == 0x5C then
        i = i + 2
        _continue_0 = true
        break
      end
      if inclass then
        if c == 0x5D then
          inclass = false
        end
        i = i + 1
        _continue_0 = true
        break
      end
      if c == 0x5B then
        inclass = true
      elseif c == 0x28 then
        local nxt = u[i + 1]
        local captured = not (nxt == 0x3F and (u[i + 2] == 0x3A or u[i + 2] == 0x3D or u[i + 2] == 0x21))
        if captured then
          n = n + 1
        end
      end
      i = i + 1
      _continue_0 = true
    until true
    if not _continue_0 then
      break
    end
  end
  return n
end
P.parse_alt = function(ps)
  local items = {
    P.parse_seq(ps)
  }
  while P.peek(ps) == 0x7C do
    ps.i = ps.i + 1
    items[#items + 1] = P.parse_seq(ps)
  end
  if #items == 1 then
    return items[1]
  else
    return {
      t = "alt",
      items = items
    }
  end
end
P.parse_seq = function(ps)
  local items = { }
  while ps.i <= ps.n do
    local c = P.peek(ps)
    if c == 0x7C or c == 0x29 then
      break
    end
    items[#items + 1] = P.parse_quant(ps, P.parse_atom(ps))
  end
  return {
    t = "seq",
    items = items
  }
end
P.parse_atom = function(ps)
  local c = P.peek(ps)
  if c == 0x28 then
    local nxt = P.peek_at(ps, 1)
    if nxt == 0x3F then
      local nxt2 = P.peek_at(ps, 2)
      if nxt2 == 0x3A then
        ps.i = ps.i + 3
        local node = P.parse_alt(ps)
        if P.peek(ps) == 0x29 then
          ps.i = ps.i + 1
        end
        return {
          t = "group",
          n = 0,
          node = node
        }
      end
      if nxt2 == 0x3D or nxt2 == 0x21 then
        ps.i = ps.i + 3
        local node = P.parse_alt(ps)
        if P.peek(ps) == 0x29 then
          ps.i = ps.i + 1
        end
        return {
          t = "look",
          neg = nxt2 == 0x21,
          node = node
        }
      end
      error("unsupported group syntax")
    end
    ps.capindex = ps.capindex + 1
    local idx = ps.capindex
    ps.i = ps.i + 1
    local node = P.parse_alt(ps)
    if P.peek(ps) == 0x29 then
      ps.i = ps.i + 1
    end
    return {
      t = "group",
      n = idx,
      node = node
    }
  end
  if c == 0x5B then
    return P.parse_class(ps)
  end
  if c == 0x2E then
    ps.i = ps.i + 1
    return {
      t = "any"
    }
  end
  if c == 0x5E then
    ps.i = ps.i + 1
    return {
      t = "bol"
    }
  end
  if c == 0x24 then
    ps.i = ps.i + 1
    return {
      t = "eol"
    }
  end
  if c == 0x5C then
    return P.parse_escape(ps, false)
  end
  ps.i = ps.i + 1
  return {
    t = "lit",
    c = c
  }
end
P.collect_groups = function(node)
  local out = { }
  if node.t == "group" and node.n > 0 then
    out[#out + 1] = node.n
  end
  if node.items then
    local _list_0 = node.items
    for _index_0 = 1, #_list_0 do
      local item = _list_0[_index_0]
      local _list_1 = P.collect_groups(item)
      for _index_1 = 1, #_list_1 do
        local g = _list_1[_index_1]
        out[#out + 1] = g
      end
    end
  end
  if node.node then
    local _list_0 = P.collect_groups(node.node)
    for _index_0 = 1, #_list_0 do
      local g = _list_0[_index_0]
      out[#out + 1] = g
    end
  end
  return out
end
P.parse_quant = function(ps, node)
  local c = P.peek(ps)
  local min, max = nil, nil
  if c == 0x2A then
    min, max = 0, math.huge
    ps.i = ps.i + 1
  elseif c == 0x2B then
    min, max = 1, math.huge
    ps.i = ps.i + 1
  elseif c == 0x3F then
    min, max = 0, 1
    ps.i = ps.i + 1
  elseif c == 0x7B then
    local save = ps.i
    local j = ps.i + 1
    local lo = ""
    while j <= ps.n and ps.u[j] >= 0x30 and ps.u[j] <= 0x39 do
      lo = lo .. string.char(ps.u[j])
      j = j + 1
    end
    if #lo > 0 then
      if ps.u[j] == 0x7D then
        min = tonumber(lo)
        max = min
        ps.i = j + 1
      elseif ps.u[j] == 0x2C then
        j = j + 1
        local hi = ""
        while j <= ps.n and ps.u[j] >= 0x30 and ps.u[j] <= 0x39 do
          hi = hi .. string.char(ps.u[j])
          j = j + 1
        end
        if ps.u[j] == 0x7D then
          min = tonumber(lo)
          if #hi > 0 then
            max = tonumber(hi)
          else
            max = math.huge
          end
          ps.i = j + 1
        end
      end
    end
    if not (min) then
      ps.i = save
      return node
    end
  end
  if not (min) then
    return node
  end
  local greedy = true
  if P.peek(ps) == 0x3F then
    greedy = false
    ps.i = ps.i + 1
  end
  return {
    t = "rep",
    node = node,
    min = min,
    max = max,
    greedy = greedy,
    groups = P.collect_groups(node)
  }
end
P.parse_escape = function(ps, inclass)
  local c = P.peek_at(ps, 1)
  if c == nil then
    ps.i = ps.i + 1
    return {
      t = "lit",
      c = 0x5C
    }
  end
  if c == 0x64 or c == 0x44 or c == 0x77 or c == 0x57 or c == 0x73 or c == 0x53 then
    ps.i = ps.i + 2
    local name = string.char(c):lower()
    local inv = c >= 0x41 and c <= 0x5A
    if inclass then
      return {
        kind = "short",
        name = name,
        inv = inv
      }
    end
    return {
      t = "class",
      ranges = { },
      shorthands = {
        {
          name = name,
          inv = inv
        }
      },
      neg = false
    }
  end
  if c >= 0x31 and c <= 0x39 then
    local j = ps.i + 1
    local digits = ""
    while j <= ps.n and ps.u[j] >= 0x30 and ps.u[j] <= 0x39 do
      digits = digits .. string.char(ps.u[j])
      j = j + 1
    end
    local num = tonumber(digits)
    if not inclass and num <= ps.ngroups then
      ps.i = j
      return {
        t = "backref",
        n = num
      }
    end
  end
  if c == 0x78 then
    local h1 = hexval(P.peek_at(ps, 2))
    local h2 = hexval(P.peek_at(ps, 3))
    if h1 and h2 then
      ps.i = ps.i + 4
      return {
        t = "lit",
        c = h1 * 16 + h2
      }
    end
  end
  if c == 0x75 then
    local v = 0
    local ok = true
    for k = 2, 5 do
      local h = hexval(P.peek_at(ps, k))
      if not h then
        ok = false
        break
      end
      v = v * 16 + h
    end
    if ok then
      ps.i = ps.i + 6
      return {
        t = "lit",
        c = v
      }
    end
  end
  if c == 0x63 then
    local x = P.peek_at(ps, 2)
    if x then
      ps.i = ps.i + 3
      return {
        t = "lit",
        c = x % 32
      }
    end
  end
  if c == 0x62 and not inclass then
    ps.i = ps.i + 2
    return {
      t = "wordb",
      neg = false
    }
  end
  if c == 0x42 and not inclass then
    ps.i = ps.i + 2
    return {
      t = "wordb",
      neg = true
    }
  end
  local ch = string.char(c)
  ps.i = ps.i + 2
  local cp = c
  if ch == "n" then
    cp = 10
  elseif ch == "r" then
    cp = 13
  elseif ch == "t" then
    cp = 9
  elseif ch == "f" then
    cp = 12
  elseif ch == "v" then
    cp = 11
  elseif ch == "0" then
    cp = 0
  elseif ch == "b" then
    cp = 8
  end
  return {
    t = "lit",
    c = cp
  }
end
P.parse_class = function(ps)
  ps.i = ps.i + 1
  local neg = false
  if P.peek(ps) == 0x5E then
    neg = true
    ps.i = ps.i + 1
  end
  local ranges = { }
  local shorthands = { }
  local first = true
  while ps.i <= ps.n do
    local _continue_0 = false
    repeat
      local c = P.peek(ps)
      if c == 0x5D and not first then
        ps.i = ps.i + 1
        break
      end
      first = false
      local lo = nil
      if c == 0x5C then
        local atom = P.parse_escape(ps, true)
        if atom.kind == "short" then
          shorthands[#shorthands + 1] = {
            name = atom.name,
            inv = atom.inv
          }
          _continue_0 = true
          break
        end
        lo = atom.c
      else
        ps.i = ps.i + 1
        lo = c
      end
      if P.peek(ps) == 0x2D and P.peek_at(ps, 1) ~= 0x5D and P.peek_at(ps, 1) ~= nil then
        ps.i = ps.i + 1
        local hi = P.peek(ps)
        if hi == 0x5C then
          local atom2 = P.parse_escape(ps, true)
          hi = atom2.c or hi
        else
          ps.i = ps.i + 1
        end
        ranges[#ranges + 1] = {
          lo,
          hi
        }
      else
        ranges[#ranges + 1] = {
          lo,
          lo
        }
      end
      _continue_0 = true
    until true
    if not _continue_0 then
      break
    end
  end
  return {
    t = "class",
    ranges = ranges,
    shorthands = shorthands,
    neg = neg
  }
end
local M = { }
M.new = function(re, units)
  return {
    re = re,
    u = units,
    n = #units
  }
end
M.copy_caps = function(caps)
  local out = { }
  for k, v in pairs(caps) do
    out[k] = v
  end
  return out
end
M.clear_groups = function(caps, groups)
  local out = caps
  for _index_0 = 1, #groups do
    local g = groups[_index_0]
    if not (out[g] == nil) then
      if out == caps then
        out = M.copy_caps(out)
      end
      out[g] = nil
    end
  end
  return out
end
M.match_node = function(m, nd, pos, caps, k)
  local t = nd.t
  if t == "lit" then
    if pos < m.n and same_char(m.u[pos + 1], nd.c, m.re.ignorecase) then
      return k(pos + 1, caps)
    end
    return false
  end
  if t == "any" then
    if pos < m.n then
      local c = m.u[pos + 1]
      if c == 10 or c == 13 or c == 0x2028 or c == 0x2029 then
        return false
      end
      return k(pos + 1, caps)
    end
    return false
  end
  if t == "class" then
    if pos < m.n and class_match(nd, m.u[pos + 1], m.re.ignorecase) then
      return k(pos + 1, caps)
    end
    return false
  end
  if t == "seq" then
    return M.match_seq(m, nd.items, 1, pos, caps, k)
  end
  if t == "alt" then
    local _list_0 = nd.items
    for _index_0 = 1, #_list_0 do
      local item = _list_0[_index_0]
      if M.match_node(m, item, pos, M.copy_caps(caps), k) then
        return true
      end
    end
    return false
  end
  if t == "group" then
    if nd.n == 0 then
      return M.match_node(m, nd.node, pos, caps, k)
    end
    return M.match_node(m, nd.node, pos, caps, function(p2, c2)
      local cc = M.copy_caps(c2)
      cc[nd.n] = {
        pos,
        p2
      }
      return k(p2, cc)
    end)
  end
  if t == "look" then
    local saved = nil
    local ok = M.match_node(m, nd.node, pos, M.copy_caps(caps), function(p2, c2)
      saved = c2
      return true
    end)
    if nd.neg then
      return (not ok) and k(pos, caps) or false
    end
    return ok and k(pos, saved) or false
  end
  if t == "backref" then
    local cap = caps[nd.n]
    if not cap then
      return k(pos, caps)
    end
    local len = cap[2] - cap[1]
    if pos + len > m.n then
      return false
    end
    for j = 0, len - 1 do
      if not (same_char(m.u[pos + 1 + j], m.u[cap[1] + 1 + j], m.re.ignorecase)) then
        return false
      end
    end
    return k(pos + len, caps)
  end
  if t == "bol" then
    return pos == 0 and k(pos, caps) or false
  end
  if t == "eol" then
    return pos == m.n and k(pos, caps) or false
  end
  if t == "wordb" then
    local before = pos > 0 and is_word_cp(m.u[pos]) or false
    local after = pos < m.n and is_word_cp(m.u[pos + 1]) or false
    local b = before ~= after
    if nd.neg then
      b = not b
    end
    return b and k(pos, caps) or false
  end
  if t == "rep" then
    return M.match_rep(m, nd, pos, caps, k)
  end
  return error("bad node " .. tostring(t))
end
M.match_seq = function(m, items, idx, pos, caps, k)
  if idx > #items then
    return k(pos, caps)
  end
  return M.match_node(m, items[idx], pos, caps, function(p2, c2)
    return M.match_seq(m, items, idx + 1, p2, c2, k)
  end)
end
M.match_rep = function(m, nd, pos, caps, k)
  local min, max = nd.min, nd.max
  local rec = nil
  rec = function(p, count, cps)
    local bodyCaps = M.clear_groups(cps, nd.groups)
    if nd.greedy then
      if count < max then
        if M.match_node(m, nd.node, p, bodyCaps, function(p2, c2)
          if p2 == p and count >= min then
            return false
          end
          return rec(p2, count + 1, c2)
        end) then
          return true
        end
      end
      if count >= min then
        return k(p, cps)
      end
      return false
    else
      if count >= min then
        if k(p, cps) then
          return k(p, cps)
        end
      end
      if count < max then
        return M.match_node(m, nd.node, p, bodyCaps, function(p2, c2)
          if p2 == p and count >= min then
            return false
          end
          return rec(p2, count + 1, c2)
        end)
      end
      return false
    end
  end
  return rec(pos, 0, caps)
end
R.compile = function(source, flags)
  local out = P.parse(source, flags)
  out.source = source
  out.flags = flags or ""
  out.global = flags ~= nil and flags:find("g", 1, true) ~= nil
  return out
end
R.build = function(re, units, startpos, endpos, caps)
  local m = {
    index = startpos,
    input = units,
    endpos = endpos,
    ngroups = re.ngroups
  }
  local full = { }
  for i = startpos + 1, endpos do
    full[#full + 1] = units[i]
  end
  m.text = js.from_u16(full)
  m[0] = m.text
  for gi = 1, re.ngroups do
    local cap = caps[gi]
    if cap then
      local part = { }
      for i = cap[1] + 1, cap[2] do
        part[#part + 1] = units[i]
      end
      m[gi] = js.from_u16(part)
      m["start" .. gi] = cap[1]
      m["end" .. gi] = cap[2]
    else
      m[gi] = nil
    end
  end
  return m
end
R.exec_at = function(re, s, start)
  local units = js.to_u16(s)
  return R.exec_units(re, units, start)
end
R.exec_units = function(re, units, start)
  local m = M.new(re, units)
  if start == nil or start < 0 then
    start = 0
  end
  for p = start, m.n do
    local endpos, caps = nil, nil
    local ok = M.match_node(m, re.ast, p, { }, function(e, c)
      endpos, caps = e, c
      return true
    end)
    if ok then
      return R.build(re, units, p, endpos, caps)
    end
  end
  return nil
end
R.match = function(re, s)
  if re.global then
    local out = { }
    local last = 0
    while true do
      local m = R.exec_at(re, s, last)
      if not (m) then
        break
      end
      out[#out + 1] = m.text
      if m.endpos == m.index then
        last = m.index + 1
        if last > #js.to_u16(s) then
          break
        end
      else
        last = m.endpos
      end
    end
    return out
  end
  return R.exec_at(re, s, 0)
end
R.test = function(re, s)
  return R.exec_at(re, s, 0) ~= nil
end
R.exec_all = function(re, s)
  local out = { }
  local last = 0
  local units = js.to_u16(s)
  while true do
    local m = R.exec_units(re, units, last)
    if not (m) then
      break
    end
    out[#out + 1] = m
    if m.endpos == m.index then
      last = m.index + 1
      if last > #units then
        break
      end
    else
      last = m.endpos
    end
  end
  return out
end
R.expand_replacement = function(m, repl)
  local out = { }
  i = 1
  local n = #repl
  while i <= n do
    local _continue_0 = false
    repeat
      local c = repl:sub(i, i)
      if c == "$" and i < n then
        local d = repl:sub(i + 1, i + 1)
        if d == "$" then
          out[#out + 1] = "$"
          i = i + 2
          _continue_0 = true
          break
        end
        if d == "&" then
          out[#out + 1] = m.text
          i = i + 2
          _continue_0 = true
          break
        end
        if d == "`" then
          local u = js.to_u16(m.input)
          local part = { }
          for k = 1, m.index do
            part[#part + 1] = u[k]
          end
          out[#out + 1] = js.from_u16(part)
          i = i + 2
          _continue_0 = true
          break
        end
        if d == "'" then
          local u = m.input
          local part = { }
          for k = m.endpos + 1, #u do
            part[#part + 1] = u[k]
          end
          out[#out + 1] = js.from_u16(part)
          i = i + 2
          _continue_0 = true
          break
        end
        if d >= "1" and d <= "9" then
          local j = i + 1
          local num = ""
          while j <= n and repl:sub(j, j) >= "0" and repl:sub(j, j) <= "9" and #num < 2 do
            num = num .. repl:sub(j, j)
            j = j + 1
          end
          local gi = tonumber(num)
          if m[gi] ~= nil then
            out[#out + 1] = m[gi]
          elseif gi <= m.ngroups then
            out[#out + 1] = ""
          else
            out[#out + 1] = "$" .. num
          end
          i = j
          _continue_0 = true
          break
        end
      end
      out[#out + 1] = c
      i = i + 1
      _continue_0 = true
    until true
    if not _continue_0 then
      break
    end
  end
  return table.concat(out)
end
R.replace = function(re, s, repl)
  local units = js.to_u16(s)
  local parts = { }
  local last = 0
  while true do
    local m = R.exec_units(re, units, last)
    if not (m) then
      break
    end
    local pre = { }
    for k = last + 1, m.index do
      pre[#pre + 1] = units[k]
    end
    parts[#parts + 1] = js.from_u16(pre)
    local val
    if type(repl) == "function" then
      val = repl(m)
    else
      val = R.expand_replacement(m, repl)
    end
    parts[#parts + 1] = val
    last = m.endpos
    if not (re.global) then
      break
    end
    if m.endpos == m.index then
      if last < #units then
        parts[#parts + 1] = js.from_u16({
          units[last + 1]
        })
        last = last + 1
      else
        break
      end
    end
  end
  local tail = { }
  for k = last + 1, #units do
    tail[#tail + 1] = units[k]
  end
  parts[#parts + 1] = js.from_u16(tail)
  return table.concat(parts)
end
R.split = function(re, s, limit)
  local out = { }
  local units = js.to_u16(s)
  local last = 0
  local pos = 0
  while pos <= #units do
    local m = R.exec_units(re, units, pos)
    if not (m) then
      break
    end
    if limit and #out >= limit then
      break
    end
    local piece = { }
    for k = last + 1, m.index do
      piece[#piece + 1] = units[k]
    end
    out[#out + 1] = js.from_u16(piece)
    for gi = 1, re.ngroups do
      out[#out + 1] = m[gi]
    end
    last = m.endpos
    if m.endpos == m.index then
      pos = m.index + 1
    else
      pos = m.endpos
    end
  end
  if not limit or #out < limit then
    local piece = { }
    for k = last + 1, #units do
      piece[#piece + 1] = units[k]
    end
    out[#out + 1] = js.from_u16(piece)
  end
  return out
end
return R
