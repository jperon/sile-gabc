local js = require("exsurge.js")
local neumes = {
  vi = true,
  pu = true,
  ta = true,
  gr = true,
  cl = true,
  un = true,
  pv = true,
  pe = true,
  po = true,
  to = true,
  ci = true,
  sc = true,
  pf = true,
  sf = true,
  tr = true,
  st = true,
  ds = true,
  ts = true,
  tg = true,
  bv = true,
  tv = true,
  pr = true,
  pi = true,
  vs = true,
  ["or"] = true,
  sa = true,
  pq = true,
  qi = true,
  ql = true,
  pt = true,
  oc = true,
  ni = true
}
local letterShorthands = { }
local _list_0 = {
  "c",
  "t",
  "s",
  "l",
  "x",
  "+",
  "a",
  "al",
  "am",
  "b",
  "cm",
  "co",
  "cw",
  "d",
  "e",
  "eq",
  "ew",
  "f",
  "fid",
  "fr",
  "g",
  "h",
  "hp",
  "hn",
  "i",
  "im",
  "iv",
  "k",
  "lb",
  "lc",
  "len",
  "lm",
  "lp",
  "lt",
  "m",
  "md",
  "moll",
  "n",
  "nl",
  "nt",
  "p",
  "par",
  "pfec",
  "pm",
  "q",
  "sb",
  "sc",
  "simil",
  "simul",
  "sj",
  "sjc",
  "sjcm",
  "sm",
  "st",
  "sta",
  "su",
  "tb",
  "th",
  "tm",
  "tw",
  "v",
  "ve",
  "vol",
  "eq-",
  "equ",
  "simp",
  "simpl",
  "sp"
}
for _index_0 = 1, #_list_0 do
  local name = _list_0[_index_0]
  letterShorthands[name] = true
end
local tironianShorthands = { }
local _list_1 = {
  "i",
  "do",
  "dr",
  "dx",
  "ps",
  "qm",
  "sb",
  "se",
  "sj",
  "sl",
  "sn",
  "sp",
  "sr",
  "st",
  "us"
}
for _index_0 = 1, #_list_1 do
  local name = _list_1[_index_0]
  tironianShorthands[name] = true
end
local modifierOrder = "MSG-><~"
local pitches = "abcdefghijklmnp"
local punctumShapes = "tuvwxyqnz"
local isDigit
isDigit = function(char)
  return char >= "1" and char <= "9"
end
local parseGlyphDescriptor
parseGlyphDescriptor = function(nabc, i)
  local neume = js.slice16(nabc, i, i + 2)
  if i + 2 > js.length16(nabc) or not neumes[neume] then
    return nil
  end
  i = i + 2
  local found = ""
  while i < js.length16(nabc) and js.includes16(modifierOrder, js.charat16(nabc, i)) do
    found = found .. js.charat16(nabc, i)
    i = i + 1
  end
  local modifiers = { }
  local _list_2 = js.chars(modifierOrder)
  for _index_0 = 1, #_list_2 do
    local modifier = _list_2[_index_0]
    if js.includes16(found, modifier) then
      modifiers[#modifiers + 1] = modifier
    end
  end
  local variant = ""
  if i < js.length16(nabc) and isDigit(js.charat16(nabc, i)) then
    variant = js.charat16(nabc, i)
    i = i + 1
  end
  local height = 5
  if i + 1 < js.length16(nabc) and js.charat16(nabc, i) == "h" then
    height = js.indexof16(pitches, js.charat16(nabc, i + 1))
    if height < 0 then
      return nil
    end
    i = i + 2
  end
  return {
    glyph = {
      neume = neume,
      modifiers = table.concat(modifiers),
      variant = variant,
      height = height
    },
    ["end"] = i
  }
end
local parseNeume
parseNeume = function(nabc, i)
  local index = i
  local glyphs = { }
  local prepunctis = ""
  local subpunctis = ""
  local letters = { }
  while true do
    local parsed = parseGlyphDescriptor(nabc, ((function()
      if #glyphs > 0 then
        return i + 1
      else
        return i
      end
    end)()))
    if not (parsed) then
      return {
        message = ((function()
          if #glyphs > 0 then
            return "no neume after !"
          else
            return "not a neume"
          end
        end)())
      }
    end
    glyphs[#glyphs + 1] = parsed.glyph
    i = parsed["end"]
    if not (i < js.length16(nabc) and js.charat16(nabc, i) == "!") then
      break
    end
  end
  while i + 1 < js.length16(nabc) do
    local prefix = js.slice16(nabc, i, i + 2)
    if prefix == "ls" or prefix == "lt" then
      local j = i + 2
      while j < js.length16(nabc) and not isDigit(js.charat16(nabc, j)) do
        j = j + 1
      end
      local shorthand = js.slice16(nabc, i + 2, j)
      local known
      if prefix == "ls" then
        known = letterShorthands[shorthand]
      else
        known = tironianShorthands[shorthand]
      end
      if j >= js.length16(nabc) or not known then
        return {
          message = "not a significative letter or Tironian note"
        }
      end
      letters[#letters + 1] = {
        name = js.slice16(nabc, i, j),
        position = tonumber(js.charat16(nabc, j))
      }
      i = j + 1
    elseif prefix == "su" or prefix == "pp" then
      local j = i + 2
      if j < js.length16(nabc) and js.includes16(punctumShapes, js.charat16(nabc, j)) then
        j = j + 1
      end
      if j >= js.length16(nabc) or not isDigit(js.charat16(nabc, j)) then
        return {
          message = "no number of puncta"
        }
      end
      local puncta = js.slice16(nabc, i, j + 1)
      if prefix == "su" then
        subpunctis = subpunctis .. puncta
      else
        prepunctis = prepunctis .. puncta
      end
      i = j + 1
    else
      break
    end
  end
  local neume = {
    type = "neume",
    glyphs = glyphs,
    base = "",
    prepunctis = prepunctis,
    subpunctis = subpunctis,
    letters = letters,
    index = index,
    length = i - index
  }
  return {
    neume = neume,
    ["end"] = i
  }
end
local baseName
baseName = function(glyphs)
  local name = ""
  for _index_0 = 1, #glyphs do
    local _continue_0 = false
    repeat
      local glyph = glyphs[_index_0]
      if name ~= "" then
        name = name .. "!"
      end
      name = name .. (glyph.neume .. glyph.modifiers .. glyph.variant)
      local height = glyph.height - glyphs[1].height
      if glyph == glyphs[1] or height == 0 then
        _continue_0 = true
        break
      end
      height = height + 5
      if height < 0 or height > 14 then
        return nil
      end
      name = name .. js.charat16(pitches, height)
      _continue_0 = true
    until true
    if not _continue_0 then
      break
    end
  end
  return name
end
local parseSpaces
parseSpaces = function(nabc, i, items)
  while i < js.length16(nabc) and (js.charat16(nabc, i) == "/" or js.charat16(nabc, i) == "`") do
    local length
    if js.charat16(nabc, i + 1) == js.charat16(nabc, i) then
      length = 2
    else
      length = 1
    end
    items[#items + 1] = {
      type = "space",
      size = ((function()
        if length == 2 then
          return "larger"
        else
          return "interelement"
        end
      end)()),
      direction = ((function()
        if js.charat16(nabc, i) == "/" then
          return 1
        else
          return -1
        end
      end)()),
      index = i,
      length = length
    }
    i = i + length
  end
  return i
end
local parseNabc
parseNabc = function(nabc)
  local items = { }
  local i = parseSpaces(nabc, 0, items)
  while i < js.length16(nabc) do
    local parsed = parseNeume(nabc, i)
    if not (parsed.neume) then
      items[#items + 1] = {
        type = "error",
        message = parsed.message,
        index = i,
        length = js.length16(nabc) - i
      }
      break
    end
    local neume = parsed.neume
    local base = baseName(neume.glyphs)
    if base == nil then
      items[#items + 1] = {
        type = "error",
        message = "the neumes are too far apart",
        index = i,
        length = neume.length
      }
    else
      neume.base = base
      items[#items + 1] = neume
    end
    i = parseSpaces(nabc, parsed["end"], items)
  end
  return items
end
local nabcAliases = {
  ["ci~"] = "cl>",
  ["pe~"] = "ta>",
  ["vs~"] = "ta>",
  ["pf~"] = "po>",
  ["sc~"] = "pe>2",
  ["sa~"] = "pe>2",
  suu1 = "ta-",
  ppu1 = "ta-",
  pfG = "sfM",
  ["cl~"] = "vi>",
  ["pr~"] = "vs>",
  visu2 = "ci",
  ["vi-su2"] = "ci-",
  visu3 = "ci1",
  visu1sux1 = "ci>",
  clSsut1 = "ciG",
  clSsu2 = "ciG1",
  visu1suw1 = "ciM",
  ["vi-su1suw1"] = "ciM-",
  visu1sut1 = "ciS",
  visut2 = "ciS1",
  visu2lsc3 = "cilsc3",
  vipp2 = "sc",
  ["vi-ppt2"] = "sc-",
  vipp3 = "sc1",
  ["vi>pp2"] = "sc>",
  peppt1 = "scG",
  vippt2 = "scS",
  ["ta>ppt1"] = "sc~",
  clpp2 = "sf",
  ["cl-ppt2"] = "sf-",
  ["cl>pp2"] = "sf>",
  toppt1 = "sfG",
  clMpp2 = "sfM1",
  clppt2 = "sfS",
  clpp2lsc2 = "sflsc2",
  ciSppt1 = "vippt1su1sut1",
  cippt1 = "vippt1su2",
  cippt1lsc3 = "vippt1su2lsc3",
  cippu1 = "vippu1su2",
  cippu1lsc3 = "vippu1su2lsc3",
  clppt1 = "toG",
  ["pf!cl~"] = "cl!po>",
  ["pf!cl~ppt1"] = "cl!po>ppt1"
}
local glyphNameCharacters = {
  B = ">",
  N = "-",
  E = "!",
  T = "~"
}
local nabcNameOfGlyph
nabcNameOfGlyph = function(glyphName)
  return glyphName:gsub("[BNET]", function(char)
    return glyphNameCharacters[char]
  end)
end
local nabcNameCharacters = {
  [">"] = "B",
  ["-"] = "N",
  ["!"] = "E",
  ["~"] = "T"
}
local glyphNameOfNabc
glyphNameOfNabc = function(nabcName)
  return nabcName:gsub("[>!~%-]", function(char)
    return nabcNameCharacters[char]
  end)
end
local nabcGlyphName
nabcGlyphName = function(font, name)
  for _ = 1, 4 do
    if font.glyphs[name] ~= nil then
      return name
    end
    if font.name == "grelaon" or not nabcAliases[name] then
      break
    end
    name = nabcAliases[name]
  end
  return nil
end
local neumeOps = nil
local layoutNabc
layoutNabc = function(items, font, options)
  local layout = {
    glyphs = { },
    errors = { },
    width = 0,
    left = 0,
    height = 0,
    depth = 0,
    raised = 0,
    lowered = 0
  }
  local ops = { }
  for _index_0 = 1, #items do
    local item = items[_index_0]
    if item.type == "space" then
      ops[#ops + 1] = {
        kern = item.direction * ((function()
          if item.size == "larger" then
            return options.largerSpace
          else
            return options.interElementSpace
          end
        end)())
      }
    elseif item.type == "error" then
      ops[#ops + 1] = {
        error = true
      }
    else
      local _list_2 = neumeOps(item, font, (options.alignment or "full"), layout)
      for _index_1 = 1, #_list_2 do
        local op = _list_2[_index_1]
        ops[#ops + 1] = op
      end
    end
  end
  local place
  place = function(ops, x, raise)
    for _index_0 = 1, #ops do
      local op = ops[_index_0]
      if op.kern ~= nil then
        x = x + op.kern
      elseif op.error then
        layout.errors[#layout.errors + 1] = x
        x = x + (options.errorWidth or 0)
      elseif op.box then
        x = place(op.box, x, raise + op.raise)
      else
        local width, height, depth = font.glyphs[op.glyph][1], font.glyphs[op.glyph][2], font.glyphs[op.glyph][3]
        local y = raise + op.raise
        layout.glyphs[#layout.glyphs + 1] = {
          name = op.glyph,
          x = x,
          y = y
        }
        layout.left = math.min(layout.left, x)
        layout.height = math.max(layout.height, y + height)
        layout.depth = math.max(layout.depth, depth - y)
        x = x + width
      end
    end
    return x
  end
  layout.width = place(ops, 0, 0)
  return layout
end
neumeOps = function(neume, font, alignment, layout)
  local glyph
  glyph = function(name)
    return font.glyphs[nabcGlyphName(font, name)]
  end
  local found
  found = function(name)
    if nabcGlyphName(font, name) then
      return name
    else
      return nil
    end
  end
  local error = {
    {
      error = true
    }
  }
  local _list_2 = neume.letters
  for _index_0 = 1, #_list_2 do
    local letter = _list_2[_index_0]
    if not (nabcGlyphName(font, letter.name)) then
      return error
    end
  end
  local inside = ""
  local _list_3 = neume.letters
  for _index_0 = 1, #_list_3 do
    local letter = _list_3[_index_0]
    if letter.position == 5 then
      inside = inside .. (letter.name .. letter.position)
    end
  end
  local letters = { }
  local _list_4 = neume.letters
  for _index_0 = 1, #_list_4 do
    local letter = _list_4[_index_0]
    if letter.position == 5 then
      letters[#letters + 1] = ""
    else
      letters[#letters + 1] = letter.name .. letter.position
    end
  end
  local base = neume.base
  local pp = neume.prepunctis
  local su = neume.subpunctis
  local tryGlyph
  tryGlyph = function(parts, ls)
    local name = nil
    if parts == 2 and pp ~= "" and su ~= "" then
      name = found(base .. pp .. su .. inside .. ls)
      if name then
        pp = ""
        su = ""
        return name
      end
    end
    if parts == 1 and su ~= "" then
      name = found(base .. su .. inside .. ls)
      if name then
        su = ""
        return name
      end
    end
    if parts == 1 and pp ~= "" then
      name = found(base .. pp .. inside .. ls)
      if name then
        pp = ""
        return name
      end
    end
    if parts == 0 and su ~= "" and ls ~= "" and found(base .. su .. inside) then
      return nil
    end
    if parts == 0 then
      return found(base .. inside .. ls)
    end
    return nil
  end
  local ppsuParts = ((function()
    if pp ~= "" then
      return 1
    else
      return 0
    end
  end)()) + ((function()
    if su ~= "" then
      return 1
    else
      return 0
    end
  end)())
  local count = #letters
  local position
  position = function(letter)
    return js.slice16(letter, -1)
  end
  local name = nil
  local parts = ppsuParts + math.min(count, 3)
  while parts >= 0 do
    if count == 3 and parts >= 3 and parts <= 3 + ppsuParts then
      local a, b, c = letters[1], letters[2], letters[3]
      name = tryGlyph(parts - 3, a .. b .. c)
      if not name and a ~= "" and b ~= "" and c ~= "" and position(a) ~= position(b) and position(a) ~= position(c) and position(b) ~= position(c) then
        local _list_5 = {
          {
            b,
            a,
            c
          },
          {
            a,
            c,
            b
          },
          {
            b,
            c,
            a
          },
          {
            c,
            a,
            b
          },
          {
            c,
            b,
            a
          }
        }
        for _index_0 = 1, #_list_5 do
          local order = _list_5[_index_0]
          if not (name) then
            name = tryGlyph(parts - 3, table.concat(order))
          end
        end
      end
      if name then
        letters = {
          "",
          "",
          ""
        }
        break
      end
    end
    if count == 2 and parts >= 2 and parts <= 2 + ppsuParts then
      local a, b = letters[1], letters[2]
      name = tryGlyph(parts - 2, a .. b)
      if not name and a ~= "" and b ~= "" and position(a) ~= position(b) then
        name = tryGlyph(parts - 2, b .. a)
      end
      if name then
        letters = {
          "",
          ""
        }
        break
      end
    end
    if count == 1 and parts >= 1 and parts <= 1 + ppsuParts then
      name = tryGlyph(parts - 1, letters[1])
      if name then
        letters = {
          ""
        }
        break
      end
    end
    name = tryGlyph(parts, "")
    if name then
      break
    end
    parts = parts - 1
  end
  if not (name and not (pp ~= "" and not found(pp)) and not (su ~= "" and not found(su))) then
    return error
  end
  local width, height, depth = glyph(name)[1], glyph(name)[2], glyph(name)[3]
  local ops = {
    {
      glyph = nabcGlyphName(font, name),
      raise = 0
    }
  }
  local _list_5 = {
    pp,
    su
  }
  for _index_0 = 1, #_list_5 do
    local _continue_0 = false
    repeat
      local puncta = _list_5[_index_0]
      if puncta == "" then
        _continue_0 = true
        break
      end
      local metrics = glyph(puncta)
      local op = {
        glyph = nabcGlyphName(font, puncta),
        raise = 0
      }
      if puncta == pp then
        table.insert(ops, 1, op)
      else
        ops[#ops + 1] = op
      end
      width = width + metrics[1]
      height = math.max(height, metrics[2])
      depth = math.max(depth, metrics[3])
      _continue_0 = true
    until true
    if not _continue_0 then
      break
    end
  end
  local box = {
    width = width,
    height = height,
    depth = depth
  }
  local raise = 0
  if neume.glyphs[1].height ~= 5 then
    local clivis = glyph("cl")
    raise = ((neume.glyphs[1].height - 5) * ((function()
      if clivis then
        return clivis[2]
      else
        return 0
      end
    end)())) / 4
    ops = {
      {
        box = ops,
        raise = raise
      }
    }
    layout.raised = math.max(layout.raised, raise)
    layout.lowered = math.max(layout.lowered, -raise)
  end
  local widths = { }
  local placed = { }
  for i = 0, 12 do
    widths[i] = 0
    placed[i] = 0
  end
  for _index_0 = 1, #letters do
    local _continue_0 = false
    repeat
      local letter = letters[_index_0]
      if letter == "" then
        _continue_0 = true
        break
      end
      local at = tonumber(position(letter))
      local _update_0 = at
      widths[_update_0] = widths[_update_0] + glyph(js.slice16(letter, 0, -1))[1]
      _continue_0 = true
    until true
    if not _continue_0 then
      break
    end
  end
  widths[10] = math.max(widths[1], widths[4], widths[7])
  widths[11] = math.max(widths[2], widths[8])
  widths[12] = math.max(widths[3], widths[6], widths[9])
  local before = { }
  local after = { }
  for _index_0 = 1, #letters do
    local _continue_0 = false
    repeat
      local letter = letters[_index_0]
      if letter == "" then
        _continue_0 = true
        break
      end
      local at = tonumber(position(letter))
      local letterWidth, letterHeight, letterDepth = glyph(js.slice16(letter, 0, -1))[1], glyph(js.slice16(letter, 0, -1))[2], glyph(js.slice16(letter, 0, -1))[3]
      local op = {
        glyph = nabcGlyphName(font, js.slice16(letter, 0, -1)),
        raise = raise
      }
      if at == 2 or at == 8 then
        op.raise = op.raise + (function()
          if at == 2 then
            return box.height + letterDepth
          else
            return -box.depth - letterHeight
          end
        end)()
        local kern = -math.max(box.width, widths[11]) / 2 - widths[at] / 2 + placed[at]
        local _update_0 = at
        placed[_update_0] = placed[_update_0] + letterWidth
        local kernAfter = -kern - letterWidth
        if placed[11] == 0 and box.width < widths[11] then
          placed[11] = 1
          table.insert(ops, 1, {
            kern = (widths[11] - box.width) / 2
          })
          kern = kern + ((widths[11] - box.width) / 2)
        end
        ops[#ops + 1] = {
          kern = kern
        }
        ops[#ops + 1] = op
        ops[#ops + 1] = {
          kern = kernAfter
        }
        _continue_0 = true
        break
      end
      op.raise = op.raise + (function()
        if at <= 3 then
          return box.height - (letterHeight - letterDepth) / 2
        elseif at <= 6 then
          return (box.height - box.depth) / 2 - (letterHeight + letterDepth) / 2
        else
          return -box.depth - (letterHeight + letterDepth) / 2
        end
      end)()
      if at % 3 == 0 then
        local kern = placed[at] - widths[12]
        local _update_0 = at
        placed[_update_0] = placed[_update_0] + letterWidth
        local kernAfter = widths[12] - placed[at]
        if placed[12] == 0 then
          placed[12] = 1
          kern = 0
        end
        after[#after + 1] = {
          kern = kern
        }
        after[#after + 1] = op
        after[#after + 1] = {
          kern = kernAfter
        }
      else
        local kern = placed[at] - widths[at]
        local _update_0 = at
        placed[_update_0] = placed[_update_0] + letterWidth
        local kernAfter = widths[at] - placed[at]
        if placed[10] == 0 then
          placed[10] = 1
          kern = widths[10] - widths[at]
        end
        before[#before + 1] = {
          kern = kern
        }
        before[#before + 1] = op
        before[#before + 1] = {
          kern = kernAfter
        }
      end
      _continue_0 = true
    until true
    if not _continue_0 then
      break
    end
  end
  local combined = { }
  for _index_0 = 1, #before do
    local op = before[_index_0]
    combined[#combined + 1] = op
  end
  for _index_0 = 1, #ops do
    local op = ops[_index_0]
    combined[#combined + 1] = op
  end
  for _index_0 = 1, #after do
    local op = after[_index_0]
    combined[#combined + 1] = op
  end
  ops = combined
  if alignment == "neume" and widths[10] > 0 then
    table.insert(ops, 1, {
      kern = -widths[10]
    })
  end
  return ops
end
local countNabcErrors
countNabcErrors = function(nabc, font)
  local count = 0
  local _list_2 = parseNabc(nabc)
  for _index_0 = 1, #_list_2 do
    local item = _list_2[_index_0]
    if item.type == "error" then
      count = count + 1
    elseif item.type == "neume" then
      local layout = {
        raised = 0,
        lowered = 0
      }
      local _list_3 = neumeOps(item, font, "full", layout)
      for _index_1 = 1, #_list_3 do
        local op = _list_3[_index_1]
        if op.error then
          count = count + 1
        end
      end
    end
  end
  return count
end
return {
  parseNabc = parseNabc,
  layoutNabc = layoutNabc,
  countNabcErrors = countNabcErrors,
  glyphNameOfNabc = glyphNameOfNabc,
  nabcNameOfGlyph = nabcNameOfGlyph,
  nabcGlyphName = nabcGlyphName,
  nabcAliases = nabcAliases,
  neumes = neumes
}
