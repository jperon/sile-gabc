local js = require("exsurge.js")
local R = require("exsurge.regex")
local oop = require("exsurge.oop")
local bit = require("bit")
local core = require("exsurge.core")
local Point, Rect
Point, Rect = core.Point, core.Rect
local CT = require("exsurge.chantconst")
local NoteShape
NoteShape = CT.NoteShape
local D = require("exsurge.drawing")
local ChantLayoutElement, CurlyBraceVisualizer, GlyphCode, joinFragments, Lyric, LyricArray, LyricType, MarkingPositionHint, RoundBraceVisualizer, QuickSvg, A, put
ChantLayoutElement, CurlyBraceVisualizer, GlyphCode, joinFragments, Lyric, LyricArray, LyricType, MarkingPositionHint, RoundBraceVisualizer, QuickSvg, A, put = D.ChantLayoutElement, D.CurlyBraceVisualizer, D.GlyphCode, D.joinFragments, D.Lyric, D.LyricArray, D.LyricType, D.MarkingPositionHint, D.RoundBraceVisualizer, D.QuickSvg, D.A, D.put
local C = require("exsurge.chant")
local ChantLineBreak, Note, TextOnly
ChantLineBreak, Note, TextOnly = C.ChantLineBreak, C.Note, C.TextOnly
local M = require("exsurge.markings")
local BraceAttachment, BracePoint, BraceShape, HorizontalEpisemaAlignment, Slur, ledgerLinePosition
BraceAttachment, BracePoint, BraceShape, HorizontalEpisemaAlignment, Slur, ledgerLinePosition = M.BraceAttachment, M.BracePoint, M.BraceShape, M.HorizontalEpisemaAlignment, M.Slur, M.ledgerLinePosition
local S = require("exsurge.signs")
local AccidentalType, Custos, DoubleBar, FullBar
AccidentalType, Custos, DoubleBar, FullBar = S.AccidentalType, S.Custos, S.DoubleBar, S.FullBar
local ledger = require("exsurge.ledgerlines")
local custosLedgerLineOverhang, hasDrawnLedgerLine, ledgerLineOverhang
custosLedgerLineOverhang, hasDrawnLedgerLine, ledgerLineOverhang = ledger.custosLedgerLineOverhang, ledger.hasDrawnLedgerLine, ledger.ledgerLineOverhang
local Glyphs = require("exsurge.glyphs")
local isClass
isClass = function(obj, cls)
  return type(obj) == "table" and getmetatable(obj) == cls
end
local half
half = function(n)
  return math.floor(n / 2)
end
local FINAL_BAR_SPACE_FACTOR = 2.0314
local minimumDividerSpace
minimumDividerSpace = function(ctxt, notation)
  if not (ctxt.minimumDividerSpace) then
    return 0
  end
  local multiplier = ctxt.neumeSpaceMultipliers["//"]
  if notation and isClass(notation, DoubleBar) then
    multiplier = multiplier * FINAL_BAR_SPACE_FACTOR
  end
  return ctxt.intraNeumeSpacing * multiplier
end
local isHiddenAccidental
isHiddenAccidental = function(notation)
  return notation.isAccidental and notation.hidden and not notation:hasLyrics()
end
local startsWordWithLyrics
startsWordWithLyrics = function(notation)
  return notation:hasLyrics() and (notation.lyrics[1].lyricType == LyricType.BeginningSyllable or notation.lyrics[1].lyricType == LyricType.SingleSyllable)
end
local isClefLineBreak
isClefLineBreak = function(notations, index)
  return js.truthy(notations[index + 1].isClef) and not notations[index + 1]:hasLyrics() and index + 1 < #notations - 1 and isClass(notations[index + 2], ChantLineBreak) and not notations[index + 2]:hasLyrics()
end
local isTextOnlyBeforeDivider
isTextOnlyBeforeDivider = function(notations, index)
  if not (isClass(notations[index + 1], TextOnly)) then
    return false
  end
  local k = index + 1
  while k < #notations do
    if notations[k + 1].isDivider then
      return true
    end
    if not (isClass(notations[k + 1], TextOnly)) then
      return false
    end
    k = k + 1
  end
  return false
end
local breakableSpaceRegex = R.compile([==[(?:\/|\s|\/\[-?(?:\d+\.?\d*|\.\d+)\])$]==], "")
local trailingSpace
trailingSpace = function(source)
  if not (source and source ~= "") then
    return nil
  end
  local m = source:match("(/%[%-?[%d%.]+%])$")
  if m then
    return m
  end
  return source:match("([/ ]+)$")
end
local isExplicitBreak
isExplicitBreak = function(source, allowBreak)
  local space = trailingSpace(source)
  if not (space and allowBreak) then
    return false
  end
  local before = #source - #space
  return not (before > 0 and source:sub(before, before) == "!")
end
local noteCounts
noteCounts = function(score)
  if not (score.noteCounts) then
    local notations = score.notations
    local n = #notations
    local counts = {
      notesInSyllable = { },
      notesBeforeInSyllable = { },
      syllablesFrom = { },
      notesFrom = { }
    }
    for k = 0, n do
      counts.syllablesFrom[k + 1] = 0
      counts.notesFrom[k + 1] = 0
    end
    local syllableStart = 0
    local notes = 0
    local endSyllable
    endSyllable = function(ending)
      for k = syllableStart, ending - 1 do
        counts.notesInSyllable[k + 1] = notes
      end
    end
    for k = 0, n - 1 do
      local notation = notations[k + 1]
      if notation.firstOfParentheses and k > 0 then
        endSyllable(k)
        syllableStart = k
        notes = 0
      end
      counts.notesBeforeInSyllable[k + 1] = notes
      if notation.isNeume and notation.notes then
        notes = notes + #notation.notes
      end
    end
    endSyllable(n)
    for k = n - 1, 0, -1 do
      local notation = notations[k + 1]
      counts.syllablesFrom[k + 1] = counts.syllablesFrom[k + 2] + ((function()
        if notation:hasLyrics() then
          return 1
        else
          return 0
        end
      end)())
      counts.notesFrom[k + 1] = counts.notesFrom[k + 2] + #(notation.notes or { })
    end
    score.noteCounts = counts
  end
  return score.noteCounts
end
local isUnbreakableBefore
isUnbreakableBefore = function(ctxt, score, index)
  local notations = score.notations
  local prev = notations[index]
  local next = notations[index + 1]
  if not (prev and next) then
    return false
  end
  if not (next.isClef or next.isDivider or prev.isDivider or next.firstOfParentheses) then
    local counts = noteCounts(score)
    local notes = counts.notesInSyllable[index + 1]
    local before = counts.notesBeforeInSyllable[index + 1]
    if notes < ctxt.unbreakableSyllableNotes or before < ctxt.unbreakableInitialNotes or notes - before < ctxt.unbreakableFinalNotes then
      return true
    end
  end
  if ctxt.unisonBreakBehavior == "breakable" then
    return false
  end
  local lastNote = prev.notes and prev.notes[#prev.notes]
  local firstNote = next.notes and next.notes[1]
  if not (lastNote and firstNote) then
    return false
  end
  if not (prev.mapping and prev.mapping == next.mapping) then
    return false
  end
  if not (lastNote.staffPosition == firstNote.staffPosition) then
    return false
  end
  local explicitSpace = isExplicitBreak(lastNote.sourceGabc or "", prev.allowLineBreakBeforeNext ~= false)
  return not explicitSpace
end
local goesBelowLyrics
goesBelowLyrics = function(ctxt, notations, index, startIndex)
  local lyrics = notations[index + 1].lyrics
  if not ctxt.useExtraTextOnly or not isClass(notations[index + 1], TextOnly) or not LyricArray.hasOnlyOneLyric(lyrics) then
    return false
  end
  local k = index - 1
  while k >= startIndex and isClass(notations[k + 1], TextOnly) and not notations[k + 1]:hasLyrics() do
    k = k - 1
  end
  if k >= startIndex and isClass(notations[k + 1], TextOnly) then
    return true
  end
  local lyricIndex = LyricArray.indexOfLyric(lyrics)
  if js.length16(lyrics[lyricIndex + 1].text) > 1 then
    return true
  end
  local nxt = notations[index + 2]
  local nextLyric
  if nxt and isClass(nxt, TextOnly) then
    nextLyric = nxt.lyrics[lyricIndex + 1]
  else
    nextLyric = nil
  end
  return js.truthy(nextLyric) and js.length16(nextLyric.text) > 0
end
local startsTextOnlyLine
startsTextOnlyLine = function(ctxt, notations, index)
  local first = index
  while first < #notations and isClass(notations[first + 1], TextOnly) and not notations[first + 1]:hasLyrics() do
    first = first + 1
  end
  if first == #notations or not goesBelowLyrics(ctxt, notations, first, 0) then
    return false
  end
  local k = first + 1
  while k < #notations and not isClass(notations[k + 1], ChantLineBreak) do
    if not isClass(notations[k + 1], TextOnly) and not isClass(notations[k + 1], Custos) then
      return false
    end
    k = k + 1
  end
  return true
end
local allowsCustosBefore
allowsCustosBefore = function(notations, index)
  if index < #notations and isClass(notations[index + 1], Custos) then
    return false
  end
  local k = index
  while k < #notations do
    local _continue_0 = false
    repeat
      do
        local nxt = notations[k + 1]
        if nxt.isClef or isClass(nxt, ChantLineBreak) then
          k = k + 1
          _continue_0 = true
          break
        end
        if nxt.euouae and nxt.euouae.start then
          return false
        end
        break
      end
      _continue_0 = true
    until true
    if not _continue_0 then
      break
    end
  end
  k = index
  while k < #notations do
    if notations[k + 1].isNeume then
      return not notations[k + 1].notes[1].noCustosBefore
    end
    k = k + 1
  end
  return true
end
local ijRegex = require("exsurge.regex").compile([==[^(i\.?)+j\.?]==], "")
local ijStarRegex = require("exsurge.regex").compile([==[^(?:[*†]|i+j\.?)$]==], "")
local R_test_ij
R_test_ij = function(text)
  return require("exsurge.regex").test(ijRegex, text)
end
local copyBeginningLyrics
copyBeginningLyrics = function(ctxt, notation)
  if not (isClass(notation, DoubleBar)) then
    return nil
  end
  local bar = notation
  if not bar:hasLyrics() or (#bar.lyrics == 1 and R_test_ij(bar.lyrics[1].text)) then
    return nil
  end
  local lyrics = { }
  local _list_0 = bar.lyrics
  for _index_0 = 1, #_list_0 do
    local lyric = _list_0[_index_0]
    local newLyric = Lyric.new(ctxt, lyric.originalText, lyric.lyricType, lyric.notation, lyric.notations, lyric.sourceIndex, lyric.openStyles)
    newLyric.elidesToNext = lyric.elidesToNext
    if lyric.verseNumber then
      newLyric.verseNumber = lyric.verseNumber:copy(ctxt, lyric.verseNumber.sourceIndex)
    end
    newLyric.endsVerseNumbers = lyric.endsVerseNumbers
    lyrics[#lyrics + 1] = newLyric
  end
  LyricArray.alignVerseNumbers(ctxt, lyrics)
  local minX = 1.7976931348623157e308
  for _index_0 = 1, #lyrics do
    local l = lyrics[_index_0]
    minX = math.min(minX, l:leftOffset())
  end
  for _index_0 = 1, #lyrics do
    local l = lyrics[_index_0]
    l.bounds.x = l.bounds.x - minX
  end
  return lyrics
end
ijRegex = require("exsurge.regex").compile([==[^(i\.?)+j\.?]==], "")
R_test_ij = function(text)
  return require("exsurge.regex").test(ijRegex, text)
end
local resetNotation
resetNotation = function(ctxt, notation)
  if notation.layoutTrailingSpace ~= nil then
    notation.calculatedTrailingSpace = notation.layoutTrailingSpace
  end
  if notation.alText then
    local _list_0 = notation.alText
    for _index_0 = 1, #_list_0 do
      local text = _list_0[_index_0]
      text.bounds.y = 0
    end
  end
  if notation.translationText then
    local _list_0 = notation.translationText
    for _index_0 = 1, #_list_0 do
      local text = _list_0[_index_0]
      text.bounds.y = 0
    end
  end
  if not (notation:hasLyrics()) then
    return 
  end
  local moved = false
  local _list_0 = notation.lyrics
  for _index_0 = 1, #_list_0 do
    local lyric = _list_0[_index_0]
    if lyric.repeatedVerseNumber then
      lyric.repeatedVerseNumber = nil
      moved = true
    end
    if lyric.needsLayout then
      lyric:recalculateMetrics(ctxt)
      lyric.needsLayout = false
      moved = true
    else
      lyric:resetConnector()
    end
    lyric.bounds.y = 0
    if lyric.lineWidth ~= nil then
      lyric.lineWidth = nil
    end
  end
  if moved then
    return notation:alignLyrics(ctxt)
  end
end
local hasBackspace
hasBackspace = function(ctxt, notation)
  local value
  if js.is_callable(notation.trailingSpace) then
    value = notation.trailingSpace(ctxt)
  else
    value = notation.trailingSpace
  end
  return value < 0
end
local nabcRight
nabcRight = function(line, index, stop)
  if stop == nil then
    stop = index
  end
  local notations = line.score.notations
  local right = -math.huge
  local i = index
  while i >= line.notationsStartIndex do
    local _list_0 = (notations[i + 1].nabcNeumes or { })
    for _index_0 = 1, #_list_0 do
      local nabc = _list_0[_index_0]
      if nabc then
        right = math.max(right, notations[i + 1].bounds.x + nabc.bounds:right())
      end
    end
    if i <= stop and notations[i + 1].firstOfParentheses then
      break
    end
    i = i - 1
  end
  return right
end
local layoutNabcLines
layoutNabcLines = function(ctxt, line, notations)
  local voices = {
    { },
    { }
  }
  for _index_0 = 1, #notations do
    local notation = notations[_index_0]
    for nabcIndex = 1, #(notation.nabcNeumes or { }) do
      local nabc = notation.nabcNeumes[nabcIndex]
      if nabc then
        voices[nabc.voice + 1][#voices[nabc.voice + 1] + 1] = {
          notation,
          nabc
        }
      end
    end
  end
  if #voices[1] == 0 and #voices[2] == 0 then
    return 
  end
  local interval = ctxt.staffInterval
  local high = -math.huge
  local low = math.huge
  for _index_0 = 1, #notations do
    local notation = notations[_index_0]
    local _list_0 = (notation.notes or { })
    for _index_1 = 1, #_list_0 do
      local note = _list_0[_index_1]
      high = math.max(high, note.staffPosition)
      low = math.min(low, note.staffPosition)
    end
  end
  local topLine = 2 * line.score.staffLineCount - 1
  local bounds = line.notationBounds
  local most
  most = function(nabcs, measure)
    local m = 0
    for _index_0 = 1, #nabcs do
      local pair = nabcs[_index_0]
      m = math.max(m, measure(pair[2]) * pair[2].unit)
    end
    return m
  end
  if #voices[1] > 0 then
    local baseline = -topLine * interval - D.NabcDimensions.aboveLinesRaise * interval - math.max(0, high - topLine - D.NabcDimensions.aboveThreshold) * interval - math.max(0, most(voices[1], function(nabc)
      return nabc.layout.depth
    end) - math.max(0, (D.NabcDimensions.aboveLinesHeight - 1) * interval))
    local _list_0 = voices[1]
    for _index_0 = 1, #_list_0 do
      local pair = _list_0[_index_0]
      pair[2]:setBaseline(baseline)
    end
    local height = D.NabcDimensions.aboveLinesHeight * interval + most(voices[1], function(nabc)
      return nabc.layout.raised
    end)
    bounds:union(Rect.new(0, baseline - height, 0, height))
  end
  if #voices[2] > 0 then
    local baseline = -interval + D.NabcDimensions.belowLinesHeight * interval + math.max(0, 1 - low - D.NabcDimensions.belowThreshold) * interval + math.max(0, most(voices[2], function(nabc)
      return nabc.layout.height
    end) - math.max(0, (D.NabcDimensions.belowLinesHeight - 0.5) * interval))
    local _list_0 = voices[2]
    for _index_0 = 1, #_list_0 do
      local pair = _list_0[_index_0]
      pair[2]:setBaseline(baseline)
    end
    bounds:union(Rect.new(0, baseline, 0, most(voices[2], function(nabc)
      return nabc.layout.lowered
    end)))
  end
  local _list_0 = voices[1]
  for _index_0 = 1, #_list_0 do
    local pair = _list_0[_index_0]
    local notation, nabc = pair[1], pair[2]
    bounds:union(Rect.new(notation.bounds.x + nabc.bounds.x, nabc.bounds.y, nabc.bounds.width, nabc.bounds.height))
  end
  local _list_1 = voices[2]
  for _index_0 = 1, #_list_1 do
    local pair = _list_1[_index_0]
    local notation, nabc = pair[1], pair[2]
    bounds:union(Rect.new(notation.bounds.x + nabc.bounds.x, nabc.bounds.y, nabc.bounds.width, nabc.bounds.height))
  end
end
local shrinkConnector
shrinkConnector = function(ctxt, lyric, lyricLines, width)
  return lyric:setConnectorWidth(math.max(width, ((function()
    if lyricLines > 1 then
      return ctxt.intraNeumeSpacing
    else
      return ctxt.minLyricWordSpacing
    end
  end)())))
end
local sumCondensable
sumCondensable = function(spaces)
  local sum = 0
  for _index_0 = 1, #spaces do
    local space = spaces[_index_0]
    sum = sum + space.condensable
  end
  return sum
end
local ChantLine = oop.extend(ChantLayoutElement, {
  init = function(self, score)
    ChantLayoutElement.init(self)
    self.score = score
    self.notationsStartIndex = 0
    self.numNotationsOnLine = 0
    self.notationBounds = nil
    self.staffLeft = 0
    self.staffRight = 0
    self.textLeft = 0
    self.isFirstLine = false
    self.startingClef = nil
    self.custos = nil
    self.clefLineBreak = nil
    self.justify = true
    self.ledgerLines = { }
    self.braces = { }
    self.slurs = { }
    self.nextLine = nil
    self.previousLine = nil
    self.lyricLineHeight = 0
    self.lyricLineBaseline = 0
    self.numLyricLines = 0
    self.spaceAfterNotations = 0
    self.spaceBetweenTextTracks = 0
    self.lastLyrics = { }
    self.lyricRows = { }
    self.extraTextOnlyIndex = nil
    self.extraTextOnlyLyricIndex = 0
  end,
  staffSpaces = function(self)
    return self.score.staffLineCount - 1
  end,
  performLayout = function(self, ctxt)
    local staffSpaces = self.score.staffLineCount - 1
    local staffLineCount = self.score.staffLineCount
    self.notationBounds = Rect.new(self.staffLeft, -(ctxt.staffLineWeight / 2 + staffLineCount * 2 - 1 + ctxt.minSpaceAboveStaff) * ctxt.staffInterval, self.staffRight - self.staffLeft, (ctxt.staffLineWeight + staffSpaces * 2 + ctxt.minSpaceAboveStaff) * ctxt.staffInterval)
    local notations = self.score.notations
    local lastNeumeIndex
    if self.extraTextOnlyIndex == nil then
      lastNeumeIndex = self.notationsStartIndex + self.numNotationsOnLine
    else
      lastNeumeIndex = self.extraTextOnlyIndex
    end
    local lastIndex = self.notationsStartIndex + self.numNotationsOnLine
    self.notationBounds:union(self.startingClef.bounds)
    self.lyricLineHeight = ctxt.textStyles.lyric.size * (ctxt.textStyles.lyric.lineHeight or 1.1)
    self.lyricLineBaseline = 0
    self.numLyricLines = 0
    self.altLineHeight = 0
    self.altLineBaseline = 0
    self.numAltLines = 0
    self.translationLineHeight = ctxt.textStyles.translation.size * (ctxt.textStyles.translation.lineHeight or 1.1)
    self.translationLineBaseline = 0
    self.numTranslationLines = 0
    local aboveLinesLineHeight = ctxt.textStyles.al.size * (ctxt.textStyles.al.lineHeight or 1.1)
    local usedLyricLines = { }
    for i = self.notationsStartIndex, lastNeumeIndex - 1 do
      local notation = notations[i + 1]
      if notation.bounds.height ~= 0 or notation.bounds.width ~= 0 then
        self.notationBounds:union(notation.bounds)
      end
      for j = 1, #notation.lyrics do
        local _continue_0 = false
        repeat
          local lyric = notation.lyrics[j]
          if not lyric.text and not lyric.verseNumber and not lyric.verseNumberInEffect then
            _continue_0 = true
            break
          end
          usedLyricLines[j] = true
          self.lyricLineBaseline = math.max(self.lyricLineBaseline, lyric.origin.y)
          _continue_0 = true
        until true
        if not _continue_0 then
          break
        end
      end
      if notation.alText and self.numAltLines < #notation.alText then
        if notation.alText[1].bounds.height > self.altLineHeight then
          self.altLineHeight = notation.alText[1].bounds.height
        end
        self.altLineBaseline = math.max(self.altLineBaseline, notation.alText[1].origin.y)
        self.numAltLines = math.max(self.numAltLines, #notation.alText)
      end
      if notation.translationText and notation.translationText[1] and notation.translationText[1].text then
        self.translationLineBaseline = math.max(self.translationLineBaseline, notation.translationText[1].origin.y)
        self.numTranslationLines = math.max(self.numTranslationLines, #notation.translationText)
      end
    end
    self.lyricRows = { }
    for j = 1, #usedLyricLines do
      self.lyricRows[j] = self.numLyricLines
      if usedLyricLines[j] then
        self.numLyricLines = self.numLyricLines + 1
      end
    end
    if self.custos then
      self.notationBounds:union(self.custos.bounds)
    end
    local _list_0 = self.braces
    for _index_0 = 1, #_list_0 do
      local brace = _list_0[_index_0]
      self.notationBounds:union(brace.bounds)
    end
    local _list_1 = self.slurs
    for _index_0 = 1, #_list_1 do
      local slur = _list_1[_index_0]
      self.notationBounds:union(slur.bounds)
    end
    local nabcNotations = { }
    for i = self.notationsStartIndex, lastNeumeIndex - 1 do
      nabcNotations[#nabcNotations + 1] = notations[i + 1]
    end
    layoutNabcLines(ctxt, self, nabcNotations)
    local notationBoundsOffset = self.notationBounds:bottom() + ctxt.minSpaceBelowStaff * ctxt.staffInterval
    self.lyricLineBaseline = self.lyricLineBaseline + notationBoundsOffset
    self.translationLineBaseline = self.translationLineBaseline + notationBoundsOffset
    self.altLineBaseline = self.altLineBaseline + (self.notationBounds.y - self.altLineHeight - ctxt.staffInterval * 0.5)
    for i = self.notationsStartIndex, lastNeumeIndex - 1 do
      local notation = notations[i + 1]
      for j = 1, #notation.lyrics do
        notation.lyrics[j].bounds.y = self:lyricRow(j - 1) * self.lyricLineHeight + self.lyricLineBaseline
      end
      local offset = self:lyricRow(#notation.lyrics) * self.lyricLineHeight
      if notation.translationText then
        for j = 1, #notation.translationText do
          notation.translationText[j].bounds.y = offset + self.translationLineBaseline
          offset = offset + self.translationLineHeight
        end
      end
      if notation.alText then
        offset = 0
        for j = 1, #notation.alText do
          notation.alText[j].bounds.y = offset + self.altLineBaseline
          offset = offset - aboveLinesLineHeight
        end
      end
    end
    self.extraTextOnlyHeight = 0
    if ctxt.useExtraTextOnly then
      local extraTextOnlyLyricIndex = self.extraTextOnlyLyricIndex
      if self.extraTextOnlyIndex == nil then
        local lastNotation = notations[lastNeumeIndex] or { }
        if isClass(lastNotation, ChantLineBreak) then
          lastNotation = notations[lastNeumeIndex - 1] or { }
        end
        if isClass(lastNotation, TextOnly) and #lastNotation.lyrics == 1 and lastNotation.lyrics[1].bounds.height > self.lyricLineHeight then
          self.extraTextOnlyHeight = self.lyricLineHeight
        end
      else
        local xOffset = 0
        local lyricLines = self.numLyricLines
        for i = self.notationsStartIndex, self.extraTextOnlyIndex - 1 do
          for j = 1, #notations[i + 1].lyrics do
            local lyric = notations[i + 1].lyrics[j]
            if lyric.text then
              lyricLines = math.max(lyricLines, self:lyricRow(j - 1) + lyric.numLines)
            end
          end
        end
        local offset = (lyricLines - 1) * self.lyricLineHeight
        offset = offset + (self.numTranslationLines * self.translationLineHeight)
        local extraLines = lyricLines - self.numLyricLines
        for i = self.extraTextOnlyIndex, lastIndex - 1 do
          local _continue_0 = false
          repeat
            local notation = notations[i + 1]
            local lyric = notation.lyrics[extraTextOnlyLyricIndex + 1]
            if not (lyric) then
              _continue_0 = true
              break
            end
            if lyric.lineWidth then
              xOffset = self.staffRight - lyric.lineWidth
              offset = offset + self.lyricLineHeight
              extraLines = extraLines + 1
            end
            extraLines = extraLines + (lyric.numLines - 1)
            lyric.bounds.y = offset + self.lyricLineBaseline
            notation.bounds.x = notation.bounds.x + xOffset
            offset = offset + ((lyric.numLines - 1) * self.lyricLineHeight)
            _continue_0 = true
          until true
          if not _continue_0 then
            break
          end
        end
        self.extraTextOnlyHeight = self.lyricLineHeight * extraLines
      end
    end
    if self.startingClef:hasLyrics() then
      for j = 1, #self.startingClef.lyrics do
        self.startingClef.lyrics[j].bounds.y = self:lyricRow(j - 1) * self.lyricLineHeight + self.lyricLineBaseline
      end
    end
    if self.isFirstLine then
      local dropCap
      if self.score:dropCapOnFirstLine(ctxt) then
        dropCap = self.score.dropCap
      else
        dropCap = nil
      end
      if self.score.annotation ~= nil then
        self.score.annotation.bounds.x = self.staffLeft / 2
        self.score.annotation.bounds.y = -ctxt.staffInterval * (staffLineCount * 2 - 1)
        if dropCap ~= nil then
          self.score.annotation.bounds.y = self.score:annotationTop(ctxt, self.lyricLineBaseline, true)
          if self.score.annotation.bounds.y < self.notationBounds.y then
            self.notationBounds.height = self.notationBounds.height + (self.notationBounds.y - self.score.annotation.bounds.y)
            self.notationBounds.y = self.score.annotation.bounds.y
          end
        end
        self.score.annotation.bounds.y = self.score.annotation.bounds.y + self.score.annotation.origin.y
      end
      if dropCap ~= nil then
        dropCap.bounds.x = self.staffLeft / 2
        dropCap.bounds.y = self.lyricLineBaseline - dropCap.origin.y
        self.notationBounds:union(dropCap.bounds)
        dropCap.bounds.y = self.lyricLineBaseline
      end
    end
    if self.numLyricLines > 0 then
      local lyricAndTextRect = Rect.new(0, notationBoundsOffset, 0, self.lyricLineHeight * self.numLyricLines + self.extraTextOnlyHeight + self.translationLineHeight * self.numTranslationLines)
      self.notationBounds:union(lyricAndTextRect)
    end
    if self.numAltLines > 0 then
      local altLineTextRect = Rect.new(0, self.notationBounds.y - self.altLineHeight - 0.5 * ctxt.staffInterval - aboveLinesLineHeight * (self.numAltLines - 1), 0, aboveLinesLineHeight * self.numAltLines)
      self.notationBounds:union(altLineTextRect)
    end
    self.notationBounds:union(Rect.new(0, -ctxt.staffInterval, 0, (ctxt.staffLineWeight / 2 + ctxt.minSpaceBelowStaff) * ctxt.staffInterval))
    for i = self.notationsStartIndex, lastIndex - 1 do
      local _list_2 = notations[i + 1].lyrics
      for _index_0 = 1, #_list_2 do
        local lyric = _list_2[_index_0]
        if lyric and js.truthy(lyric.protrusionWidth) then
          self.notationBounds:union(Rect.new(lyric:getRight(), self.notationBounds.y, 0, 0))
        end
      end
    end
    local totalHeight = self.notationBounds.height
    self.bounds.x = 0
    self.bounds.y = self.notationBounds.y
    self.bounds.width = self.notationBounds:right()
    self.bounds.height = totalHeight
    self.origin = Point.new(self.staffLeft, -self.notationBounds.y)
  end,
  reach = function(self, top, bottom)
    local bounds = self.notationBounds
    local above = math.max(0, bounds.y - top)
    local below = math.max(0, bottom - bounds:bottom())
    bounds:union(Rect.new(bounds.x, bounds.y - above, 0, bounds.height + above + below))
    self.bounds.height = bounds.height
    self.origin.y = -bounds.y
    return {
      above = above,
      below = below
    }
  end,
  createSvgFragment = function(self, ctxt, top, cacheKey)
    if top == nil then
      top = 0
    end
    local cache = self.svgFragmentCache
    local inner = nil
    if cacheKey ~= nil and cache and cache.key == cacheKey then
      inner = cache.inner
    else
      inner = self:createInnerSvgFragment(ctxt)
    end
    if cacheKey ~= nil then
      self.svgFragmentCache = {
        key = cacheKey,
        inner = inner
      }
    end
    return QuickSvg.createFragment("g", A("class", "chantLine", "transform", "translate(" .. js.numstr(self.bounds.x) .. "," .. js.numstr(self.bounds.y - top) .. ")", "element-index", self.elementIndex), inner)
  end,
  createInnerSvgFragment = function(self, ctxt)
    local inner = { }
    local x1 = self.staffLeft
    local x2 = self.staffRight
    local staffSpaces = self.score.staffLineCount - 1
    if ctxt.editable then
      inner[#inner + 1] = QuickSvg.createFragment("rect", A("x", x1, "y", ctxt.staffInterval * (self.score.staffLineCount * -2 + 1), "width", x2 - x1, "height", ctxt.staffInterval * 2 * staffSpaces, "fill", "none"))
    end
    local staffLines = { }
    local i = self.score.staffLineCount * -2 + 1
    while i < 0 do
      staffLines[#staffLines + 1] = QuickSvg.createFragment("line", A("x1", x1, "y1", ctxt.staffInterval * i, "x2", x2, "y2", ctxt.staffInterval * i, "stroke", ctxt.staffLineColor, "stroke-width", ctxt.staffLineWeight, "class", "staffLine"))
      i = i + 2
    end
    inner[#inner + 1] = QuickSvg.createFragment("g", A("class", "staffLines"), table.concat(staffLines))
    local cursor = self:layoutInsertionCursor(ctxt)
    if cursor then
      inner[#inner + 1] = cursor:createSvgFragment(ctxt)
    end
    local _list_0 = self.ledgerLines
    for _index_0 = 1, #_list_0 do
      local ledgerLine = _list_0[_index_0]
      local y = ctxt:calculateHeightFromStaffPosition(ledgerLine.staffPosition)
      inner[#inner + 1] = QuickSvg.createFragment("line", A("x1", ledgerLine.x1, "y1", y, "x2", ledgerLine.x2, "y2", y, "stroke", ctxt.staffLineColor, "stroke-width", ctxt.staffLineWeight, "class", "ledgerLine"))
    end
    local _list_1 = self.braces
    for _index_0 = 1, #_list_1 do
      local brace = _list_1[_index_0]
      inner[#inner + 1] = brace:createSvgFragment(ctxt)
    end
    local _list_2 = self.slurs
    for _index_0 = 1, #_list_2 do
      local slur = _list_2[_index_0]
      inner[#inner + 1] = slur:createSvgFragment(ctxt)
    end
    if self.isFirstLine then
      if self.score.dropCap ~= nil then
        inner[#inner + 1] = self.score.dropCap:createSvgFragment(ctxt)
      end
      if self.score.annotation ~= nil and (not ctxt.mergeAnnotationWithTextLeft or self.score.dropCap) then
        if self.score.annotation.annotations then
          local _list_3 = self.score.annotation.annotations
          for _index_0 = 1, #_list_3 do
            local annotation = _list_3[_index_0]
            inner[#inner + 1] = annotation:createSvgFragment(ctxt)
          end
        else
          inner[#inner + 1] = self.score.annotation:createSvgFragment(ctxt)
        end
      end
    end
    inner[#inner + 1] = self.startingClef:createSvgFragment(ctxt)
    local notations = self.score.notations
    local lastIndex = self.notationsStartIndex + self.numNotationsOnLine
    for i = self.notationsStartIndex, lastIndex - 1 do
      if notations[i + 1] ~= self.custos then
        inner[#inner + 1] = notations[i + 1]:createSvgFragment(ctxt)
      end
    end
    if self.custos then
      inner[#inner + 1] = self.custos:createSvgFragment(ctxt)
    end
    return table.concat(inner)
  end,
  layoutInsertionCursor = function(self, ctxt)
    if self.insertionCursor then
      self.insertionCursor:performLayout(ctxt)
      local element = self.score.insertionElement
      local trailing
      if element.trailingSpace and element.calculatedTrailingSpace then
        trailing = element.calculatedTrailingSpace
      else
        trailing = 0
      end
      self.insertionCursor.bounds.x = element.bounds:right() + trailing / 2 - self.insertionCursor.origin.x
    end
    return self.insertionCursor
  end,
  buildFromChantNotationIndex = function(self, ctxt, newElementStart, width, lineIndex)
    if lineIndex == nil then
      lineIndex = ((function()
        if newElementStart ~= 0 then
          return #self.score.lines
        else
          return 0
        end
      end)())
    else
      lineIndex = lineIndex
    end
    local notations = self.score.notations
    local beginningLyrics = nil
    local prev = nil
    local prevNeume = nil
    local prevLyrics = { }
    local condensableSpaces = {
      sum = 0
    }
    self.notationsStartIndex = newElementStart
    self.numNotationsOnLine = 0
    self.clefLineBreak = nil
    self.svgFragmentCache = nil
    self.paddingLeft = 0
    self.extraTextOnlyIndex = nil
    self.extraTextOnlyLyricIndex = 0
    local extent = self.score:lineExtent(ctxt, lineIndex, width)
    self.staffLeft = extent.left
    self.staffRight = extent.right
    self.textLeft = extent.textLeft
    self.isFirstLine = lineIndex == 0
    if self.isFirstLine then
      if self.score.dropCap then
        self.paddingLeft = (self.staffLeft - self.score.dropCap.bounds.width) / 2
      end
    else
      prev = notations[newElementStart]
      beginningLyrics = copyBeginningLyrics(ctxt, prev)
      if beginningLyrics then
        local _list_0 = prev.lyrics
        for _index_0 = 1, #_list_0 do
          local lyric = _list_0[_index_0]
          lyric.bounds.y = 9007199254740991
        end
      end
    end
    local startsWithClefChange = js.truthy(#notations > 0 and notations[newElementStart + 1].isClef)
    if startsWithClefChange then
      ctxt.activeClef = notations[newElementStart + 1]
      notations[newElementStart + 1].line = self
      newElementStart = newElementStart + 1
      self.notationsStartIndex = self.notationsStartIndex + 1
      local previousLine = lineIndex > 0 and self.score.lines and self.score.lines[lineIndex]
      if previousLine and previousLine.clefLineBreak and previousLine.clefLineBreak == notations[newElementStart + 1] then
        notations[newElementStart + 1].line = self
        newElementStart = newElementStart + 1
        self.notationsStartIndex = self.notationsStartIndex + 1
      end
    end
    self.startingClef = ctxt.activeClef:clone()
    self.startingClef:performLayout(ctxt)
    if ctxt.clefVisibility ~= "visible" and not startsWithClefChange then
      self.startingClef:hide(ctxt)
    end
    self.startingClef.bounds.x = self.staffLeft
    local curr = self.startingClef
    if beginningLyrics then
      LyricArray.setNotation(beginningLyrics, curr)
    end
    local rightNotationBoundary = self.staffRight - Glyphs.CustosLong.bounds.width * ctxt.glyphScaling
    local lastTranslationTextWithEndNeume = nil
    local lastNotationIndex = #notations - 1
    if curr:hasLyrics() then
      LyricArray.mergeIn(self.lastLyrics, curr.lyrics)
    end
    if ctxt.lastStartBrace and not ctxt.lastStartBrace.note then
      ctxt.lastStartBrace.note = self.startingClef
    end
    local lastLyricsBeforeTextOnly = nil
    local textOnlyStartIndex = nil
    local firstOnLine = nil
    self.furthestLaidOut = newElementStart
    local i = newElementStart
    while i <= lastNotationIndex do
      local _continue_0 = false
      repeat
        if not (isHiddenAccidental(curr)) then
          prev = curr
          if not (isClass(curr, TextOnly)) then
            prevNeume = curr
          end
        end
        curr = notations[i + 1]
        if i > self.furthestLaidOut then
          self.furthestLaidOut = i
        end
        if width > 0 and self.numNotationsOnLine > 0 and isClefLineBreak(notations, i) then
          self.clefLineBreak = notations[i + 2]
          self.justify = self.clefLineBreak.justify or self.extraTextOnlyIndex ~= nil or self:getWhitespaceOnRight(ctxt) < 0
          if self.justify then
            self:findNeumesToJustify(prevLyrics)
          end
          break
        end
        resetNotation(ctxt, curr)
        self:repeatVerseNumbers(ctxt, i)
        if curr.isAccidental and curr.soft then
          curr:setHidden(ctxt, not self:isSoftAccidentalVisible(i))
        elseif curr.isNeume then
          self:spaceNeumeBeforeSoftAccidental(ctxt, i)
        end
        local actualRightBoundary = nil
        if i == lastNotationIndex or isClass(curr, Custos) or (isClass(prev, Custos) and curr.isDivider) or (isClass(curr, ChantLineBreak) and isClass(prevNeume, Custos)) or (isClass(curr, TextOnly) and isClass(prevNeume, Custos)) then
          actualRightBoundary = self.staffRight
        elseif i == lastNotationIndex - 1 then
          actualRightBoundary = math.max(rightNotationBoundary, self.staffRight - notations[lastNotationIndex + 1].bounds.width)
        else
          actualRightBoundary = rightNotationBoundary
        end
        local planned = self.plannedEnd ~= nil and i < self.plannedEnd
        if planned then
          if self.extraTextOnlyIndex == nil and goesBelowLyrics(ctxt, notations, i, self.notationsStartIndex) then
            actualRightBoundary = self.staffRight
          else
            actualRightBoundary = math.huge
          end
        end
        local forceBreak = not planned and not curr.isDivider and not isClass(curr, ChantLineBreak) and not isClass(curr, Custos) and not (isClass(curr, TextOnly) and curr:hasLyrics() and R.test(ijStarRegex, curr.lyrics[1].text)) and lastNotationIndex - i > 1 and not prevNeume.keepWithNext and prevNeume.bounds:right() >= rightNotationBoundary
        forceBreak = forceBreak or self.plannedEnd == i or (self.extraTextOnlyIndex ~= nil and not isClass(curr, TextOnly) and not isClass(curr, ChantLineBreak) and not isClass(curr, Custos) and curr:hasLyrics())
        if isClass(curr, TextOnly) and prev == prevNeume then
          lastLyricsBeforeTextOnly = { }
          local _list_0 = self.lastLyrics
          for _index_0 = 1, #_list_0 do
            local lyric = _list_0[_index_0]
            lastLyricsBeforeTextOnly[#lastLyricsBeforeTextOnly + 1] = lyric
          end
          textOnlyStartIndex = i
        end
        if isClass(curr, TextOnly) and notations[(textOnlyStartIndex or -1) + 1] and not notations[(textOnlyStartIndex or -1) + 1]:hasLyrics() then
          textOnlyStartIndex = i
        end
        local fitsOnLine = false
        if isHiddenAccidental(curr) and self.plannedEnd ~= i then
          curr.bounds.x = prevNeume.bounds:right() + prevNeume.calculatedTrailingSpace
          fitsOnLine = true
        else
          local spaces
          if self.extraTextOnlyIndex then
            spaces = {
              sum = 0
            }
          else
            spaces = condensableSpaces
          end
          fitsOnLine = not forceBreak and self:positionNotationElement(ctxt, self.lastLyrics, prevNeume, curr, actualRightBoundary, spaces)
        end
        if not forceBreak and fitsOnLine == false and isClass(curr, ChantLineBreak) and self.extraTextOnlyIndex ~= nil then
          fitsOnLine = true
        end
        if not forceBreak and fitsOnLine == false and curr.isDivider and self.numNotationsOnLine > 0 then
          if ctxt.minimumDividerSpace then
            local minX = prev.bounds:right() + minimumDividerSpace(ctxt, curr)
            if curr.bounds.x > minX then
              curr.bounds.x = minX
            end
          end
          fitsOnLine = true
        end
        local candidateForExtraTextOnlyLine = ctxt.useExtraTextOnly and isClass(curr, TextOnly) and LyricArray.hasOnlyOneLyric(curr.lyrics) and (fitsOnLine == false or self.extraTextOnlyIndex ~= nil)
        local extraTextOnlyLyricIndex = nil
        if candidateForExtraTextOnlyLine and self.extraTextOnlyIndex == nil then
          extraTextOnlyLyricIndex = LyricArray.indexOfLyric(curr.lyrics)
          if textOnlyStartIndex == i then
            local currentLyric = notations[i + 1].lyrics[extraTextOnlyLyricIndex + 1].text
            if js.length16(currentLyric) <= 1 then
              local nextNotation = notations[i + 2]
              candidateForExtraTextOnlyLine = nextNotation and isClass(nextNotation, TextOnly) and nextNotation.lyrics[extraTextOnlyLyricIndex + 1] and js.length16(nextNotation.lyrics[extraTextOnlyLyricIndex + 1].text) > 0
            end
          end
        end
        if planned and not forceBreak and fitsOnLine == false and not candidateForExtraTextOnlyLine then
          fitsOnLine = self:positionNotationElement(ctxt, self.lastLyrics, prevNeume, curr, math.huge, condensableSpaces)
        end
        if candidateForExtraTextOnlyLine then
          extraTextOnlyLyricIndex = self.extraTextOnlyLyricIndex
          if self.extraTextOnlyIndex == nil and #notations[(textOnlyStartIndex or -1) + 1].lyrics > 0 then
            if textOnlyStartIndex == self.notationsStartIndex or not ctxt.startExtraTextOnlyFromFirst then
              textOnlyStartIndex = i
              local lastNotationWithLyrics = nil
              local k = i - 1
              while k >= self.notationsStartIndex do
                if notations[k + 1]:hasLyrics() then
                  lastNotationWithLyrics = notations[k + 1]
                  break
                end
                k = k - 1
              end
              lastLyricsBeforeTextOnly = { }
            end
            if lastNotationWithLyrics then
              local _list_0 = lastNotationWithLyrics.lyrics
              for _index_0 = 1, #_list_0 do
                local lyric = _list_0[_index_0]
                lastLyricsBeforeTextOnly[#lastLyricsBeforeTextOnly + 1] = lyric
              end
            end
            self.extraTextOnlyIndex = textOnlyStartIndex
            extraTextOnlyLyricIndex = LyricArray.indexOfLyric(curr.lyrics)
            self.extraTextOnlyLyricIndex = extraTextOnlyLyricIndex
            self.lastLyricsBeforeTextOnly = lastLyricsBeforeTextOnly
            self.lastLyrics = { }
            i = textOnlyStartIndex
            self.numNotationsOnLine = textOnlyStartIndex - self.notationsStartIndex
            _continue_0 = true
            break
          end
          curr.lyrics[extraTextOnlyLyricIndex + 1].lineWidth = nil
          if not fitsOnLine or i == self.extraTextOnlyIndex then
            curr.bounds.x = self.textLeft + curr.lyrics[extraTextOnlyLyricIndex + 1].origin.x
            local lastLyricRight
            if ctxt.startExtraTextOnlyFromFirst then
              lastLyricRight = LyricArray.getRight(self.lastLyrics) + (ctxt.minLyricWordSpacing or 0)
            else
              lastLyricRight = self.textLeft
            end
            curr.lyrics[extraTextOnlyLyricIndex + 1]:setMaxWidth(ctxt, self.staffRight - self.textLeft, self.staffRight - lastLyricRight)
            firstOnLine = curr
          end
          if firstOnLine then
            firstOnLine.lyrics[extraTextOnlyLyricIndex + 1].lineWidth = curr.lyrics[extraTextOnlyLyricIndex + 1]:getRight()
          end
        elseif fitsOnLine == false then
          local overflow = {
            from = i,
            prev = prevNeume,
            lyrics = { },
            right = -math.huge,
            condensableSpaces = condensableSpaces
          }
          local _list_0 = self.lastLyrics
          for _index_0 = 1, #_list_0 do
            local lyric = _list_0[_index_0]
            overflow.lyrics[#overflow.lyrics + 1] = lyric
          end
          if not (forceBreak) then
            overflow.from = i + 1
            if not (isClass(curr, TextOnly)) then
              overflow.prev = curr
            end
            if curr:hasLyrics() then
              LyricArray.mergeIn(overflow.lyrics, curr.lyrics)
            end
            overflow.right = self:reachOf(curr)
          end
          while self.plannedEnd ~= i and self.numNotationsOnLine > 1 and (curr.isDivider or isClass(curr, Custos) or isTextOnlyBeforeDivider(notations, i)) and not isUnbreakableBefore(ctxt, self.score, i - 1) do
            i = i - 1
            curr = notations[i + 1]
            self.numNotationsOnLine = self.numNotationsOnLine - 1
            if self.lastLyricsBeforeTextOnly and isTextOnlyBeforeDivider(notations, i) then
              self.lastLyricsBeforeTextOnly = nil
            end
          end
          local countSyllables = 0
          local countNotes = 0
          if ctxt.minSyllablesLastLine ~= 0 and ctxt.minNotesLastLine ~= 0 then
            local k = i + 1
            while k < #notations and countSyllables < ctxt.minSyllablesLastLine and countNotes < ctxt.minNotesLastLine do
              local notation = notations[k + 1]
              if notation:hasLyrics() then
                countSyllables = countSyllables + 1
              end
              local _list_1 = (notation.notes or { })
              for _index_0 = 1, #_list_1 do
                local note = _list_1[_index_0]
                if note then
                  countNotes = countNotes + 1
                end
              end
              k = k + 1
            end
          end
          local breakInArea = nil
          local j = i - 1
          while j > self.notationsStartIndex and self.plannedEnd ~= i do
            local _continue_1 = false
            repeat
              local cne = notations[j + 1]
              curr = notations[j + 2]
              if ctxt.minSyllablesLastLine ~= 0 and ctxt.minNotesLastLine ~= 0 then
                countSyllables = countSyllables + ((function()
                  if curr:hasLyrics() then
                    return 1
                  else
                    return 0
                  end
                end)())
                countNotes = countNotes + #(curr.notes or { })
              end
              if cne.firstWithNoWidth then
                self.numNotationsOnLine = self.numNotationsOnLine - 1
                j = j - 1
                _continue_1 = true
                break
              end
              if lastTranslationTextWithEndNeume then
                self.numNotationsOnLine = self.numNotationsOnLine - 1
                if cne == lastTranslationTextWithEndNeume then
                  lastTranslationTextWithEndNeume = nil
                end
                j = j - 1
                _continue_1 = true
                break
              end
              if curr and curr.notes and (curr.notes[1].shape == NoteShape.Quilisma or curr.notes[1].shape == NoteShape.Inclinatum) then
                self.numNotationsOnLine = self.numNotationsOnLine - 1
                j = j - 1
                _continue_1 = true
                break
              end
              if countSyllables < ctxt.minSyllablesLastLine and countNotes < ctxt.minNotesLastLine then
                self.numNotationsOnLine = self.numNotationsOnLine - 1
                j = j - 1
                _continue_1 = true
                break
              end
              if cne.keepWithNext == true then
                if cne.allowLineBreakBeforeNext and not self.maxNumNotationsOnLine and not isUnbreakableBefore(ctxt, self.score, j + 1) and (not self:keepsInArea(j) or self:isOverlongArea(ctxt, j, overflow)) then
                  self.maxNumNotationsOnLine = self.numNotationsOnLine
                end
                self.numNotationsOnLine = self.numNotationsOnLine - 1
              elseif isUnbreakableBefore(ctxt, self.score, j + 1) then
                self.numNotationsOnLine = self.numNotationsOnLine - 1
              elseif self:keepsInArea(j) then
                if breakInArea == nil then
                  breakInArea = self.numNotationsOnLine
                end
                if not self.maxNumNotationsOnLine and self:isOverlongArea(ctxt, j, overflow) then
                  self.maxNumNotationsOnLine = self.numNotationsOnLine
                end
                self.numNotationsOnLine = self.numNotationsOnLine - 1
              else
                break
              end
              j = j - 1
              _continue_1 = true
            until true
            if not _continue_1 then
              break
            end
          end
          if j == self.notationsStartIndex and breakInArea ~= nil then
            self.numNotationsOnLine = breakInArea
          end
          if self.extraTextOnlyIndex and (self.notationsStartIndex + self.numNotationsOnLine) <= self.extraTextOnlyIndex then
            self.extraTextOnlyIndex = nil
          end
          if self.numNotationsOnLine == 0 then
            self.numNotationsOnLine = 1
          end
          curr = self:findNeumesToJustify(prevLyrics)
          self.lastLyrics = prevLyrics
          if self.maxNumNotationsOnLine then
            local extraSpace = self:getWhitespaceOnRight(ctxt)
            if extraSpace / #self.toJustify > ctxt.staffInterval * ctxt.maxExtraSpaceInStaffIntervals then
              local subset = { }
              for k = self.notationsStartIndex + self.numNotationsOnLine, self.notationsStartIndex + self.maxNumNotationsOnLine - 1 do
                subset[#subset + 1] = notations[k + 1]
              end
              LyricArray.mergeInArray(prevLyrics, subset)
              self.numNotationsOnLine = self.maxNumNotationsOnLine
              self.maxNumNotationsOnLine = nil
            end
          end
          local nextIndex = ((function()
            if self.extraTextOnlyIndex == nil then
              return self.notationsStartIndex + self.numNotationsOnLine
            else
              return self.extraTextOnlyIndex
            end
          end)()) + 1
          local nextNotation = self.score.notations[nextIndex]
          if nextNotation and startsWordWithLyrics(nextNotation) and (self.custos or self:wantsEolCustos(ctxt)) then
            if self.custos then
              self.toJustify[#self.toJustify + 1] = self.custos
            else
              self.toJustify[#self.toJustify + 1] = false
            end
          end
          if j - 1 >= self.notationsStartIndex and notations[j + 1].isDivider and isClass(notations[j], Custos) then
            local prevOnLine
            if j - 2 >= self.notationsStartIndex then
              prevOnLine = notations[j - 1]
            else
              prevOnLine = self.startingClef
            end
            prevLyrics = { }
            local k = j - 2
            while k >= self.notationsStartIndex do
              if notations[k + 1]:hasLyrics() then
                LyricArray.mergeIn(prevLyrics, notations[k + 1].lyrics)
                break
              end
              k = k - 1
            end
            if k < self.notationsStartIndex and self.startingClef:hasLyrics() then
              LyricArray.mergeIn(prevLyrics, self.startingClef.lyrics)
            end
            condensableSpaces.sum = condensableSpaces.sum - table.remove(condensableSpaces).condensable
            condensableSpaces.sum = condensableSpaces.sum - table.remove(condensableSpaces).condensable
            self:positionNotationElement(ctxt, prevLyrics, prevOnLine, notations[j + 1], self.staffRight, condensableSpaces)
            self.custos = notations[j]
            self.custos.bounds.x = self.staffRight - self.custos.bounds.width - self.custos.leadingSpace
          end
          local keepIndex = self.notationsStartIndex + self.numNotationsOnLine
          if self.plannedEnd ~= i and notations[keepIndex + 1] and notations[keepIndex + 1].isDivider then
            i = keepIndex
            curr = notations[i]
            _continue_0 = true
            break
          end
          break
        end
        if curr:hasLyrics() then
          LyricArray.mergeIn(self.lastLyrics, curr.lyrics)
        end
        if lastTranslationTextWithEndNeume and curr == lastTranslationTextWithEndNeume.translationText[1].endNeume then
          lastTranslationTextWithEndNeume = nil
        elseif curr.translationText and #curr.translationText > 0 and curr.translationText[1].endNeume then
          lastTranslationTextWithEndNeume = curr
        end
        curr.line = self
        self.numNotationsOnLine = self.numNotationsOnLine + 1
        if curr.isClef then
          ctxt.activeClef = curr
        end
        if isClass(curr, ChantLineBreak) and width > 0 then
          self.justify = curr.justify or self.extraTextOnlyIndex ~= nil or self:getWhitespaceOnRight(ctxt) < 0
          if self.justify then
            self:findNeumesToJustify(prevLyrics)
          end
          break
        end
        if isClass(curr, Custos) then
          self.custos = curr
        elseif curr.isNeume then
          self.custos = nil
        end
        i = i + 1
        _continue_0 = true
      until true
      if not _continue_0 then
        break
      end
    end
    local lastIndex = self.notationsStartIndex + self.numNotationsOnLine - 1
    local last = notations[lastIndex + 1] or { }
    while lastIndex > 0 and (isClass(last, ChantLineBreak) or isClass(last, Custos) or isClass(last, TextOnly)) do
      lastIndex = lastIndex - 1
      last = notations[lastIndex + 1]
    end
    local isLastLine = self.notationsStartIndex + self.numNotationsOnLine == #notations
    if (self.justify and self.extraTextOnlyIndex ~= nil) or (width > 0 and isLastLine) then
      if not (self.toJustify) then
        self:findNeumesToJustify(prevLyrics)
      end
      self.justify = (not isLastLine or last.isDivider) and self:getWhitespaceOnRight(ctxt) / (#(self.toJustify or { }) or 1) <= ctxt.staffInterval * ctxt.maxExtraSpaceInStaffIntervals
    end
    if not self.custos and self:wantsEolCustos(ctxt) then
      local k = self.notationsStartIndex + self.numNotationsOnLine
      while k < #notations do
        local notation = notations[k + 1]
        if notation.isNeume then
          self.custos = Custos.new(true)
          ctxt.currNotationIndex = k - 1
          self.custos:performLayout(ctxt)
          if self.justify then
            self.custos.bounds.x = self.staffRight - self.custos.bounds.width - self.custos.leadingSpace
          else
            self.custos.bounds.x = self:notationRight(prevNeume) + prevNeume.calculatedTrailingSpace
          end
          break
        end
        k = k + 1
      end
    end
    if self.lastLyricsBeforeTextOnly then
      self.lastLyrics = self.lastLyricsBeforeTextOnly
      self.lastLyricsBeforeTextOnly = nil
    end
    local whitespace = nil
    local rightEdge = self.staffRight
    if width > 0 then
      whitespace = self:getWhitespaceOnRight()
      if whitespace < 0 then
        rightEdge = rightEdge - whitespace
      end
    end
    local k = 1
    while self.lastLyrics and self.lastLyrics[k] do
      local lyric = self.lastLyrics[k]
      if lyric:allowsConnector() then
        lyric:setNeedsConnector(true, 0)
        if width > 0 and ctxt.minLyricWordSpacing < ctxt.hyphenWidth then
          whitespace = rightEdge - lyric:getRight()
          if whitespace < 0 then
            shrinkConnector(ctxt, lyric, #self.lastLyrics, ctxt.hyphenWidth + whitespace)
          end
        end
      end
      k = k + 1
    end
    if width <= 0 then
      local lastNotation = notations[self.notationsStartIndex + self.numNotationsOnLine]
      if lastNotation then
        self.staffRight = lastNotation.bounds:right()
      end
      self.justify = false
    end
    self:justifyElements(ctxt, self.justify, condensableSpaces)
    self:alignHiddenAccidentals()
    self:centerDividers(ctxt)
    if width > 0 and isLastLine and self.score.extendLastSystemStaffLines ~= true then
      local lastNotation = notations[self.notationsStartIndex + self.numNotationsOnLine]
      if lastNotation then
        self.staffRight = lastNotation.bounds:right()
      end
    end
    return self:finishLayout(ctxt)
  end,
  readEnd = function(self, ctxt)
    local notations = self.score.notations
    local count = #notations
    local furthest = self.furthestLaidOut
    local endp = math.min(count, furthest + 3)
    local k = furthest + 1
    while k < count and isClass(notations[k + 1], TextOnly) do
      k = k + 1
    end
    endp = math.max(endp, math.min(count, k + 1))
    k = self.notationsStartIndex + self.numNotationsOnLine
    while k < count and not (notations[k + 1].isNeume and not notations[k + 1].hasNoWidth) do
      k = k + 1
    end
    endp = math.max(endp, math.min(count, k + 1))
    if ctxt.minSyllablesLastLine ~= 0 and ctxt.minNotesLastLine ~= 0 then
      local syllables = 0
      local notes = 0
      k = furthest + 1
      while k < count and syllables < ctxt.minSyllablesLastLine and notes < ctxt.minNotesLastLine do
        if notations[k + 1]:hasLyrics() then
          syllables = syllables + 1
        end
        notes = notes + #(notations[k + 1].notes or { })
        k = k + 1
      end
      endp = math.max(endp, k)
    end
    return endp
  end
})
ChantLine.centerDividers = function(self, ctxt)
  local lastIndex
  if self.extraTextOnlyIndex == nil then
    lastIndex = self.notationsStartIndex + self.numNotationsOnLine
  else
    lastIndex = self.extraTextOnlyIndex
  end
  for i = self.notationsStartIndex, lastIndex - 1 do
    local curr = self.score.notations[i + 1]
    if curr and curr.isDivider then
      local prev
      if i > self.notationsStartIndex then
        prev = self.score.notations[i]
      else
        prev = self.startingClef
      end
      local nxt
      if i + 1 == lastIndex then
        nxt = self.custos
      else
        nxt = self.score.notations[i + 2]
      end
      if prev == nxt and nxt == self.custos then
        if i - 2 >= self.notationsStartIndex then
          prev = self.score.notations[i - 1]
        else
          prev = self.startingClef
        end
        nxt.bounds.x = self.staffRight - nxt.bounds.width
      end
      if prev and nxt then
        local oldBoundsX = curr.bounds.x
        local barWidth = curr.bounds.width
        local leftPoint
        if isClass(prev, TextOnly) and prev:hasLyrics() then
          leftPoint = prev.lyrics[1]:getRight()
        else
          leftPoint = prev.bounds:right()
        end
        local rightPoint
        if isClass(nxt, TextOnly) and nxt:hasLyrics() then
          rightPoint = nxt.lyrics[1]:getLeft()
        else
          rightPoint = nxt.bounds.x
        end
        if isClass(prev, TextOnly) then
          local prevAlt = nil
          local k = i - 1
          while k >= self.notationsStartIndex do
            if not (isClass(self.score.notations[k + 1], TextOnly)) then
              prevAlt = self.score.notations[k + 1]
              break
            end
            k = k - 1
          end
          if prevAlt then
            leftPoint = prevAlt.bounds:right()
          else
            leftPoint = 0
          end
        end
        if isClass(nxt, TextOnly) then
          local nextAlt = nil
          local endp = self.notationsStartIndex + self.numNotationsOnLine
          local k = i + 1
          while k < endp do
            local notation = self.score.notations[k + 1]
            if not (isClass(notation, TextOnly) or isClass(notation, ChantLineBreak)) then
              nextAlt = notation
              break
            end
            k = k + 1
          end
          nextAlt = nextAlt or self.custos
          if nextAlt and not nextAlt.isDivider and not nextAlt:hasLyrics() then
            rightPoint = nextAlt.bounds.x
          elseif rightPoint < curr.bounds:right() then
            rightPoint = 0
          end
        end
        if js.truthy(leftPoint) and js.truthy(rightPoint) then
          curr.bounds.x = (leftPoint + rightPoint - barWidth) / 2
          curr.bounds.x = math.max(curr.bounds.x, leftPoint + minimumDividerSpace(ctxt, curr))
        end
        if curr:hasLyrics() then
          local offset = oldBoundsX - curr.bounds.x
          local j = #curr.lyrics
          while j >= 1 do
            local _update_0 = j
            curr.lyrics[_update_0].bounds.x = curr.lyrics[_update_0].bounds.x + offset
            curr.lyrics[j].needsLayout = true
            j = j - 1
          end
        end
      elseif i == lastIndex - 1 and self.justify and (isClass(curr, DoubleBar) or isClass(curr, FullBar)) then
        curr.bounds.x = self.staffRight - curr.bounds.width
        if prev then
          curr.bounds.x = math.max(curr.bounds.x, prev.bounds:right() + minimumDividerSpace(ctxt, curr))
        end
      end
    end
  end
end
ChantLine.isSoftAccidentalVisible = function(self, index)
  local notations = self.score.notations
  local accidental = notations[index + 1]
  local clef = self.startingClef
  local inEffect = nil
  local i = index - 1
  while i >= self.notationsStartIndex do
    local notation = notations[i + 1]
    if notation.isAccidental and notation.staffPosition == accidental.staffPosition then
      inEffect = notation.accidentalType
      break
    end
    if notation.isClef then
      clef = notation
      break
    end
    i = i - 1
  end
  if inEffect == nil and clef.defaultAccidental and clef.defaultAccidental.staffPosition == accidental.staffPosition then
    inEffect = clef.defaultAccidental.accidentalType
  end
  if accidental.accidentalType == AccidentalType.Natural then
    return inEffect ~= nil and inEffect ~= AccidentalType.Natural
  end
  return inEffect ~= accidental.accidentalType
end
ChantLine.spaceNeumeBeforeSoftAccidental = function(self, ctxt, index)
  local notations = self.score.notations
  local neume = notations[index + 1]
  local accidental = notations[index + 2]
  local nxt = notations[index + 3]
  if not accidental or not accidental.soft or accidental.firstOfParentheses or not nxt or not nxt.isNeume or nxt.firstOfParentheses or not (js.is_callable(neume.trailingSpace) and type(neume.trailingSpace) == "table" and neume.trailingSpace.isDefault) then
    return 
  end
  accidental:setHidden(ctxt, not self:isSoftAccidentalVisible(index + 1))
  neume.keepWithNext = accidental.hidden
  neume.allowLineBreakBeforeNext = false
  if accidental.hidden then
    local splitSpace = 0
    if nxt.notes[1].shape ~= NoteShape.Quilisma then
      splitSpace = ctxt.intraNeumeSpacing
      neume.allowLineBreakBeforeNext = true
    end
    neume.calculatedTrailingSpace = neume.calculatedTrailingSpace + (splitSpace - neume.trailingSpace(ctxt))
  end
end
ChantLine.alignHiddenAccidentals = function(self)
  local notations = self.score.notations
  local nxt = nil
  local i = self.notationsStartIndex + self.numNotationsOnLine - 1
  while i >= self.notationsStartIndex do
    local notation = notations[i + 1]
    if not isHiddenAccidental(notation) then
      nxt = notation
    elseif nxt then
      notation.bounds.x = nxt.bounds.x
    end
    i = i - 1
  end
end
ChantLine.findNeumesToJustify = function(self, prevLyrics)
  self.toJustify = { }
  local prev = nil
  local curr = nil
  local nxt = nil
  local nextOrCurr = nil
  local lastIndex = self.notationsStartIndex + self.numNotationsOnLine
  local i = self.notationsStartIndex
  while i < lastIndex do
    prev = nextOrCurr
    curr = self.score.notations[i + 1]
    if curr.isAccidental then
      i = i + 1
      nxt = self.score.notations[i + 1]
    else
      nxt = nil
    end
    nextOrCurr = nxt or curr
    if curr and prev then
      if not (self.extraTextOnlyIndex ~= nil and i >= self.extraTextOnlyIndex and isClass(curr, TextOnly)) then
        LyricArray.mergeIn(prevLyrics, prev.lyrics)
        if self:canJustifyBefore(prev, curr, nextOrCurr, i, prevLyrics) then
          if not (nextOrCurr == self.custos and not nextOrCurr:hasLyrics()) then
            self.toJustify[#self.toJustify + 1] = curr
          end
        end
      end
    end
    i = i + 1
  end
  if nextOrCurr ~= nil then
    LyricArray.mergeIn(prevLyrics, nextOrCurr.lyrics)
  end
  return nextOrCurr
end
ChantLine.canJustifyBefore = function(self, prev, curr, nextOrCurr, index, prevLyrics)
  if prev.keepWithNext == true then
    return false
  end
  if (isClass(prev, Custos) or prev.isClef) and prev.notationIndex ~= nil and self.score.notations[prev.notationIndex + 1] == prev and self:startsWithClefChangeAt(prev.notationIndex) then
    return false
  end
  local hasLyrics = nextOrCurr:hasLyrics()
  if not curr.isDivider and #prevLyrics > 0 and prevLyrics[1]:allowsConnector() and hasLyrics then
    return false
  end
  if isClass(nextOrCurr, ChantLineBreak) then
    return false
  end
  if index == 0 and self.score.useDropCap and hasLyrics then
    return false
  end
  return true
end
ChantLine.getWhitespaceOnRight = function(self, ctxt)
  local notations = self.score.notations
  local lastIndex = self.notationsStartIndex + self.numNotationsOnLine
  local last = notations[lastIndex]
  if self.extraTextOnlyIndex ~= nil and isClass(last, TextOnly) then
    lastIndex = self.extraTextOnlyIndex
    last = notations[lastIndex]
  end
  local lastRightNeume
  if last then
    lastRightNeume = self:notationRight(last) + last.calculatedTrailingSpace
  else
    lastRightNeume = 0
  end
  local lastLyrics = self.lastLyricsBeforeTextOnly or self.lastLyrics
  local lastRightLyric
  if #lastLyrics > 0 then
    lastRightLyric = LyricArray.getRight(lastLyrics, false, true)
  else
    lastRightLyric = 0
  end
  if self.custos then
    lastRightNeume = lastRightNeume + (self.custos.bounds.width + self.custos.leadingSpace)
    if self.custos:hasLyrics() then
      lastRightLyric = LyricArray.getRight(self.custos.lyrics, false, true)
    end
  elseif ctxt and lastIndex < #notations and self:wantsEolCustos(ctxt) then
    lastRightNeume = lastRightNeume + (Glyphs.CustosLong.bounds.width * ctxt.glyphScaling)
  end
  return self.staffRight - math.max(lastRightLyric, lastRightNeume)
end
ChantLine.notationRight = function(self, notation)
  local notations = self.score.notations
  local index = notation.notationIndex
  if not (index) then
    return notation.bounds:right()
  end
  if notations[index + 1] ~= notation then
    return notation.bounds:right()
  end
  local stop = index
  while stop > self.notationsStartIndex and isClass(notations[stop + 1], TextOnly) do
    stop = stop - 1
  end
  return math.max(notation.bounds:right(), nabcRight(self, index, stop))
end
ChantLine.keepsInArea = function(self, index)
  local score = self.score
  if not (score.keptInAreas) then
    local inside = {
      noLineBreak = false,
      euouae = false
    }
    score.keptInAreas = { }
    local _list_0 = score.notations
    for _index_0 = 1, #_list_0 do
      local notation = _list_0[_index_0]
      local kept = false
      local _list_1 = {
        "noLineBreak",
        "euouae"
      }
      for _index_1 = 1, #_list_1 do
        local area = _list_1[_index_1]
        local boundary = notation[area]
        if boundary and boundary.start then
          inside[area] = true
        end
        if inside[area] and not (boundary and boundary["end"]) then
          kept = true
        end
        if boundary and boundary["end"] then
          inside[area] = false
        end
      end
      score.keptInAreas[#score.keptInAreas + 1] = kept
    end
  end
  return score.keptInAreas[index + 1]
end
ChantLine.isOverlongArea = function(self, ctxt, index, overflow)
  local notations = self.score.notations
  local startIndex = index
  while startIndex > 0 and self:keepsInArea(startIndex - 1) do
    startIndex = startIndex - 1
  end
  if startIndex <= self.notationsStartIndex then
    return true
  end
  if overflow.overlong == nil then
    local last = index
    while last + 1 < #notations and self:keepsInArea(last) do
      last = last + 1
    end
    local spaces = {
      sum = 0
    }
    local prev = overflow.prev
    local right = overflow.right
    for k = overflow.from, last do
      local _continue_0 = false
      repeat
        local curr = notations[k + 1]
        resetNotation(ctxt, curr)
        if curr.isNeume then
          self:spaceNeumeBeforeSoftAccidental(ctxt, k)
        end
        if isHiddenAccidental(curr) then
          curr.bounds.x = prev.bounds:right() + prev.calculatedTrailingSpace
          _continue_0 = true
          break
        end
        self:positionNotationElement(ctxt, overflow.lyrics, prev, curr, math.huge, spaces)
        right = math.max(right, self:reachOf(curr))
        if curr:hasLyrics() then
          LyricArray.mergeIn(overflow.lyrics, curr.lyrics)
        end
        if not (isClass(curr, TextOnly)) then
          prev = curr
        end
        _continue_0 = true
      until true
      if not _continue_0 then
        break
      end
    end
    self.furthestLaidOut = math.max(self.furthestLaidOut, last)
    local condensable = spaces.sum
    local _list_0 = overflow.condensableSpaces
    for _index_0 = 1, #_list_0 do
      local space = _list_0[_index_0]
      if space.notation.notationIndex > startIndex then
        condensable = condensable + space.condensable
      end
    end
    local left
    left = function(notation)
      local m = notation.bounds.x
      local _list_1 = notation.lyrics
      for _index_0 = 1, #_list_1 do
        local lyric = _list_1[_index_0]
        if lyric then
          m = math.min(m, lyric:getLeft())
        end
      end
      return m
    end
    overflow.overlong = right - condensable - left(notations[startIndex + 1]) > self.staffRight - left(notations[self.notationsStartIndex + 1])
  end
  return overflow.overlong
end
ChantLine.startsWithClefChangeAt = function(self, index)
  local notations = self.score.notations
  local isPart
  isPart = function(notation)
    return (isClass(notation, Custos) or js.truthy(notation.isClef)) and not notation:hasLyrics()
  end
  if index < self.notationsStartIndex or not notations[index + 1] or not isPart(notations[index + 1]) then
    return false
  end
  for k = self.notationsStartIndex, index - 1 do
    if not (isPart(notations[k + 1])) then
      return false
    end
  end
  local k = index
  while k < #notations and isPart(notations[k + 1]) do
    if notations[k + 1].isClef then
      return true
    end
    k = k + 1
  end
  return false
end
ChantLine.reachOf = function(self, notation)
  local right = self:notationRight(notation)
  if notation:hasLyrics() then
    return math.max(right, LyricArray.getRight(notation.lyrics, false, true))
  else
    return right
  end
end
ChantLine.wantsEolCustos = function(self, ctxt)
  local custos = self:eolCustos(ctxt)
  return custos == "always" or (custos == "allowed" and allowsCustosBefore(self.score.notations, self.notationsStartIndex + self.numNotationsOnLine))
end
ChantLine.eolCustos = function(self, ctxt)
  local notations = self.score.notations
  local lastIndex = self.notationsStartIndex + self.numNotationsOnLine - 1
  local last = self.clefLineBreak or notations[lastIndex + 1]
  if last and isClass(last, ChantLineBreak) then
    if last.custos == "force" then
      return "always"
    end
    if last.custos == "none" then
      return "never"
    end
  end
  local i = lastIndex
  while i >= self.notationsStartIndex do
    if notations[i + 1].isNeume then
      local notes = notations[i + 1].notes
      if notes[#notes].noCustos then
        return "never"
      end
      break
    end
    i = i - 1
  end
  if ctxt.eolCustos == "manual" then
    return "never"
  else
    return "allowed"
  end
end
ChantLine.justifyElements = function(self, ctxt, doJustify, condensableSpaces)
  local toJustify = self.toJustify or { }
  local notations = self.score.notations
  local lastIndex = self.notationsStartIndex + self.numNotationsOnLine
  local lastNotation = notations[lastIndex]
  local extraSpaceBeforeCustos = 0
  if self.staffRight < math.huge and self.custos and lastNotation.keepWithNext then
    extraSpaceBeforeCustos = self.custos.bounds.x - self:notationRight(lastNotation) - lastNotation.calculatedTrailingSpace
  end
  if extraSpaceBeforeCustos > 0 then
    local i = 1
    while self.lastLyrics and self.lastLyrics[i] do
      local lyric = self.lastLyrics[i]
      if lyric:allowsConnector() then
        local connectorWidth = lyric:getConnectorWidth()
        if ctxt.minLyricWordSpacing < connectorWidth then
          shrinkConnector(ctxt, lyric, #self.lastLyrics, connectorWidth - extraSpaceBeforeCustos)
        end
      end
      i = i + 1
    end
    self.custos.bounds.x = self:notationRight(lastNotation) + lastNotation.calculatedTrailingSpace
  end
  local extraSpace = self:getWhitespaceOnRight()
  if math.abs(extraSpace) < 0.5 or (extraSpace > 0 and ((doJustify and #toJustify == 0) or not doJustify)) then
    return 
  end
  self.condensableSpaces = condensableSpaces
  local offset = 0
  local increment = extraSpace / #toJustify
  local multiplier = 0
  local toJustifyIndex = 1
  if extraSpace < 0 then
    local filtered = { }
    for _index_0 = 1, #condensableSpaces do
      local space = condensableSpaces[_index_0]
      if space.condensable > 0 then
        filtered[#filtered + 1] = space
      end
    end
    toJustify = filtered
    if condensableSpaces.sum ~= 0 then
      multiplier = extraSpace / condensableSpaces.sum
    else
      multiplier = 0
    end
    increment = 0
  end
  local nextToJustify = toJustify[toJustifyIndex]
  toJustifyIndex = toJustifyIndex + 1
  local incrementOffsetAtNextChance = false
  local curr = nil
  local prev = nil
  for i = self.notationsStartIndex, lastIndex - 1 do
    local _continue_0 = false
    repeat
      prev = curr
      curr = notations[i + 1]
      if self.extraTextOnlyIndex ~= nil and i >= self.extraTextOnlyIndex and isClass(curr, TextOnly) then
        _continue_0 = true
        break
      end
      if multiplier == 0 and curr == self.custos then
        if curr:hasLyrics() then
          curr.bounds.x = math.min(curr.bounds.x + (self.staffRight - LyricArray.getRight(curr.lyrics)), self.staffRight - curr.bounds.width)
          offset = offset + increment
        else
          curr.bounds.x = math.min(curr.bounds.x + offset, self.staffRight - curr.bounds.width)
        end
        _continue_0 = true
        break
      end
      if multiplier ~= 0 then
        if nextToJustify and nextToJustify.notation == curr then
          offset = offset + (multiplier * nextToJustify.condensable)
          nextToJustify = toJustify[toJustifyIndex]
          toJustifyIndex = toJustifyIndex + 1
        end
      elseif nextToJustify == curr then
        if prev.hasNoWidth then
          incrementOffsetAtNextChance = true
        else
          offset = offset + increment
        end
        nextToJustify = toJustify[toJustifyIndex]
        toJustifyIndex = toJustifyIndex + 1
      elseif incrementOffsetAtNextChance and not prev.hasNoWidth then
        incrementOffsetAtNextChance = false
        offset = offset + increment
      end
      curr.bounds.x = curr.bounds.x + offset
      _continue_0 = true
    until true
    if not _continue_0 then
      break
    end
  end
  if extraSpaceBeforeCustos > 0 then
    self.custos.bounds.x = self:notationRight(lastNotation) + lastNotation.calculatedTrailingSpace
  end
end
ChantLine.handleEndBrace = function(self, ctxt, note, i)
  local startBrace = ctxt.lastStartBrace
  if not (startBrace) then
    return 
  end
  local k = startBrace.notationIndex
  local notations = self.score.notations
  local dy = ctxt.intraNeumeSpacing / 2
  local startNote = startBrace.note
  local y = 0
  if startBrace.isAbove then
    y = math.min(ctxt:calculateHeightFromStaffPosition(self.score.staffLineCount * 2), (startNote.bounds.y - dy), (note.bounds.y - dy))
    for idx = k, i do
      local n = notations[idx + 1]
      y = math.min(y, (function()
        if n then
          return n.bounds.y - dy
        else
          return y
        end
      end)())
    end
  else
    y = math.max(ctxt:calculateHeightFromStaffPosition(0), (startNote.bounds:bottom() + dy), (note.bounds:bottom() + dy))
    for idx = k, i do
      local n = notations[idx + 1]
      y = math.max(y, (function()
        if n then
          return n.bounds:bottom() + dy
        else
          return y
        end
      end)())
    end
  end
  local addAcuteAccent = false
  if startBrace.shape == BraceShape.RoundBrace then
    self.braces[#self.braces + 1] = RoundBraceVisualizer.new(ctxt, startBrace:getAttachmentX(startNote), note.braceEnd:getAttachmentX(note), y, startBrace.isAbove)
  else
    if startBrace.shape == BraceShape.AccentedCurlyBrace then
      addAcuteAccent = true
    end
    self.braces[#self.braces + 1] = CurlyBraceVisualizer.new(ctxt, startBrace:getAttachmentX(startNote), note.braceEnd:getAttachmentX(note), y, startBrace.isAbove, addAcuteAccent)
  end
  ctxt.lastStartBrace = nil
end
ChantLine.finishLayout = function(self, ctxt)
  self.ledgerLines = { }
  self.slurs = { }
  local customLedgerLines = { }
  local notations = self.score.notations
  local lastIndex = self.notationsStartIndex + self.numNotationsOnLine
  local addLedgerLine
  addLedgerLine = function(x1, x2, staffPosition)
    x2 = math.min(x2, self.staffRight)
    local last = nil
    local i = #self.ledgerLines
    while i >= 1 and not last do
      if self.ledgerLines[i].staffPosition == staffPosition then
        last = self.ledgerLines[i]
      end
      i = i - 1
    end
    if last and x1 <= last.x2 and x2 >= last.x1 then
      last.x1 = math.min(last.x1, x1)
      last.x2 = math.max(last.x2, x2)
      return 
    end
    if last and x1 > last.x2 and x1 - last.x2 <= ctxt.staffInterval * ctxt.minLedgerSeparation then
      local halfWidth = (x1 - last.x2) / 2
      last.x2 = last.x2 + halfWidth
      x1 = x1 - halfWidth
    end
    self.ledgerLines[#self.ledgerLines + 1] = {
      x1 = x1,
      x2 = x2,
      staffPosition = staffPosition
    }
  end
  local processElementForLedgerLine
  processElementForLedgerLine = function(line)
    local offsetX = line.element.neume.bounds.x
    local overhang = ctxt.staffInterval * ledgerLineOverhang
    local x1
    if line.x1 == nil then
      x1 = line.element.bounds.x
    else
      x1 = line.x1
    end
    local x2
    if line.x2 == nil then
      x2 = line.endElem.bounds:right()
    else
      x2 = line.x2
    end
    return addLedgerLine(offsetX + x1 - overhang, offsetX + x2 + overhang, line.staffPosition)
  end
  local processSignForLedgerLine
  processSignForLedgerLine = function(notation)
    local lines = { }
    local overhang = ctxt.staffInterval * ledgerLineOverhang
    if notation.isAccidental and not notation.hidden then
      local _list_0 = {
        false,
        true
      }
      for _index_0 = 1, #_list_0 do
        local isAbove = _list_0[_index_0]
        if hasDrawnLedgerLine(notation, isAbove) then
          lines[#lines + 1] = {
            x1 = notation.bounds.x - overhang,
            x2 = notation.bounds:right() + overhang,
            isAbove = isAbove
          }
        end
      end
    elseif isClass(notation, Custos) then
      local custosOverhang = ctxt.staffInterval * custosLedgerLineOverhang
      local isAbove = notation.staffPosition >= ledgerLinePosition(ctxt, true)
      if isAbove or notation.staffPosition <= ledgerLinePosition(ctxt, false) then
        lines[#lines + 1] = {
          x1 = notation.bounds.x - custosOverhang,
          x2 = notation.bounds:right() + ((function()
            if notation == self.custos then
              return 0
            else
              return custosOverhang
            end
          end)()),
          isAbove = isAbove
        }
      end
    elseif notation.isDivider and notation.ledgerLineExtent then
      local extent = notation.ledgerLineExtent
      lines[#lines + 1] = {
        x1 = notation.bounds.x + extent.x1 - overhang,
        x2 = notation.bounds.x + extent.x2 + overhang,
        isAbove = true
      }
    end
    for _index_0 = 1, #lines do
      local line = lines[_index_0]
      addLedgerLine(line.x1, line.x2, ledgerLinePosition(ctxt, line.isAbove))
    end
  end
  local episemata = { }
  local startBrace = nil
  local positionNonLyricText
  positionNonLyricText = function(text, neume, rightX, leftX)
    if leftX == nil then
      leftX = 0
    end
    text:setMaxWidth(ctxt, self.staffRight - self.textLeft)
    text.bounds.x = leftX
    if rightX ~= nil then
      text.bounds.x = (text.bounds.x + rightX - text.bounds.width) / 2
    end
    local beyondStaffRight = neume.bounds.x + text.bounds:right() - self.staffRight
    if beyondStaffRight > 0 then
      text.bounds.x = text.bounds.x - beyondStaffRight
    end
    if neume.bounds.x + text.bounds.x < self.textLeft then
      text.bounds.x = self.textLeft - neume.bounds.x
    end
  end
  for i = self.notationsStartIndex, lastIndex - 1 do
    local _continue_0 = false
    repeat
      local neume = notations[i + 1]
      if isClass(neume, Custos) then
        processSignForLedgerLine(neume)
        _continue_0 = true
        break
      end
      processSignForLedgerLine(neume)
      if neume.alText then
        local _list_0 = neume.alText
        for _index_0 = 1, #_list_0 do
          local text = _list_0[_index_0]
          positionNonLyricText(text, neume)
        end
      end
      if neume.translationText then
        local _list_0 = neume.translationText
        for _index_0 = 1, #_list_0 do
          local text = _list_0[_index_0]
          if text.endNeume then
            local endIndex = text.endNeume.notationIndex
            local endsOnLine = nil
            if endIndex ~= nil and notations[endIndex + 1] == text.endNeume then
              endsOnLine = endIndex >= i and endIndex < lastIndex
            else
              endsOnLine = false
              for k = i, lastIndex - 1 do
                if notations[k + 1] == text.endNeume then
                  endsOnLine = true
                end
              end
            end
            local rightX = nil
            if not endsOnLine then
              rightX = self.staffRight
            elseif text.endNeume:hasLyrics() then
              local rights = { }
              local _list_1 = text.endNeume.lyrics
              for _index_1 = 1, #_list_1 do
                local lyric = _list_1[_index_1]
                rights[#rights + 1] = lyric.bounds:right()
              end
              rightX = text.endNeume.bounds.x + js.jsmax(unpack(rights))
            else
              rightX = text.endNeume.bounds:right()
            end
            rightX = rightX - neume.bounds.x
            positionNonLyricText(text, neume, rightX)
          elseif ctxt.translationCentering == "center" then
            local lyric
            if neume:hasLyrics() then
              lyric = neume.lyrics[1]
            else
              lyric = nil
            end
            local lyricLeft
            if lyric then
              lyricLeft = lyric.bounds.x
            else
              lyricLeft = 0
            end
            local lyricRight
            if lyric then
              lyricRight = lyric.bounds.x + lyric.widthWithoutConnector
            else
              lyricRight = neume.bounds.width
            end
            positionNonLyricText(text, neume, lyricRight, lyricLeft)
          else
            positionNonLyricText(text, neume)
          end
        end
      end
      if not (neume.isNeume) then
        _continue_0 = true
        break
      end
      local _list_0 = neume.ledgerLines
      for _index_0 = 1, #_list_0 do
        local line = _list_0[_index_0]
        processElementForLedgerLine(line)
      end
      for j = 1, #neume.notes do
        local note = neume.notes[j]
        if #note.episemata == 0 then
          episemata = { }
        end
        for k = 1, #note.episemata do
          local episema = note.episemata[k]
          if episema.layoutBounds then
            episema.bounds = episema.layoutBounds:clone()
          end
          local spaceBetweenEpisemata = 0
          if #episemata > 0 then
            spaceBetweenEpisemata = neume.bounds.x + episema.bounds.x - (episemata[#episemata].note.neume.bounds.x + episemata[#episemata].bounds:right())
          end
          if #episemata == 0 or episemata[#episemata].positionHint ~= episema.positionHint or episemata[#episemata].terminating == true or episemata[#episemata].alignment == HorizontalEpisemaAlignment.Left or episemata[#episemata].alignment == HorizontalEpisemaAlignment.Center or episema.alignment == HorizontalEpisemaAlignment.Right or episema.alignment == HorizontalEpisemaAlignment.Center or (spaceBetweenEpisemata > ctxt.intraNeumeSpacing * 2 and note.glyphVisualizer.glyphCode ~= GlyphCode.None) then
            episemata = {
              episema
            }
          else
            local newY = nil
            if episema.positionHint == MarkingPositionHint.Below then
              newY = math.max(episema.bounds.y, episemata[#episemata].bounds.y)
            else
              newY = math.min(episema.bounds.y, episemata[#episemata].bounds.y)
            end
            if episema.bounds.y ~= newY then
              episema.bounds.y = newY
            else
              for l = 1, #episemata do
                episemata[l].bounds.y = newY
              end
            end
            local newWidth = neume.bounds.x + episema.bounds.x - (episemata[#episemata].note.neume.bounds.x + episemata[#episemata].bounds.x)
            if newWidth < 0 then
              newWidth = newWidth * -1
              local _update_0 = #episemata
              episemata[_update_0].bounds.x = episemata[_update_0].bounds.x - newWidth
            end
            episemata[#episemata].bounds.width = newWidth
            episemata[#episemata + 1] = episema
          end
        end
        if note.slurs then
          self:handleSlurs(ctxt, note)
        end
        if note.customLedgerLines then
          self:handleCustomLedgerLines(ctxt, note, customLedgerLines)
        end
        if note.braceEnd then
          self:handleEndBrace(ctxt, note, i)
        end
        if note.braceStart then
          ctxt.lastStartBrace = note.braceStart
          startBrace = note.braceStart
          startBrace.notationIndex = i
        end
      end
      _continue_0 = true
    until true
    if not _continue_0 then
      break
    end
  end
  local blockNotations = { }
  for i = self.notationsStartIndex, lastIndex - 1 do
    blockNotations[#blockNotations + 1] = notations[i + 1]
  end
  self:alignEpisemaBlocks(blockNotations)
  local iAfterLoop = lastIndex
  if startBrace ~= nil then
    if self.custos then
      local nextNotation = notations[lastIndex + 1]
      local nextNote = nextNotation and nextNotation.notes and nextNotation.notes[1]
      local nextNotationButOne = notations[lastIndex + 2]
      local nextNoteButOne = nextNotationButOne and nextNotationButOne.notes and nextNotationButOne.notes[1]
      local braceEnd = (nextNote and nextNote.braceEnd) or (nextNotation and nextNotation.isAccidental and nextNoteButOne and nextNoteButOne.braceEnd)
      if braceEnd then
        self.custos.braceEnd = braceEnd
        self:handleEndBrace(ctxt, self.custos, iAfterLoop)
      else
        self.braceStart = startBrace
        self.custos.braceEnd = BracePoint.new(self.custos, startBrace.isAbove, startBrace.shape, BraceAttachment.Right)
        self:handleEndBrace(ctxt, self.custos, iAfterLoop - 1)
        ctxt.lastStartBrace = BracePoint.new(nil, startBrace.isAbove, startBrace.shape, BraceAttachment.Left)
        ctxt.lastStartBrace.notationIndex = iAfterLoop
      end
    end
  end
  if self.custos then
    processSignForLedgerLine(self.custos)
  end
  local openSlurs = ctxt.openSlurs or { }
  local _list_0 = {
    "above",
    "below"
  }
  for _index_0 = 1, #_list_0 do
    local _continue_0 = false
    repeat
      local side = _list_0[_index_0]
      local startObj = openSlurs[side]
      if not startObj or lastIndex >= #notations then
        _continue_0 = true
        break
      end
      self.slurs[#self.slurs + 1] = Slur.new(ctxt, self:startX(startObj), startObj.y, self.staffRight, startObj.y, side == "above")
      startObj.x = nil
      _continue_0 = true
    until true
    if not _continue_0 then
      break
    end
  end
  local openLedgerLines = ctxt.openLedgerLines or { }
  local _list_1 = {
    "above",
    "below"
  }
  for _index_0 = 1, #_list_1 do
    local _continue_0 = false
    repeat
      local side = _list_1[_index_0]
      local startObj = openLedgerLines[side]
      if not startObj or lastIndex >= #notations then
        _continue_0 = true
        break
      end
      customLedgerLines[#customLedgerLines + 1] = {
        x1 = self:startX(startObj),
        x2 = self.staffRight,
        staffPosition = ledgerLinePosition(ctxt, side == "above")
      }
      startObj.x = nil
      _continue_0 = true
    until true
    if not _continue_0 then
      break
    end
  end
  for _index_0 = 1, #customLedgerLines do
    local line = customLedgerLines[_index_0]
    line.x1 = math.max(line.x1, self.staffLeft)
    line.x2 = math.min(line.x2, self.staffRight)
    self.ledgerLines[#self.ledgerLines + 1] = line
  end
end
ChantLine.startX = function(self, startObj)
  if startObj.x == nil then
    return self.startingClef.bounds:right()
  else
    return startObj.x
  end
end
ChantLine.handleCustomLedgerLines = function(self, ctxt, note, customLedgerLines)
  local openLedgerLines = ctxt.openLedgerLines or { }
  ctxt.openLedgerLines = openLedgerLines
  local extent
  extent = function(e)
    return ((function()
      if e == "overhang" then
        return ledgerLineOverhang
      else
        return e
      end
    end)()) * ctxt.staffInterval
  end
  local _list_0 = note.customLedgerLines
  for _index_0 = 1, #_list_0 do
    local line = _list_0[_index_0]
    local side
    if line.isAbove then
      side = "above"
    else
      side = "below"
    end
    local staffPosition = ledgerLinePosition(ctxt, line.isAbove)
    local x = note.neume.bounds.x + ((function()
      if line.before then
        return note.bounds.x
      else
        return note.bounds:right()
      end
    end)())
    local startObj = openLedgerLines[side]
    if line.kind == "fixed" then
      customLedgerLines[#customLedgerLines + 1] = {
        x1 = x - extent(line.left),
        x2 = x + extent(line.right),
        staffPosition = staffPosition
      }
    elseif line.kind == "start" then
      if not (startObj) then
        openLedgerLines[side] = {
          x = x - extent(line.left),
          right = line.right
        }
      end
    elseif startObj then
      customLedgerLines[#customLedgerLines + 1] = {
        x1 = self:startX(startObj),
        x2 = x + extent(startObj.right),
        staffPosition = staffPosition
      }
      openLedgerLines[side] = nil
    end
  end
end
ChantLine.alignEpisemaBlocks = function(self, notations)
  local blocks = { }
  local blockOrder = { }
  for _index_0 = 1, #notations do
    local notation = notations[_index_0]
    local _list_0 = (notation.notes or { })
    for _index_1 = 1, #_list_0 do
      local note = _list_0[_index_1]
      local _list_1 = note.episemata
      for _index_2 = 1, #_list_1 do
        local episema = _list_1[_index_2]
        local isAbove = episema.positionHint ~= MarkingPositionHint.Below
        local tuning = note.episemaTuning and note.episemaTuning[(function()
          if isAbove then
            return "above"
          else
            return "below"
          end
        end)()]
        if tuning and tuning.block then
          if not (blocks[tuning]) then
            blocks[tuning] = { }
            blockOrder[#blockOrder + 1] = tuning
          end
          blocks[tuning][#blocks[tuning] + 1] = episema
        end
      end
    end
  end
  for _index_0 = 1, #blockOrder do
    local tuning = blockOrder[_index_0]
    local episemata = blocks[tuning]
    local y = nil
    if episemata[1].positionHint == MarkingPositionHint.Below then
      y = -math.huge
      for _index_1 = 1, #episemata do
        local e = episemata[_index_1]
        y = math.max(y, e.bounds.y)
      end
    else
      y = math.huge
      for _index_1 = 1, #episemata do
        local e = episemata[_index_1]
        y = math.min(y, e.bounds.y)
      end
    end
    for _index_1 = 1, #episemata do
      local e = episemata[_index_1]
      e.bounds.y = y
    end
  end
end
ChantLine.handleSlurs = function(self, ctxt, note)
  local openSlurs = ctxt.openSlurs or { }
  ctxt.openSlurs = openSlurs
  local _list_0 = note.slurs
  for _index_0 = 1, #_list_0 do
    local mark = _list_0[_index_0]
    local side
    if mark.isAbove then
      side = "above"
    else
      side = "below"
    end
    local point = Slur.pointOnNote(ctxt, note, mark)
    local startObj = openSlurs[side]
    if mark.kind == "fixed" then
      self.slurs[#self.slurs + 1] = Slur.new(ctxt, point.x, point.y, point.x + mark.width * ctxt.staffInterval, point.y - mark.height * ctxt.staffInterval, mark.isAbove)
    elseif mark.kind == "start" then
      if not (startObj) then
        openSlurs[side] = point
      end
    elseif startObj then
      local y
      if startObj.x == nil then
        y = point.y
      else
        y = startObj.y
      end
      self.slurs[#self.slurs + 1] = Slur.new(ctxt, self:startX(startObj), y, point.x, point.y, mark.isAbove)
      openSlurs[side] = nil
    end
  end
end
ChantLine.positionNotationElement = function(self, ctxt, prevLyrics, prev, curr, rightNotationBoundary, condensableSpaces)
  if condensableSpaces == nil then
    condensableSpaces = {
      sum = 0
    }
  end
  if condensableSpaces.sum == nil then
    condensableSpaces.sum = 0
  end
  local space = {
    notation = curr,
    total = 0,
    condensable = 0
  }
  local fixedX = false
  if (not curr.hasNoWidth or curr.firstWithNoWidth == curr) and prev.firstWithNoWidth then
    curr.bounds.x = prev.firstWithNoWidth.bounds.x
    fixedX = true
  else
    curr.bounds.x = prev.bounds:right()
  end
  if (isClass(curr, TextOnly) and self.extraTextOnlyIndex == nil) or (not curr:hasLyrics() and prev.calculatedTrailingSpace < 0 and not hasBackspace(ctxt, prev)) then
    if hasBackspace(ctxt, prev) then
      curr.bounds.x = curr.bounds.x + prev.calculatedTrailingSpace
    end
    if hasBackspace(ctxt, prev) then
      curr.calculatedTrailingSpace = 0
    else
      curr.calculatedTrailingSpace = prev.calculatedTrailingSpace
    end
    if curr:hasLyrics() then
      curr.calculatedTrailingSpace = curr.calculatedTrailingSpace - curr.lyrics[1].bounds.width
    end
    if isClass(curr, TextOnly) and #curr.lyrics == 1 then
      curr.lyrics[1]:setMaxWidth(ctxt, self.staffRight, self.staffRight - LyricArray.getRight(prevLyrics) - ctxt.minLyricWordSpacing)
    end
  elseif not fixedX then
    curr.bounds.x = curr.bounds.x + prev.calculatedTrailingSpace
  end
  if curr.isDivider then
    curr.bounds.x = math.max(curr.bounds.x, prev.bounds:right() + minimumDividerSpace(ctxt, curr))
  end
  if not prev.isDivider and not prev.isAccidental and self.numNotationsOnLine > 0 and startsWordWithLyrics(curr) then
    curr.bounds.x = curr.bounds.x + (ctxt.intraNeumeSpacing * ctxt.interVerbalMultiplier)
  end
  local startsWithClefChange = (isClass(curr, Custos) or js.truthy(curr.isClef)) and curr.notationIndex ~= nil and self.score.notations[curr.notationIndex + 1] == curr and self:startsWithClefChangeAt(curr.notationIndex)
  if curr.hasNoWidth or fixedX then
    space.total = 0
    space.condensable = 0
  elseif self.extraTextOnlyIndex ~= nil and isClass(curr, TextOnly) then
    curr.bounds.x = 0
    space.total = 0
    space.condensable = 0
  else
    space.total = curr.bounds.x - prev.bounds:right()
    if hasBackspace(ctxt, prev) then
      space.condensable = 0
    else
      space.condensable = space.total * ctxt.condensingTolerance
    end
    if curr.isDivider then
      space.condensable = math.min(space.condensable, math.max(0, space.total - minimumDividerSpace(ctxt, curr)))
    end
    if curr.firstOfParentheses or curr.nabcNeumes then
      local notations = self.score.notations
      local stop
      if prev.notationIndex ~= nil and notations[prev.notationIndex + 1] == prev then
        stop = prev.notationIndex
      else
        stop = self.notationsStartIndex
      end
      local shift = math.max(0, nabcRight(self, curr.notationIndex - 1, stop) - prev.bounds:right())
      if ctxt.nabcAlignment == "neume" then
        local _list_0 = (curr.nabcNeumes or { })
        for _index_0 = 1, #_list_0 do
          local nabc = _list_0[_index_0]
          shift = shift + math.max(0, ((function()
            if nabc then
              return -nabc.bounds.x
            else
              return 0
            end
          end)()))
        end
      end
      curr.bounds.x = curr.bounds.x + shift
      space.total = space.total + shift
    end
  end
  if startsWithClefChange then
    space.condensable = 0
  end
  local currRight
  currRight = function()
    return self:notationRight(curr)
  end
  local clearShift
  clearShift = function()
    local shift = 0
    local _list_0 = curr.lyrics
    for _index_0 = 1, #_list_0 do
      local _continue_0 = false
      repeat
        local lyric = _list_0[_index_0]
        if not (lyric.clear) then
          _continue_0 = true
          break
        end
        shift = math.max(shift, prev.bounds:right() - lyric:getLeft())
        if #prevLyrics > 0 then
          shift = math.max(shift, LyricArray.getRight(prevLyrics) - curr.bounds.x)
        end
        _continue_0 = true
      until true
      if not _continue_0 then
        break
      end
    end
    return shift
  end
  local cleared = false
  local _list_0 = curr.lyrics
  for _index_0 = 1, #_list_0 do
    local lyric = _list_0[_index_0]
    if lyric.clear then
      cleared = true
    end
  end
  if cleared then
    local shift = clearShift()
    curr.bounds.x = curr.bounds.x + shift
    space.total = space.total + shift
    space.condensable = 0
  end
  if #prevLyrics == 0 then
    local maxRight = currRight() + curr.calculatedTrailingSpace
    for i = 1, #curr.lyrics do
      local currLyric = curr.lyrics[i]
      local needsConnector = currLyric:allowsConnector() and currLyric.dropCap and currLyric.originalText and currLyric.text == ""
      currLyric:setNeedsConnector(needsConnector)
      local minLeft = self.staffLeft - self.paddingLeft
      if currLyric:getLeft() < minLeft then
        curr.bounds.x = curr.bounds.x - (currLyric:getLeft() - minLeft)
      end
      space.condensable = math.min(space.condensable, currLyric:getLeft() - minLeft)
      maxRight = math.max(maxRight, currLyric:getRight() - (currLyric.protrusionWidth or 0))
    end
    if maxRight > rightNotationBoundary + condensableSpaces.sum + space.condensable then
      return false
    end
    condensableSpaces[#condensableSpaces + 1] = space
    condensableSpaces.sum = condensableSpaces.sum + space.condensable
    return true
  else
    if curr.firstOfSyllable and #prevLyrics > 0 and not curr:hasLyrics() then
      curr.bounds.x = math.max(curr.bounds.x, prevLyrics[1]:getRight())
      space.total = curr.bounds.x - prev.bounds:right()
      if startsWithClefChange then
        space.condensable = 0
      else
        space.condensable = space.total * ctxt.condensingTolerance
      end
    end
  end
  if isClass(curr, ChantLineBreak) then
    space.condensable = 0
  end
  if curr:hasLyrics() == false then
    if currRight() + curr.calculatedTrailingSpace > rightNotationBoundary + condensableSpaces.sum + space.condensable then
      return false
    end
    condensableSpaces[#condensableSpaces + 1] = space
    condensableSpaces.sum = condensableSpaces.sum + space.condensable
    return true
  end
  local condensed = false
  while true do
    local hasShifted = false
    local atLeastOneWithoutConnector = false
    for i = 1, #curr.lyrics do
      local _continue_0 = false
      repeat
        if not (curr.lyrics[i].originalText) then
          _continue_0 = true
          break
        end
        local prevLyricRight = 0
        local condensableSpacesSincePrevLyric = {
          sum = 0
        }
        local condensableSpaceSincePrevLyric = nil
        if i <= #prevLyrics and prevLyrics[i] then
          prevLyricRight = prevLyrics[i]:getRight()
          local notationI = #condensableSpaces - 1
          while notationI >= 0 and condensableSpaces[notationI + 1].notation ~= prevLyrics[i].notation do
            notationI = notationI - 1
          end
          if notationI >= 0 then
            for k = notationI + 2, #condensableSpaces do
              condensableSpacesSincePrevLyric[#condensableSpacesSincePrevLyric + 1] = condensableSpaces[k]
            end
            condensableSpacesSincePrevLyric.sum = sumCondensable(condensableSpacesSincePrevLyric)
          else
            condensableSpacesSincePrevLyric.sum = 0
          end
          if cleared then
            condensableSpacesSincePrevLyric.sum = 0
          end
        end
        curr.lyrics[i]:setNeedsConnector(false)
        local currLyricLeft = curr.lyrics[i]:getLeft()
        if not (prevLyrics[i] and prevLyrics[i]:allowsConnector()) then
          local extraSpace = currLyricLeft - prevLyricRight - ctxt.minLyricWordSpacing
          if extraSpace < 0 then
            local shift = prevLyricRight + ctxt.minLyricWordSpacing - currLyricLeft
            curr.bounds.x = curr.bounds.x + shift
            condensableSpaceSincePrevLyric = 0
            hasShifted = shift > 0.5
          else
            condensableSpaceSincePrevLyric = extraSpace
          end
        else
          if prevLyricRight + 0.1 > currLyricLeft - condensableSpacesSincePrevLyric.sum - space.condensable then
            local shift = prevLyricRight - currLyricLeft
            if shift < -0.1 then
              local multiplier = shift / (condensableSpacesSincePrevLyric.sum + space.condensable)
              local offset = 0
              for _index_0 = 1, #condensableSpacesSincePrevLyric do
                local s = condensableSpacesSincePrevLyric[_index_0]
                offset = offset + (multiplier * s.condensable)
                s.notation.bounds.x = s.notation.bounds.x + offset
              end
            end
            curr.bounds.x = curr.bounds.x + shift
            condensableSpaceSincePrevLyric = 0
            atLeastOneWithoutConnector = true
            hasShifted = shift > 0.5
          else
            if ctxt.minLyricWordSpacing < ctxt.hyphenWidth then
              local spaceBetweenSyls = currLyricLeft - prevLyricRight
              if spaceBetweenSyls < ctxt.hyphenWidth then
                shrinkConnector(ctxt, prevLyrics[i], #prevLyrics, spaceBetweenSyls)
              end
            end
            prevLyrics[i]:setNeedsConnector(true)
            prevLyricRight = prevLyrics[i]:getRight()
            if prevLyricRight + 0.1 > currLyricLeft then
              local shift = prevLyricRight - currLyricLeft
              curr.bounds.x = curr.bounds.x + shift
              condensableSpaceSincePrevLyric = 0
              hasShifted = shift > 0.5
            else
              condensableSpaceSincePrevLyric = currLyricLeft - prevLyricRight
            end
          end
        end
        if condensableSpaceSincePrevLyric ~= nil then
          if condensableSpaceSincePrevLyric < condensableSpacesSincePrevLyric.sum + space.condensable then
            local multiplier = condensableSpaceSincePrevLyric / (condensableSpacesSincePrevLyric.sum + space.condensable)
            space.condensable = space.condensable * multiplier
            if condensableSpacesSincePrevLyric.sum ~= 0 then
              for _index_0 = 1, #condensableSpacesSincePrevLyric do
                local s = condensableSpacesSincePrevLyric[_index_0]
                s.condensable = s.condensable * multiplier
              end
              condensed = true
            end
          end
        end
        _continue_0 = true
      until true
      if not _continue_0 then
        break
      end
    end
    if not (#curr.lyrics > 1 and hasShifted and atLeastOneWithoutConnector) then
      break
    end
  end
  if condensed then
    condensableSpaces.sum = sumCondensable(condensableSpaces)
  end
  if cleared then
    curr.bounds.x = curr.bounds.x + clearShift()
  end
  local i = math.min(#curr.lyrics, #prevLyrics) - 1
  while i >= 0 do
    local pLyrics = prevLyrics[i + 1]
    if pLyrics and pLyrics.needsConnector and js.truthy(pLyrics.connectorWidth) then
      local currLyricLeft = curr.lyrics[i + 1]:getLeft()
      local prevLyricRight = pLyrics:getRight() - pLyrics.connectorWidth
      local spaceBetweenSyls = currLyricLeft - prevLyricRight
      if spaceBetweenSyls >= ctxt.hyphenWidth then
        spaceBetweenSyls = 0
      end
      pLyrics:setConnectorWidth(spaceBetweenSyls)
    end
    i = i - 1
  end
  if currRight() + curr.calculatedTrailingSpace < rightNotationBoundary + condensableSpaces.sum + space.condensable and (rightNotationBoundary == math.huge or LyricArray.getRight(curr.lyrics, true, true) <= self.staffRight + condensableSpaces.sum + space.condensable) then
    if prev.isAccidental and not prev.hidden then
      local shift = curr.bounds.x - prev.bounds.width - prev.calculatedTrailingSpace - prev.bounds.x
      prev.bounds.x = prev.bounds.x + shift
      if math.abs(shift) > 0.1 then
        local lastCondensable = condensableSpaces[#condensableSpaces]
        condensableSpaces.sum = condensableSpaces.sum - lastCondensable.condensable
        lastCondensable.condensable = 0
      end
    end
    condensableSpaces[#condensableSpaces + 1] = space
    condensableSpaces.sum = condensableSpaces.sum + space.condensable
    return true
  end
  return false
end
ChantLine.repeatVerseNumbers = function(self, ctxt, index)
  local notations = self.score.notations
  local notation = notations[index + 1]
  if not ctxt.repeatVerseNumbers or not notation:hasLyrics() then
    return 
  end
  local repeated = false
  for lyricIndex = 1, #notation.lyrics do
    local _continue_0 = false
    repeat
      local lyric = notation.lyrics[lyricIndex]
      if not (lyric.verseNumberInEffect and lyric.originalText) then
        _continue_0 = true
        break
      end
      local beforeFound = false
      for i = self.notationsStartIndex, index - 1 do
        local before = notations[i + 1].lyrics[lyricIndex]
        if before and before.originalText then
          beforeFound = true
          break
        end
      end
      if beforeFound then
        _continue_0 = true
        break
      end
      lyric.repeatedVerseNumber = lyric:getRepeatedVerseNumber(ctxt)
      repeated = true
      _continue_0 = true
    until true
    if not _continue_0 then
      break
    end
  end
  if repeated then
    return notation:alignLyrics(ctxt)
  end
end
ChantLine.lyricRow = function(self, index)
  if index < #self.lyricRows then
    return self.lyricRows[index + 1]
  else
    return self.numLyricLines
  end
end
ChantLine.bisectNotationAtX = function(self, x, useMidpoint)
  if useMidpoint == nil then
    useMidpoint = true
  end
  local minIndex = -1
  local maxIndex = math.min(self.numNotationsOnLine, math.huge)
  local curIndex = minIndex + half(maxIndex - minIndex)
  local startIndex = self.notationsStartIndex
  local length = math.max(0, math.min(self.numNotationsOnLine, #self.score.notations - startIndex))
  local notationAt
  notationAt = function(index)
    if index >= 0 and index < length then
      return self.score.notations[startIndex + index + 1]
    else
      return nil
    end
  end
  while minIndex < curIndex do
    local notation = notationAt(curIndex)
    local notationX = notation.bounds.x
    if notationX > x then
      maxIndex = curIndex
    else
      minIndex = curIndex
    end
    curIndex = minIndex + half(maxIndex - minIndex)
  end
  local notation = notationAt(curIndex)
  if useMidpoint and notation and notation.bounds.width == 0 and curIndex + 1 < length then
    local nextNotation = notationAt(curIndex + 1)
    local closenessToLeft = x - notation.bounds.x
    local closenessToRight = nextNotation.bounds.x - x
    if nextNotation.bounds.width == 0 and closenessToRight < closenessToLeft then
      curIndex = curIndex + 1
    end
  end
  return notationAt(curIndex)
end
return {
  ChantLine = ChantLine,
  isHiddenAccidental = isHiddenAccidental,
  startsWordWithLyrics = startsWordWithLyrics,
  isClefLineBreak = isClefLineBreak,
  isTextOnlyBeforeDivider = isTextOnlyBeforeDivider,
  goesBelowLyrics = goesBelowLyrics,
  startsTextOnlyLine = startsTextOnlyLine,
  allowsCustosBefore = allowsCustosBefore,
  copyBeginningLyrics = copyBeginningLyrics,
  resetNotation = resetNotation,
  hasBackspace = hasBackspace,
  shrinkConnector = shrinkConnector,
  sumCondensable = sumCondensable,
  breakableSpaceRegex = breakableSpaceRegex,
  isUnbreakableBefore = isUnbreakableBefore,
  noteCounts = noteCounts
}
