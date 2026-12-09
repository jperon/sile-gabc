local js = require("exsurge.js")
local R = require("exsurge.regex")
local oop = require("exsurge.oop")
local unicode = require("exsurge.unicode")
local whitespaceRegex = R.compile([[[\s]+]], "")
local has = js.arr_includes
local idx = js.arr_indexof
local sub
sub = function(u, start, len)
  if len == nil then
    return js.slice16(js.from_u16(u), start)
  else
    return js.slice16(js.from_u16(u), start, start + len)
  end
end
local Language = oop.extend(nil, {
  init = function(self, name)
    if name ~= nil then
      self.name = name
    else
      self.name = "<unknown>"
    end
    self.centerNeume = false
  end,
  syllabify = function(self, text)
    local parsedWords = { }
    if text == nil or text == "" then
      return parsedWords
    end
    local words = R.split(whitespaceRegex, text)
    for _index_0 = 1, #words do
      local word = words[_index_0]
      parsedWords[#parsedWords + 1] = self:syllabifyWord(word)
    end
    return parsedWords
  end
})
local English = oop.extend(Language, {
  init = function(self)
    Language.init(self, "English")
    self.centerNeume = true
    self.regexLetter = R.compile([[[a-z\u00c0-\u02af\u0300-\u036f\u1e00-\u1eff‿]+]], "i")
  end,
  findVowelSegment = function(self, s, startIndex)
    local match = R.exec_at(self.regexLetter, js.slice16(s, startIndex), 0)
    if match then
      return {
        found = true,
        startIndex = startIndex + match.index,
        length = js.length16(match.text)
      }
    end
    return {
      found = false,
      startIndex = -1,
      length = -1
    }
  end
})
local Latin = oop.extend(Language, {
  init = function(self)
    Language.init(self, "Latin")
    self.diphthongs = {
      "ae",
      "au",
      "oe",
      "aé",
      "áu",
      "oé"
    }
    self.possibleDiphthongs = { }
    local _list_0 = self.diphthongs
    for _index_0 = 1, #_list_0 do
      local d = _list_0[_index_0]
      self.possibleDiphthongs[#self.possibleDiphthongs + 1] = d
    end
    local _list_1 = {
      "ei",
      "eu",
      "ui",
      "éi",
      "éu",
      "úi"
    }
    for _index_0 = 1, #_list_1 do
      local d = _list_1[_index_0]
      self.possibleDiphthongs[#self.possibleDiphthongs + 1] = d
    end
    self.regexVowel = R.compile([[(i|(?:[qg]|^)u)?([eé][iu]|[uú]i|[ao][eé]|[aá]u|[aeiouáéíóúäëïöüāēīōūăĕĭŏŭåe̊o̊ůæœǽyýÿ)]], "gi")
    local wordExceptions = { }
    wordExceptions.huius = {
      "hui",
      "us"
    }
    wordExceptions.cuius = {
      "cui",
      "us"
    }
    wordExceptions.huic = {
      "huic"
    }
    wordExceptions.cui = {
      "cui"
    }
    wordExceptions.hui = {
      "hui"
    }
    wordExceptions.euge = {
      "eu",
      "ge"
    }
    wordExceptions.seu = {
      "seu"
    }
    self.wordExceptions = wordExceptions
    self.vowels = {
      "a",
      "e",
      "i",
      "o",
      "u",
      "á",
      "é",
      "í",
      "ó",
      "ú",
      "ä",
      "ë",
      "ï",
      "ö",
      "ü",
      "ā",
      "ē",
      "ī",
      "ō",
      "ū",
      "ă",
      "ĕ",
      "ĭ",
      "ŏ",
      "ŭ",
      "å",
      "e̊",
      "o̊",
      "ů",
      "æ",
      "œ",
      "ǽ",
      "y",
      "ý",
      "ÿ"
    }
    self.vowelsThatMightBeConsonants = {
      "i",
      "u"
    }
    self.muteConsonantsAndF = {
      "b",
      "c",
      "d",
      "g",
      "p",
      "t",
      "f"
    }
    self.liquidConsonants = {
      "l",
      "r"
    }
  end,
  isVowel = function(self, c)
    return has(self.vowels, c)
  end,
  isVowelThatMightBeConsonant = function(self, c)
    return has(self.vowelsThatMightBeConsonants, c)
  end,
  isVowelActingAsConsonant = function(self, substring)
    return self:isVowelThatMightBeConsonant(js.charat16(substring, 0)) and self:isVowel(js.charat16(substring, 1))
  end,
  isMuteConsonantOrF = function(self, c)
    return has(self.muteConsonantsAndF, c)
  end,
  isLiquidConsonant = function(self, c)
    return has(self.liquidConsonants, c)
  end,
  isDiphthong = function(self, s)
    return has(self.diphthongs, s)
  end,
  isPossibleDiphthong = function(self, s)
    return has(self.possibleDiphthongs, s)
  end,
  syllabifyWord = function(self, word)
    local syllables = { }
    local haveCompleteSyllable = false
    local previousWasVowel = false
    local workingString = js.to_u16(unicode.lower(word))
    local wordUnits = js.to_u16(word)
    local startSyllable = 0
    local wordLength = #workingString
    local makeSyllable
    makeSyllable = function(length)
      if haveCompleteSyllable then
        syllables[#syllables + 1] = sub(wordUnits, startSyllable, length)
        startSyllable = startSyllable + length
      end
      haveCompleteSyllable = false
    end
    local i = 0
    while i < wordLength do
      local c = js.from_u16({
        workingString[i + 1]
      })
      local lookahead = "*"
      local haveLookahead = i + 1 < wordLength
      if haveLookahead then
        lookahead = js.from_u16({
          workingString[i + 2]
        })
      end
      local cIsVowel = self:isVowel(c)
      if c == "i" then
        if i == 0 and haveLookahead and self:isVowel(lookahead) then
          cIsVowel = false
        elseif previousWasVowel and haveLookahead and self:isVowel(lookahead) then
          cIsVowel = false
        end
      end
      if c == "-" then
        haveCompleteSyllable = true
        previousWasVowel = false
        makeSyllable(i - startSyllable)
        startSyllable = startSyllable + 1
      elseif cIsVowel then
        haveCompleteSyllable = true
        if previousWasVowel and not self:isDiphthong(js.from_u16({
          workingString[i],
          workingString[i + 1]
        })) then
          makeSyllable(i - startSyllable)
          haveCompleteSyllable = true
        end
        previousWasVowel = true
      elseif haveLookahead then
        if (c == "q" and lookahead == "u") or (lookahead == "h" and (c == "c" or c == "p" or c == "t")) then
          makeSyllable(i - startSyllable)
          i = i + 1
        elseif previousWasVowel and self:isVowel(lookahead) then
          makeSyllable(i - startSyllable)
        elseif self:isMuteConsonantOrF(c) and self:isLiquidConsonant(lookahead) then
          makeSyllable(i - startSyllable)
        elseif haveCompleteSyllable then
          makeSyllable(i + 1 - startSyllable)
        end
        previousWasVowel = false
      end
      i = i + 1
    end
    if haveCompleteSyllable then
      syllables[#syllables + 1] = sub(wordUnits, startSyllable)
    elseif startSyllable > 0 then
      syllables[#syllables] = syllables[#syllables] .. sub(wordUnits, startSyllable)
    end
    return syllables
  end,
  findVowelSegment = function(self, s, startIndex, ignore)
    local stringSlice = js.slice16(s, startIndex)
    local match = R.exec_at(self.regexVowel, stringSlice, 0)
    local isIgnoredMatch
    isIgnoredMatch = function(range)
      if not (match) then
        return false
      end
      return (range.index <= match.index and range.endIndex > match.index) or (range.index < match.endpos and range.endIndex >= match.endpos)
    end
    local inIgnore = nil
    if match and ignore and #ignore > 0 then
      for _index_0 = 1, #ignore do
        local range = ignore[_index_0]
        if isIgnoredMatch(range) then
          inIgnore = range
          break
        end
      end
    end
    while inIgnore do
      match = R.exec_at(self.regexVowel, stringSlice, match.endpos)
      inIgnore = nil
      if match and ignore then
        for _index_0 = 1, #ignore do
          local range = ignore[_index_0]
          if isIgnoredMatch(range) then
            inIgnore = range
            break
          end
        end
      end
    end
    if match then
      local index = match.index
      if match[1] then
        index = index + js.length16(match[1])
      end
      return {
        found = true,
        startIndex = startIndex + index,
        length = js.length16(match[2])
      }
    end
    return {
      found = false,
      startIndex = -1,
      length = -1
    }
  end
})
local Spanish = oop.extend(Language, {
  init = function(self)
    Language.init(self, "Spanish")
    self.vowels = {
      "a",
      "e",
      "i",
      "o",
      "u",
      "y",
      "á",
      "é",
      "í",
      "ó",
      "ú",
      "ü"
    }
    self.weakVowels = {
      "i",
      "u",
      "ü",
      "y"
    }
    self.strongVowels = {
      "a",
      "e",
      "o",
      "á",
      "é",
      "í",
      "ó",
      "ú"
    }
    self.diphthongs = {
      "ai",
      "ei",
      "oi",
      "ui",
      "ia",
      "ie",
      "io",
      "iu",
      "au",
      "eu",
      "ou",
      "ua",
      "ue",
      "uo",
      "ái",
      "éi",
      "ói",
      "úi",
      "iá",
      "ié",
      "ió",
      "iú",
      "áu",
      "éu",
      "óu",
      "uá",
      "ué",
      "uó",
      "üe",
      "üi"
    }
    self.uDiphthongExceptions = {
      "gue",
      "gui",
      "qua",
      "que",
      "qui",
      "quo",
      "gué",
      "guí",
      "quá",
      "qué",
      "quí",
      "quó"
    }
  end,
  isVowel = function(self, c)
    return has(self.vowels, c)
  end,
  isWeakVowel = function(self, c)
    return has(self.weakVowels, c)
  end,
  isStrongVowel = function(self, c)
    return has(self.strongVowels, c)
  end,
  isDiphthong = function(self, s)
    return has(self.diphthongs, s)
  end,
  createSyllable = function(self, text)
    return text
  end,
  syllabifyWord = function(self, word)
    local syllables = { }
    local haveCompleteSyllable = false
    local previousIsVowel = false
    local previousIsStrongVowel = false
    local startSyllable = 0
    local u = js.to_u16(word)
    local n = #u
    local i = 0
    while i < n do
      local c = js.from_u16({
        u[i + 1]
      })
      c = unicode.lower(c)
      if self:isVowel(c) then
        haveCompleteSyllable = true
        local cIsStrongVowel = self:isStrongVowel(c)
        if previousIsVowel then
          if cIsStrongVowel then
            if previousIsStrongVowel then
              syllables[#syllables + 1] = self:createSyllable(sub(u, startSyllable, i - startSyllable))
              startSyllable = i
            end
          end
        end
        previousIsVowel = true
        previousIsStrongVowel = cIsStrongVowel
      else
        if haveCompleteSyllable then
          if js.from_u16({
            u[i + 1]
          }) == "-" then
            syllables[#syllables + 1] = self:createSyllable(sub(u, startSyllable, i - startSyllable))
            i = i + 1
            startSyllable = i
          else
            local numberOfConsonants = 1
            local consonant2 = nil
            local j = i + 1
            while j < n do
              if self:isVowel(js.from_u16({
                u[j + 1]
              })) then
                break
              end
              numberOfConsonants = numberOfConsonants + 1
              j = j + 1
            end
            if numberOfConsonants == 1 then
              syllables[#syllables + 1] = self:createSyllable(sub(u, startSyllable, i - startSyllable))
              startSyllable = i
            elseif numberOfConsonants == 2 then
              consonant2 = unicode.lower(js.from_u16({
                u[i + 2]
              }))
              if consonant2 == "l" or consonant2 == "r" or (c == "c" and consonant2 == "h") then
                syllables[#syllables + 1] = self:createSyllable(sub(u, startSyllable, i - startSyllable))
                startSyllable = i
                i = i + 1
              else
                i = i + 1
                syllables[#syllables + 1] = self:createSyllable(sub(u, startSyllable, i - startSyllable))
                startSyllable = i
              end
            elseif numberOfConsonants == 3 then
              consonant2 = unicode.lower(js.from_u16({
                u[i + 2]
              }))
              if consonant2 == "s" then
                i = i + 2
                syllables[#syllables + 1] = self:createSyllable(sub(u, startSyllable, i - startSyllable))
              else
                i = i + 1
                syllables[#syllables + 1] = self:createSyllable(sub(u, startSyllable, i - startSyllable))
              end
              startSyllable = i
            elseif numberOfConsonants == 4 then
              syllables[#syllables + 1] = self:createSyllable(sub(u, startSyllable, i - startSyllable + 2))
              startSyllable = i + 2
              i = i + 3
            end
          end
          haveCompleteSyllable = false
        end
        previousIsVowel = false
      end
      i = i + 1
    end
    if haveCompleteSyllable then
      syllables[#syllables + 1] = sub(u, startSyllable)
    elseif startSyllable > 0 then
      syllables[#syllables] = syllables[#syllables] .. sub(u, startSyllable)
    elseif #syllables == 0 then
      syllables[#syllables + 1] = self:createSyllable(word)
    end
    return syllables
  end,
  findVowelSegment = function(self, s, startIndex)
    local workingString = unicode.lower(s)
    local n = js.length16(workingString)
    local index = startIndex
    while index < n do
      local _continue_0 = false
      repeat
        if js.charat16(workingString, index) == "u" and index > 0 and idx(self.uDiphthongExceptions, js.slice16(workingString, index - 1, index + 2)) >= 0 then
          index = index + 1
          _continue_0 = true
          break
        end
        if idx(self.diphthongs, js.slice16(workingString, index, index + 2)) >= 0 then
          return {
            found = true,
            startIndex = index,
            length = 2
          }
        end
        if self:isVowel(js.charat16(workingString, index)) then
          return {
            found = true,
            startIndex = index,
            length = 1
          }
        end
        index = index + 1
        _continue_0 = true
      until true
      if not _continue_0 then
        break
      end
    end
    return {
      found = false,
      startIndex = -1,
      length = -1
    }
  end
})
local makeTrie
makeTrie = function(strings, backwards)
  if backwards == nil then
    backwards = false
  end
  local root = {
    next = { },
    isFinal = false
  }
  for _index_0 = 1, #strings do
    local _continue_0 = false
    repeat
      local string = strings[_index_0]
      local chars = js.chars(string)
      if #chars == 0 then
        _continue_0 = true
        break
      end
      if backwards then
        local rev = { }
        for i = #chars, 1, -1 do
          rev[#rev + 1] = chars[i]
        end
        chars = rev
      end
      local node = root
      for _index_1 = 1, #chars do
        local char = chars[_index_1]
        local nxt = node.next[char]
        if not (nxt) then
          nxt = {
            next = { },
            isFinal = false
          }
          node.next[char] = nxt
        end
        node = nxt
      end
      node.isFinal = true
      _continue_0 = true
    until true
    if not _continue_0 then
      break
    end
  end
  return root
end
local ELISION_MARK = "\u{FFFE}"
local VowelRulesLanguage = oop.extend(Language, {
  init = function(self, name, rules)
    Language.init(self, name)
    self.vowels = { }
    local _list_0 = js.chars(rules.vowels)
    for _index_0 = 1, #_list_0 do
      local ch = _list_0[_index_0]
      self.vowels[ch] = true
    end
    self.prefixes = makeTrie(rules.prefixes or { }, true)
    self.suffixes = makeTrie(rules.suffixes or { }, false)
    self.secondary = makeTrie(rules.secondary or { }, false)
  end,
  isVowel = function(self, char)
    return char ~= nil and self.vowels[char] == true
  end,
  findVowelSegment = function(self, s, startIndex, ignore)
    if ignore == nil then
      ignore = { }
    end
    local chars = { }
    local indices = { }
    local index = startIndex
    local _list_0 = js.chars(js.slice16(s, startIndex))
    for _index_0 = 1, #_list_0 do
      local char = _list_0[_index_0]
      local offset = index - startIndex
      local range = nil
      for _index_1 = 1, #ignore do
        local r = ignore[_index_1]
        if r.index <= offset and offset < r.endIndex then
          range = r
          break
        end
      end
      if not range then
        chars[#chars + 1] = char
        indices[#indices + 1] = index
      elseif offset == range.index then
        chars[#chars + 1] = ELISION_MARK
        indices[#indices + 1] = index
      end
      index = index + js.length16(char)
    end
    indices[#indices + 1] = index
    local segment
    segment = function(start, endpos)
      return {
        found = true,
        startIndex = indices[start + 1],
        length = indices[endpos + 1] - indices[start + 1]
      }
    end
    local isInPrefix
    isInPrefix = function(i)
      local node = self.prefixes
      local nxt = nil
      if i >= 0 and chars[i + 1] ~= nil then
        nxt = node.next[chars[i + 1]]
      end
      while i >= 0 and nxt do
        node = nxt
        i = i - 1
        if i >= 0 and chars[i + 1] ~= nil then
          nxt = node.next[chars[i + 1]]
        end
      end
      return node.isFinal
    end
    local start = -1
    local endp = -1
    local suffix = nil
    for i = 0, #chars do
      local char = chars[i + 1]
      if start < 0 then
        if self:isVowel(char) then
          local following = chars[i + 2]
          if (not self:isVowel(following) and following ~= ELISION_MARK) or not isInPrefix(i) then
            start = i
          end
        end
      elseif not suffix then
        if not self:isVowel(char) then
          endp = i
          if char ~= nil then
            suffix = self.suffixes.next[char or "\0"]
          end
          if char == nil then
            suffix = nil
          end
          if not (suffix) then
            return segment(start, endp)
          end
        end
      else
        if suffix.isFinal then
          endp = i
        end
        suffix = suffix.next[char or "\0"]
        if not (suffix) then
          return segment(start, endp)
        end
      end
    end
    start = 0
    while start < #chars do
      local node = self.secondary
      endp = -1
      local i = start
      while true do
        if chars[i + 1] == nil then
          break
        end
        local nxt = node.next[chars[i + 1]]
        if not (nxt) then
          break
        end
        node = nxt
        if node.isFinal then
          endp = i + 1
        end
        i = i + 1
      end
      if endp >= 0 then
        return segment(start, endp)
      end
      start = start + 1
    end
    return {
      found = false,
      startIndex = -1,
      length = -1
    }
  end
})
VowelRulesLanguage.fromVowelFile = function(text)
  local rules = { }
  local aliases = { }
  local current = nil
  local reComment = R.compile([[#[^\n\r]*]], "g")
  local statements = R.split((R.compile([[;]], "")), (R.replace(reComment, text, "")))
  local reStatement = R.compile([[^\s*(\w+)([\s\S]*)$]], "")
  local reName = R.compile("\\[([^\\]]+)\\]", "g")
  local reSplit = R.compile([[[\s,]+]], "")
  for _index_0 = 1, #statements do
    local _continue_0 = false
    repeat
      local statement = statements[_index_0]
      local match = R.exec_at(reStatement, statement, 0)
      if not (match) then
        _continue_0 = true
        break
      end
      local keyword = match[1]
      local rest = match[2]
      local names = { }
      local _list_0 = R.exec_all(reName, rest)
      for _index_1 = 1, #_list_0 do
        local m = _list_0[_index_1]
        names[#names + 1] = m[1]
      end
      local strings = { }
      local _list_1 = R.split(reSplit, rest)
      for _index_1 = 1, #_list_1 do
        local part = _list_1[_index_1]
        if part ~= "" then
          strings[#strings + 1] = part
        end
      end
      if keyword == "language" and #names > 0 then
        current = rules[names[1]]
        if not (current) then
          current = {
            vowels = "",
            prefixes = { },
            suffixes = { },
            secondary = { }
          }
          rules[names[1]] = current
        end
      elseif keyword == "alias" and #names == 2 then
        aliases[names[1]] = names[2]
      elseif current and keyword == "vowel" then
        for _index_1 = 1, #strings do
          local s = strings[_index_1]
          current.vowels = current.vowels .. s
        end
      elseif current and (keyword == "prefix" or keyword == "suffix") then
        local target
        if keyword == "prefix" then
          target = current.prefixes
        else
          target = current.suffixes
        end
        for _index_1 = 1, #strings do
          local s = strings[_index_1]
          target[#target + 1] = s
        end
      elseif current and keyword == "secondary" then
        for _index_1 = 1, #strings do
          local s = strings[_index_1]
          current.secondary[#current.secondary + 1] = s
        end
      end
      _continue_0 = true
    until true
    if not _continue_0 then
      break
    end
  end
  local languages = { }
  for name, rule in pairs(rules) do
    languages[name] = VowelRulesLanguage.new(name, rule)
  end
  for alias, target in pairs(aliases) do
    local name = target
    local i = 0
    while i < 10 and not languages[name] and aliases[name] do
      name = aliases[name]
      i = i + 1
    end
    if languages[name] and not languages[alias] then
      languages[alias] = languages[name]
    end
  end
  return languages
end
local ChurchSlavonic = oop.extend(VowelRulesLanguage, {
  init = function(self)
    return VowelRulesLanguage.init(self, "Church Slavonic", {
      vowels = "aàáâąAÀÁÂĄeèéêëěęEÈÉÊËĚĘiìíîIÌÍÎoòóôOÒÓÔuùúûůUÙÚÛŮyỳýYỲÝæǽÆǼœŒ",
      secondary = {
        "l",
        "L",
        "ĺ",
        "Ĺ",
        "r",
        "R",
        "ŕ",
        "Ŕ",
        "m",
        "M"
      }
    })
  end
})
local Hungarian = oop.extend(VowelRulesLanguage, {
  init = function(self)
    return VowelRulesLanguage.init(self, "Hungarian", {
      vowels = "aáAÁéeëÉEËiíIÍoóöőOÓÖŐuúüűUÚÜŰ"
    })
  end
})
local language = {
  english = English.new(),
  latin = Latin.new(),
  spanish = Spanish.new(),
  churchSlavonic = ChurchSlavonic.new(),
  hungarian = Hungarian.new()
}
return {
  Language = Language,
  English = English,
  Latin = Latin,
  Spanish = Spanish,
  VowelRulesLanguage = VowelRulesLanguage,
  ChurchSlavonic = ChurchSlavonic,
  Hungarian = Hungarian,
  language = language,
  makeTrie = makeTrie,
  ELISION_MARK = ELISION_MARK
}
