local js = require("exsurge.js")
local oop = require("exsurge.oop")
local core = require("exsurge.core")
local Pitch, Rect, Step
Pitch, Rect, Step = core.Pitch, core.Rect, core.Step
local CT = require("exsurge.chantconst")
local LiquescentType, NoteShape, NoteShapeModifiers
LiquescentType, NoteShape, NoteShapeModifiers = CT.LiquescentType, CT.NoteShape, CT.NoteShapeModifiers
local D = require("exsurge.drawing")
local ChantLayoutElement, GlyphVisualizer, GlyphCode, CavumGlyphCode, QuickSvg, MarkingPositionHint, A, put, ordered_get, TextTypes, LyricType
ChantLayoutElement, GlyphVisualizer, GlyphCode, CavumGlyphCode, QuickSvg, MarkingPositionHint, A, put, ordered_get, TextTypes, LyricType = D.ChantLayoutElement, D.GlyphVisualizer, D.GlyphCode, D.CavumGlyphCode, D.QuickSvg, D.MarkingPositionHint, D.A, D.put, D.ordered_get, D.TextTypes, D.LyricType
local S = require("exsurge.signs")
local Custos, Accidental, InsertionCursor
Custos, Accidental, InsertionCursor = S.Custos, S.Accidental, S.InsertionCursor
local N = require("exsurge.neumes")
local ledger = require("exsurge.ledgerlines")
local determineLedgerLines
determineLedgerLines = ledger.determineLedgerLines
local textmod = require("exsurge.text")
local lazy = { }
local need
need = function(name)
  lazy[name] = lazy[name] or require(name)
  return lazy[name]
end
local bit = require("bit")
local band = bit.band
local bit_val
bit_val = function(value, mask)
  return band(value, mask) ~= 0
end
local Note = oop.extend(ChantLayoutElement, {
  init = function(self, pitch)
    ChantLayoutElement.init(self)
    if pitch ~= nil then
      self.pitch = pitch
    else
      self.pitch = nil
    end
    self.glyphVisualizer = nil
    self.staffPosition = 4
    self.liquescent = LiquescentType.None
    self.shape = NoteShape.Default
    self.shapeModifiers = NoteShapeModifiers.None
    self.neume = nil
    self.episemata = { }
    self.morae = { }
  end,
  setGlyph = function(self, ctxt, glyphCode)
    if js.truthy(bit_val(self.shapeModifiers, NoteShapeModifiers.Cavum)) then
      glyphCode = CavumGlyphCode[glyphCode] or glyphCode
    end
    if self.glyphVisualizer then
      self.glyphVisualizer:setGlyph(ctxt, glyphCode)
    else
      self.glyphVisualizer = GlyphVisualizer.new(ctxt, glyphCode)
    end
    self.glyphVisualizer:setStaffPosition(ctxt, self.staffPosition)
    self.bounds.x = self.glyphVisualizer.bounds.x
    self.bounds.y = self.glyphVisualizer.bounds.y
    self.bounds.width = self.glyphVisualizer.bounds.width
    self.bounds.height = self.glyphVisualizer.bounds.height
    self.origin.x = self.glyphVisualizer.origin.x
    self.origin.y = self.glyphVisualizer.origin.y
  end,
  shapeModifierMatches = function(self, shapeModifier)
    if shapeModifier == NoteShapeModifiers.None then
      return self.shapeModifiers == NoteShapeModifiers.None
    else
      return band(self.shapeModifiers, shapeModifier) ~= 0
    end
  end,
  createSvgFragment = function(self, ctxt)
    self.glyphVisualizer.bounds.x = self.bounds.x
    self.glyphVisualizer.bounds.y = self.bounds.y
    return self.glyphVisualizer:createSvgFragment(ctxt, self)
  end
})
Note.className = "Note"
local Clef = oop.extend(S.ChantNotationElementBase or D.ChantNotationElement, {
  className = "Clef",
  init = function(self, staffPosition, octave, defaultAccidental)
    D.ChantNotationElement.init(self)
    self.isClef = true
    self.staffPosition = staffPosition
    self.octave = octave
    self.defaultAccidental = defaultAccidental
    self.activeAccidental = defaultAccidental
    self.keepWithNext = true
  end,
  resetAccidentals = function(self)
    self.activeAccidental = self.defaultAccidental
  end,
  pitchToStaffPosition = function(self, pitch)
    return nil
  end,
  glyphCode = function(self)
    return GlyphCode.None
  end,
  performLayout = function(self, ctxt)
    ctxt.activeClef = self
    D.ChantNotationElement.performLayout(self, ctxt)
    local glyph = GlyphVisualizer.new(ctxt, self:glyphCode())
    glyph:setStaffPosition(ctxt, self.staffPosition)
    self:addVisualizer(glyph)
    return self:finishLayout(ctxt)
  end,
  pitchAt = function(self, step, octaveOffset, staffPosition)
    if self.activeAccidental and self.activeAccidental.staffPosition == staffPosition then
      step = step + self.activeAccidental.accidentalType
    end
    return Pitch.new(step, self.octave + octaveOffset)
  end,
  finishLayout = function(self, ctxt)
    if self.defaultAccidental then
      local accidentalGlyph = self.defaultAccidental:createGlyphVisualizer(ctxt)
      accidentalGlyph.bounds.x = accidentalGlyph.bounds.x + (self.visualizers[1].bounds:right() + ctxt.intraNeumeSpacing)
      self:addVisualizer(accidentalGlyph)
    end
    if self.secondClef then
      self:addSecondClef(ctxt)
    end
    return D.ChantNotationElement.finishLayout(self, ctxt)
  end,
  hide = function(self, ctxt)
    self.visualizers = { }
    if ctxt.clefVisibility == "invisible" then
      self.bounds.width = 0
    end
  end,
  addSecondClef = function(self, ctxt)
    local secondClef = self.secondClef
    secondClef:performLayout(ctxt)
    ctxt.activeClef = self
    local x
    if math.abs(secondClef.staffPosition - self.staffPosition) > 2 then
      x = 0
    else
      x = self.bounds:right() + ctxt.intraNeumeSpacing
    end
    local _list_0 = secondClef.visualizers
    for _index_0 = 1, #_list_0 do
      local visualizer = _list_0[_index_0]
      visualizer.bounds.x = visualizer.bounds.x + x
      self:addVisualizer(visualizer)
    end
  end,
  clone = function(self)
    if self.model then
      return self.model:clone()
    end
    local clone = getmetatable(self).new(self.staffPosition, self.octave, self.defaultAccidental)
    clone.small = self.small
    clone.sans = self.sans
    clone.secondClef = self.secondClef and self.secondClef:clone()
    clone.sourceGabc = self.sourceGabc
    clone.sourceIndex = self.sourceIndex
    clone.elementIndex = self.elementIndex
    clone.model = self
    return clone
  end
})
local DiatonicClef = oop.extend(Clef, {
  init = function(self, staffPosition, octave, defaultAccidental)
    Clef.init(self, staffPosition, octave, defaultAccidental)
    self.leadingSpace = 0
  end,
  pitchToStaffPosition = function(self, pitch)
    return (pitch.octave - self.octave) * 7 + self.staffPosition + Pitch.stepToStaffOffset(pitch.step) - Pitch.stepToStaffOffset(self.clefStep)
  end,
  staffPositionToPitch = function(self, staffPosition)
    local offset = staffPosition - self.staffPosition + Pitch.stepToStaffOffset(self.clefStep)
    return self:pitchAt(Pitch.staffOffsetToStep(offset), math.floor(offset / 7), staffPosition)
  end
})
local DoClef = oop.extend(DiatonicClef, {
  className = "DoClef",
  clefStep = Step.Do,
  glyphCode = function(self)
    return GlyphCode.DoClef
  end
})
local __defaultDoClef = DoClef.new(7, 2)
Clef.default = function()
  return __defaultDoClef
end
local FaClef = oop.extend(DiatonicClef, {
  className = "FaClef",
  clefStep = Step.Fa,
  glyphCode = function(self)
    return GlyphCode.FaClef
  end
})
local clefType
clefType = function(clef)
  if not (clef) then
    return nil
  end
  if js.isa(clef, DoClef) then
    return "c"
  elseif js.isa(clef, FaClef) then
    return "f"
  else
    return nil
  end
end
local TrebleClef = oop.extend(DiatonicClef, {
  className = "TrebleClef",
  init = function(self, staffPosition, octave, defaultAccidental, small)
    if small == nil then
      small = false
    end
    DiatonicClef.init(self, staffPosition, octave, defaultAccidental)
    self.small = small
  end,
  clefStep = Step.So,
  glyphCode = function(self)
    if self.small then
      return GlyphCode.TrebleClefSmall
    else
      return GlyphCode.TrebleClef
    end
  end
})
local ChiRhoClef = oop.extend(Clef, {
  className = "ChiRhoClef",
  init = function(self, staffPosition, octave, defaultAccidental, sans)
    if sans == nil then
      sans = false
    end
    Clef.init(self, staffPosition, octave, defaultAccidental)
    self.leadingSpace = 0
    self.sans = sans
  end,
  pitchToStaffPosition = function(self, pitch)
    local halfSteps = (pitch.octave - self.octave) * 12 + pitch.step
    return self.staffPosition + (halfSteps * 2) / 3
  end,
  staffPositionToPitch = function(self, staffPosition)
    local halfSteps = math.ceil(((staffPosition - self.staffPosition) * 3) / 2 - 0.5)
    local octaveOffset = math.floor(halfSteps / 12)
    return self:pitchAt(halfSteps - octaveOffset * 12, octaveOffset, staffPosition)
  end,
  glyphCode = function(self)
    if self.sans then
      return GlyphCode.ChiRhoClefSans
    else
      return GlyphCode.ChiRhoClef
    end
  end
})
local TextOnly = oop.extend(D.ChantNotationElement, {
  className = "TextOnly",
  init = function(self, sourceIndex, sourceLength)
    D.ChantNotationElement.init(self)
    self.sourceIndex = sourceIndex
    self.sourceLength = sourceLength
    self.sourceGabc = ""
    self.trailingSpace = 0
  end,
  performLayout = function(self, ctxt)
    D.ChantNotationElement.performLayout(self, ctxt)
    self:addVisualizer(GlyphVisualizer.new(ctxt, GlyphCode.None))
    self.origin.x = 0
    self.origin.y = -ctxt.staffInterval
    return self:finishLayout(ctxt)
  end
})
local ChantLineBreak = oop.extend(D.ChantNotationElement, {
  className = "ChantLineBreak",
  init = function(self, justify, custos)
    if custos == nil then
      custos = "auto"
    end
    D.ChantNotationElement.init(self)
    self.calculatedTrailingSpace = 0
    self.layoutTrailingSpace = 0
    self.trailingSpace = 0
    self.justify = justify
    self.custos = custos
  end,
  performLayout = function(self, ctxt)
    self.layoutId = D.newLayoutId()
    self.bounds = Rect.new(0, 0, 0, 0)
    self.needsLayout = false
  end,
  clone = function(self)
    local lb = getmetatable(self).new()
    lb.justify = self.justify
    lb.custos = self.custos
    return lb
  end
})
local ChantMapping = oop.extend(nil, {
  init = function(self, source, notations, sourceIndex)
    self.source = source
    self.notations = notations
    self.sourceIndex = sourceIndex
  end
})
local dropCapLineCount
dropCapLineCount = function(ctxt)
  local lines = math.floor(ctxt.dropCapLines)
  if lines >= 0 and lines < math.huge then
    return lines
  else
    return 1
  end
end
local dropCapPlacement
dropCapPlacement = function(ctxt)
  local position = ctxt.dropCapPosition
  local anchor = ctxt.dropCapAnchor
  return {
    position = ((function()
      if position == "firsttop" or position == "firstbaseline" or position == "lastbottom" then
        return position
      else
        return "lastbaseline"
      end
    end)()),
    anchor = ((function()
      if anchor == "top" or anchor == "bottom" then
        return anchor
      else
        return "baseline"
      end
    end)())
  }
end
local lineLayoutInputs = { }
local ChantScore = oop.extend(nil, {
  init = function(self, ctxt, mappings, useDropCap)
    if mappings == nil then
      mappings = { }
    end
    self.mappings = mappings
    self.lines = { }
    self.notes = { }
    self.staffLineCount = 4
    self.language = nil
    if ctxt then
      self.titles = need("exsurge.titles").Titles.new(ctxt, self)
    end
    self.startingClef = nil
    self.useDropCap = useDropCap
    self.dropCap = nil
    self.dropCapRelayouts = 0
    self.annotation = nil
    self.compiled = false
    self.autoColoring = true
    self.needsLayout = true
    self.extendLastSystemStaffLines = true
    self.bounds = Rect.new()
    self.pages = {
      self
    }
    self.firstPageEmpty = false
    if ctxt then
      return self:updateNotations(ctxt)
    end
  end,
  copyLines = function(self, startLine, endLine)
    local result = getmetatable(self).new()
    result.lines = { }
    for i = startLine + 1, endLine do
      result.lines[#result.lines + 1] = self.lines[i]
    end
    result.bounds = self.bounds:clone()
    local lastLine = result.lines[#result.lines]
    result.bounds.height = lastLine.bounds:bottom() - lastLine.origin.y
    if startLine == 0 then
      result.titles = self.titles
      result.dropCap = self.dropCap
      result.annotation = self.annotation
      local dropCap = self.dropCap
      if dropCap and endLine <= self:lastLineBesideDropCap() then
        result.bounds.height = math.max(result.bounds.height, result.lines[1].bounds.y + dropCap.bounds.y - dropCap.origin.y + dropCap.bounds.height)
      end
    end
    return result
  end,
  updateSelection = function(self, selection)
    self.selection = selection
    local elementSelection = (selection and selection.element) or {
      indices = { }
    }
    local selectedIndices = elementSelection.indices
    local selectedSet = { }
    for _index_0 = 1, #selectedIndices do
      local index = selectedIndices[_index_0]
      selectedSet[index] = true
    end
    local insertion = elementSelection.insertion
    if not insertion and #selectedIndices == 1 and js.isa(self.notes[selectedIndices[1] + 1], TextOnly) then
      insertion = {
        afterElementIndex = selectedIndices[1]
      }
    end
    for i = 1, #self.notes do
      self.notes[i].selected = selectedSet[i - 1] == true
    end
    (self.startingClef.model or self.startingClef).selected = selectedSet[-1] == true
    local _list_0 = self.lines
    for _index_0 = 1, #_list_0 do
      local line = _list_0[_index_0]
      line.insertionCursor = nil
    end
    self.insertionElement = nil
    local insertionLine = nil
    if insertion then
      if type(insertion.chantLine) == "number" then
        insertionLine = self.lines[insertion.chantLine + 1]
        self.insertionElement = insertionLine.startingClef
        insertionLine.insertionCursor = InsertionCursor.new()
      elseif type(insertion.afterElementIndex) == "number" then
        self.insertionElement = self.notes[insertion.afterElementIndex + 1]
        if not self.insertionElement then
          insertionLine = self.lines[1]
          self.insertionElement = insertionLine.startingClef
        elseif self.insertionElement.neume then
          self.insertionElement = self.insertionElement.neume
        end
        if not (insertionLine) then
          insertionLine = self.insertionElement.line or self.lines[#self.lines]
          local index = self.insertionElement.notationIndex
          if index ~= nil and index < insertionLine.notationsStartIndex then
            self.insertionElement = insertionLine.startingClef
          end
        end
        insertionLine.insertionCursor = InsertionCursor.new()
      end
    end
  end,
  updateNotations = function(self, ctxt)
    self.notations = { }
    self.notes = { }
    self.hasLyrics = false
    self.hasAboveLinesText = false
    self.hasTranslations = false
    local elementSelection = (self.selection and self.selection.element) or {
      indices = { }
    }
    local selectedSet = { }
    local _list_0 = elementSelection.indices
    for _index_0 = 1, #_list_0 do
      local index = _list_0[_index_0]
      selectedSet[index] = true
    end
    local nonNoteElementCount = 0
    self.startingClef = nil
    local _list_1 = self.mappings
    for _index_0 = 1, #_list_1 do
      local mapping = _list_1[_index_0]
      local _list_2 = mapping.notations
      for _index_1 = 1, #_list_2 do
        local _continue_0 = false
        repeat
          local notation = _list_2[_index_1]
          notation.score = self
          notation.mapping = mapping
          if not (self.startingClef) then
            if notation.isNeume then
              self.startingClef = Clef.default()
            elseif notation.isClef then
              self.startingClef = notation
              _continue_0 = true
              break
            end
          end
          self.notations[#self.notations + 1] = notation
          notation.notationIndex = #self.notations - 1
          if not self.hasLyrics and notation:hasLyrics() then
            self.hasLyrics = true
          end
          self:updateLanguage(notation)
          if not self.hasAboveLinesText and notation.alText then
            self.hasAboveLinesText = true
          end
          if not self.hasTranslations and notation.translationText then
            self.hasTranslations = true
          end
          local elements = notation.notes or {
            notation
          }
          for _index_2 = 1, #elements do
            local element = elements[_index_2]
            self.notes[#self.notes + 1] = element
            local elementIndex = #self.notes - 1
            element.elementIndex = elementIndex
            if js.isa(element, Note) then
              element.noteIndex = elementIndex - nonNoteElementCount
            else
              nonNoteElementCount = nonNoteElementCount + 1
            end
            element.selected = selectedSet[elementIndex] == true
          end
          _continue_0 = true
        until true
        if not _continue_0 then
          break
        end
      end
    end
    if not (self.startingClef) then
      self.startingClef = Clef.default()
    end
    self.startingClef.elementIndex = -1
    self:updateVerseNumbers()
    if self.useDropCap or self.dropCap then
      self:recreateDropCap(ctxt)
    else
      self:updateFirstWordStyles(ctxt)
    end
    self.needsLayout = true
  end,
  updateVerseNumbers = function(self)
    local inEffect = { }
    local _list_0 = self.notations
    for _index_0 = 1, #_list_0 do
      local notation = _list_0[_index_0]
      for lyricIndex = 1, #notation.lyrics do
        local lyric = notation.lyrics[lyricIndex]
        if lyric.verseNumber or lyric.endsVerseNumbers then
          inEffect[lyricIndex] = lyric.verseNumber
        elseif lyric.verseNumberInEffect ~= inEffect[lyricIndex] then
          lyric.verseNumberInEffect = inEffect[lyricIndex]
          lyric.verseNumberCopy = nil
        end
      end
    end
  end,
  updateLanguage = function(self, notation)
    if not (self.language) then
      return 
    end
    local _list_0 = notation.lyrics
    for _index_0 = 1, #_list_0 do
      local lyric = _list_0[_index_0]
      if lyric and lyric.language ~= self.language then
        lyric.language = self.language
        notation.needsLayout = true
      end
    end
  end,
  recreateDropCap = function(self, ctxt)
    self.dropCap = nil
    local useDropCap = self.useDropCap and dropCapLineCount(ctxt) ~= 0
    local first = nil
    local _list_0 = self.notations
    for _index_0 = 1, #_list_0 do
      local notation = _list_0[_index_0]
      if notation:hasLyrics() and notation.lyrics[1] ~= nil and notation.lyrics[1].spans and #notation.lyrics[1].spans > 0 then
        first = notation
        break
      end
    end
    local _list_1 = self.notations
    for _index_0 = 1, #_list_1 do
      local notation = _list_1[_index_0]
      local lyrics = notation.lyrics[1]
      if notation == first then
        local hadDropCap = lyrics.dropCap
        if not useDropCap or not hadDropCap then
          lyrics:setFirstWordStyles(ctxt, nil)
        end
        if useDropCap then
          self.dropCap = lyrics:generateDropCap(ctxt)
        else
          lyrics:removeDropCap(ctxt)
        end
        if not useDropCap or not hadDropCap or lyrics.dropCap ~= hadDropCap then
          notation.needsLayout = true
        end
      elseif lyrics and lyrics.dropCap then
        lyrics:removeDropCap(ctxt)
        notation.needsLayout = true
      end
    end
    return self:updateFirstWordStyles(ctxt)
  end,
  updateBrackets = function(self)
    local ranges = { }
    local start = nil
    local range = nil
    local hadRanges = false
    local _list_0 = self.notations
    for _index_0 = 1, #_list_0 do
      local notation = _list_0[_index_0]
      local _list_1 = (notation.notes or { })
      for _index_1 = 1, #_list_1 do
        local _continue_0 = false
        repeat
          local note = _list_1[_index_1]
          if note.bracketRanges then
            hadRanges = true
          end
          if note.bracketStart and not start then
            start = note
            range = {
              low = note.staffPosition,
              high = note.staffPosition
            }
          end
          if not (start) then
            _continue_0 = true
            break
          end
          range.low = math.min(range.low, note.staffPosition)
          range.high = math.max(range.high, note.staffPosition)
          if note.bracketEnd then
            local entry = ranges[start] or { }
            entry.start = range
            ranges[start] = entry
            entry = ranges[note] or { }
            entry["end"] = range
            ranges[note] = entry
            start = nil
          end
          _continue_0 = true
        until true
        if not _continue_0 then
          break
        end
      end
    end
    if next(ranges) == nil and not hadRanges then
      return 
    end
    local sameRange
    sameRange = function(a, b)
      return a == b or (js.truthy(a) and js.truthy(b) and a.low == b.low and a.high == b.high)
    end
    local none = { }
    local _list_1 = self.notations
    for _index_0 = 1, #_list_1 do
      local notation = _list_1[_index_0]
      local _list_2 = (notation.notes or { })
      for _index_1 = 1, #_list_2 do
        local _continue_0 = false
        repeat
          local note = _list_2[_index_1]
          local before = note.bracketRanges or none
          local after = ranges[note] or none
          if sameRange(before.start, after.start) and sameRange(before["end"], after["end"]) then
            _continue_0 = true
            break
          end
          note.bracketRanges = ranges[note]
          notation.needsLayout = true
          _continue_0 = true
        until true
        if not _continue_0 then
          break
        end
      end
    end
  end,
  updateFirstWordStyles = function(self, ctxt)
    local lyrics = { }
    local _list_0 = self.notations
    for _index_0 = 1, #_list_0 do
      local _continue_0 = false
      repeat
        local notation = _list_0[_index_0]
        local lyric
        if notation:hasLyrics() then
          lyric = notation.lyrics[1]
        else
          lyric = nil
        end
        if not lyric or not lyric.spans or #lyric.spans == 0 then
          _continue_0 = true
          break
        end
        lyrics[#lyrics + 1] = lyric
        if lyric.lyricType ~= LyricType.BeginningSyllable and lyric.lyricType ~= LyricType.MiddleSyllable then
          break
        end
        _continue_0 = true
      until true
      if not _continue_0 then
        break
      end
    end
    local _list_1 = (self.firstWordLyrics or { })
    for _index_0 = 1, #_list_1 do
      local lyric = _list_1[_index_0]
      if not js.arr_includes(lyrics, lyric) and lyric:setFirstWordStyles(ctxt, nil) then
        lyric.notation.needsLayout = true
      end
    end
    for i = 1, #lyrics do
      if lyrics[i]:setFirstWordStyles(ctxt, ((function()
        if i == 1 then
          return "syllable"
        else
          return "word"
        end
      end)())) then
        lyrics[i].notation.needsLayout = true
      end
    end
    self.firstWordLyrics = lyrics
  end,
  initializeLayout = function(self, ctxt)
    ctxt.activeClef = self.startingClef
    ctxt.notations = self.notations
    ctxt.currNotationIndex = 0
    ctxt.staffLineCount = self.staffLineCount
    self:updateBrackets()
    determineLedgerLines(ctxt, self.notations)
    if self.dropCap then
      self.dropCap:measureAtSize(ctxt)
    end
    if self.annotation then
      return self.annotation:recalculateMetrics(ctxt)
    end
  end,
  performLayout = function(self, ctxt, force)
    if not force and self.needsLayout == false then
      return 
    end
    ctxt:noticeFontChanges()
    ctxt:updateHyphenWidth()
    self:initializeLayout(ctxt)
    for i = 0, #self.notations - 1 do
      local notation = self.notations[i + 1]
      if force or notation.needsLayout then
        ctxt.currNotationIndex = i
        notation:performLayout(ctxt)
      elseif notation.isClef then
        ctxt.activeClef = notation
      end
    end
    self.needsLayout = false
  end,
  performLayoutAsync = function(self, ctxt, finishedCallback)
    self:performLayout(ctxt)
    if finishedCallback then
      return finishedCallback(self)
    end
  end,
  waitForLyricFont = function(self, ctxt, ready)
    return ready()
  end,
  linesBesideDropCap = function(self)
    if self.dropCap then
      return (self.dropCap.linesBeside or 1)
    else
      return 0
    end
  end,
  lastLineBesideDropCap = function(self)
    return math.max(0, math.min(self:linesBesideDropCap(), #self.lines) - 1)
  end,
  staffTop = function(self, ctxt)
    return ctxt:calculateHeightFromStaffPosition(self.staffLineCount * 2 - 1)
  end,
  lineExtent = function(self, ctxt, lineIndex, width)
    local left = 0
    local textLeft = 0
    if lineIndex == 0 or lineIndex < self:linesBesideDropCap() then
      if self.dropCap then
        left = self.dropCap.bounds.width + self.dropCap.padding * 2
      end
      if self.annotation and (not ctxt.mergeAnnotationWithTextLeft or self.dropCap) then
        left = math.max(left, self.annotation.bounds.width + self.annotation.padding * 2)
      end
      if self.dropCap and not self:dropCapOnFirstLine(ctxt) then
        textLeft = left
      end
    end
    return {
      left = left,
      right = ((function()
        if width > 0 then
          return width
        else
          return math.huge
        end
      end)()),
      textLeft = textLeft
    }
  end,
  dropCapOnFirstLine = function(self, ctxt)
    local placement = dropCapPlacement(ctxt)
    return self:linesBesideDropCap() == 1 and placement.anchor == "baseline" and (placement.position == "lastbaseline" or placement.position == "firstbaseline")
  end,
  annotationTop = function(self, ctxt, dropCapBaseline, centered)
    local staffTop = self:staffTop(ctxt)
    local lowest = dropCapBaseline - self.annotation.bounds.height - self.annotation.padding - self.dropCap.origin.y
    if lowest < staffTop then
      return lowest
    elseif centered then
      return (staffTop + lowest) / 2
    else
      return staffTop
    end
  end,
  startDropCapLayout = function(self, ctxt)
    local dropCap = self.dropCap
    if not dropCap or self.dropCapRelayouts ~= 0 then
      return 
    end
    dropCap.linesBeside = math.max(1, dropCapLineCount(ctxt))
    if dropCap.sizeForLines then
      return dropCap:measureAtSize(ctxt)
    end
  end,
  fitDropCap = function(self, ctxt)
    local dropCap = self.dropCap
    local placement = dropCapPlacement(ctxt)
    local relayouts = self.dropCapRelayouts
    self.dropCapRelayouts = 0
    if not dropCap or self:linesBesideDropCap() < 2 or not ctxt:hasDefaultDropCapSize() or not ((placement.position == "lastbaseline" and placement.anchor == "baseline") or (placement.position == "firsttop" and placement.anchor == "top")) then
      return false
    end
    dropCap:fitBoundsToLetter(ctxt)
    local first = self.lines[1]
    local last = self.lines[self:lastLineBesideDropCap() + 1]
    local size = dropCap.sizeForLines
    local reach = last.bounds.y - first.bounds.y + last.lyricLineBaseline - self:staffTop(ctxt)
    local fitted = (dropCap.fontSize(ctxt) * reach) / dropCap.origin.y
    if not (fitted > 0) then
      return false
    end
    dropCap:measureAtSize(ctxt, fitted)
    local widening = self:lineExtent(ctxt, 0, 0).left - first.staffLeft
    if math.abs(widening) >= 0.5 and relayouts < 2 then
      self.dropCapRelayouts = relayouts + 1
      return true
    end
    if widening >= 0.5 then
      dropCap:measureAtSize(ctxt, size)
    end
    return false
  end,
  placeDropCap = function(self, ctxt)
    local dropCap = self.dropCap
    local lines = self.lines
    if not dropCap or self:dropCapOnFirstLine(ctxt) then
      return 0
    end
    dropCap:fitBoundsToLetter(ctxt)
    local lastIndex = self:lastLineBesideDropCap()
    local first = lines[1]
    local last = lines[lastIndex + 1]
    local lastY = last.bounds.y - first.bounds.y
    local placement = dropCapPlacement(ctxt)
    local y = 0
    if placement.position == "firsttop" then
      y = self:staffTop(ctxt)
    elseif placement.position == "firstbaseline" then
      y = first.lyricLineBaseline
    elseif placement.position == "lastbottom" then
      y = lastY + last.notationBounds:bottom()
    else
      y = lastY + last.lyricLineBaseline
    end
    if placement.anchor == "top" then
      y = y + dropCap.origin.y
    elseif placement.anchor == "bottom" then
      y = y - (dropCap.bounds.height - dropCap.origin.y)
    end
    dropCap.bounds.x = first.staffLeft / 2
    dropCap.bounds.y = y
    local top = y - dropCap.origin.y
    local bottom = top + dropCap.bounds.height
    if self.annotation then
      local annotationTop = self:annotationTop(ctxt, y, false)
      self.annotation.bounds.y = annotationTop + self.annotation.origin.y
      top = math.min(top, annotationTop)
    end
    local above = first:reach(top, -math.huge).above
    local below = last:reach(math.huge, bottom - lastY).below
    for i = 1, #lines do
      local _update_0 = i
      lines[_update_0].bounds.y = lines[_update_0].bounds.y + (above + ((function()
        if i - 1 > lastIndex then
          return below
        else
          return 0
        end
      end)()))
    end
    return above + below
  end,
  layoutChantLines = function(self, ctxt, width, finishedCallback)
    local lastLines = self.lines
    self.lines = { }
    self.keptInAreas = nil
    ctxt:noticeFontChanges()
    self:startDropCapLayout(ctxt)
    if ctxt.mergeAnnotationWithTextLeft and self.annotation and not self.dropCap then
      local annotation = self.annotation
      local annotationSpans = { }
      if annotation.annotations then
        local _list_0 = annotation.annotations
        for _index_0 = 1, #_list_0 do
          local a = _list_0[_index_0]
          annotationSpans[#annotationSpans + 1] = a.spans
        end
      else
        annotationSpans[1] = annotation.spans
      end
      self.overrideTextLeft = D.TextLeftRight.new(ctxt, "", "textLeft")
      if ctxt.mapAnnotationSpansToTextLeft then
        local mapped = { }
        for _index_0 = 1, #annotationSpans do
          local spans = annotationSpans[_index_0]
          mapped[#mapped + 1] = ctxt.mapAnnotationSpansToTextLeft(spans)
        end
        annotationSpans = mapped
      end
      local merged = {
        unpack(annotationSpans)
      }
      merged[#merged + 1] = self.titles.textLeft and self.titles.textLeft.spans
      self.overrideTextLeft.spans = ctxt.mergeAnnotationWithTextLeft(unpack(merged))
    else
      self.overrideTextLeft = nil
    end
    local y
    if width > 0 then
      y = self.titles:layoutTitles(ctxt, width)
    else
      y = 0
    end
    local currIndex = 0
    ctxt.activeClef = self.startingClef
    ctxt.lastStartBrace = nil
    ctxt.openSlurs = nil
    ctxt.openLedgerLines = nil
    local spaceBetweenSystems = ctxt.staffInterval * ctxt.spaceBetweenSystems
    local lineBreaker = nil
    if ctxt.lineBreaking == "optimal" and width > 0 then
      lineBreaker = need("exsurge.linebreaking").LineBreaker.new(self, ctxt, width)
    end
    if lineBreaker then
      lineBreaker:plannedEnd(0, 0)
    end
    local settings = self:lineLayoutSettings(ctxt, width, js.truthy(lineBreaker))
    local reusable = self:reusableLines(ctxt, width, lastLines, settings, lineBreaker)
    while true do
      local line = nil
      if #self.lines < reusable then
        line = lastLines[#self.lines + 1]
        self:reuseLine(ctxt, line)
      else
        line = need("exsurge.chantline").ChantLine.new(self)
        local startIndex = currIndex
        local clef = ctxt.activeClef
        local extent = self:lineExtent(ctxt, #self.lines, width)
        if lineBreaker then
          line.plannedEnd = lineBreaker:plannedEnd(#self.lines, currIndex)
        end
        line:buildFromChantNotationIndex(ctxt, currIndex, width)
        line:performLayout(ctxt)
        if settings then
          self:recordLineLayout(ctxt, line, startIndex, clef, extent)
        end
      end
      currIndex = line.notationsStartIndex + line.numNotationsOnLine
      line.elementIndex = #self.lines
      self.lines[#self.lines + 1] = line
      line.bounds.y = -line.notationBounds.y + y
      y = y + (line.bounds.height + spaceBetweenSystems)
      if currIndex >= #self.notations then
        break
      end
    end
    self.linesLaidOutWith = settings
    if self:fitDropCap(ctxt) then
      self:layoutChantLines(ctxt, width, finishedCallback)
      return 
    end
    y = y + self:placeDropCap(ctxt)
    local firstLine = self.lines[1]
    self.bounds.x = 0
    self.bounds.y = 0
    local widths = { }
    local _list_0 = self.lines
    for _index_0 = 1, #_list_0 do
      local line = _list_0[_index_0]
      widths[#widths + 1] = line.bounds.width
    end
    self.bounds.width = js.jsmax(unpack(widths))
    self.bounds.height = y - spaceBetweenSystems
    self.pages = {
      self
    }
    self.firstPageEmpty = false
    local ys = { }
    local _list_1 = self.lines
    for _index_0 = 1, #_list_1 do
      local line = _list_1[_index_0]
      ys[#ys + 1] = line.bounds.y
    end
    self.laidOutLines = {
      lines = self.lines,
      ys = ys
    }
    if self.selection then
      self:updateSelection(self.selection)
    end
    if finishedCallback then
      return finishedCallback(self)
    end
  end,
  lineLayoutSettings = function(self, ctxt, width, planned)
    if self.dropCap and not self:dropCapOnFirstLine(ctxt) then
      return nil
    end
    return table.concat({
      need("exsurge.linebreaking").layoutSettings(self, ctxt),
      "planned=" .. tostring(planned),
      "width=" .. js.numstr(width),
      "staffLineCount=" .. js.numstr(self.staffLineCount),
      "extendLastSystemStaffLines=" .. tostring(self.extendLastSystemStaffLines)
    }, ";")
  end,
  reusableLines = function(self, ctxt, width, lines, settings, lineBreaker)
    if not settings or settings ~= self.linesLaidOutWith then
      return 0
    end
    local notations = self.notations
    local clef = self.startingClef
    local startIndex = 0
    local reusable = 0
    local i = 0
    while i < #lines and startIndex < #notations do
      local line = lines[i + 1]
      local inputs = lineLayoutInputs[line]
      local readStart = need("exsurge.linebreaking").readFrom(startIndex)
      local extent = self:lineExtent(ctxt, i, width)
      if not inputs or inputs.clef ~= clef or inputs.clefLayoutId ~= clef.layoutId or inputs.extent.left ~= extent.left or inputs.extent.right ~= extent.right or inputs.extent.textLeft ~= extent.textLeft or not need("exsurge.linebreaking").isReadUpToDate(notations, readStart, inputs) then
        break
      end
      local bad = false
      for k = 1, #inputs.sourceIndices do
        if notations[readStart + k].mapping.sourceIndex ~= inputs.sourceIndices[k] then
          bad = true
          break
        end
      end
      if bad then
        break
      end
      if lineBreaker and (lineBreaker.plannedEnds[i .. ":" .. startIndex] ~= line.plannedEnd or readStart + #inputs.read > lineBreaker.touchedFrom) then
        break
      end
      local first = inputs.first
      if first and (first.dropCap ~= self.dropCap or first.annotation ~= self.annotation or first.sizes ~= self:dropCapAndAnnotationSizes()) then
        break
      end
      clef = inputs.clefAfter
      startIndex = line.notationsStartIndex + line.numNotationsOnLine
      if not (inputs.leftOpen) then
        reusable = i + 1
      end
      i = i + 1
    end
    return reusable
  end,
  recordLineLayout = function(self, ctxt, line, startIndex, clef, extent)
    local notations = self.notations
    local readStart = need("exsurge.linebreaking").readFrom(startIndex)
    local read = { }
    local readEnd = line:readEnd(ctxt)
    for i = readStart + 1, readEnd do
      read[#read + 1] = notations[i]
    end
    local translationEnds = { }
    local isOpen
    isOpen = function(open)
      if not (open) then
        return false
      end
      return next(open) ~= nil
    end
    for _index_0 = 1, #read do
      local notation = read[_index_0]
      if notation.translationText and #notation.translationText > 0 then
        translationEnds[#translationEnds + 1] = notation
        translationEnds[#translationEnds + 1] = notation.translationText[1].endNeume
      end
    end
    local inputs = {
      read = read,
      layoutIds = { },
      toEnd = readStart + #read == #notations,
      translationEnds = translationEnds,
      sourceIndices = { },
      clef = clef,
      clefLayoutId = clef.layoutId,
      clefAfter = ctxt.activeClef,
      extent = extent,
      leftOpen = js.truthy(ctxt.lastStartBrace) or isOpen(ctxt.openSlurs) or isOpen(ctxt.openLedgerLines)
    }
    for _index_0 = 1, #read do
      local notation = read[_index_0]
      inputs.layoutIds[#inputs.layoutIds + 1] = notation.layoutId
      inputs.sourceIndices[#inputs.sourceIndices + 1] = notation.mapping.sourceIndex
    end
    if line.isFirstLine then
      local dropCap = self.dropCap
      local annotation = self.annotation
      inputs.first = {
        dropCap = dropCap,
        annotation = annotation,
        sizes = self:dropCapAndAnnotationSizes(),
        placed = {
          ((function()
            if dropCap then
              return dropCap.bounds.x
            else
              return 0
            end
          end)()),
          ((function()
            if dropCap then
              return dropCap.bounds.y
            else
              return 0
            end
          end)()),
          ((function()
            if annotation then
              return annotation.bounds.x
            else
              return 0
            end
          end)()),
          ((function()
            if annotation then
              return annotation.bounds.y
            else
              return 0
            end
          end)())
        }
      }
    end
    lineLayoutInputs[line] = inputs
  end,
  reuseLine = function(self, ctxt, line)
    local inputs = lineLayoutInputs[line]
    local first = inputs.first
    ctxt.activeClef = inputs.clefAfter
    if first then
      if self.dropCap then
        self.dropCap.bounds.x = first.placed[1]
        self.dropCap.bounds.y = first.placed[2]
      end
      if self.annotation then
        self.annotation.bounds.x = first.placed[3]
        self.annotation.bounds.y = first.placed[4]
      end
    end
  end,
  dropCapAndAnnotationSizes = function(self)
    local parts = { }
    local _list_0 = {
      self.dropCap,
      self.annotation
    }
    for _index_0 = 1, #_list_0 do
      local element = _list_0[_index_0]
      if element then
        parts[#parts + 1] = table.concat({
          js.numstr(element.bounds.width),
          js.numstr(element.bounds.height),
          js.numstr(element.origin.x),
          js.numstr(element.origin.y),
          js.numstr(element.padding)
        }, ",")
      else
        parts[#parts + 1] = ""
      end
    end
    return table.concat(parts, ";")
  end,
  paginate = function(self, height, firstPageHeight)
    if firstPageHeight == nil then
      firstPageHeight = height
    end
    if not (height) then
      return 
    end
    local laidOut = self.laidOutLines
    if laidOut and laidOut.lines == self.lines then
      for i = 1, #self.lines do
        self.lines[i].bounds.y = laidOut.ys[i]
      end
    end
    self.pages = { }
    local pageHeight
    if firstPageHeight < math.huge then
      pageHeight = math.min(firstPageHeight, height)
    else
      pageHeight = height
    end
    self.firstPageEmpty = pageHeight < height and self:copyLines(0, self:lastLineBesideDropCap() + 1).bounds.height > pageHeight
    if self.firstPageEmpty then
      pageHeight = height
    end
    local pageHeightOffset = 0
    local startLineIndex = 0
    for i = 1, #self.lines - 1 do
      local line = self.lines[i + 1]
      local bottom = line.bounds:bottom() - pageHeightOffset - line.origin.y
      if bottom > pageHeight and i > self:lastLineBesideDropCap() then
        self.pages[#self.pages + 1] = self:copyLines(startLineIndex, i)
        startLineIndex = i
        pageHeightOffset = line.bounds.y - line.origin.y
        line.bounds.y = line.origin.y
        pageHeight = height
      else
        line.bounds.y = line.bounds.y - pageHeightOffset
      end
    end
    self.pages[#self.pages + 1] = self:copyLines(startLineIndex, #self.lines)
  end,
  getSvgProps = function(self, ctxt, zoom)
    local width
    if type(zoom) == "number" then
      width = zoom * self.bounds.width
    elseif zoom then
      width = nil
    else
      width = self.bounds.width
    end
    local height
    if zoom then
      height = nil
    else
      height = self.bounds.height
    end
    return A("xmlns", QuickSvg.ns, "xmlns:xlink", QuickSvg.xlink, "version", "1.1", "class", ctxt:getSvgClass() .. ((function()
      if ctxt.editable then
        return " EditableChantScore"
      else
        return ""
      end
    end)()), "width", width, "height", height, "viewBox", table.concat({
      js.numstr(0),
      js.numstr(0),
      js.numstr(self.bounds.width),
      js.numstr(self.bounds.height)
    }, " "))
  end,
  createDefsFragment = function(self, ctxt)
    local fragment = { }
    local _list_0 = ctxt.defOrder
    for _index_0 = 1, #_list_0 do
      local def = _list_0[_index_0]
      fragment[#fragment + 1] = ctxt.defs[def]
    end
    fragment[#fragment + 1] = ctxt:createStyle()
    return QuickSvg.createFragment("defs", A(), table.concat(fragment))
  end,
  lineSvgProps = function(self, ctxt, height)
    return A("xmlns", QuickSvg.ns, "version", "1.1", "class", ctxt:getSvgClass(), "width", self.bounds.width, "height", height, "viewBox", table.concat({
      js.numstr(0),
      js.numstr(0),
      js.numstr(self.bounds.width),
      js.numstr(height)
    }, " "))
  end,
  createSvg = function(self, ctxt)
    local fragment = {
      self:createDefsFragment(ctxt)
    }
    if self.titles then
      fragment[#fragment + 1] = self.titles:createSvgFragment(ctxt)
    end
    local settings = need("exsurge.linebreaking").layoutSettings(self, ctxt)
    for i = 1, #self.lines do
      fragment[#fragment + 1] = self.lines[i]:createSvgFragment(ctxt, 0, self:lineSvgKey(self.lines[i], settings))
    end
    local inner = QuickSvg.createFragment("g", A(), table.concat(fragment))
    return QuickSvg.createFragment("svg", self:getSvgProps(ctxt), inner)
  end,
  lineSvgKey = function(self, line, settings)
    if line.insertionCursor then
      return nil
    end
    local score = line.score
    local notations = score.notations
    local endp = line.notationsStartIndex + line.numNotationsOnLine
    local selected
    selected = function(element)
      if element.selected or (element.model and element.model.selected) then
        return 1
      else
        return 0
      end
    end
    local describe
    describe = function(notation)
      local description = js.jsstring(notation.layoutId) .. ":" .. ((function()
        if notation.mapping then
          return js.jsstring(notation.mapping.sourceIndex)
        else
          return ""
        end
      end)()) .. ":"
      if not (notation.notes) then
        return description .. js.jsstring(selected(notation))
      end
      local _list_0 = notation.notes
      for _index_0 = 1, #_list_0 do
        local note = _list_0[_index_0]
        description = description .. js.jsstring(selected(note))
      end
      return description
    end
    local key = settings .. "|" .. describe(line.startingClef)
    for i = line.notationsStartIndex, endp - 1 do
      key = key .. "," .. describe(notations[i + 1])
    end
    if line.custos then
      key = key .. "|" .. describe(line.custos)
    end
    if line.isFirstLine then
      local placed = { }
      local _list_0 = {
        score.dropCap,
        score.annotation
      }
      for _index_0 = 1, #_list_0 do
        local element = _list_0[_index_0]
        if element then
          placed[#placed + 1] = (js.numstr(element.bounds.x) .. "," .. js.numstr(element.bounds.y))
        else
          placed[#placed + 1] = "nil"
        end
      end
      key = key .. "|" .. score:dropCapAndAnnotationSizes() .. "|" .. table.concat(placed, ",")
    end
    return key
  end,
  dropCapTransformBesideLine = function(self, i, top)
    local first = self.lines[1]
    if self.dropCap and i > 0 and i <= self:lastLineBesideDropCap() then
      return "translate(" .. js.numstr(first.bounds.x) .. "," .. js.numstr(first.bounds.y - top) .. ")"
    else
      return nil
    end
  end,
  createSvgForEachLine = function(self, ctxt)
    local fragment = { }
    local fragmentDefs = self:createDefsFragment(ctxt)
    local top = 0
    for i = 1, #self.lines do
      local lineFragment = fragmentDefs .. self.lines[i]:createSvgFragment(ctxt, top)
      local dropCapTransform = self:dropCapTransformBesideLine(i - 1, top)
      if dropCapTransform then
        lineFragment = lineFragment .. QuickSvg.createFragment("g", A("transform", dropCapTransform), self.dropCap:createSvgFragment(ctxt))
      end
      local height = self.lines[i].bounds.height + ctxt.staffInterval * 1.5
      lineFragment = QuickSvg.createFragment("g", A(), lineFragment)
      local props = self:lineSvgProps(ctxt, height)
      put(props, "xmlns:xlink", QuickSvg.xlink)
      lineFragment = QuickSvg.createFragment("svg", props, lineFragment)
      fragment[#fragment + 1] = lineFragment
      top = top + height
    end
    return table.concat(fragment)
  end,
  serializeToJson = function(self)
    local data = {
      type = "score",
      ["auto-coloring"] = true,
      annotation = (function()
        if self.annotation then
          return ""
        else
          return ""
        end
      end)()
    }
    return data
  end,
  unserializeFromJson = function(self, data, ctxt)
    return error("Gabc non porté")
  end
})
local ChantDocument = oop.extend(nil, {
  init = function(self)
    self.layout = {
      units = "mm",
      ["default-font"] = {
        ["font-family"] = "Crimson",
        ["font-size"] = 14
      },
      page = {
        width = 8.5,
        height = 11,
        ["margin-left"] = 0,
        ["margin-top"] = 0,
        ["margin-right"] = 0,
        ["margin-bottom"] = 0
      }
    }
    self.scores = { }
  end,
  copyLayout = function(self, to_, from_)
    to_.layout = {
      units = from_.layout.units,
      ["default-font"] = {
        ["font-family"] = from_.layout["default-font"]["font-family"],
        ["font-size"] = from_.layout["default-font"]["font-size"]
      },
      page = {
        width = from_.layout.page.width,
        height = from_.layout.page.height,
        ["margin-left"] = from_.layout.page["margin-left"],
        ["margin-top"] = from_.layout.page["margin-top"],
        ["margin-right"] = from_.layout.page["margin-right"],
        ["margin-bottom"] = from_.layout.page["margin-bottom"]
      }
    }
  end,
  serializeToJson = function(self)
    local data = {
      layout = self.layout,
      scores = { }
    }
    local _list_0 = self.scores
    for _index_0 = 1, #_list_0 do
      local score = _list_0[_index_0]
      data.scores[#data.scores + 1] = score:serializeToJson()
    end
    return data
  end,
  unserializeFromJson = function(self, data)
    self:copyLayout(self, data)
    self.scores = { }
    local _list_0 = data.scores
    for _index_0 = 1, #_list_0 do
      local item = _list_0[_index_0]
      local score = ChantScore.new()
      score:unserializeFromJson(item)
      self.scores[#self.scores + 1] = score
    end
  end
})
D.NoteShape = NoteShape
D.LiquescentType = LiquescentType
D.NoteShapeModifiers = NoteShapeModifiers
return {
  LiquescentType = LiquescentType,
  NoteShape = NoteShape,
  NoteShapeModifiers = NoteShapeModifiers,
  Note = Note,
  Clef = Clef,
  DiatonicClef = DiatonicClef,
  DoClef = DoClef,
  FaClef = FaClef,
  TrebleClef = TrebleClef,
  ChiRhoClef = ChiRhoClef,
  TextOnly = TextOnly,
  ChantLineBreak = ChantLineBreak,
  ChantMapping = ChantMapping,
  ChantScore = ChantScore,
  ChantDocument = ChantDocument,
  clefType = clefType,
  dropCapLineCount = dropCapLineCount,
  dropCapPlacement = dropCapPlacement
}
