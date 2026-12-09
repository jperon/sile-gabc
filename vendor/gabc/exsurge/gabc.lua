local js = require("exsurge.js")
local R = require("exsurge.regex")
local oop = require("exsurge.oop")
local bit = require("bit")
local core = require("exsurge.core")
local Pitch, Point, Rect, Margins, Size, Step
Pitch, Point, Rect, Margins, Size, Step = core.Pitch, core.Point, core.Rect, core.Margins, core.Size, core.Step
local CT = require("exsurge.chantconst")
local LiquescentType, NoteShape, NoteShapeModifiers
LiquescentType, NoteShape, NoteShapeModifiers = CT.LiquescentType, CT.NoteShape, CT.NoteShapeModifiers
local D = require("exsurge.drawing")
local MarkingPositionHint, LyricType, Lyric, LyricArray, AboveLinesText, ChoralSign, NabcChoralSign, TranslationText, DefaultTrailingSpace, GlyphCode, Annotation, Annotations, LyricTieSpecials, VerseNumber
MarkingPositionHint, LyricType, Lyric, LyricArray, AboveLinesText, ChoralSign, NabcChoralSign, TranslationText, DefaultTrailingSpace, GlyphCode, Annotation, Annotations, LyricTieSpecials, VerseNumber = D.MarkingPositionHint, D.LyricType, D.Lyric, D.LyricArray, D.AboveLinesText, D.ChoralSign, D.NabcChoralSign, D.TranslationText, D.DefaultTrailingSpace, D.GlyphCode, D.Annotation, D.Annotations, D.LyricTieSpecials, D.VerseNumber
local T = require("exsurge.text")
local languages = T.language
local C = require("exsurge.chant")
local Note, ChantMapping, ChantScore, ChantDocument, Clef, DoClef, FaClef, TrebleClef, ChantLineBreak, ChiRhoClef, TextOnly
Note, ChantMapping, ChantScore, ChantDocument, Clef, DoClef, FaClef, TrebleClef, ChantLineBreak, ChiRhoClef, TextOnly = C.Note, C.ChantMapping, C.ChantScore, C.ChantDocument, C.Clef, C.DoClef, C.FaClef, C.TrebleClef, C.ChantLineBreak, C.ChiRhoClef, C.TextOnly
local Markings = require("exsurge.markings")
local Signs = require("exsurge.signs")
local Neumes = require("exsurge.neumes")
local escapeChar, escapedCharSource, restoreEscapes
do
  local _obj_0 = require("exsurge.gabcescapes")
  escapeChar, escapedCharSource, restoreEscapes = _obj_0.escapeChar, _obj_0.escapedCharSource, _obj_0.restoreEscapes
end
local tex = require("exsurge.texlengths")
local band = bit.band
local bor = bit.bor
local bnot = bit.bnot
local JS_parseInt, readSource, getNabcLines, getLyricLines, splitLyricLine, applyLyricLines, splitNabc, applyHeader, modeText, createMappingsFromSource, startParsing, finishMappings, createMappingsFromWords, createMappingFromWord, createSyllableLyrics, createLyric, makeLyric, parseNotations, joinElements, createNeumesFromNotes, createFusedNeumes, createNoteFromData, processInstructionForNote, endAutomaticBrace, processDecorationForNote, processEpisemaTuning, customLedgerLine, setStaffPositionAndOffset, gabcHeightToExsurgeHeight, getStaffPositionOffset, lyricTextIndex, linkTranslation, endTrailingAreas, markBracketStart, markNoLineBreakStart, markAutoFusionStart, setAreaBoundaries, readSyllableControls, NeumeBuilder, states, TrailingSpaceForAccidental, TrailingSpaceMultiple, NeumeSpace, createClef, splitWordsAfresh, maskWordEnds, splitMaskedWords, splitWords, nonEmptyWords, parseWord, setAutomaticLeanings, nextGregorioGlyph, splitFusion, fusedGlyphOfNeume, isLinea, isEmptyWord, isEmptyMaskedWord, maskGabc, maskGabcNow, findHeaderEnd, matchHeaderLine, camelCaseKey, headerTextValue, hasAreas, mergeAreas, hasMarks, openStylesKey, openStylesAfter, openStylesAfterLines, openingTags, replaceLyricTies, joinNabc, headerLines, GabcHeader, punctuationAtStart, elementCountForNotations, completeGregorioGlyphs, languagesByName, languagesByCenteringScheme, marksForNext, needToEndBrace, lastMasked, isAutoFusible, startsAutoFusedGlyph, isTailLiquescent, isNeverFused, isPlainPunctum, punctuationRegex, headerAnnotations
local gabcStaffPosition = Neumes.gabcStaffPosition
isLinea = function(note)
  return note.shape == NoteShape.Default and (band(note.shapeModifiers, NoteShapeModifiers.Linea) ~= 0 or js.truthy(note.linea))
end
fusedGlyphOfNeume = function(neume, fused)
  local kind = nil
  if js.isa(neume, Neumes.Punctum) or js.isa(neume, Neumes.Oriscus) then
    kind = Neumes.FusedGlyphKind.Punctum
  elseif js.isa(neume, Neumes.Virga) then
    if band(neume.notes[1].shapeModifiers, NoteShapeModifiers.Reverse) ~= 0 then
      kind = Neumes.FusedGlyphKind.VirgaReversa
    else
      kind = Neumes.FusedGlyphKind.Virga
    end
  elseif js.isa(neume, Neumes.Clivis) then
    kind = Neumes.FusedGlyphKind.Flexus
  elseif js.isa(neume, Neumes.Podatus) or js.isa(neume, Neumes.PesQuassus) then
    kind = Neumes.FusedGlyphKind.Pes
  elseif js.isa(neume, Neumes.Porrectus) then
    kind = Neumes.FusedGlyphKind.Porrectus
  else
    return nil
  end
  return {
    kind = kind,
    notes = neume.notes,
    fused = fused
  }
end
isAutoFusible = function(note)
  local _exp_0 = note.shape
  if NoteShape.Default == _exp_0 then
    return not isLinea(note)
  elseif NoteShape.Oriscus == _exp_0 or NoteShape.Quilisma == _exp_0 then
    return true
  elseif NoteShape.Virga == _exp_0 then
    return band(note.shapeModifiers, NoteShapeModifiers.Reverse) == 0
  else
    return false
  end
end
startsAutoFusedGlyph = function(note)
  return js.truthy(note.fused) or note.shape ~= NoteShape.Default or js.truthy(note.quadratum) or js.truthy(note.quilismaQuadratum) or band(note.liquescent, LiquescentType.InitioDebilis) ~= 0
end
isTailLiquescent = function(note)
  return band(note.liquescent, bnot(LiquescentType.InitioDebilis)) ~= 0
end
isNeverFused = function(note)
  return note.shape == NoteShape.Stropha or isLinea(note)
end
isPlainPunctum = function(note)
  return note.shape == NoteShape.Default and not isLinea(note) and not note.quadratum and not note.quilismaQuadratum
end
completeGregorioGlyphs = {
  ["scandicus"] = true,
  ["pesQuadratum"] = true,
  ["salicusFlexus"] = true,
  ["ancus"] = true,
  ["torculusLiquescens"] = true,
  ["torculusResupinusFlexus"] = true,
  ["porrectusFlexus"] = true
}
nextGregorioGlyph = function(notes, index)
  local first = notes[index + 1]
  local position
  position = function(i)
    return gabcStaffPosition(notes[i + 1])
  end
  local canAdd
  canAdd = function(i)
    return i < #notes and not notes[i + 1].fused and band(notes[i + 1].liquescent, LiquescentType.InitioDebilis) == 0
  end
  local endp = index + 1
  if first.shape == NoteShape.Inclinatum then
    while canAdd(endp) and notes[endp + 1].shape == NoteShape.Inclinatum and position(endp) ~= position(endp - 1) do
      endp = endp + 1
    end
    return {
      length = endp - index
    }
  elseif first.shape == NoteShape.Stropha then
    while endp - index < 3 and canAdd(endp) and notes[endp + 1].shape == NoteShape.Stropha and position(endp) == position(index) do
      endp = endp + 1
    end
    return {
      length = endp - index
    }
  elseif first.shape == NoteShape.Virga then
    if band(first.shapeModifiers, NoteShapeModifiers.Reverse) ~= 0 then
      return {
        length = 1,
        kind = Neumes.FusedGlyphKind.VirgaReversa
      }
    end
    while endp - index < 3 and canAdd(endp) and notes[endp + 1].shape == NoteShape.Virga and band(notes[endp + 1].shapeModifiers, NoteShapeModifiers.Reverse) == 0 and position(endp) == position(index) do
      endp = endp + 1
    end
    if endp - index == 1 then
      return {
        length = 1,
        kind = Neumes.FusedGlyphKind.Virga
      }
    end
    return {
      length = endp - index
    }
  end
  if isLinea(first) then
    return {
      length = 1
    }
  end
  if isTailLiquescent(first) then
    return {
      length = 1,
      kind = Neumes.FusedGlyphKind.Punctum
    }
  end
  local isNormalPunctum = first.shape == NoteShape.Default and band(first.liquescent, LiquescentType.InitioDebilis) == 0
  local type
  if first.quadratum then
    type = "quadratum"
  elseif first.quilismaQuadratum then
    type = "quilismaQuadratum"
  else
    type = "punctum"
  end
  while canAdd(endp) do
    local note = notes[endp + 1]
    local interval = position(endp) - position(endp - 1)
    local nextType = nil
    if math.abs(interval) > 5 then
      break
    end
    if note.shape == NoteShape.Oriscus and band(note.shapeModifiers, NoteShapeModifiers.Stemmed) ~= 0 then
      if type == "punctum" and interval > 0 then
        nextType = "pesOriscus"
      end
    elseif isPlainPunctum(note) and interval ~= 0 then
      if type == "punctum" then
        if interval > 0 then
          nextType = "pes"
        else
          nextType = "flexus"
        end
      elseif type == "pes" then
        if interval < 0 then
          nextType = "torculus"
        elseif isNormalPunctum then
          nextType = "scandicus"
        end
      elseif type == "quadratum" then
        if interval > 0 then
          nextType = "pesQuadratum"
        else
          nextType = "flexus"
        end
      elseif type == "quilismaQuadratum" then
        if interval > 0 then
          nextType = "pesQuadratum"
        end
      elseif type == "pesOriscus" then
        if interval > 0 then
          nextType = "salicus"
        end
      elseif type == "salicus" then
        if interval < 0 then
          nextType = "salicusFlexus"
        end
      elseif type == "flexus" then
        if interval > 0 then
          if isNormalPunctum then
            nextType = "porrectus"
          end
        elseif band(note.liquescent, LiquescentType.Small) ~= 0 then
          nextType = "ancus"
        end
      elseif type == "torculus" then
        if interval > 0 then
          nextType = "torculusResupinus"
        elseif note.liquescent == LiquescentType.Small then
          nextType = "torculusLiquescens"
        end
      elseif type == "torculusResupinus" or type == "porrectus" then
        if interval < 0 then
          nextType = type .. "Flexus"
        end
      end
    end
    if nextType == nil then
      break
    end
    type = nextType
    if completeGregorioGlyphs[type] or isTailLiquescent(note) then
      endp = endp + 1
      break
    end
    endp = endp + 1
  end
  if type == "torculus" and first.shape == NoteShape.Oriscus then
    return {
      length = 1,
      kind = Neumes.FusedGlyphKind.Punctum,
      fusesNext = true
    }
  end
  local kinds = {
    punctum = Neumes.FusedGlyphKind.Punctum,
    quadratum = Neumes.FusedGlyphKind.Punctum,
    quilismaQuadratum = Neumes.FusedGlyphKind.Punctum,
    pes = Neumes.FusedGlyphKind.Pes,
    flexus = Neumes.FusedGlyphKind.Flexus,
    porrectus = Neumes.FusedGlyphKind.Porrectus
  }
  return {
    length = endp - index,
    kind = kinds[type]
  }
end
splitFusion = function(notes, fused, previousInterval)
  local pieces = { }
  local add
  add = function(kind, glyphNotes)
    local glyphFused = fused or #pieces > 0
    pieces[#pieces + 1] = {
      glyph = {
        kind = kind,
        notes = glyphNotes,
        fused = glyphFused
      },
      fused = glyphFused
    }
  end
  local interval
  interval = function(i)
    return gabcStaffPosition(notes[i + 2]) - gabcStaffPosition(notes[i + 1])
  end
  local i = 0
  while i < #notes do
    local _continue_0 = false
    repeat
      if i == #notes - 1 then
        add(((function()
          if notes[i + 1].shape == NoteShape.Virga then
            return Neumes.FusedGlyphKind.Virga
          else
            return Neumes.FusedGlyphKind.Punctum
          end
        end)()), {
          notes[i + 1]
        })
        break
      end
      local shift = interval(i)
      if shift ~= 0 and i + 1 == #notes - 1 then
        local rest = { }
        for k = i + 1, #notes do
          rest[#rest + 1] = notes[k]
        end
        add(((function()
          if shift < 0 then
            return Neumes.FusedGlyphKind.Flexus
          else
            return Neumes.FusedGlyphKind.Pes
          end
        end)()), rest)
        break
      end
      if previousInterval >= 0 and shift < 0 and interval(i + 1) > 0 then
        if i + 2 == #notes - 1 then
          local rest = { }
          for k = i + 1, #notes do
            rest[#rest + 1] = notes[k]
          end
          add(Neumes.FusedGlyphKind.Porrectus, rest)
          break
        end
        add(Neumes.FusedGlyphKind.Flexus, {
          notes[i + 1],
          notes[i + 2]
        })
        previousInterval = interval(i + 1)
        i = i + 2
        _continue_0 = true
        break
      end
      add(Neumes.FusedGlyphKind.Punctum, {
        notes[i + 1]
      })
      previousInterval = shift
      i = i + 1
      _continue_0 = true
    until true
    if not _continue_0 then
      break
    end
  end
  return pieces
end
local setFinalTrailingSpace
setFinalTrailingSpace = function(ctxt, neumes, finalTrailingSpace)
  if #neumes > 0 then
    if not (type(finalTrailingSpace) == "table" and finalTrailingSpace.isDefault) then
      local last = neumes[#neumes]
      last.trailingSpace = finalTrailingSpace
      last.keepWithNext = true
      local value
      if js.is_callable(finalTrailingSpace) then
        value = finalTrailingSpace(ctxt)
      else
        value = finalTrailingSpace
      end
      if value > 0 then
        last.allowLineBreakBeforeNext = true
        last.keepWithNext = true
      end
    end
  end
end
local commentMask = "\u{FDD0}"
local areaTagRegex = R.compile([==[<(\/)?(eu|nlba)>]==], "g")
local clearRegex = R.compile([==[<\s*clear\s*\/?\s*>]==], "g")
local protrusionRegex = R.compile([==[<\s*pr\s*(?::\s*(\d*\.?\d+|\d+\.)\s*)?\/?\s*>]==], "g")
local escapeSource = "\\$(" .. escapedCharSource .. ")"
local escapeRegex = R.compile(escapeSource, "g")
local smallCapsSource = "%[^%\\s][^%\\n]*%(?=[^\\n%(]*\\()"
local commentSource = "%[^\\n]*\\n?"
local commentRegex = R.compile(("<sp>[^<]*?<\\/sp>|<v>[\\s\\S]*?<\\/v>|" .. smallCapsSource .. "|" .. escapeSource .. "|(<alt>[\\s\\S]*?<\\/alt>)|(\\((?:\\$[\\s\\S]|[^)$])*\\)?)|(" .. commentSource .. "|\\uFEFF)"), "g")
local notesMaskRegex = R.compile((escapeSource .. "|(%(?:\\$[^\\n]|[^\\n)$])*|\\n)"), "g")
local commentMaskRegex = R.compile([==[\uFDD0]==], "g")
local nonEmptyMaskedRegex = R.compile([==[[^\s\uFDD0]]==], "")
local syllablesRegex = R.compile([==[(?=[^\s\uFDD0])((?:<v>[\s\S]*?<\/v>|<alt>[\s\S]*?<\/alt>|<sp>[^<]*?<\/sp>|[^(])*)(?:\(?([^)]*)\)?)?]==], "g")
local altTranslationRegex = R.compile([==[<alt>(.*?)<\/alt>|\[(alt:)?(.*?)\]]==], "g")
local lyricLineRegex = R.compile([==[(<verseNum(?:\s*\/>|>[\s\S]*?<\/verseNum>)(?:<\/[a-z]+>)*\s*)|(<v>[\s\S]*?<\/v>|<alt>[\s\S]*?<\/alt>)|(<sp>[^<]*?<\/sp>|<[^<>]*>)|([\s+-]+)|([\s\S])]==], "gi")
local leadingControlsRegex = R.compile(("^(?:" .. (areaTagRegex.source .. "|" .. clearRegex.source .. "|" .. protrusionRegex.source) .. ")*"), "")
local notationsRegex = R.compile([==[z0|z[+-]?|Z[+-]?|((?:::|:\?|[,`](?:0\?|\?0?)|\^0?|`0?|,0|[,;][1-8]?|:)['_]*)|(?:[cf]|[cf]b|treble-?|xp-?)[1-5](?:@[cf]b?[1-5])?|\[nocustos\]|\/[0!]|\/\[-?(?:\.\d+|\d+(?:\.\d*)?)\]|\/+| |\!|\[\[|\[[^\[\]]*\]|\]\]?|<\/?nlba>|@\[|(?:-|@(?![cf]b?[1-5]))?[a-npA-NP](?:[oOwWvVrRsxXyY#~\+>_\.'0-9|=q?]|<(?!\/?nlba>)|\[(?!\[)[^\]]*\]?)*|\{([^}]+)\}?]==], "g")
local noteMarkRegex = R.compile([==[^(?:\[\[|\]\]?|<\/?nlba>|@\[|\[[^\[\]]*\])$]==], "")
local bracketedCommandRegex = R.compile([==[^([a-z]+):(.*)]==], "")
local secondClefRegex = R.compile([==[^((?:[cf]|[cf]b|treble-?|xp-?)[1-5])@([cf])(b?)([1-5])$]==], "")
local braceSpecRegex = R.compile([==[([ou])(b|cb|cba):([01])(?:([{}])|;([^\]]+))]==], "")
local slurRegex = R.compile([==[^([ou])slur:([012])(?:;([^,]+),(.+)|([{}]))$]==], "")
local ledgerLineRegex = R.compile([==[^([ou])ll:(?:([01])|(\})|([^;{]+)([;{])(.+))$]==], "")
local episemaTuningRegex = R.compile([==[^([ou])h(?::(m|[ou]?[lh])?([+-][^{}]+)?)?([{}])?$]==], "")
local headerEndRegex = R.compile([==[(?:^\uFEFF?|\n)[ \t]*(%%+)[ \t\r]*(\n|$)(?:[ \t\r]*\n)*]==], "g")
local headerEndLineRegex = R.compile([==[^\s*%%+\s*$]==], "")
local headerStartRegex = R.compile([==[^\uFEFF?(?:[ \t\r]*(?:[%#][^\n]*)?\n)*[ \t]*[\w-_.]+[ \t]*:]==], "")
local headerLineRegex = R.compile([==[^[ \t]*([\w-_.]+)[ \t]*:\s*(.*?)(;;?[ \t]*(?:%.*)?)?$]==], "i")
local headerValueEndRegex = R.compile([==[^(.*?);;?[ \t]*(?:%.*)?$]==], "")
local headerEscapedLineRegex = R.compile([==[^[ \t]*([\w-_.]+)[ \t]*:\s*((?:\$[\s\S]?|[^$])*?)(;;?[ \t]*(?:%.*)?)?$]==], "i")
local headerEscapedValueEndRegex = R.compile([==[^((?:\$[\s\S]?|[^$])*?);;?[ \t]*(?:%.*)?$]==], "")
local headerNotValueRegex = R.compile([==[^[ \t]*(?:[\w-_.]+[ \t]*:|[%#])]==], "i")
local headerCommentRegex = R.compile([==[^%.*]==], "")
punctuationRegex = R.compile([==[^[!-/:-@[-`{-~\u00a1-\u00bf\u2010-\u205e]]==], "")
local styleTagRegex = R.compile([==[<v>[\s\S]*?<\/v>|<sp>[^<]*?<\/sp>|<(\/)?(i|b|tt|sc|ul|c)>]==], "g")
local closingStyleTagsRegex = R.compile([==[<\/(?:i|b|tt|sc|ul|c)>]==], "g")
local wordEndRegex = R.compile([==[(<v>[\s\S]*?<\/v>|<alt>[\s\S]*?<\/alt>|<sp>[^<]*?<\/sp>)|\)((?:<\/(?:eu|nlba|i|b|tt|sc|ul|c)>)*)\s(?=[^\)]*(?:\(|$))]==], "g")
local splitContextRegex = R.compile([==[[\s()<>%$\uFEFF]]==], "")
local splitAfterRegex = R.compile([==[[)<>%$]]==], "")
local carriedStyles = {
  "i",
  "b",
  "tt",
  "sc",
  "ul",
  "c"
}
local romanModeNumbers = {
  "i",
  "ii",
  "iii",
  "iv",
  "v",
  "vi",
  "vii",
  "viii"
}
lastMasked = {
  gabc = "",
  masked = ""
}
maskGabc = function(gabc)
  if gabc ~= lastMasked.gabc then
    lastMasked = {
      gabc = gabc,
      masked = maskGabcNow(gabc)
    }
  end
  return lastMasked.masked
end
maskGabcNow = function(gabc)
  return R.replace(commentRegex, gabc, function(m)
    local escaped, alt, notes, comment = m[1], m[2], m[3], m[4]
    if escaped then
      return escapeChar(escaped)
    elseif alt then
      return R.replace(escapeRegex, alt, function(em)
        return escapeChar(em[1])
      end)
    elseif notes then
      return R.replace(notesMaskRegex, notes, function(nm)
        if nm[1] then
          return escapeChar(nm[1])
        else
          return string.rep(commentMask, js.length16(nm.text))
        end
      end)
    elseif comment then
      return string.rep(commentMask, js.length16(comment))
    else
      return m.text
    end
  end)
end
isEmptyWord = function(word)
  return isEmptyMaskedWord(maskGabc(word))
end
isEmptyMaskedWord = function(masked)
  return not R.test(nonEmptyMaskedRegex, masked)
end
findHeaderEnd = function(gabc)
  local last = 0
  local result = nil
  while true do
    local m = R.exec_at(headerEndRegex, gabc, last)
    if not (m) then
      break
    end
    if (m[1] == "%%" and js.truthy(m[2])) or R.test(headerStartRegex, gabc) then
      result = m
      break
    end
    last = m.endpos
    if m.endpos == m.index then
      last = last + 1
    end
  end
  return result
end
matchHeaderLine = function(line)
  local match = R.exec_at(headerLineRegex, line, 0)
  if match and match[1] == "lyric-line" then
    return R.exec_at(headerEscapedLineRegex, line, 0)
  else
    return match
  end
end
local multiLineHeaderValue
multiLineHeaderValue = function(lines, startIndex, escaped)
  if escaped == nil then
    escaped = false
  end
  local values = { }
  local i = startIndex + 1
  while i < #lines do
    if R.test(headerNotValueRegex, lines[i + 1]) then
      break
    end
    local match = R.exec_at(((function()
      if escaped then
        return headerEscapedValueEndRegex
      else
        return headerValueEndRegex
      end
    end)())), lines[i + 1], 0
    if match then
      values[#values + 1] = match[1]
      return {
        values = values,
        ["end"] = i
      }
    end
    values[#values + 1] = lines[i + 1]
    i = i + 1
  end
  return nil
end
local readHeaderField
readHeaderField = function(lines, i)
  local match = matchHeaderLine(lines[i + 1])
  if not (match) then
    return nil
  end
  return {
    match = match,
    multiLine = ((function()
      if match[3] then
        return nil
      else
        return multiLineHeaderValue(lines, i, match[1] == "lyric-line")
      end
    end)())
  }
end
camelCaseKey = function(key)
  return R.replace((R.compile([==[-([a-z])]==], "g")), key, function(m)
    return js.upper(m[1])
  end)
end
headerLines = function(key, value)
  if js.includes16(value, "\n") then
    return js.split16(tostring(key) .. ": " .. tostring(value) .. ";;", "\n")
  else
    return {
      tostring(key) .. ": " .. tostring(value) .. ";"
    }
  end
end
GabcHeader = oop.extend(nil, {
  init = function(self, text)
    if type(text) ~= "string" then
      text = ""
    end
    self.comments = { }
    self.cValues = { }
    self.original = ""
    local match = findHeaderEnd(text)
    if match then
      local txtHeader = js.slice16(text, 0, match.index + js.length16(match.text))
      self.original = txtHeader
      txtHeader = js.replace_literal(txtHeader, "\u{FEFF}", "", false)
      local lines = js.split16(txtHeader, "\n")
      local i = 1
      while i <= #lines do
        local line = lines[i]
        local field = readHeaderField(lines, i - 1)
        local m = field and field.match
        if m then
          local key = camelCaseKey(m[1])
          local value = m[2]
          local multiLine = field.multiLine
          if multiLine then
            local joined = {
              value
            }
            local _list_0 = multiLine.values
            for _index_0 = 1, #_list_0 do
              local v = _list_0[_index_0]
              joined[#joined + 1] = v
            end
            value = table.concat(joined, "\n")
            i = multiLine["end"] + 1
          end
          if self[m[1]] then
            local arrayName = m[1] .. "Array"
            if not (self[arrayName]) then
              self[arrayName] = {
                self[m[1]]
              }
            end
            self[arrayName][#self[arrayName] + 1] = value
          else
            self[m[1]] = value
          end
          if key ~= m[1] then
            self[key] = self[m[1]]
          end
        else
          local cm = R.exec_at(headerCommentRegex, line, 0)
          if cm then
            if not (R.test(headerEndLineRegex, line)) then
              local m2 = matchHeaderLine(js.slice16(line, 1))
              if m2 then
                local key = camelCaseKey(m2[1])
                self.cValues[m2[1]] = m2[2]
                if key ~= m2[1] then
                  self.cValues[key] = m2[2]
                end
              else
                self.comments[i] = line
              end
            end
          end
        end
        i = i + 1
      end
    end
  end
})
GabcHeader.getLength = function(gabc)
  local match = findHeaderEnd(gabc)
  if match then
    return match.index + js.length16(match.text)
  else
    return 0
  end
end
headerAnnotations = setmetatable({ }, {
  __mode = "k"
})
punctuationAtStart = function(text)
  return R.test(punctuationRegex, text)
end
headerTextValue = function(value)
  if not (value) then
    return ""
  end
  return js.trim16((R.replace((R.compile([==[\s+]==], "g")), value, " ")))
end
elementCountForNotations = function(items)
  local sum = 0
  for _index_0 = 1, #items do
    local item = items[_index_0]
    sum = sum + ((function()
      if item.notes then
        return #item.notes
      else
        return 1
      end
    end)())
  end
  return sum
end
hasAreas = function(areas)
  return js.truthy(areas.euouae) or js.truthy(areas.noLineBreak)
end
mergeAreas = function(a, b)
  local areas = { }
  for k, v in pairs(a) do
    areas[k] = v
  end
  local _list_0 = {
    "euouae",
    "noLineBreak"
  }
  for _index_0 = 1, #_list_0 do
    local name = _list_0[_index_0]
    if b[name] then
      local merged = { }
      if a[name] then
        for k, v in pairs(a[name]) do
          merged[k] = v
        end
      end
      for k, v in pairs(b[name]) do
        merged[k] = v
      end
      areas[name] = merged
    end
  end
  return areas
end
local noMarksForNext = {
  noteMarks = { },
  areas = { }
}
hasMarks = function(marks)
  return #marks.noteMarks > 0 or hasAreas(marks.areas) or js.truthy(marks.episemaBlocks and (marks.episemaBlocks.above or marks.episemaBlocks.below))
end
openStylesKey = function(openStyles)
  if openStyles == nil then
    openStyles = { }
  end
  local any = false
  for _index_0 = 1, #openStyles do
    local styles = openStyles[_index_0]
    if #styles > 0 then
      any = true
    end
  end
  if not (any) then
    return ""
  end
  local parts = { }
  for _index_0 = 1, #openStyles do
    local styles = openStyles[_index_0]
    parts[#parts + 1] = table.concat(styles, " ")
  end
  local s = table.concat(parts, "|")
  s = R.replace((R.compile([==[\|+$]==], "")), s, "")
  return s
end
openStylesAfter = function(openStyles, text)
  if #openStyles == 0 and not js.includes16(text, "<") then
    return { }
  end
  local open = { }
  for _index_0 = 1, #openStyles do
    local style = openStyles[_index_0]
    open[style] = true
  end
  local _list_0 = R.exec_all(styleTagRegex, text)
  for _index_0 = 1, #_list_0 do
    local _continue_0 = false
    repeat
      local m = _list_0[_index_0]
      if not (m[2]) then
        _continue_0 = true
        break
      end
      if m[1] then
        open[m[2]] = nil
      else
        open[m[2]] = true
      end
      _continue_0 = true
    until true
    if not _continue_0 then
      break
    end
  end
  local out = { }
  for _index_0 = 1, #carriedStyles do
    local style = carriedStyles[_index_0]
    if open[style] then
      out[#out + 1] = style
    end
  end
  return out
end
openStylesAfterLines = function(openStyles, lines)
  if openStyles == nil then
    openStyles = { }
  end
  local out = { }
  local n = math.max(#lines, #openStyles)
  for i = 1, n do
    if i <= #lines then
      out[i] = openStylesAfter((openStyles[i] or { }), lines[i])
    else
      out[i] = openStyles[i]
    end
  end
  return out
end
openingTags = function(openStyles)
  local tags = { }
  for _index_0 = 1, #openStyles do
    local style = openStyles[_index_0]
    tags[#tags + 1] = "<" .. tostring(style) .. ">"
  end
  return table.concat(tags)
end
replaceLyricTies = function(ctxt, text)
  local lyricTieSpecial = LyricTieSpecials[ctxt.lyricTie]
  local lyricTie = (lyricTieSpecial and ctxt.specials[lyricTieSpecial]) or " "
  return R.replace((R.compile([==[(^|<\/sp>)([\s\S]*?)($|<sp>)]==], "g")), text, function(m)
    local pre, main, post = m[1], m[2], m[3]
    local inner = R.replace((R.compile([==[(<v>[\s\S]*?<\/v>|<alt>[\s\S]*?<\/alt>|\[[^\]]*\])|~]==], "g")), main, function(im)
      if im[1] then
        return R.replace((R.compile([==[~]==], "g")), im[1], " ")
      else
        return lyricTie
      end
    end)
    return pre .. inner .. post
  end)
end
local headerLinesFor = headerLines
readSource = function(gabcSource)
  local headerLength = GabcHeader.getLength(gabcSource)
  return {
    headerLength = headerLength,
    nabcLines = getNabcLines(gabcSource, headerLength),
    lyricLines = getLyricLines(gabcSource, headerLength),
    notations = js.slice16(gabcSource, headerLength)
  }
end
getNabcLines = function(gabc, headerLength)
  if headerLength == nil then
    headerLength = GabcHeader.getLength(gabc)
  end
  if not headerLength then
    return 0
  end
  local value = GabcHeader.new(js.slice16(gabc, 0, headerLength))["nabc-lines"]
  local n = JS_parseInt(value)
  if n and n > 0 then
    return n
  else
    return 0
  end
end
JS_parseInt = function(value)
  if not (value) then
    return 0
  end
  return js.parseint(js.trim16(value))
end
getLyricLines = function(gabc, headerLength)
  if headerLength == nil then
    headerLength = GabcHeader.getLength(gabc)
  end
  local lyricLines = { }
  if not headerLength then
    return lyricLines
  end
  local lines = { }
  local starts = { }
  local start = 0
  local _list_0 = js.split16(js.slice16(gabc, 0, headerLength), "\n")
  for _index_0 = 1, #_list_0 do
    local line = _list_0[_index_0]
    local bom
    if start == 0 and js.startswith16(line, "\u{FEFF}") then
      bom = 1
    else
      bom = 0
    end
    local body = js.slice16(line, bom)
    if js.endswith16(body, "\r") then
      body = js.replace_literal(body, "\r", "", false)
    end
    lines[#lines + 1] = body
    starts[#starts + 1] = start + bom
    start = start + (js.length16(line) + 1)
  end
  local i = 1
  while i <= #lines do
    local _continue_0 = false
    repeat
      local field = readHeaderField(lines, i - 1)
      if not (field) then
        i = i + 1
        _continue_0 = true
        break
      end
      local match, multiLine = field.match, field.multiLine
      if match[1] == "lyric-line" then
        local text = match[2]
        local first = starts[i] + js.length16(lines[i]) - js.length16(text) - js.length16(match[3] or "")
        local indices = { }
        for k = 0, js.length16(text) - 1 do
          indices[#indices + 1] = first + k
        end
        if multiLine then
          for j = 1, #multiLine.values do
            local value = multiLine.values[j]
            local lineStart = starts[i + j]
            text = text .. "\n" .. value
            indices[#indices + 1] = lineStart - 1
            for k = 0, js.length16(value) - 1 do
              indices[#indices + 1] = lineStart + k
            end
          end
        end
        if js.trim16(text) ~= "" then
          local maskedText = R.replace(escapeRegex, text, function(m)
            return escapeChar(m[1])
          end)
          lyricLines[#lyricLines + 1] = {
            text = maskedText,
            indices = indices
          }
        end
      end
      if multiLine then
        i = multiLine["end"] + 1
      end
      i = i + 1
      _continue_0 = true
    until true
    if not _continue_0 then
      break
    end
  end
  return lyricLines
end
splitLyricLine = function(ctxt, line)
  local syllables = { }
  local syllable = nil
  local _list_0 = R.exec_all(lyricLineRegex, line.text)
  for _index_0 = 1, #_list_0 do
    local _continue_0 = false
    repeat
      local m = _list_0[_index_0]
      local allText, breaks, char = m.text, m[4], m[5]
      if breaks ~= nil then
        if syllable then
          if R.test((R.compile([==[\s]==], "")), breaks) then
            syllable.breakAfter = " "
          elseif js.includes16(breaks, "-") then
            syllable.breakAfter = "-"
          else
            syllable.breakAfter = "+"
          end
          syllables[#syllables + 1] = syllable
          syllable = nil
        end
        _continue_0 = true
        break
      end
      if not (syllable) then
        syllable = {
          text = "",
          raw = "",
          index = line.indices[m.index + 1],
          breakAfter = ""
        }
      end
      syllable.raw = syllable.raw .. allText
      syllable.text = syllable.text .. ((function()
        if char == "_" then
          return " "
        else
          return allText
        end
      end)())
      _continue_0 = true
    until true
    if not _continue_0 then
      break
    end
  end
  if syllable then
    syllables[#syllables + 1] = syllable
  end
  for _index_0 = 1, #syllables do
    local s = syllables[_index_0]
    s.text = replaceLyricTies(ctxt, s.text)
  end
  local result = { }
  for _index_0 = 1, #syllables do
    local s = syllables[_index_0]
    local text
    if s.raw == "_" then
      text = ""
    else
      text = s.text .. ((function()
        if s.breakAfter == "-" then
          return "-"
        else
          return ""
        end
      end)())
    end
    result[#result + 1] = {
      text = text,
      index = s.index,
      lyricType = LyricType.SingleSyllable
    }
  end
  local word = { }
  for i = 1, #result do
    local _continue_0 = false
    repeat
      local lyric = result[i]
      if lyric.text ~= "" then
        word[#word + 1] = lyric
      end
      if i < #result and (syllables[i].breakAfter == "+" or syllables[i].breakAfter == "-") then
        _continue_0 = true
        break
      end
      for k = 1, #word do
        if #word == 1 then
          word[k].lyricType = LyricType.SingleSyllable
        elseif k == 1 then
          word[k].lyricType = LyricType.BeginningSyllable
        elseif k == #word then
          word[k].lyricType = LyricType.EndingSyllable
        else
          word[k].lyricType = LyricType.MiddleSyllable
        end
      end
      word = { }
      _continue_0 = true
    until true
    if not _continue_0 then
      break
    end
  end
  return result
end
applyLyricLines = function(ctxt, mappings, lyricLines)
  if #lyricLines == 0 then
    return 
  end
  local slots = { }
  for _index_0 = 1, #mappings do
    local mapping = mappings[_index_0]
    local _list_0 = (mapping.lyricSlots or { })
    for _index_1 = 1, #_list_0 do
      local slot = _list_0[_index_1]
      slots[#slots + 1] = slot
    end
  end
  local lines = { }
  for _index_0 = 1, #lyricLines do
    local line = lyricLines[_index_0]
    lines[#lines + 1] = splitLyricLine(ctxt, line)
  end
  local openStyles = { }
  for i = 1, #lines do
    openStyles[i] = { }
  end
  for s = 1, #slots do
    local notation, notations = slots[s].notation, slots[s].notations
    local oldLyrics = { }
    local lyrics = { }
    local _list_0 = notation.lyrics
    for _index_0 = 1, #_list_0 do
      local lyric = _list_0[_index_0]
      if lyric.fromLyricLine then
        oldLyrics[#oldLyrics + 1] = lyric
      else
        lyrics[#lyrics + 1] = lyric
      end
    end
    local last = -1
    for k = 1, #lines do
      if lines[k][s] and lines[k][s].text ~= "" then
        last = k
      end
    end
    local lyricFor
    lyricFor = function(key, lyricIndex, text, lyricType, index, opening)
      if opening == nil then
        opening = ""
      end
      local found = nil
      for _index_0 = 1, #oldLyrics do
        local lyric = oldLyrics[_index_0]
        if lyric.lyricLineKey == key and lyric.lyricIndex == lyricIndex then
          found = lyric
          break
        end
      end
      if found then
        local moved = index - found.lyricLineIndex
        found.sourceIndex = found.sourceIndex - moved
        if found.verseNumber then
          found.verseNumber.sourceIndex = found.verseNumber.sourceIndex - moved
        end
      else
        found = createLyric(ctxt, text, lyricType, notation, notations, index, opening)
        found.sourceIndex = -found.sourceIndex
        if found.verseNumber then
          found.verseNumber.sourceIndex = -found.verseNumber.sourceIndex
        end
        found.fromLyricLine = true
        found.lyricLineKey = key
        found.lyricIndex = lyricIndex
      end
      found.lyricLineIndex = index
      return found
    end
    if last >= 0 then
      local firstLyric = { }
      for i = 1, math.min(1, #lyrics) do
        firstLyric[#firstLyric + 1] = lyrics[i]
      end
      lyrics = firstLyric
      local index = lines[last][s].index
      if #lyrics == 0 then
        lyrics[#lyrics + 1] = lyricFor("\\0", 0, "", LyricType.SingleSyllable, index)
      end
      for k = 1, last do
        local syllable = lines[k][s] or {
          text = "",
          index = index,
          lyricType = LyricType.SingleSyllable
        }
        local opening = openingTags(openStyles[k])
        openStyles[k] = openStylesAfter(openStyles[k], syllable.text)
        local key = table.concat({
          syllable.text,
          js.jsstring(syllable.lyricType),
          opening
        }, "\\0")
        lyrics[#lyrics + 1] = lyricFor(key, k, syllable.text, syllable.lyricType, syllable.index, opening)
      end
    end
    local changed = #lyrics ~= #notation.lyrics
    if not (changed) then
      for i = 1, #lyrics do
        if lyrics[i] ~= notation.lyrics[i] then
          changed = true
        end
      end
    end
    if changed then
      notation.lyrics = lyrics
      notation.needsLayout = true
    end
  end
end
splitNabc = function(data, nabcLines)
  local gabc = { }
  local cuts = { }
  local parts = { }
  local part = nil
  local lastGabc = ""
  local index = 0
  local snippets = js.split16(data, "|")
  for i = 1, #snippets do
    local snippet = snippets[i]
    local state = (i - 1) % (nabcLines + 1)
    if state == 0 then
      if i > 1 and js.trim16(lastGabc) ~= "" and js.trim16(snippet) ~= "" then
        cuts[#cuts + 1] = #table.concat(gabc)
        gabc[#gabc + 1] = "/"
      elseif i > 1 then
        gabc[#gabc + 1] = commentMask
      end
      if js.trim16(snippet) ~= "" or not part then
        part = {
          index = index,
          ["end"] = index + js.length16(snippet),
          nabc = { }
        }
        parts[#parts + 1] = part
      end
      if js.trim16(snippet) ~= "" then
        lastGabc = snippet
      end
      gabc[#gabc + 1] = snippet
    else
      gabc[#gabc + 1] = string.rep(commentMask, js.length16(snippet) + 1)
      part.nabc[state] = joinNabc(part.nabc[state], snippet)
    end
    index = index + (js.length16(snippet) + 1)
  end
  for _index_0 = 1, #parts do
    local p = parts[_index_0]
    for v = 1, #p.nabc do
      p.nabc[v] = p.nabc[v] or ""
    end
  end
  local filtered = { }
  for _index_0 = 1, #parts do
    local p = parts[_index_0]
    if #p.nabc > 0 then
      filtered[#filtered + 1] = p
    end
  end
  return {
    gabc = table.concat(gabc),
    cuts = cuts,
    parts = filtered
  }
end
joinNabc = function(first, second)
  if first and second then
    return first .. "/" .. second
  else
    return (first or "") .. second
  end
end
applyHeader = function(score, ctxt, header, options)
  if options == nil then
    options = { }
  end
  local rawAnnotations = header.annotationArray or {
    header.annotation
  }
  local annotations = { }
  for _index_0 = 1, #rawAnnotations do
    local value = rawAnnotations[_index_0]
    local text = headerTextValue(value)
    if text ~= "" then
      annotations[#annotations + 1] = text
    end
  end
  if #annotations > 1 then
    annotations = {
      annotations[1],
      annotations[2]
    }
  end
  if not score.annotation or headerAnnotations[score.annotation] then
    local annotation = nil
    if #annotations > 0 then
      if options.annotation ~= false then
        if #annotations == 1 then
          annotation = Annotation.new(ctxt, annotations[1])
        else
          annotation = Annotations.new(ctxt, unpack(annotations))
        end
      end
    elseif options.mode ~= false then
      local mode = modeText(ctxt, headerTextValue(header.mode), headerTextValue(header["mode-modifier"]), headerTextValue(header["mode-differentia"]))
      if mode ~= "" then
        annotation = Annotation.new(ctxt, mode)
      end
    end
    if annotation then
      headerAnnotations[annotation] = true
    end
    score.annotation = annotation
  end
  local staffLineCount = js.parseint(headerTextValue(header["staff-lines"]))
  if options.staffLines ~= false and staffLineCount and staffLineCount >= 2 and staffLineCount <= 5 and staffLineCount ~= score.staffLineCount then
    score.staffLineCount = staffLineCount
    local _list_0 = score.notations
    for _index_0 = 1, #_list_0 do
      local notation = _list_0[_index_0]
      notation.needsLayout = true
    end
  end
  local language = nil
  if options.language ~= false then
    language = languagesByName[js.lower(headerTextValue(header.language))]
  end
  if options.legacy then
    language = languagesByCenteringScheme[js.lower(headerTextValue(header["centering-scheme"]))] or language
  end
  if language then
    score.language = language
    local _list_0 = score.notations
    for _index_0 = 1, #_list_0 do
      local notation = _list_0[_index_0]
      score:updateLanguage(notation)
    end
  end
  if options.legacy then
    local initialStyle = headerTextValue(header["initial-style"])
    if R.test((R.compile([==[^[012]$]==], "")), initialStyle) then
      score.useDropCap = initialStyle ~= "0"
      score:recreateDropCap(ctxt)
    end
  end
  score.needsLayout = true
end
languagesByName = { }
languagesByName.latin = languages.latin
languagesByName.la = languages.latin
languagesByName.lat = languages.latin
languagesByName.english = languages.english
languagesByName.en = languages.english
languagesByName.eng = languages.english
languagesByName.spanish = languages.spanish
languagesByName["español"] = languages.spanish
languagesByName.es = languages.spanish
languagesByName.spa = languages.spanish
local _list_0 = {
  "church slavonic",
  "church slavic",
  "old church slavonic",
  "old slavonic",
  "old bulgarian",
  "slavic",
  "cu",
  "chu",
  "polish",
  "pl",
  "pol",
  "czech",
  "cs",
  "ces",
  "cze",
  "slovak",
  "sk",
  "slk",
  "slo"
}
for _index_0 = 1, #_list_0 do
  local name = _list_0[_index_0]
  languagesByName[name] = languages.churchSlavonic
end
languagesByName.hungarian = languages.hungarian
languagesByName.hu = languages.hungarian
languagesByName.hun = languages.hungarian
languagesByCenteringScheme = {
  latine = languages.latin,
  english = languages.english
}
modeText = function(ctxt, mode, modifier, differentia)
  if modifier == nil then
    modifier = ""
  end
  if differentia == nil then
    differentia = ""
  end
  if mode == "" then
    return ""
  end
  local number
  if R.test((R.compile([==[^[1-8]]==], "")), mode) then
    number = js.parseint(js.charat16(mode, 0))
  else
    number = 0
  end
  if number and number > 0 then
    local roman = romanModeNumbers[number]
    local prefix
    if ctxt.modeNumberSystem == "arabic" then
      prefix = js.charat16(mode, 0)
    elseif ctxt.modeNumberSystem == "roman-minuscule" then
      prefix = roman
    else
      prefix = js.upper(roman)
    end
    mode = prefix .. js.slice16(mode, 1)
  end
  local _list_1 = {
    modifier,
    differentia
  }
  for _index_0 = 1, #_list_1 do
    local part = _list_1[_index_0]
    if part ~= "" then
      mode = mode .. ((function()
        if punctuationAtStart(part) then
          return ""
        else
          return " "
        end
      end)()) .. part
    end
  end
  return mode
end
splitWordsAfresh = function(source)
  local words = { }
  local maskedWords = { }
  local starts = { }
  local start = 0
  local _list_1 = js.split16(maskWordEnds(maskGabc(source)), "\n")
  for _index_0 = 1, #_list_1 do
    local maskedWord = _list_1[_index_0]
    words[#words + 1] = js.slice16(source, start, start + js.length16(maskedWord))
    maskedWords[#maskedWords + 1] = maskedWord
    starts[#starts + 1] = start
    start = start + (js.length16(maskedWord) + 1)
  end
  return {
    source = source,
    words = words,
    maskedWords = maskedWords,
    starts = starts
  }
end
maskWordEnds = function(masked)
  return R.replace(wordEndRegex, masked, function(m)
    local text, closingTags = m[1], m[2]
    if text then
      return R.replace((R.compile([==[\n]==], "g")), text, " ")
    else
      return ")" .. closingTags .. "\n"
    end
  end)
end
splitMaskedWords = function(gabcNotations, last)
  if last and last.source == gabcNotations then
    return last
  end
  return splitWordsAfresh(gabcNotations)
end
splitWords = function(gabcNotations)
  return splitMaskedWords(gabcNotations).words
end
nonEmptyWords = function(allWords, maskedWords)
  local words = { }
  local starts = { }
  local start = 0
  for i = 1, #allWords do
    local keep = false
    if maskedWords then
      keep = not isEmptyMaskedWord(maskedWords[i])
    else
      keep = not isEmptyWord(allWords[i])
    end
    if keep then
      words[#words + 1] = allWords[i]
      starts[#starts + 1] = start
    end
    start = start + (js.length16(allWords[i]) + 1)
  end
  return {
    words = words,
    starts = starts
  }
end
parseWord = function(gabcWord)
  local syllables = { }
  local maskedWord = maskGabc(gabcWord)
  local _list_1 = R.exec_all(syllablesRegex, maskedWord)
  for _index_0 = 1, #_list_1 do
    local match = _list_1[_index_0]
    local lyricsText = js.trim16(js.slice16(gabcWord, match.index, match.index + js.length16(match[1])))
    local lyrics = js.split16(lyricsText, "|")
    local notations
    if match[2] == nil then
      notations = nil
    else
      notations = js.slice16(gabcWord, match.index + js.length16(match[1]) + 1, match.index + js.length16(match[1]) + 1 + js.length16(match[2]))
    end
    syllables[#syllables + 1] = {
      notations = notations,
      lyrics = lyrics
    }
  end
  return syllables
end
setAutomaticLeanings = function(notes)
  local run = { }
  local leaning = nil
  local rising = 0
  local count = 0
  local unison = true
  local previous = nil
  local endRun
  endRun = function()
    local runLeaning = leaning
    if not (runLeaning) then
      if unison and (count > 1 or (count == 1 and rising == 0)) then
        runLeaning = "unison"
      elseif rising > 0 then
        runLeaning = "ascending"
      else
        runLeaning = "descending"
      end
    end
    for _index_0 = 1, #run do
      local note = run[_index_0]
      note.automaticLeaning = runLeaning
    end
    run = { }
    unison = true
  end
  for _index_0 = 1, #notes do
    local note = notes[_index_0]
    local isInclinatum = note.shape == NoteShape.Inclinatum
    local isLiquescent = isInclinatum and band(note.liquescent, bor(LiquescentType.Small, bor(LiquescentType.Ascending, LiquescentType.Descending))) ~= 0
    local step
    if previous then
      step = js.jssign(note.staffPosition - previous.staffPosition)
    else
      step = 0
    end
    note.automaticLeaning = nil
    if isInclinatum and not note.leaning and not isLiquescent then
      if leaning then
        note.automaticLeaning = leaning
      else
        rising = rising + step
        if step ~= 0 and count > 0 then
          unison = false
        end
        run[#run + 1] = note
      end
      count = count + 1
    else
      if isLiquescent then
        unison = false
        leaning = "descending"
      elseif isInclinatum then
        leaning = note.leaning
      end
      if #run > 0 then
        if not (isInclinatum) then
          rising = rising + step
        end
        endRun()
      end
      if isInclinatum then
        count = count + 1
      else
        rising = 0
        count = 0
        unison = true
        leaning = nil
      end
    end
    previous = note
  end
  if #run > 0 then
    return endRun()
  end
end
markBracketStart = function(note)
  note.bracketStart = true
end
markNoLineBreakStart = function(element)
  local merged = { }
  if element.noLineBreak then
    for k, v in pairs(element.noLineBreak) do
      merged[k] = v
    end
  end
  merged.start = true
  element.noLineBreak = merged
end
markAutoFusionStart = function(note)
  local merged = { }
  if note.autoFusion then
    for k, v in pairs(note.autoFusion) do
      merged[k] = v
    end
  end
  merged.start = true
  note.autoFusion = merged
end
setAreaBoundaries = function(items, areas)
  local _list_1 = {
    "euouae",
    "noLineBreak"
  }
  for _index_0 = 1, #_list_1 do
    local _continue_0 = false
    repeat
      local name = _list_1[_index_0]
      local area = areas[name]
      if not (area) then
        _continue_0 = true
        break
      end
      if area.start then
        local merged = { }
        if items[1][name] then
          for k, v in pairs(items[1][name]) do
            merged[k] = v
          end
        end
        merged.start = true
        items[1][name] = merged
      end
      if area["end"] then
        local last = items[#items]
        local merged = { }
        if last[name] then
          for k, v in pairs(last[name]) do
            merged[k] = v
          end
        end
        merged["end"] = true
        last[name] = merged
      end
      _continue_0 = true
    until true
    if not _continue_0 then
      break
    end
  end
end
readSyllableControls = function(text, areas)
  local printedText = R.replace(areaTagRegex, text, function(m)
    local area
    if m[2] == "eu" then
      area = "euouae"
    else
      area = "noLineBreak"
    end
    local merged = { }
    if areas[area] then
      for k, v in pairs(areas[area]) do
        merged[k] = v
      end
    end
    merged[(function()
      if m[1] then
        return "end"
      else
        return "start"
      end
    end)()] = true
    areas[area] = merged
    return ""
  end)
  printedText = R.replace(clearRegex, printedText, "")
  printedText = R.replace(protrusionRegex, printedText, "")
  if printedText ~= text and js.trim16(printedText) == "" then
    return ""
  else
    return printedText
  end
end
lyricTextIndex = function(ctxt, lyric, text, index)
  index = js.length16(R.replace((R.compile([==[\s+]==], "g")), (ctxt.textStyles.lyric.prefix or "") .. js.slice16(text, 0, index), " "))
  local textIndex = 0
  local _list_1 = lyric.spans
  for _index_0 = 1, #_list_1 do
    local span = _list_1[_index_0]
    if index < span.index + js.length16(span.text) then
      return textIndex + math.max(0, index - span.index)
    end
    textIndex = textIndex + js.length16(span.text)
  end
  return textIndex
end
linkTranslation = function(notation, lastTranslationNeumes)
  local last = lastTranslationNeumes[1]
  for i = 1, #notation.translationText do
    local text = notation.translationText[i]
    local lastText
    if last and text.textAnchor == "end" then
      lastText = last.translationText[i]
    else
      lastText = nil
    end
    if lastText then
      lastText.endNeume = notation
    end
  end
  lastTranslationNeumes[1] = notation
end
endTrailingAreas = function(mappings, areas)
  local notations
  if #mappings > 0 then
    notations = mappings[#mappings].notations
  else
    notations = { }
  end
  if #notations == 0 then
    return 
  end
  return setAreaBoundaries(notations, {
    euouae = ((function()
      if areas.euouae and areas.euouae["end"] then
        return {
          ["end"] = true
        }
      else
        return nil
      end
    end)()),
    noLineBreak = ((function()
      if areas.noLineBreak and areas.noLineBreak["end"] then
        return {
          ["end"] = true
        }
      else
        return nil
      end
    end)())
  })
end
createMappingsFromSource = function(ctxt, gabcSource)
  local src = readSource(gabcSource)
  ctxt.nabcLines = src.nabcLines
  ctxt.lyricLines = #src.lyricLines
  local split = splitMaskedWords(src.notations)
  startParsing(ctxt)
  local mappings = createMappingsFromWords(ctxt, split.words, split.maskedWords)
  finishMappings(ctxt, mappings, src.lyricLines)
  return mappings
end
startParsing = function(ctxt)
  ctxt.activeClef = Clef.default()
  ctxt.activeClef:resetAccidentals()
  needToEndBrace = nil
  marksForNext = noMarksForNext
end
finishMappings = function(ctxt, mappings, lyricLines)
  endTrailingAreas(mappings, marksForNext.areas)
  applyLyricLines(ctxt, mappings, lyricLines)
  if #mappings > 0 and #mappings[#mappings].notations > 0 then
    mappings[#mappings].notations[#mappings[#mappings].notations].trailingSpace = 0
  end
end
createMappingsFromWords = function(ctxt, words, maskedWords)
  local mappings = { }
  local lastTranslationNeumes = { }
  local ne = nonEmptyWords(words, maskedWords)
  for i = 1, #ne.words do
    local mapping = createMappingFromWord(ctxt, ne.words[i], ne.starts[i], lastTranslationNeumes)
    if mapping then
      mappings[#mappings + 1] = mapping
    end
  end
  return mappings
end
createMappingFromWord = function(ctxt, word, sourceIndex, lastTranslationNeumes, insertionIndex)
  local matches = R.exec_all(syllablesRegex, (maskGabc(word)))
  local notations = { }
  local currSyllable = 0
  local maskedWord = maskGabc(word)
  local resetAccidentals = false
  local followsMarks = hasMarks(marksForNext)
  local openStylesBefore = marksForNext.openStyles
  local parsedUnderChiRho = js.isa(ctxt.activeClef, ChiRhoClef)
  local lyricSlots = { }
  local trailingAreas = { }
  local closingStyleTags = ""
  local mappingOf
  mappingOf = function()
    local merged = mergeAreas(marksForNext.areas, trailingAreas)
    local nMarks = { }
    for k, v in pairs(marksForNext) do
      nMarks[k] = v
    end
    nMarks.areas = merged
    marksForNext = nMarks
    if closingStyleTags ~= "" then
      marksForNext.openStyles = openStylesAfterLines(marksForNext.openStyles, (js.split16(closingStyleTags, "|")))
    end
    local mapping = ChantMapping.new(word, notations, sourceIndex)
    if hasMarks(marksForNext) or openStylesKey(marksForNext.openStyles) ~= "" then
      mapping.marksForNext = marksForNext
    end
    if followsMarks then
      mapping.followsMarks = true
    end
    if parsedUnderChiRho then
      mapping.parsedUnderChiRho = true
    end
    if openStylesKey(openStylesBefore) ~= "" then
      mapping.openStylesBefore = openStylesBefore
    end
    if #lyricSlots > 0 then
      mapping.lyricSlots = lyricSlots
    end
    return mapping
  end
  if #matches > 0 then
    local lastMatch = matches[#matches]
    local trailingText = R.replace(commentMaskRegex, lastMatch[1], "")
    if lastMatch[2] == nil and readSyllableControls(R.replace(closingStyleTagsRegex, trailingText, ""), trailingAreas) == "" then
      table.remove(matches)
      if R.exec_at((R.compile([==[<\/(?:i|b|tt|sc|ul|c)>]==], "")), trailingText, 0) ~= nil then
        closingStyleTags = trailingText
      end
    else
      trailingAreas = { }
    end
  end
  for j = 1, #matches do
    local _continue_0 = false
    repeat
      local match = matches[j]
      local lyricText = replaceLyricTies(ctxt, R.replace(commentMaskRegex, match[1], ""))
      local alText = { }
      local translationText = { }
      local notationData = match[2]
      local areas = { }
      local printedText = readSyllableControls(lyricText, areas)
      if printedText == "" then
        lyricText = ""
      end
      if currSyllable == 0 and R.test((R.compile([==[[a-z]]==], "i")), printedText) and R.test((R.compile([==[[a-np]]==], "i")), notationData or "undefined") then
        ctxt.activeClef:resetAccidentals()
        resetAccidentals = true
      end
      local notationsSourceIndex = sourceIndex + match.index + js.length16(match[1]) + 1
      local nabc
      if ctxt.nabcLines > 0 and notationData and js.includes16(notationData, "|") then
        nabc = splitNabc(notationData, ctxt.nabcLines)
      else
        nabc = nil
      end
      local items = parseNotations(ctxt, ((function()
        if nabc then
          return ((function()
            if isEmptyWord(nabc.gabc) then
              return ""
            else
              return nabc.gabc
            end
          end)())
        else
          return notationData
        end
      end)()), notationsSourceIndex, insertionIndex)
      local itemNotes = { }
      for _index_0 = 1, #items do
        local item = items[_index_0]
        local _list_1 = (item.notes or { })
        for _index_1 = 1, #_list_1 do
          local note = _list_1[_index_1]
          itemNotes[#itemNotes + 1] = note
        end
      end
      if nabc then
        local sourceIndexOf
        sourceIndexOf = function(item)
          if item.notes then
            return item.notes[1].sourceIndex
          else
            return item.sourceIndex
          end
        end
        local drawsNabc
        drawsNabc = function(item)
          return js.truthy(item) and not item.isClef and not js.isa(item, ChantLineBreak)
        end
        local _list_1 = nabc.parts
        for _index_0 = 1, #_list_1 do
          local _continue_1 = false
          repeat
            local part = _list_1[_index_0]
            local partIndex = notationsSourceIndex + part.index
            local notation = nil
            for _index_1 = 1, #items do
              local item = items[_index_1]
              if sourceIndexOf(item) >= partIndex then
                notation = item
                break
              end
            end
            notation = notation or items[#items]
            if not (notation) then
              _continue_1 = true
              break
            end
            if not (drawsNabc(notation)) then
              local idx = js.arr_indexof(items, notation) + 1
              local nextItem = items[idx + 1]
              if not drawsNabc(nextItem) or sourceIndexOf(nextItem) >= notationsSourceIndex + part["end"] then
                nextItem = TextOnly.new(partIndex, 0)
                table.insert(items, idx + 1, nextItem)
              end
              notation = nextItem
            end
            notation.nabc = notation.nabc or { }
            for v = 1, #part.nabc do
              notation.nabc[v] = joinNabc(notation.nabc[v], part.nabc[v])
            end
            _continue_1 = true
          until true
          if not _continue_1 then
            break
          end
        end
        local _list_2 = nabc.cuts
        for _index_0 = 1, #_list_2 do
          local cut = _list_2[_index_0]
          local noteBefore = nil
          for _index_1 = 1, #itemNotes do
            local note = itemNotes[_index_1]
            if note.sourceIndex - notationsSourceIndex < cut then
              noteBefore = note
            end
          end
          if noteBefore and js.endswith16(noteBefore.sourceGabc, "/") and js.charat16(notationData, noteBefore.sourceIndex - notationsSourceIndex + js.length16(noteBefore.sourceGabc) - 1) ~= "/" then
            noteBefore.sourceGabc = js.slice16(noteBefore.sourceGabc, 0, js.length16(noteBefore.sourceGabc) - 1)
          end
        end
      end
      if #items == 0 then
        _continue_0 = true
        break
      end
      local notationWithLyrics = nil
      for i = 1, #items do
        local _continue_1 = false
        repeat
          do
            local cne = items[i]
            if cne.isAccidental and i < #items then
              _continue_1 = true
              break
            end
            notationWithLyrics = cne
            break
          end
          _continue_1 = true
        until true
        if not _continue_1 then
          break
        end
      end
      if notationWithLyrics and notationWithLyrics.isNeume then
        lyricSlots[#lyricSlots + 1] = {
          notation = notationWithLyrics,
          notations = items
        }
        if ctxt.lyricLines > 0 and js.includes16(lyricText, "|") then
          lyricText = js.split16(lyricText, "|")[1]
          areas = { }
          readSyllableControls(lyricText, areas)
        end
      end
      setAutomaticLeanings(itemNotes)
      for _index_0 = 1, #itemNotes do
        local note = itemNotes[_index_0]
        endAutomaticBrace(note)
      end
      setAreaBoundaries(items, marksForNext.areas)
      local nMarks = { }
      for k, v in pairs(marksForNext) do
        nMarks[k] = v
      end
      nMarks.areas = { }
      marksForNext = nMarks
      setAreaBoundaries(items, areas)
      if resetAccidentals then
        items[1].resetsAccidentalsBefore = true
        resetAccidentals = false
      end
      if insertionIndex and insertionIndex >= 0 then
        insertionIndex = insertionIndex - elementCountForNotations(items)
      end
      items[1].firstOfSyllable = printedText ~= ""
      items[1].firstOfParentheses = true
      for _index_0 = 1, #items do
        local item = items[_index_0]
        notations[#notations + 1] = item
      end
      local indexOffset = 0
      while true do
        local m = R.exec_at(altTranslationRegex, lyricText, 0)
        if not (m) then
          break
        end
        local index = m.index
        lyricText = js.slice16(lyricText, 0, index) .. js.slice16(lyricText, index + js.length16(m.text))
        index = index + (sourceIndex + indexOffset + 1)
        if m[1] ~= nil then
          local elem = AboveLinesText.new(ctxt, m[1], notationWithLyrics, index + 4)
          elem.alIndex = #alText
          alText[#alText + 1] = elem
        elseif m[2] ~= nil then
          local elem = AboveLinesText.new(ctxt, m[3], notationWithLyrics, index + js.length16(m[2]))
          elem.alIndex = #alText
          alText[#alText + 1] = elem
        else
          local elem = TranslationText.new(ctxt, m[3], notationWithLyrics, index)
          elem.translationIndex = #translationText
          translationText[#translationText + 1] = elem
        end
        indexOffset = indexOffset + js.length16(m.text)
      end
      if readSyllableControls(lyricText, { }) == "" then
        lyricText = ""
      end
      if lyricText == "" and #alText == 0 and #translationText == 0 then
        _continue_0 = true
        break
      end
      if notationWithLyrics == nil then
        return mappingOf()
      end
      if #alText > 0 then
        notationWithLyrics.alText = alText
      end
      if #translationText > 0 then
        notationWithLyrics.translationText = translationText
        linkTranslation(notationWithLyrics, lastTranslationNeumes)
      end
      if lyricText == "" then
        _continue_0 = true
        break
      end
      local proposedLyricType = nil
      local cne = notationWithLyrics
      if not (cne.isNeume or js.isa(cne, TextOnly)) then
        proposedLyricType = LyricType.Directive
      elseif currSyllable == 0 and j == #matches then
        proposedLyricType = LyricType.SingleSyllable
      elseif currSyllable == 0 and j < #matches then
        proposedLyricType = LyricType.BeginningSyllable
      elseif j == #matches then
        proposedLyricType = LyricType.EndingSyllable
      else
        proposedLyricType = LyricType.MiddleSyllable
      end
      currSyllable = currSyllable + 1
      local lyrics = createSyllableLyrics(ctxt, lyricText, proposedLyricType, notationWithLyrics, items, sourceIndex + match.index)
      if lyrics == nil or #lyrics == 0 then
        _continue_0 = true
        break
      end
      notationWithLyrics.lyrics = lyrics
      _continue_0 = true
    until true
    if not _continue_0 then
      break
    end
  end
  return mappingOf()
end
createSyllableLyrics = function(ctxt, text, proposedLyricType, notation, notations, sourceIndex)
  local lyrics = { }
  local lyricTexts = js.split16(text, "|")
  local openStyles = marksForNext.openStyles or { }
  local nMarks = { }
  for k, v in pairs(marksForNext) do
    nMarks[k] = v
  end
  nMarks.openStyles = openStylesAfterLines(openStyles, lyricTexts)
  marksForNext = nMarks
  for i = 1, #lyricTexts do
    local lyricText = lyricTexts[i]
    if i > 1 then
      if R.test((R.compile([==[\s$]==], "")), lyricText) then
        lyricText = R.replace((R.compile([==[\s+$]==], "")), lyricText, "")
        proposedLyricType = LyricType.EndingSyllable
      else
        proposedLyricType = LyricType.MiddleSyllable
      end
    end
    local lyric = createLyric(ctxt, lyricText, proposedLyricType, notation, notations, sourceIndex, openingTags(openStyles[i] or { }))
    lyric.lyricIndex = #lyrics
    lyrics[#lyrics + 1] = lyric
    sourceIndex = sourceIndex + (js.length16(lyricTexts[i]) + 1)
  end
  notation.lyrics = lyrics
  return lyrics
end
createLyric = function(ctxt, lyricText, proposedLyricType, notation, notations, sourceIndex, openStyles)
  local leading = R.exec_at(leadingControlsRegex, lyricText, 0)
  local lyricSourceIndex = sourceIndex + js.length16(leading.text)
  local clear = false
  local protrusion = nil
  lyricText = R.replace(areaTagRegex, lyricText, "")
  lyricText = R.replace(clearRegex, lyricText, function(m)
    clear = true
    return ""
  end)
  lyricText = R.replace(protrusionRegex, lyricText, function(m)
    if not (protrusion) then
      local factor
      if m[1] then
        factor = js.parsefloat(m[1])
      else
        factor = nil
      end
      protrusion = {
        factor = factor,
        textIndex = m.index
      }
    end
    return ""
  end)
  local verseNumber = nil
  local endsVerseNumbers = false
  local verseNumberMatch = R.exec_at((R.compile([==[^(\s*)((?:<[a-z]+>)*)<verseNum(?:\s*\/>|>([\s\S]*?)<\/verseNum>)((?:<\/[a-z]+>)*)\s*]==], "i")), lyricText, 0)
  if verseNumberMatch then
    local tags = { }
    local _list_1 = R.exec_all((R.compile([==[\w+]==], "g")), verseNumberMatch[2])
    for _index_0 = 1, #_list_1 do
      local tm = _list_1[_index_0]
      tags[#tags + 1] = tm.text
    end
    local rev = { }
    for i = #tags, 1, -1 do
      rev[#rev + 1] = "</" .. tags[i] .. ">"
    end
    if verseNumberMatch[4] ~= table.concat(rev) then
      verseNumberMatch = nil
    end
  end
  if verseNumberMatch then
    local space, open, number, close = verseNumberMatch[1], verseNumberMatch[2], verseNumberMatch[3], verseNumberMatch[4]
    local length = js.length16(verseNumberMatch.text)
    local tieSpecial = LyricTieSpecials[ctxt.lyricTie]
    local tie = tieSpecial and ctxt.specials[tieSpecial]
    if tie and js.startswith16(lyricText, tie, length) then
      local tail = js.slice16(lyricText, length + js.length16(tie))
      local ws = R.exec_at((R.compile([==[^\s*]==], "")), tail, 0)
      length = length + (js.length16(tie) + js.length16(ws.text))
    end
    local verseNumberText = js.trim16((number or ""))
    if verseNumberText ~= "" then
      local vsIndex = lyricSourceIndex + ((function()
        if open ~= "" then
          return js.length16(space)
        else
          return js.indexof16(verseNumberMatch.text, ">", 0) + 1
        end
      end)())
      verseNumber = VerseNumber.new(ctxt, open .. verseNumberText .. close, vsIndex)
    else
      endsVerseNumbers = true
    end
    lyricText = js.slice16(lyricText, length)
    lyricSourceIndex = lyricSourceIndex + length
    if protrusion then
      protrusion.textIndex = math.max(0, protrusion.textIndex - length)
    end
  end
  local centerStartIndex = -1
  local centerLength = 0
  local braces = { }
  local bracesRemoved = 0
  local bracesBeforeProtrusion = 0
  lyricText = R.replace((R.compile([==[(<v>[\s\S]*?<\/v>)|[{}]]==], "g")), lyricText, function(m)
    if m[1] then
      return m[1]
    end
    local brace = m.text
    if not (braces[brace]) then
      braces[brace] = {
        index = m.index,
        at = m.index - bracesRemoved
      }
    end
    bracesRemoved = bracesRemoved + 1
    if protrusion and m.index < protrusion.textIndex then
      bracesBeforeProtrusion = bracesBeforeProtrusion + 1
    end
    return ""
  end)
  local opening = braces["{"]
  local closing = braces["}"]
  if opening and closing and closing.index > opening.index then
    centerStartIndex = opening.at
    centerLength = closing.at - opening.at
  end
  if protrusion then
    protrusion.textIndex = protrusion.textIndex - bracesBeforeProtrusion
  end
  local lyric = makeLyric(ctxt, lyricText, proposedLyricType, notation, notations, lyricSourceIndex, openStyles)
  if centerStartIndex >= 0 then
    local textIndex = 0
    local centerEndIndex = -1
    local _list_1 = lyric.spans
    for _index_0 = 1, #_list_1 do
      local span = _list_1[_index_0]
      if centerStartIndex >= span.index and centerStartIndex <= span.index + js.length16(span.text) then
        centerEndIndex = centerStartIndex + centerLength
        centerStartIndex = centerStartIndex + (textIndex - span.index)
      end
      if centerEndIndex >= 0 and centerEndIndex >= span.index and centerEndIndex <= span.index + js.length16(span.text) then
        centerEndIndex = centerEndIndex + (textIndex - span.index)
        centerLength = centerEndIndex - centerStartIndex
        centerEndIndex = -1
        break
      end
      textIndex = textIndex + js.length16(span.text)
    end
    if centerEndIndex >= 0 then
      centerEndIndex = textIndex
      centerLength = centerEndIndex - centerStartIndex
    end
  end
  if centerStartIndex >= 0 then
    lyric.centerStartIndex = centerStartIndex
    lyric.centerLength = centerLength
  end
  if clear then
    lyric.clear = true
  end
  if verseNumber then
    lyric.verseNumber = verseNumber
  end
  if endsVerseNumbers then
    lyric.endsVerseNumbers = true
  end
  if protrusion then
    protrusion.textIndex = lyricTextIndex(ctxt, lyric, lyricText, protrusion.textIndex)
    lyric.protrusion = protrusion
  end
  return lyric
end
makeLyric = function(ctxt, text, lyricType, notation, notations, sourceIndex, openStyles)
  if openStyles == nil then
    openStyles = ""
  end
  local elides = false
  local forceConnector = false
  local preventConnector = false
  if js.length16(text) > 1 or text == "-" then
    local lastChar = js.charat16(text, js.length16(text) - 1)
    if lastChar == "-" then
      forceConnector = true
      if lyricType == LyricType.EndingSyllable then
        lyricType = LyricType.MiddleSyllable
      elseif lyricType == LyricType.SingleSyllable then
        lyricType = LyricType.BeginningSyllable
      end
      text = js.slice16(text, 0, js.length16(text) - 1)
    elseif lastChar == " " then
      if lyricType == LyricType.MiddleSyllable then
        lyricType = LyricType.EndingSyllable
      elseif lyricType == LyricType.BeginningSyllable then
        lyricType = LyricType.SingleSyllable
      end
      text = js.slice16(text, 0, js.length16(text) - 1)
    elseif lastChar == "—" or lastChar == "–" then
      preventConnector = true
    elseif R.test((R.compile([==[<\/e>$]==], "")), text) or (ctxt.italicMeansElision and R.test((R.compile([==[<\/i>$]==], "")), text)) then
      elides = true
    end
  end
  if R.test((R.compile([==[^(?:[*†]+|i+j|\d+)\.?$]==], "")), text) then
    lyricType = LyricType.Directive
  end
  local lyric = Lyric.new(ctxt, text, lyricType, notation, notations, sourceIndex, openStyles, false)
  lyric.elidesToNext = elides
  if forceConnector then
    lyric:setForceConnector(true)
  end
  if preventConnector then
    lyric:setPreventConnector(true)
  end
  return lyric
end
parseNotations = function(ctxt, data, sourceIndex, insertionIndex)
  if data == nil or data == "" then
    return {
      TextOnly.new(sourceIndex, 0)
    }
  end
  local baseSourceIndex = sourceIndex
  local sourceLength = 0
  local notations = { }
  local notes = { }
  local trailingSpace = DefaultTrailingSpace
  local endsWithSpace = false
  local nextNoteMarks = { }
  local _list_1 = marksForNext.noteMarks
  for _index_0 = 1, #_list_1 do
    local mark = _list_1[_index_0]
    nextNoteMarks[#nextNoteMarks + 1] = mark
  end
  local nMarks = { }
  for k, v in pairs(marksForNext) do
    nMarks[k] = v
  end
  nMarks.noteMarks = { }
  marksForNext = nMarks
  local spaceBeforeNextNote = nil
  local joinsNextElement = false
  local autoFused = { }
  local autoFusing = false
  local currentMatch = nil
  local secondClef = nil
  local lastNote
  lastNote = function()
    if #notes > 0 then
      return notes[#notes]
    end
    for i = #notations, 1, -1 do
      local notationNotes = notations[i].notes
      if notationNotes and #notationNotes > 0 then
        return notationNotes[#notationNotes]
      end
    end
    return nil
  end
  local addToLastSourceGabc
  addToLastSourceGabc = function(gabc)
    if #notes > 0 then
      notes[#notes].sourceGabc = notes[#notes].sourceGabc .. gabc
    end
  end
  local addNotation = nil
  local addSpace
  addSpace = function(atom, space, breakable)
    endsWithSpace = breakable and (endsWithSpace or #notes > 0)
    local prevNotation = notations[#notations]
    if #notes == 0 and js.charat16(data, currentMatch.index - 1) == "!" and prevNotation and prevNotation.isNeume then
      prevNotation.trailingSpace = space
    end
    local endsNeume = #notes > 0
    trailingSpace = space
    addToLastSourceGabc(atom)
    addNotation(nil)
    if endsNeume and not breakable then
      notations[#notations].allowLineBreakBeforeNext = false
    end
    joinsNextElement = atom == "/0" or atom == "/!"
  end
  addNotation = function(notation)
    if #notes > 0 then
      local fused = false
      for _index_0 = 1, #notes do
        local note = notes[_index_0]
        if note.fused or autoFused[note] then
          fused = true
        end
      end
      local neumes
      if fused then
        neumes = createFusedNeumes(ctxt, notes, trailingSpace, autoFused)
      else
        neumes = createNeumesFromNotes(ctxt, notes, trailingSpace)
      end
      joinsNextElement = joinElements(neumes, joinsNextElement)
      for _index_0 = 1, #neumes do
        local neume = neumes[_index_0]
        notations[#notations + 1] = neume
      end
      notes = { }
    end
    trailingSpace = DefaultTrailingSpace
    if notation ~= nil then
      local prevNotation = notations[#notations]
      notation.sourceIndex = sourceIndex
      notation.sourceGabc = currentMatch.text
      notation.continuesElement = js.truthy(notation.isAccidental) and joinsNextElement
      joinsNextElement = js.truthy(notation.isAccidental)
      if notation.isClef then
        ctxt.activeClef = notation
        if secondClef then
          notation.secondClef = secondClef
        end
        if prevNotation and js.is_callable(prevNotation.trailingSpace) and type(prevNotation.trailingSpace) == "table" and prevNotation.trailingSpace.isDefault and prevNotation.isDivider then
          prevNotation.trailingSpace = TrailingSpaceForAccidental
        end
      elseif notation.isAccidental then
        ctxt.activeClef.activeAccidental = notation
      elseif js.is_callable(notation.trailingSpace) and type(notation.trailingSpace) == "table" and notation.trailingSpace.isDefault and js.isa(notation, Signs.Custos) then
        notation.trailingSpace = TrailingSpaceForAccidental
      elseif notation.resetsAccidentals then
        ctxt.activeClef:resetAccidentals()
      end
      local include = false
      for _index_0 = 1, #nextNoteMarks do
        local mark = nextNoteMarks[_index_0]
        if mark == markNoLineBreakStart then
          include = true
        end
      end
      if include then
        markNoLineBreakStart(notation)
        local filtered = { }
        for _index_0 = 1, #nextNoteMarks do
          local mark = nextNoteMarks[_index_0]
          if mark ~= markNoLineBreakStart then
            filtered[#filtered + 1] = mark
          end
        end
        nextNoteMarks = filtered
      end
      notations[#notations + 1] = notation
    end
  end
  local last = 0
  while true do
    local m = R.exec_at(notationsRegex, data, last)
    if not (m) then
      break
    end
    currentMatch = m
    sourceIndex = baseSourceIndex + m.index
    sourceLength = js.length16(m.text)
    local atom = m.text
    local bar = m[1]
    secondClef = nil
    local secondClefMatch = R.exec_at(secondClefRegex, atom, 0)
    if secondClefMatch then
      secondClef = createClef(secondClefMatch[2], js.parseint(secondClefMatch[4]), js.truthy(secondClefMatch[3]))
      atom = secondClefMatch[1]
    end
    local barSigns = ""
    if bar then
      local bm = R.exec_at((R.compile([==[['_]*$]==], "")), bar, 0)
      barSigns = bm.text
    end
    local barWithCarryover = js.includes16(barSigns, "_")
    if barSigns ~= "" then
      atom = js.slice16(atom, 0, js.length16(atom) - js.length16(barSigns))
    end
    if atom ~= " " and js.charat16(atom, 0) ~= "/" and atom ~= "[nocustos]" and not R.test(noteMarkRegex, atom) then
      endsWithSpace = false
    end
    if atom == "," or atom == ",0" then
      addNotation(Signs.QuarterBar.new(barWithCarryover, atom == ",0"))
    elseif atom == "`" or atom == "`0" then
      addNotation(Signs.Virgula.new(barWithCarryover, atom == "`0"))
    elseif atom == "^" or atom == "^0" then
      addNotation(Signs.DivisioMinimis.new(barWithCarryover, atom == "^0"))
    elseif atom == ",?" or atom == ",0?" or atom == ",?0" or atom == "`?" or atom == "`0?" or atom == "`?0" then
      local high = js.includes16(atom, "0")
      local parenthesizedBar
      if js.charat16(atom, 0) == "," then
        parenthesizedBar = Signs.QuarterBar.new(barWithCarryover, high)
      else
        parenthesizedBar = Signs.Virgula.new(barWithCarryover, high)
      end
      parenthesizedBar.parenthesized = true
      addNotation(parenthesizedBar)
    elseif atom == ";" then
      addNotation(Signs.HalfBar.new(barWithCarryover))
    elseif atom == ";1" or atom == ";2" or atom == ";3" or atom == ";4" or atom == ";5" or atom == ";6" or atom == ";7" or atom == ";8" or atom == ",1" or atom == ",2" or atom == ",3" or atom == ",4" or atom == ",5" or atom == ",6" or atom == ",7" or atom == ",8" then
      addNotation(Signs.DominicanBar.new(js.parseint(js.charat16(atom, 1))))
    elseif atom == ":" or atom == ":?" then
      addNotation(Signs.FullBar.new(barWithCarryover, atom == ":?"))
    elseif atom == "::" then
      addNotation(Signs.DoubleBar.new())
    elseif atom == "c1" or atom == "c2" or atom == "c3" or atom == "c4" or atom == "c5" or atom == "f1" or atom == "f2" or atom == "f3" or atom == "f4" or atom == "f5" or atom == "cb1" or atom == "cb2" or atom == "cb3" or atom == "cb4" or atom == "cb5" or atom == "fb1" or atom == "fb2" or atom == "fb3" or atom == "fb4" or atom == "fb5" then
      ctxt.activeClef = createClef(js.charat16(atom, 0), js.parseint(js.charat16(atom, js.length16(atom) - 1)), js.charat16(atom, 1) == "b")
      addNotation(ctxt.activeClef)
    elseif atom == "treble1" or atom == "treble2" or atom == "treble3" or atom == "treble4" or atom == "treble5" or atom == "treble-1" or atom == "treble-2" or atom == "treble-3" or atom == "treble-4" or atom == "treble-5" then
      ctxt.activeClef = TrebleClef.new(2 * js.parseint(js.charat16(atom, js.length16(atom) - 1)) - 1, 2, nil, js.charat16(atom, 6) == "-")
      addNotation(ctxt.activeClef)
    elseif atom == "xp1" or atom == "xp2" or atom == "xp3" or atom == "xp4" or atom == "xp5" or atom == "xp-1" or atom == "xp-2" or atom == "xp-3" or atom == "xp-4" or atom == "xp-5" then
      ctxt.activeClef = ChiRhoClef.new(2 * js.parseint(js.charat16(atom, js.length16(atom) - 1)) - 1, 2, nil, js.charat16(atom, js.length16(atom) - 2) == "-")
      addNotation(ctxt.activeClef)
    elseif atom == "z" or atom == "z+" or atom == "z-" or atom == "Z" or atom == "Z+" or atom == "Z-" then
      addNotation(ChantLineBreak.new(js.charat16(atom, 0) == "z", ((function()
        if js.charat16(atom, 1) == "+" then
          return "force"
        elseif js.charat16(atom, 1) == "-" then
          return "none"
        else
          return "auto"
        end
      end)())))
    elseif atom == "z0" then
      addNotation(Signs.Custos.new(true))
    elseif atom == "[nocustos]" then
      local note = lastNote()
      if note then
        note.noCustos = true
      else
        nextNoteMarks[#nextNoteMarks + 1] = function(n)
          n.noCustosBefore = true
        end
      end
    elseif atom == "[[" then
      nextNoteMarks[#nextNoteMarks + 1] = markBracketStart
      if spaceBeforeNextNote == nil then
        spaceBeforeNextNote = 0
      end
    elseif atom == "]]" then
      local note = lastNote()
      if note then
        local hasBracketStart = false
        for _index_0 = 1, #nextNoteMarks do
          local mark = nextNoteMarks[_index_0]
          if mark == markBracketStart then
            hasBracketStart = true
          end
        end
        if not (hasBracketStart) then
          note.bracketEnd = true
        end
      end
      if spaceBeforeNextNote == nil then
        spaceBeforeNextNote = 0
      end
    elseif atom == "<nlba>" then
      nextNoteMarks[#nextNoteMarks + 1] = markNoLineBreakStart
      spaceBeforeNextNote = TrailingSpaceMultiple(1)
    elseif atom == "</nlba>" then
      local markEnd
      markEnd = function(n)
        local merged = { }
        if n.noLineBreak then
          for k, v in pairs(n.noLineBreak) do
            merged[k] = v
          end
        end
        merged["end"] = true
        n.noLineBreak = merged
      end
      local note = lastNote()
      if note then
        markEnd(note)
      else
        nextNoteMarks[#nextNoteMarks + 1] = markEnd
      end
      spaceBeforeNextNote = TrailingSpaceMultiple(1)
    elseif atom == "@[" then
      nextNoteMarks[#nextNoteMarks + 1] = markAutoFusionStart
    elseif atom == "]" then
      local note = lastNote()
      if note then
        local merged = { }
        if note.autoFusion then
          for k, v in pairs(note.autoFusion) do
            merged[k] = v
          end
        end
        merged["end"] = true
        note.autoFusion = merged
      end
      autoFusing = false
      local filtered = { }
      for _index_0 = 1, #nextNoteMarks do
        local mark = nextNoteMarks[_index_0]
        if mark ~= markAutoFusionStart then
          filtered[#filtered + 1] = mark
        end
      end
      nextNoteMarks = filtered
    elseif atom == "!" then
      trailingSpace = 0
      addToLastSourceGabc(atom)
      addNotation(nil)
      joinsNextElement = true
    elseif atom == " " then
      addSpace(atom, NeumeSpace(" "), true)
    elseif atom == "/0" or atom == "/!" then
      addSpace(atom, NeumeSpace(atom), false)
    elseif js.startswith16(atom, "/[") then
      local factor = js.parsefloat(js.slice16(atom, 2, js.length16(atom) - 1))
      addSpace(atom, NeumeSpace("/", factor), factor > 0)
    elseif js.charat16(atom, 0) == "/" then
      local slashes = js.length16(atom)
      local spaceFn
      if slashes == 1 then
        spaceFn = NeumeSpace("/")
      else
        spaceFn = function(c)
          return NeumeSpace("//")(c) + NeumeSpace("/", slashes - 2)(c)
        end
      end
      addSpace(atom, spaceFn, true)
    elseif js.charat16(atom, 0) == "[" then
      local instruction = js.slice16(atom, 1, js.length16(atom) - 1)
      local command = R.exec_at(bracketedCommandRegex, instruction, 0)
      local results = R.exec_at(ledgerLineRegex, instruction, 0)
      local line = results and not results[2] and customLedgerLine(results)
      if command and command[1] == "alt" then
        local text = command[2]
        local alIndex = sourceIndex + 1
        nextNoteMarks[#nextNoteMarks + 1] = function(n)
          n.alText = AboveLinesText.new(ctxt, text, n, alIndex)
        end
      elseif line then
        local lineBefore = { }
        for k, v in pairs(line) do
          lineBefore[k] = v
        end
        lineBefore.before = true
        nextNoteMarks[#nextNoteMarks + 1] = function(n)
          n.customLedgerLines = (n.customLedgerLines or { })
          n.customLedgerLines[#n.customLedgerLines + 1] = lineBefore
        end
      else
        processEpisemaTuning(instruction, nil)
      end
    elseif js.length16(atom) > 1 and js.endswith16(atom, "+") then
      local custos = Signs.Custos.new()
      setStaffPositionAndOffset(custos, atom, ctxt.activeClef)
      addNotation(custos)
    elseif js.length16(atom) > 1 and R.test((R.compile([==[[xXyY#]]==], "")), js.charat16(atom, 1)) then
      local accidentalType = nil
      local c1 = js.charat16(atom, 1)
      if c1 == "y" or c1 == "Y" then
        accidentalType = Signs.AccidentalType.Natural
      elseif c1 == "#" then
        accidentalType = Signs.AccidentalType.Sharp
      else
        accidentalType = Signs.AccidentalType.Flat
      end
      local noteArray = { }
      createNoteFromData(ctxt, ctxt.activeClef, atom, noteArray, sourceIndex)
      local accidental = Signs.Accidental.new(noteArray[1].staffPosition, accidentalType, R.test((R.compile([==[^.(?:[XY]|##)]==], "")), atom))
      if js.charat16(atom, 2) == "?" then
        accidental.parenthesized = true
      end
      accidental.pitch = ctxt.activeClef:staffPositionToPitch(noteArray[1].staffPosition)
      accidental.sourceIndex = sourceIndex
      accidental.sourceLength = sourceLength
      accidental.trailingSpace = TrailingSpaceForAccidental
      ctxt.activeClef.activeAccidental = accidental
      addNotation(accidental)
    elseif js.length16(atom) > 1 and js.charat16(atom, 0) == "{" then
      trailingSpace = 0
      addNotation(nil)
      local bracketedNotations = parseNotations(ctxt, m[2], sourceIndex + 1)
      local _list_2 = marksForNext.noteMarks
      for _index_0 = 1, #_list_2 do
        local mark = _list_2[_index_0]
        nextNoteMarks[#nextNoteMarks + 1] = mark
      end
      nMarks = { }
      for k, v in pairs(marksForNext) do
        nMarks[k] = v
      end
      nMarks.noteMarks = { }
      marksForNext = nMarks
      for _index_0 = 1, #bracketedNotations do
        local neume = bracketedNotations[_index_0]
        neume.hasNoWidth = true
        neume.firstWithNoWidth = bracketedNotations[1]
      end
      for _index_0 = 1, #bracketedNotations do
        local neume = bracketedNotations[_index_0]
        notations[#notations + 1] = neume
      end
      joinsNextElement = false
    else
      if spaceBeforeNextNote ~= nil then
        if #notes > 0 then
          trailingSpace = spaceBeforeNextNote
          addNotation(nil)
          joinsNextElement = spaceBeforeNextNote == 0
        end
        spaceBeforeNextNote = nil
      end
      if insertionIndex == -1 then
        trailingSpace = TrailingSpaceMultiple(1)
        addNotation(nil)
      end
      local firstNewNote = #notes
      createNoteFromData(ctxt, ctxt.activeClef, atom, notes, sourceIndex)
      for _index_0 = 1, #nextNoteMarks do
        local mark = nextNoteMarks[_index_0]
        mark(notes[firstNewNote + 1])
      end
      nextNoteMarks = { }
      if notes[firstNewNote + 1].autoFusion and notes[firstNewNote + 1].autoFusion.start then
        autoFusing = true
      end
      if autoFusing then
        for i = firstNewNote + 1, #notes do
          autoFused[notes[i]] = true
        end
      end
      if insertionIndex then
        insertionIndex = insertionIndex - 1
      end
    end
    if js.includes16(barSigns, "'") then
      notations[#notations].hasVerticalEpisema = true
    end
    last = m.endpos
  end
  addNotation(nil)
  nMarks = { }
  for k, v in pairs(marksForNext) do
    nMarks[k] = v
  end
  nMarks.noteMarks = nextNoteMarks
  marksForNext = nMarks
  for _index_0 = 1, #notations do
    local notation = notations[_index_0]
    local _list_2 = (notation.notes or { })
    for _index_1 = 1, #_list_2 do
      local note = _list_2[_index_1]
      if note.noLineBreak then
        local merged = { }
        if notation.noLineBreak then
          for k, v in pairs(notation.noLineBreak) do
            merged[k] = v
          end
        end
        for k, v in pairs(note.noLineBreak) do
          merged[k] = v
        end
        notation.noLineBreak = merged
      end
    end
  end
  if endsWithSpace then
    local lastNotation = notations[#notations]
    lastNotation.keepWithNext = false
    lastNotation.allowLineBreakBeforeNext = false
  end
  return notations
end
TrailingSpaceForAccidental = function(ctxt)
  return ctxt.intraNeumeSpacing * ctxt.accidentalSpaceMultiplier
end
TrailingSpaceMultiple = function(multiplier)
  return function(ctxt)
    return ctxt.intraNeumeSpacing * multiplier
  end
end
NeumeSpace = function(code, factor)
  if factor == nil then
    factor = 1
  end
  return function(ctxt)
    return ctxt.intraNeumeSpacing * ctxt.neumeSpaceMultipliers[code] * factor
  end
end
createClef = function(type, line, flat)
  local staffPosition = 2 * line - 1
  if type == "c" then
    return DoClef.new(staffPosition, 2, ((function()
      if flat then
        return Signs.Accidental.new(staffPosition - 1, Signs.AccidentalType.Flat)
      else
        return nil
      end
    end)()))
  end
  return FaClef.new(staffPosition, 2, ((function()
    if flat then
      return Signs.Accidental.new(((function()
        if staffPosition <= 3 then
          return staffPosition + 3
        else
          return staffPosition - 4
        end
      end)()), Signs.AccidentalType.Flat)
    else
      return nil
    end
  end)()))
end
joinElements = function(neumes, joinsPreviousElement)
  local tailLiquescence = bor(LiquescentType.Large, bor(LiquescentType.Small, bor(LiquescentType.Ascending, LiquescentType.Descending)))
  local isInclinatum
  isInclinatum = function(note)
    return note.shape == NoteShape.Inclinatum
  end
  local glyphs = { }
  local run = { }
  local runIsFused = false
  local endRun
  endRun = function()
    local i = 0
    while i < #run do
      local glyph = nextGregorioGlyph(run, i)
      local notesSlice = { }
      for k = i + 1, i + glyph.length do
        notesSlice[#notesSlice + 1] = run[k]
      end
      glyphs[#glyphs + 1] = {
        notes = notesSlice,
        kind = glyph.kind,
        fused = runIsFused and i == 0
      }
      i = i + glyph.length
    end
    run = { }
  end
  for _index_0 = 1, #neumes do
    local neume = neumes[_index_0]
    local isFusedNeume = js.isa(neume, Neumes.FusedNeume)
    if isFusedNeume or neume.fusedToPrevious or #run == 0 then
      endRun()
      runIsFused = js.truthy(neume.fusedToPrevious)
    end
    if isFusedNeume then
      local notesCopy = { }
      local _list_1 = neume.notes
      for _index_1 = 1, #_list_1 do
        local note = _list_1[_index_1]
        notesCopy[#notesCopy + 1] = note
      end
      glyphs[#glyphs + 1] = {
        notes = notesCopy,
        fused = js.truthy(neume.fusedToPrevious),
        isFusedNeume = true
      }
    else
      local _list_1 = neume.notes
      for _index_1 = 1, #_list_1 do
        local note = _list_1[_index_1]
        run[#run + 1] = note
      end
    end
  end
  endRun()
  local isSingleNote
  isSingleNote = function(glyph)
    return not isInclinatum(glyph.notes[1]) and (#glyph.notes == 1 or (not glyph.isFusedNeume and (glyph.notes[1].shape == NoteShape.Virga or glyph.notes[1].shape == NoteShape.Stropha)))
  end
  local isInclinata
  isInclinata = function(glyph)
    return isInclinatum(glyph.notes[1])
  end
  local isPes
  isPes = function(glyph)
    return not glyph.isFusedNeume and glyph.kind == Neumes.FusedGlyphKind.Pes
  end
  local isVirga
  isVirga = function(glyph)
    return not glyph.isFusedNeume and glyph.kind == Neumes.FusedGlyphKind.Virga
  end
  local isStropha
  isStropha = function(glyph)
    return #glyph.notes == 1 and glyph.notes[1].shape == NoteShape.Stropha
  end
  local isDescending
  isDescending = function(glyph)
    return #glyph.notes > 1 and glyph.notes[#glyph.notes].staffPosition < glyph.notes[1].staffPosition
  end
  local lastNoteOf
  lastNoteOf = function(glyph)
    return glyph.notes[#glyph.notes]
  end
  local doNotCut = joinsPreviousElement
  local forceCut = false
  local previous = nil
  local starts = { }
  for i = 1, #glyphs do
    local glyph = glyphs[i]
    local cut = false
    if i > 1 and glyph.fused then
      doNotCut = true
    elseif forceCut then
      cut = true
      previous = nil
    end
    forceCut = false
    if isInclinata(glyph) and not isDescending(glyph) then
      if not (doNotCut) then
        cut = true
      end
      doNotCut = true
    elseif isStropha(glyph) or (isInclinata(glyph) and isDescending(glyph)) then
      doNotCut = false
      if isStropha(glyph) and band(lastNoteOf(glyph).liquescent, bor(LiquescentType.Ascending, LiquescentType.Descending)) ~= 0 then
        forceCut = true
      end
    else
      local step
      if previous then
        step = glyph.notes[1].staffPosition - lastNoteOf(previous).staffPosition
      else
        step = 0
      end
      if previous and band(lastNoteOf(previous).liquescent, tailLiquescence) == 0 and ((isSingleNote(previous) and step == 0) or (isInclinata(previous) and isSingleNote(glyph) and math.abs(step) < 2) or (isPes(previous) and isVirga(glyph) and step >= 0)) then
        doNotCut = false
      elseif doNotCut then
        doNotCut = false
      else
        cut = true
      end
    end
    if #lastNoteOf(glyph).morae > 0 then
      forceCut = true
    end
    previous = glyph
    if i == 1 then
      cut = not joinsPreviousElement
    end
    if cut then
      starts[glyph.notes[1]] = true
    end
  end
  for _index_0 = 1, #neumes do
    local neume = neumes[_index_0]
    neume.continuesElement = not starts[neume.notes[1]]
    for i = 1, #neume.notes do
      if i > 1 and starts[neume.notes[i]] then
        neume.notes[i].startsElement = true
      end
    end
  end
  return doNotCut and not forceCut
end
NeumeBuilder = oop.extend(nil, {
  init = function(self, notes)
    self.notes = notes
    self.neumes = { }
    self.firstNoteIndex = 0
    self.currNoteIndex = 0
  end,
  createNeume = function(self, neume, includeCurrNote, includePrevNote)
    if includePrevNote == nil then
      includePrevNote = true
    end
    local lastNoteIndex = nil
    if includeCurrNote then
      lastNoteIndex = self.currNoteIndex
    elseif includePrevNote then
      lastNoteIndex = self.currNoteIndex - 1
    else
      lastNoteIndex = self.currNoteIndex - 2
    end
    if lastNoteIndex < 0 then
      return nil
    end
    while self.firstNoteIndex <= lastNoteIndex do
      local note = self.notes[self.firstNoteIndex + 1]
      self.firstNoteIndex = self.firstNoteIndex + 1
      neume:addNote(note)
      if note.alText then
        neume.alText = neume.alText or { }
        neume.alText[#neume.alText + 1] = note.alText
        note.alText.noteIndex = self.firstNoteIndex - 1
      end
    end
    self.neumes[#self.neumes + 1] = neume
    if not (includeCurrNote) then
      self.currNoteIndex = self.currNoteIndex - 1
      if not (includePrevNote) then
        self.currNoteIndex = self.currNoteIndex - 1
      end
      neume.keepWithNext = true
      if self.notes[self.currNoteIndex + 2].shape == NoteShape.Quilisma then
        neume.trailingSpace = 0
      else
        neume.trailingSpace = TrailingSpaceMultiple(1)
        neume.allowLineBreakBeforeNext = true
      end
    end
    return states.unknown
  end
})
states = { }
states.unknown = {
  neume = function()
    return Neumes.Punctum.new()
  end,
  handle = function(currNote, prevNote, notesRemaining, builder)
    if currNote.linea then
      return builder:createNeume(Neumes.Punctum.new(), true)
    elseif currNote.shape == NoteShape.Virga then
      return states.virga
    elseif currNote.shape == NoteShape.Stropha then
      return states.apostropha
    elseif currNote.shape == NoteShape.Oriscus then
      return states.oriscus
    elseif currNote.shape == NoteShape.Inclinatum then
      return states.punctaInclinata
    elseif band(currNote.shapeModifiers, NoteShapeModifiers.Cavum) ~= 0 and band(currNote.shapeModifiers, NoteShapeModifiers.Linea) ~= 0 then
      return builder:createNeume(Neumes.Punctum.new(), true)
    else
      return states.punctum
    end
  end
}
states.punctum = {
  neume = function()
    return Neumes.Punctum.new()
  end,
  handle = function(currNote, prevNote, notesRemaining, builder)
    if currNote.shape == NoteShape.Oriscus and band(currNote.shapeModifiers, NoteShapeModifiers.Stemmed) ~= 0 and currNote.staffPosition > prevNote.staffPosition and prevNote.liquescent == LiquescentType.None and currNote.liquescent == LiquescentType.None then
      return states.pesOriscus
    end
    if currNote.shape ~= NoteShape.Default or prevNote.liquescent == LiquescentType.Small then
      local neume = Neumes.Punctum.new()
      local state = builder:createNeume(neume, false)
      if currNote.staffPosition > prevNote.staffPosition and (js.jsmod(currNote.staffPosition, 2) == 1 or prevNote.staffPosition ~= currNote.staffPosition - 1 or not prevNote.morae or #prevNote.morae == 0) then
        neume.trailingSpace = 0
      end
      return state
    end
    if currNote.staffPosition > prevNote.staffPosition then
      if currNote.ictus then
        currNote.ictus.positionHint = MarkingPositionHint.Above
      end
      if prevNote.quadratum then
        return builder:createNeume(Neumes.PesQuadratum.new(), true)
      end
      return states.podatus
    elseif currNote.staffPosition < prevNote.staffPosition then
      if prevNote.ictus then
        prevNote.ictus.positionHint = MarkingPositionHint.Above
      end
      return ((function()
        if currNote.shape == NoteShape.Inclinatum then
          return states.climacus
        else
          return states.clivis
        end
      end)())
    elseif not prevNote.morae or #prevNote.morae == 0 then
      return states.distropha
    end
    return builder:createNeume(Neumes.Punctum.new(), false)
  end
}
states.punctaInclinata = {
  neume = function()
    return Neumes.PunctaInclinata.new()
  end,
  handle = function(currNote, prevNote, notesRemaining, builder)
    if currNote.shape ~= NoteShape.Inclinatum then
      return builder:createNeume(Neumes.PunctaInclinata.new(), false)
    else
      return states.punctaInclinata
    end
  end
}
states.oriscus = {
  neume = function()
    return Neumes.Oriscus.new()
  end,
  handle = function(currNote, prevNote, notesRemaining, builder)
    if currNote.shape == NoteShape.Default then
      if currNote.staffPosition > prevNote.staffPosition then
        return builder:createNeume(Neumes.PesQuassus.new(), true)
      elseif currNote.staffPosition < prevNote.staffPosition then
        return builder:createNeume(Neumes.Clivis.new(), true)
      end
    end
    local neume = Neumes.Oriscus.new()
    local state = builder:createNeume(neume, false)
    if currNote.staffPosition > prevNote.staffPosition and (js.jsmod(currNote.staffPosition, 2) == 1 or prevNote.staffPosition ~= currNote.staffPosition - 1 or not prevNote.morae or #prevNote.morae == 0) then
      neume.trailingSpace = 0
    end
    return state
  end
}
states.pesOriscus = {
  neume = function()
    return Neumes.PesOriscus.new()
  end,
  handle = function(currNote, prevNote, notesRemaining, builder)
    if currNote.shape == NoteShape.Default and currNote.staffPosition > prevNote.staffPosition then
      return states.salicus
    else
      return builder:createNeume(Neumes.PesOriscus.new(), false)
    end
  end
}
states.podatus = {
  neume = function()
    return Neumes.Podatus.new()
  end,
  handle = function(currNote, prevNote, notesRemaining, builder)
    if currNote.staffPosition > prevNote.staffPosition then
      if currNote.ictus then
        currNote.ictus.positionHint = MarkingPositionHint.Above
      end
      if prevNote.ictus then
        prevNote.ictus.positionHint = MarkingPositionHint.Below
      end
      return ((function()
        if prevNote.shape == NoteShape.Oriscus then
          return states.salicus
        else
          return states.scandicus
        end
      end)())
    elseif currNote.staffPosition < prevNote.staffPosition then
      return ((function()
        if currNote.shape == NoteShape.Inclinatum then
          return states.pesSubpunctis
        else
          return states.torculus
        end
      end)())
    else
      return builder:createNeume(Neumes.Podatus.new(), false)
    end
  end
}
states.clivis = {
  neume = function()
    return Neumes.Clivis.new()
  end,
  handle = function(currNote, prevNote, notesRemaining, builder)
    if currNote.shape == NoteShape.Default and currNote.staffPosition > prevNote.staffPosition then
      if currNote.ictus then
        currNote.ictus.positionHint = MarkingPositionHint.Above
      end
      return states.porrectus
    elseif currNote.staffPosition < prevNote.staffPosition and band(currNote.liquescent, LiquescentType.Small) ~= 0 then
      return builder:createNeume(Neumes.Ancus.new(), true)
    else
      return builder:createNeume(Neumes.Clivis.new(), false)
    end
  end
}
states.climacus = {
  neume = function()
    return Neumes.Climacus.new()
  end,
  handle = function(currNote, prevNote, notesRemaining, builder)
    if currNote.shape ~= NoteShape.Inclinatum then
      return builder:createNeume(Neumes.Climacus.new(), false)
    else
      return states.climacus
    end
  end
}
states.porrectus = {
  neume = function()
    return Neumes.Porrectus.new()
  end,
  handle = function(currNote, prevNote, notesRemaining, builder)
    if currNote.shape == NoteShape.Default and currNote.staffPosition < prevNote.staffPosition then
      return builder:createNeume(Neumes.PorrectusFlexus.new(), true)
    else
      return builder:createNeume(Neumes.Porrectus.new(), false)
    end
  end
}
states.pesSubpunctis = {
  neume = function()
    return Neumes.PesSubpunctis.new()
  end,
  handle = function(currNote, prevNote, notesRemaining, builder)
    if currNote.shape ~= NoteShape.Inclinatum then
      return builder:createNeume(Neumes.PesSubpunctis.new(), false)
    else
      return states.pesSubpunctis
    end
  end
}
states.salicus = {
  neume = function()
    return Neumes.Salicus.new()
  end,
  handle = function(currNote, prevNote, notesRemaining, builder)
    if currNote.shape == NoteShape.Default and currNote.staffPosition < prevNote.staffPosition then
      return states.salicusFlexus
    else
      return builder:createNeume(Neumes.Salicus.new(), false)
    end
  end
}
states.salicusFlexus = {
  neume = function()
    return Neumes.SalicusFlexus.new()
  end,
  handle = function(currNote, prevNote, notesRemaining, builder)
    return builder:createNeume(Neumes.SalicusFlexus.new(), false)
  end
}
states.scandicus = {
  neume = function()
    return Neumes.Scandicus.new()
  end,
  handle = function(currNote, prevNote, notesRemaining, builder)
    if prevNote.shape == NoteShape.Virga and currNote.shape == NoteShape.Inclinatum and currNote.staffPosition < prevNote.staffPosition then
      return builder:createNeume(Neumes.Podatus.new(), false, false)
    elseif currNote.shape == NoteShape.Default and currNote.staffPosition < prevNote.staffPosition then
      return states.scandicusFlexus
    else
      return builder:createNeume(Neumes.Scandicus.new(), false)
    end
  end
}
states.scandicusFlexus = {
  neume = function()
    return Neumes.ScandicusFlexus.new()
  end,
  handle = function(currNote, prevNote, notesRemaining, builder)
    return builder:createNeume(Neumes.ScandicusFlexus.new(), false)
  end
}
states.virga = {
  neume = function()
    return Neumes.Virga.new()
  end,
  handle = function(currNote, prevNote, notesRemaining, builder)
    if currNote.shape == NoteShape.Inclinatum and currNote.staffPosition < prevNote.staffPosition then
      return states.climacus
    elseif currNote.shape == NoteShape.Virga and currNote.staffPosition == prevNote.staffPosition then
      return states.bivirga
    else
      return builder:createNeume(Neumes.Virga.new(), false)
    end
  end
}
states.bivirga = {
  neume = function()
    return Neumes.Bivirga.new()
  end,
  handle = function(currNote, prevNote, notesRemaining, builder)
    if currNote.shape == NoteShape.Virga and currNote.staffPosition == prevNote.staffPosition then
      return builder:createNeume(Neumes.Trivirga.new(), true)
    else
      return builder:createNeume(Neumes.Bivirga.new(), false)
    end
  end
}
states.apostropha = {
  neume = function()
    return Neumes.Apostropha.new()
  end,
  handle = function(currNote, prevNote, notesRemaining, builder)
    if currNote.staffPosition == prevNote.staffPosition then
      return states.distropha
    else
      return builder:createNeume(Neumes.Apostropha.new(), false)
    end
  end
}
states.distropha = {
  neume = function()
    return Neumes.Distropha.new()
  end,
  handle = function(currNote, prevNote, notesRemaining, builder)
    if currNote.staffPosition == prevNote.staffPosition then
      if prevNote.morae and #prevNote.morae > 0 then
        return builder:createNeume(Neumes.Distropha.new(), false)
      else
        return states.tristropha
      end
    else
      return builder:createNeume(Neumes.Apostropha.new(), false, false)
    end
  end
}
states.tristropha = {
  neume = function()
    return Neumes.Tristropha.new()
  end,
  handle = function(currNote, prevNote, notesRemaining, builder)
    return builder:createNeume(Neumes.Distropha.new(), false, false)
  end
}
states.torculus = {
  neume = function()
    return Neumes.Torculus.new()
  end,
  handle = function(currNote, prevNote, notesRemaining, builder)
    if currNote.shape == NoteShape.Default and currNote.staffPosition > prevNote.staffPosition then
      if currNote.ictus then
        currNote.ictus.positionHint = MarkingPositionHint.Above
      end
      return states.torculusResupinus
    end
    return builder:createNeume(Neumes.Torculus.new(), false)
  end
}
states.torculusResupinus = {
  neume = function()
    return Neumes.TorculusResupinus.new()
  end,
  handle = function(currNote, prevNote, notesRemaining, builder)
    if currNote.shape == NoteShape.Default and currNote.staffPosition < prevNote.staffPosition then
      return builder:createNeume(Neumes.TorculusResupinusFlexus.new(), true)
    else
      return builder:createNeume(Neumes.TorculusResupinus.new(), false)
    end
  end
}
createNeumesFromNotes = function(ctxt, notes, finalTrailingSpace)
  local builder = NeumeBuilder.new(notes)
  local neumes = builder.neumes
  local state = states.unknown
  while builder.currNoteIndex < #notes do
    local prevNote
    if builder.currNoteIndex > 0 then
      prevNote = notes[builder.currNoteIndex]
    else
      prevNote = nil
    end
    local currNote = notes[builder.currNoteIndex + 1]
    if (currNote.linea or currNote.quadratum) and state ~= states.unknown then
      state = builder:createNeume(state.neume(), false)
    else
      state = state.handle(currNote, prevNote, #notes - 1 - builder.currNoteIndex, builder)
    end
    if builder.currNoteIndex == #notes - 1 and state ~= states.unknown then
      builder:createNeume(state.neume(), true)
    end
    builder.currNoteIndex = builder.currNoteIndex + 1
  end
  setFinalTrailingSpace(ctxt, neumes, finalTrailingSpace)
  return neumes
end
createFusedNeumes = function(ctxt, notes, finalTrailingSpace, autoFused)
  local pieces = { }
  local startsArea
  startsArea = function(note)
    return js.truthy(note.autoFusion and note.autoFusion.start)
  end
  local addNeumes
  addNeumes = function(someNotes, fused)
    local neumes = createNeumesFromNotes(ctxt, someNotes, DefaultTrailingSpace)
    for i = 1, #neumes do
      local neume = neumes[i]
      local neumeFused = fused and i == 1
      pieces[#pieces + 1] = {
        glyph = fusedGlyphOfNeume(neume, neumeFused),
        neume = neume,
        fused = neumeFused
      }
    end
  end
  local addSegment
  addSegment = function(segment, fusedAfter)
    local glyphs = { }
    local i = 0
    local fused = js.truthy(segment[1].fused) and not isNeverFused(segment[1])
    while i < #segment do
      local glyph = nextGregorioGlyph(segment, i)
      glyphs[#glyphs + 1] = {
        start = i,
        length = glyph.length,
        kind = glyph.kind,
        fused = fused
      }
      fused = js.truthy(glyph.fusesNext)
      i = i + glyph.length
    end
    local first = 0
    while first < #glyphs and glyphs[first + 1].fused and glyphs[first + 1].kind do
      first = first + 1
    end
    local last = #glyphs
    if fusedAfter then
      while last > first and glyphs[last].kind and (last == #glyphs or glyphs[last + 1].fused) do
        last = last - 1
      end
    end
    local addGlyph
    addGlyph = function(glyph)
      local slice = { }
      for k = glyph.start + 1, glyph.start + glyph.length do
        slice[#slice + 1] = segment[k]
      end
      pieces[#pieces + 1] = {
        glyph = {
          kind = glyph.kind,
          notes = slice,
          fused = glyph.fused
        },
        fused = glyph.fused
      }
    end
    for k = 1, first do
      addGlyph(glyphs[k])
    end
    if last > first then
      local slice = { }
      for k = glyphs[first + 1].start + 1, glyphs[last].start + glyphs[last].length do
        slice[#slice + 1] = segment[k]
      end
      addNeumes(slice, glyphs[first + 1].fused)
    end
    for k = last + 1, #glyphs do
      addGlyph(glyphs[k])
    end
  end
  local addAutoFused
  addAutoFused = function(areaNotes)
    local fusing = { }
    local fusingIsFused = false
    local others = { }
    local othersAreFused = false
    local endedWithNote = false
    local fusingInterval = 0
    local endFusing
    endFusing = function()
      if #fusing > 0 then
        local _list_1 = splitFusion(fusing, fusingIsFused, fusingInterval)
        for _index_0 = 1, #_list_1 do
          local piece = _list_1[_index_0]
          pieces[#pieces + 1] = piece
        end
      end
      fusing = { }
    end
    local endOthers
    endOthers = function()
      if #others > 0 then
        addNeumes(others, othersAreFused)
      end
      others = { }
    end
    for _index_0 = 1, #areaNotes do
      local note = areaNotes[_index_0]
      if #fusing > 0 and isTailLiquescent(note) and not note.fused and band(note.liquescent, LiquescentType.InitioDebilis) == 0 then
        fusing[#fusing + 1] = note
        endFusing()
        endedWithNote = true
      elseif isAutoFusible(note) then
        local previous = others[#others]
        endOthers()
        if startsAutoFusedGlyph(note) then
          endFusing()
        end
        if #fusing == 0 then
          fusingIsFused = js.truthy(note.fused) or (not startsArea(note) and band(note.liquescent, LiquescentType.InitioDebilis) == 0)
          if previous and not startsAutoFusedGlyph(note) and (previous.shape == NoteShape.Stropha or previous.shape == NoteShape.Virga) then
            fusingInterval = gabcStaffPosition(note) - gabcStaffPosition(previous)
          else
            fusingInterval = 0
          end
        end
        fusing[#fusing + 1] = note
        endedWithNote = isTailLiquescent(note) or note.shape == NoteShape.Virga
        if endedWithNote then
          endFusing()
        end
      else
        endFusing()
        if note.fused then
          endOthers()
        end
        if not (#others > 0) then
          othersAreFused = (js.truthy(note.fused) or (not startsArea(note) and endedWithNote)) and not isNeverFused(note)
        end
        others[#others + 1] = note
        endedWithNote = false
      end
    end
    endFusing()
    return endOthers()
  end
  local start = 0
  while start < #notes do
    local inArea = autoFused[notes[start + 1]] == true
    local endp = start + 1
    while endp < #notes and (autoFused[notes[endp + 1]] == true) == inArea and not (inArea and startsArea(notes[endp + 1])) do
      endp = endp + 1
    end
    if inArea then
      local slice = { }
      for k = start + 1, endp do
        slice[#slice + 1] = notes[k]
      end
      addAutoFused(slice)
    else
      local segmentStart = start
      while segmentStart < endp do
        local segmentEnd = segmentStart + 1
        while segmentEnd < endp and not notes[segmentEnd + 1].fused do
          segmentEnd = segmentEnd + 1
        end
        local slice = { }
        for k = segmentStart + 1, segmentEnd do
          slice[#slice + 1] = notes[k]
        end
        addSegment(slice, (segmentEnd < #notes and js.truthy(notes[segmentEnd + 1].fused) and not isNeverFused(notes[segmentEnd + 1])))
        segmentStart = segmentEnd
      end
    end
    start = endp
  end
  local neumes = { }
  local fusedToPrevious = { }
  local first = 1
  while first <= #pieces do
    local last = first + 1
    if pieces[first].glyph then
      while last <= #pieces and pieces[last].fused and pieces[last].glyph do
        last = last + 1
      end
    end
    local run = { }
    for k = first, last - 1 do
      run[#run + 1] = pieces[k]
    end
    local runNeumes = { }
    if #run > 1 or (run[1].glyph and run[1].fused) then
      local glyphList = { }
      for _index_0 = 1, #run do
        local piece = run[_index_0]
        glyphList[#glyphList + 1] = piece.glyph
      end
      local neume = Neumes.FusedNeume.new(glyphList)
      local lastNeume = run[#run].neume
      if lastNeume then
        neume.trailingSpace = lastNeume.trailingSpace
        neume.keepWithNext = lastNeume.keepWithNext
        neume.allowLineBreakBeforeNext = lastNeume.allowLineBreakBeforeNext
      end
      for i = 1, #neume.notes do
        local note = neume.notes[i]
        if note.alText then
          neume.alText = neume.alText or { }
          neume.alText[#neume.alText + 1] = note.alText
          note.alText.noteIndex = i - 1
        end
      end
      runNeumes = {
        neume
      }
    elseif run[1].neume then
      runNeumes = {
        run[1].neume
      }
    else
      runNeumes = createNeumesFromNotes(ctxt, run[1].glyph.notes, DefaultTrailingSpace)
    end
    for i = 1, #runNeumes do
      neumes[#neumes + 1] = runNeumes[i]
      fusedToPrevious[#fusedToPrevious + 1] = (i == 1 and run[1].fused and #neumes > 1)
    end
    first = last
  end
  for n = 1, #neumes - 1 do
    local current = neumes[n]
    if fusedToPrevious[n + 1] then
      if js.isa(current, Neumes.FusedNeume) then
        current.fusedToNext = true
      end
      neumes[n + 1].fusedToPrevious = true
      current.trailingSpace = 0
      current.keepWithNext = true
      current.allowLineBreakBeforeNext = false
    elseif js.is_callable(current.trailingSpace) and type(current.trailingSpace) == "table" and current.trailingSpace.isDefault then
      current.keepWithNext = true
      if neumes[n + 1].notes[1].shape == NoteShape.Quilisma then
        current.trailingSpace = 0
      else
        current.trailingSpace = TrailingSpaceMultiple(1)
        current.allowLineBreakBeforeNext = true
      end
    end
  end
  setFinalTrailingSpace(ctxt, neumes, finalTrailingSpace)
  return neumes
end
createNoteFromData = function(ctxt, clef, data, notes, sourceIndex)
  local note = Note.new()
  note.sourceIndex = sourceIndex
  note.sourceGabc = restoreEscapes(data)
  local episemaBlocks = marksForNext.episemaBlocks
  if episemaBlocks and (episemaBlocks.above or episemaBlocks.below) then
    note.episemaTuning = {
      above = episemaBlocks.above,
      below = episemaBlocks.below
    }
  end
  if js.length16(data) < 1 then
    error("Invalid note data: " .. tostring(data))
  end
  if js.charat16(data, 0) == "-" then
    note.liquescent = LiquescentType.InitioDebilis
    data = js.slice16(data, 1)
  elseif js.charat16(data, 0) == "@" then
    note.fused = true
    data = js.slice16(data, 1)
  end
  if js.length16(data) < 1 then
    error("Invalid note data: " .. tostring(data))
  end
  local firstChar = js.charat16(data, 0)
  if js.upper(firstChar) == firstChar and js.lower(firstChar) ~= firstChar then
    note.shape = NoteShape.Inclinatum
    local second = js.charat16(data, 1)
    local leanings = {
      "descending",
      "ascending",
      "unison"
    }
    local leaning = leanings[(tonumber(second) or -1) + 1]
    if leaning then
      note.leaning = leaning
    end
  end
  setStaffPositionAndOffset(note, data, clef)
  note.pitch = clef:staffPositionToPitch(note.staffPosition)
  local mark = nil
  local episemaNoteIndex = #notes
  local episemaNote = note
  local i = 1
  local startRepeatedNote
  startRepeatedNote = function(sourceGabc)
    local newNote = Note.new()
    newNote.sourceIndex = sourceIndex + i
    newNote.sourceGabc = sourceGabc
    newNote.staffPosition = note.staffPosition
    newNote.pitch = note.pitch
    notes[#notes + 1] = note
    note = newNote
    episemaNoteIndex = episemaNoteIndex + 1
  end
  while i < js.length16(data) do
    local c = js.charat16(data, i)
    local lookahead = "\0"
    local haveLookahead = i + 1 < js.length16(data)
    if haveLookahead then
      lookahead = js.charat16(data, i + 1)
    end
    if c == "." then
      mark = nil
      if #note.morae > 0 and #notes > 0 then
        local previousNote = notes[#notes]
        local previousMora = note.morae[#note.morae]
        previousMora.note = previousNote
      end
      mark = Markings.Mora.new(ctxt, note)
      if haveLookahead and lookahead == "1" then
        mark.positionHint = MarkingPositionHint.Above
      elseif haveLookahead and lookahead == "0" then
        mark.positionHint = MarkingPositionHint.Below
      end
      note.morae[#note.morae + 1] = mark
    elseif c == "_" then
      local episemaHadModifier = false
      mark = Markings.HorizontalEpisema.new(episemaNote)
      while haveLookahead do
        if lookahead == "0" then
          mark.positionHint = MarkingPositionHint.Below
        elseif lookahead == "1" then
          mark.positionHint = MarkingPositionHint.Above
        elseif lookahead == "2" then
          mark.terminating = true
        elseif lookahead == "3" then
          mark.alignment = Markings.HorizontalEpisemaAlignment.Left
        elseif lookahead == "4" then
          mark.alignment = Markings.HorizontalEpisemaAlignment.Center
        elseif lookahead == "5" then
          mark.alignment = Markings.HorizontalEpisemaAlignment.Right
        else
          break
        end
        if mark.alignment ~= Markings.HorizontalEpisemaAlignment.Default and mark.positionHint ~= MarkingPositionHint.Below then
          episemaHadModifier = true
        end
        i = i + 1
        haveLookahead = i + 1 < js.length16(data)
        if haveLookahead then
          lookahead = js.charat16(data, i + 1)
        end
      end
      if episemaNote then
        episemaNote.episemata[#episemaNote.episemata + 1] = mark
      end
      if episemaNote == note and episemaHadModifier then
        episemaNote = note
      elseif episemaNoteIndex >= 0 and #notes > 0 then
        episemaNoteIndex = episemaNoteIndex - 1
        episemaNote = notes[episemaNoteIndex + 1]
      end
    elseif c == "'" then
      mark = Markings.Ictus.new(ctxt, note)
      if haveLookahead and lookahead == "1" then
        mark.positionHint = MarkingPositionHint.Above
      elseif haveLookahead and lookahead == "0" then
        mark.positionHint = MarkingPositionHint.Below
      elseif note.shape == NoteShape.Virga then
        mark.positionHint = MarkingPositionHint.Above
      end
      note.ictus = mark
    elseif c == "|" then
      note.inclinataFlags = (note.inclinataFlags or 0) + 1
    elseif c == "r" then
      if haveLookahead and R.test((R.compile([==[^[0-8]$]==], "")), lookahead) then
        if lookahead == "0" then
          note.shapeModifiers = bor(note.shapeModifiers, NoteShapeModifiers.Cavum)
          note.shapeModifiers = bor(note.shapeModifiers, NoteShapeModifiers.Linea)
        elseif lookahead == "1" then
          note.accent = Markings.Accent.new(ctxt, note, GlyphCode.AcuteAccent)
        elseif lookahead == "2" then
          note.accent = Markings.Accent.new(ctxt, note, GlyphCode.GraveAccent)
        elseif lookahead == "3" then
          note.accent = Markings.Accent.new(ctxt, note, GlyphCode.Circle)
        elseif lookahead == "4" then
          note.accent = Markings.Accent.new(ctxt, note, GlyphCode.Semicircle)
        elseif lookahead == "5" then
          note.accent = Markings.Accent.new(ctxt, note, GlyphCode.ReversedSemicircle)
        elseif lookahead == "6" then
          note.accent = Markings.MusicaFicta.new(ctxt, note, GlyphCode.Flat)
        elseif lookahead == "7" then
          note.accent = Markings.MusicaFicta.new(ctxt, note, GlyphCode.Natural)
        elseif lookahead == "8" then
          note.accent = Markings.MusicaFicta.new(ctxt, note, GlyphCode.Sharp)
        end
        i = i + 1
      else
        note.shapeModifiers = bor(note.shapeModifiers, NoteShapeModifiers.Cavum)
      end
    elseif c == "R" then
      note.shapeModifiers = bor(note.shapeModifiers, NoteShapeModifiers.Linea)
    elseif c == "s" then
      if note.shape == NoteShape.Stropha then
        startRepeatedNote("s")
      end
      note.shape = NoteShape.Stropha
    elseif c == "v" then
      if note.shape == NoteShape.Virga then
        startRepeatedNote("v")
      end
      note.shape = NoteShape.Virga
    elseif c == "V" then
      if js.charat16(data, i - 1) == "V" then
        note.shapeModifiers = band(note.shapeModifiers, bnot(NoteShapeModifiers.Reverse))
        startRepeatedNote("V")
        note.shape = NoteShape.Virga
      else
        note.shape = NoteShape.Virga
        note.shapeModifiers = bor(note.shapeModifiers, NoteShapeModifiers.Reverse)
      end
    elseif c == "w" then
      note.shape = NoteShape.Quilisma
    elseif c == "W" then
      note.shape = NoteShape.Quilisma
      note.quilismaQuadratum = true
    elseif c == "q" then
      note.quadratum = true
    elseif c == "=" then
      note.linea = true
    elseif c == "o" or c == "O" then
      note.shape = NoteShape.Oriscus
      if c == "O" then
        note.shapeModifiers = bor(note.shapeModifiers, NoteShapeModifiers.Stemmed)
      end
      if haveLookahead and (lookahead == "<" or lookahead == "1") then
        note.shapeModifiers = bor(note.shapeModifiers, NoteShapeModifiers.Ascending)
        i = i + 1
      elseif haveLookahead and (lookahead == ">" or lookahead == "0") then
        note.shapeModifiers = bor(note.shapeModifiers, NoteShapeModifiers.Descending)
        i = i + 1
      end
    elseif c == "~" then
      if note.shape == NoteShape.Inclinatum then
        note.liquescent = bor(note.liquescent, LiquescentType.Small)
      elseif note.shape == NoteShape.Oriscus then
        note.liquescent = bor(note.liquescent, LiquescentType.Large)
      else
        note.liquescent = bor(note.liquescent, LiquescentType.Small)
      end
    elseif c == "<" then
      note.liquescent = bor(note.liquescent, LiquescentType.Ascending)
    elseif c == ">" then
      note.liquescent = bor(note.liquescent, LiquescentType.Descending)
    elseif c == "x" or c == "X" then
      if note.pitch.step == Step.Mi then
        note.pitch.step = Step.Me
      elseif note.pitch.step == Step.Ti then
        note.pitch.step = Step.Te
      end
    elseif c == "y" or c == "Y" then
      if note.pitch.step == Step.Te then
        note.pitch.step = Step.Ti
      elseif note.pitch.step == Step.Me then
        note.pitch.step = Step.Mi
      elseif note.pitch.step == Step.Du then
        note.pitch.step = Step.Do
      elseif note.pitch.step == Step.Fu then
        note.pitch.step = Step.Fa
      end
    elseif c == "#" then
      if note.pitch.step == Step.Do then
        note.pitch.step = Step.Du
      elseif note.pitch.step == Step.Fa then
        note.pitch.step = Step.Fu
      end
    elseif c == "[" then
      local startIndex = i + 1
      i = i + 1
      while i < js.length16(data) and js.charat16(data, i) ~= "]" do
        i = i + 1
      end
      processInstructionForNote(ctxt, note, js.slice16(data, startIndex, i), startIndex)
    end
    i = i + 1
  end
  notes[#notes + 1] = note
end
processInstructionForNote = function(ctxt, note, instruction, sourceIndexOffset)
  if instruction == "nocustos" then
    note.noCustos = true
    return 
  end
  if processDecorationForNote(note, instruction) then
    return 
  end
  local results = R.exec_at(bracketedCommandRegex, instruction, 0)
  if results == nil then
    return 
  end
  local cmd, data = results[1], results[2]
  if cmd == "cs" then
    note.choralSign = ChoralSign.new(ctxt, data, note, note.sourceIndex + sourceIndexOffset)
    note.choralNabc = nil
    return 
  elseif cmd == "cn" then
    note.choralNabc = NabcChoralSign.new(data, note, note.sourceIndex + sourceIndexOffset)
    note.choralSign = nil
    return 
  elseif cmd == "alt" then
    note.alText = AboveLinesText.new(ctxt, data, note, note.sourceIndex + sourceIndexOffset)
    return 
  elseif cmd == "shape" then
    note.shapeHint = data
    return 
  elseif cmd == "ll" then
    if note.lowLedgerLine == nil and R.test((R.compile([==[^[01]$]==], "")), data) then
      note.lowLedgerLine = data == "1"
    end
    return 
  elseif cmd == "hl" then
    if note.highLedgerLine == nil and R.test((R.compile([==[^[01]$]==], "")), data) then
      note.highLedgerLine = data == "1"
    end
    return 
  end
  results = R.exec_at(braceSpecRegex, instruction, 0)
  if results == nil then
    return 
  end
  local above = results[1] == "o"
  local shape = Markings.BraceShape.CurlyBrace
  if results[2] == "b" then
    shape = Markings.BraceShape.RoundBrace
  elseif results[2] == "cb" then
    shape = Markings.BraceShape.CurlyBrace
  elseif results[2] == "cba" then
    shape = Markings.BraceShape.AccentedCurlyBrace
  end
  local attachmentPoint
  if results[3] == "1" then
    attachmentPoint = Markings.BraceAttachment.Left
  else
    attachmentPoint = Markings.BraceAttachment.Right
  end
  if results[4] == "{" or results[5] then
    note.braceStart = Markings.BracePoint.new(note, above, shape, attachmentPoint)
  else
    note.braceEnd = Markings.BracePoint.new(note, above, shape, attachmentPoint)
  end
  if results[5] then
    note.braceStart.automatic = true
    note.braceStart.length = tex.texLengthToStaffIntervals(results[5])
  end
end
endAutomaticBrace = function(note)
  if note.braceEnd and note.braceEnd.automatic then
    note.braceEnd = nil
  end
  if needToEndBrace and not note.braceStart and not note.braceEnd then
    note.braceEnd = Markings.BracePoint.new(note, needToEndBrace.isAbove, needToEndBrace.shape, ((function()
      if needToEndBrace.attachment == Markings.BraceAttachment.Left then
        return Markings.BraceAttachment.Right
      else
        return Markings.BraceAttachment.Left
      end
    end)()))
    note.braceEnd.automatic = true
    needToEndBrace = nil
  elseif note.braceStart and note.braceStart.automatic then
    needToEndBrace = note.braceStart
  end
end
processDecorationForNote = function(note, instruction)
  if processEpisemaTuning(instruction, note) then
    return true
  end
  local results = R.exec_at(ledgerLineRegex, instruction, 0)
  if results then
    if results[2] and results[1] == "o" then
      if note.ledgerLineAbove == nil then
        note.ledgerLineAbove = results[2] == "1"
      end
    elseif results[2] then
      if note.ledgerLineBelow == nil then
        note.ledgerLineBelow = results[2] == "1"
      end
    else
      local line = customLedgerLine(results)
      if line then
        note.customLedgerLines = (note.customLedgerLines or { })
        note.customLedgerLines[#note.customLedgerLines + 1] = line
      end
    end
    return true
  end
  results = R.exec_at(slurRegex, instruction, 0)
  if results then
    local mark = {
      isAbove = results[1] == "o",
      shift = tonumber(results[2]),
      kind = ((function()
        if results[5] == "{" then
          return "start"
        elseif results[5] == "}" then
          return "end"
        else
          return "fixed"
        end
      end)())
    }
    if mark.kind == "fixed" then
      local width = tex.texLengthToStaffIntervals(results[3])
      local height = tex.texLengthToStaffIntervals(results[4])
      if width == nil or height == nil then
        return true
      end
      mark.width = width
      mark.height = height
    end
    note.slurs = (note.slurs or { })
    note.slurs[#note.slurs + 1] = mark
    return true
  end
  return false
end
processEpisemaTuning = function(instruction, note)
  local results = R.exec_at(episemaTuningRegex, instruction, 0)
  if not (results) then
    return false
  end
  local side
  if results[1] == "o" then
    side = "above"
  else
    side = "below"
  end
  local hasPositionOrNudge = js.truthy(results[2]) or js.truthy(results[3])
  local tuning = { }
  if results[2] then
    tuning.position = results[2]
  end
  if results[3] then
    local nudge = tex.texLengthToStaffIntervals(results[3])
    if nudge == nil then
      return true
    end
    tuning.nudge = nudge
  end
  local blocks = marksForNext.episemaBlocks or { }
  if results[4] == "{" then
    if not (blocks[side]) then
      local nb = { }
      for k, v in pairs(blocks) do
        nb[k] = v
      end
      local tcopy = { }
      for k, v in pairs(tuning) do
        tcopy[k] = v
      end
      tcopy.block = true
      nb[side] = tcopy
      local nMarks = { }
      for k, v in pairs(marksForNext) do
        nMarks[k] = v
      end
      nMarks.episemaBlocks = nb
      marksForNext = nMarks
    end
  elseif results[4] == "}" then
    if not (hasPositionOrNudge) then
      local nb = { }
      for k, v in pairs(blocks) do
        nb[k] = v
      end
      nb[side] = nil
      local nMarks = { }
      for k, v in pairs(marksForNext) do
        nMarks[k] = v
      end
      nMarks.episemaBlocks = nb
      marksForNext = nMarks
    end
  elseif note and hasPositionOrNudge and not blocks[side] then
    local merged = { }
    if note.episemaTuning then
      for k, v in pairs(note.episemaTuning) do
        merged[k] = v
      end
    end
    merged[side] = tuning
    note.episemaTuning = merged
  end
  return true
end
customLedgerLine = function(results)
  local isAbove = results[1] == "o"
  if results[3] then
    return {
      isAbove = isAbove,
      kind = "end"
    }
  end
  local extent
  extent = function(text)
    if text == "0" then
      return 0
    elseif text == "1" then
      return "overhang"
    else
      return tex.texLengthToStaffIntervals(text)
    end
  end
  local left = extent(results[4])
  local right
  if results[5] == ";" then
    right = tex.texLengthToStaffIntervals(results[6])
  else
    right = extent(results[6])
  end
  if left == nil or right == nil then
    return nil
  end
  return {
    isAbove = isAbove,
    kind = ((function()
      if results[5] == ";" then
        return "fixed"
      else
        return "start"
      end
    end)()),
    left = left,
    right = right
  }
end
gabcHeightToExsurgeHeight = function(gabcHeight)
  local letter = js.lower(gabcHeight)
  return js.char_code_at16(letter, 0) - js.char_code_at16("c", 0) - ((function()
    if letter == "p" then
      return 1
    else
      return 0
    end
  end)())
end
getStaffPositionOffset = function(staffPosition, zeroOrNine)
  local offset = 0
  if zeroOrNine and R.test((R.compile([==[0|9]==], "")), zeroOrNine) then
    local basis
    if js.jsmod(staffPosition, 2) ~= 0 then
      basis = 2
    else
      basis = 1
    end
    offset = ((function()
      if tonumber(zeroOrNine) ~= 0 then
        return basis
      else
        return -basis
      end
    end)()) / 3
  end
  return offset
end
setStaffPositionAndOffset = function(note, gabcAtom, clef)
  local staffPosition = gabcHeightToExsurgeHeight(js.charat16(gabcAtom, 0))
  note.staffPositionOffset = 0
  if js.isa(clef, ChiRhoClef) then
    local first = js.charat16(gabcAtom, 0)
    local isLeaning = js.isa(note, Note) and R.test((R.compile([==[[A-NP]]==], "")), first) and js.charat16(gabcAtom, 1) == "0"
    local zeroOrNine
    if isLeaning then
      zeroOrNine = nil
    else
      zeroOrNine = js.charat16(gabcAtom, 1)
    end
    if js.jsmod(staffPosition, 2) == 0 and zeroOrNine ~= "9" then
      zeroOrNine = "0"
    end
    note.staffPositionOffset = getStaffPositionOffset(staffPosition, zeroOrNine)
  end
  note.staffPosition = staffPosition + note.staffPositionOffset
end
return {
  GabcHeader = GabcHeader,
  createMappingsFromSource = createMappingsFromSource,
  createMappingsFromWords = createMappingsFromWords,
  readSource = readSource,
  getNabcLines = getNabcLines,
  getLyricLines = getLyricLines,
  splitLyricLine = splitLyricLine,
  applyLyricLines = applyLyricLines,
  splitNabc = splitNabc,
  applyHeader = applyHeader,
  modeText = modeText,
  splitWords = splitWords,
  splitMaskedWords = splitMaskedWords,
  parseWord = parseWord,
  parseSource = parseSource,
  createMappingFromWord = createMappingFromWord,
  createSyllableLyrics = createSyllableLyrics,
  createLyric = createLyric,
  makeLyric = makeLyric,
  parseNotations = parseNotations,
  createClef = createClef,
  joinElements = joinElements,
  createNeumesFromNotes = createNeumesFromNotes,
  createFusedNeumes = createFusedNeumes,
  createNoteFromData = createNoteFromData,
  processInstructionForNote = processInstructionForNote,
  processDecorationForNote = processDecorationForNote,
  processEpisemaTuning = processEpisemaTuning,
  customLedgerLine = customLedgerLine,
  setStaffPositionAndOffset = setStaffPositionAndOffset,
  gabcHeightToExsurgeHeight = gabcHeightToExsurgeHeight,
  getStaffPositionOffset = getStaffPositionOffset,
  maskGabc = maskGabc,
  isEmptyWord = isEmptyWord,
  splitWordsAfresh = splitWordsAfresh,
  replaceLyricTies = replaceLyricTies,
  maskWordEnds = maskWordEnds,
  nonEmptyWords = nonEmptyWords,
  setAutomaticLeanings = setAutomaticLeanings,
  markBracketStart = markBracketStart,
  markNoLineBreakStart = markNoLineBreakStart,
  markAutoFusionStart = markAutoFusionStart,
  readSyllableControls = readSyllableControls,
  lyricTextIndex = lyricTextIndex,
  linkTranslation = linkTranslation,
  endTrailingAreas = endTrailingAreas,
  elementCountForNotations = elementCountForNotations,
  TrailingSpaceForAccidental = TrailingSpaceForAccidental,
  hasMarks = hasMarks,
  mergeAreas = mergeAreas,
  openStylesKey = openStylesKey,
  openStylesAfter = openStylesAfter,
  openStylesAfterLines = openStylesAfterLines,
  openingTags = openingTags,
  noMarksForNext = noMarksForNext,
  findHeaderEnd = findHeaderEnd,
  matchHeaderLine = matchHeaderLine,
  camelCaseKey = camelCaseKey,
  readHeaderField = readHeaderField
}
