local js = require("exsurge.js")
local oop = require("exsurge.oop")
local bit = require("bit")
local CT = require("exsurge.chantconst")
local LiquescentType, NoteShape, NoteShapeModifiers
LiquescentType, NoteShape, NoteShapeModifiers = CT.LiquescentType, CT.NoteShape, CT.NoteShapeModifiers
local D = require("exsurge.drawing")
D.NoteShape = NoteShape
D.LiquescentType = LiquescentType
D.NoteShapeModifiers = NoteShapeModifiers
local ChantNotationElement, GlyphCode, InclinatumGlyphTurn, LineaVisualizer, MarkingPositionHint, NeumeBeamVisualizer, NeumeLineVisualizer, porrectusGlyphCode, VirgaLineVisualizer
ChantNotationElement, GlyphCode, InclinatumGlyphTurn, LineaVisualizer, MarkingPositionHint, NeumeBeamVisualizer, NeumeLineVisualizer, porrectusGlyphCode, VirgaLineVisualizer = D.ChantNotationElement, D.GlyphCode, D.InclinatumGlyphTurn, D.LineaVisualizer, D.MarkingPositionHint, D.NeumeBeamVisualizer, D.NeumeLineVisualizer, D.porrectusGlyphCode, D.VirgaLineVisualizer
local Glyphs = require("exsurge.glyphs")
local M = require("exsurge.markings")
local NoteBracket, ledgerLinePosition
NoteBracket, ledgerLinePosition = M.NoteBracket, M.ledgerLinePosition
local hasDrawnLedgerLine
hasDrawnLedgerLine = require("exsurge.ledgerlines").hasDrawnLedgerLine
local band = bit.band
local porrectusGlyph
porrectusGlyph = function(start_, end_)
  return porrectusGlyphCode(start_.staffPosition - end_.staffPosition, band(bit.bor(start_.shapeModifiers, end_.shapeModifiers), NoteShapeModifiers.Cavum) ~= 0)
end
local auctusHead
auctusHead = function(note, glyph)
  if band(note.liquescent, LiquescentType.Ascending) ~= 0 then
    return GlyphCode.PunctumQuadratumAscLiquescent
  end
  if band(note.liquescent, LiquescentType.Descending) ~= 0 then
    return GlyphCode.PunctumQuadratumDesLiquescent
  end
  return glyph
end
local inclinatumGlyph
inclinatumGlyph = function(ctxt, note)
  if band(note.liquescent, bit.bor(LiquescentType.Ascending, LiquescentType.Descending)) ~= 0 then
    return GlyphCode.PunctumInclinatumAuctus
  end
  local leaning
  if ctxt.inclinatumLeaning then
    leaning = (note.leaning or note.automaticLeaning)
  else
    leaning = nil
  end
  local _exp_0 = leaning
  if "ascending" == _exp_0 then
    return GlyphCode.PunctumInclinatumAscendens
  elseif "descending" == _exp_0 then
    return GlyphCode.PunctumInclinatumDescendens
  else
    return GlyphCode.PunctumInclinatum
  end
end
local inclinatumStepAngle = math.atan(2 / 3)
local inclinatumLean = (6 * math.pi) / 180
local inclinatumTurn
inclinatumTurn = function(note)
  return InclinatumGlyphTurn[note.glyphVisualizer.glyphCode] or 0
end
local inclinatumTopOffset
inclinatumTopOffset = function(ctxt, note)
  return inclinatumTurn(note) * math.sin(inclinatumLean) * Glyphs.PunctumInclinatum.origin.y * ctxt.glyphScaling
end
local porrectusThirdGlyph
porrectusThirdGlyph = function(second, third)
  if band(third.liquescent, LiquescentType.Small) ~= 0 then
    return GlyphCode.TerminatingAscLiquescent
  elseif band(third.liquescent, LiquescentType.Descending) ~= 0 then
    return GlyphCode.PunctumQuadratumDesLiquescent
  else
    if third.staffPosition - second.staffPosition > 1 then
      return GlyphCode.PodatusUpper
    else
      return GlyphCode.PodatusUpperShort
    end
  end
end
local flexusEndGlyph
flexusEndGlyph = function(last)
  if band(last.liquescent, LiquescentType.Small) ~= 0 then
    return GlyphCode.TerminatingDesLiquescent
  end
  if band(last.liquescent, LiquescentType.Ascending) ~= 0 then
    return GlyphCode.PunctumQuadratumAscLiquescent
  end
  if band(last.liquescent, LiquescentType.Descending) ~= 0 then
    return GlyphCode.PunctumQuadratumDesLiquescent
  end
  return GlyphCode.PunctumQuadratum
end
local beforeFlexusEndGlyph
beforeFlexusEndGlyph = function(last)
  if band(last.liquescent, LiquescentType.Small) ~= 0 then
    return GlyphCode.PunctumQuadratumDesLiquescent
  else
    return GlyphCode.PunctumQuadratum
  end
end
local firstNoteGlyph
firstNoteGlyph = function(first)
  if first.liquescent == LiquescentType.InitioDebilis then
    return GlyphCode.TerminatingDesLiquescent
  end
  if first.shape == NoteShape.Quilisma then
    return GlyphCode.Quilisma
  end
  return GlyphCode.PunctumQuadratum
end
local hasStrokeHint
hasStrokeHint = function(upper, lower)
  return upper.shape == NoteShape.Default and lower.liquescent == LiquescentType.None and js.truthy(lower.shapeHint) and js.arr_includes(js.split16(lower.shapeHint, ","), "stroke")
end
local punctumGlyphCode
punctumGlyphCode = function(note)
  if note.liquescent ~= LiquescentType.None then
    if note.shape == NoteShape.Inclinatum then
      return GlyphCode.PunctumInclinatumLiquescent
    elseif note.shape == NoteShape.Oriscus then
      return GlyphCode.OriscusLiquescent
    elseif band(note.liquescent, LiquescentType.Ascending) ~= 0 then
      return GlyphCode.PunctumQuadratumAscLiquescent
    elseif band(note.liquescent, LiquescentType.Descending) ~= 0 then
      return GlyphCode.PunctumQuadratumDesLiquescent
    else
      return GlyphCode.PunctumQuadratumLiquescent
    end
  else
    if note.shape == NoteShape.Inclinatum then
      return GlyphCode.PunctumInclinatum
    elseif note.shape == NoteShape.Quilisma then
      return GlyphCode.Quilisma
    else
      return GlyphCode.PunctumQuadratum
    end
  end
end
local orisGetGlyphCode
orisGetGlyphCode = function(note, pointsToHigherNote)
  if band(note.shapeModifiers, NoteShapeModifiers.Ascending) ~= 0 then
    return GlyphCode.OriscusAsc
  elseif band(note.shapeModifiers, NoteShapeModifiers.Descending) ~= 0 then
    return GlyphCode.OriscusDes
  elseif pointsToHigherNote then
    return GlyphCode.OriscusAsc
  else
    return GlyphCode.OriscusDes
  end
end
local orisGetLastNoteGlyphCode
orisGetLastNoteGlyphCode = function(ctxt, note)
  local staffPosition = ctxt.activeClef:pitchToStaffPosition(note.pitch)
  local i = ctxt.currNotationIndex + 1
  while i < #ctxt.notations do
    local notation = ctxt.notations[i + 1]
    if notation.isNeume and not notation.hasNoWidth then
      local _list_0 = notation.notes
      for _index_0 = 1, #_list_0 do
        local nextNote = _list_0[_index_0]
        local nextStaffPosition = ctxt.activeClef:pitchToStaffPosition(nextNote.pitch)
        if nextStaffPosition ~= staffPosition then
          return orisGetGlyphCode(note, nextStaffPosition > staffPosition)
        end
      end
    end
    i = i + 1
  end
  return orisGetGlyphCode(note, false)
end
local orisPointsToNextNeume
orisPointsToNextNeume = function(note)
  return not (band(note.shapeModifiers, NoteShapeModifiers.Ascending) ~= 0 or band(note.shapeModifiers, NoteShapeModifiers.Descending) ~= 0)
end
local gabcStaffPosition
gabcStaffPosition = function(note)
  return note.staffPosition - (note.staffPositionOffset or 0)
end
local hasEpisemaAbove
hasEpisemaAbove = function(note)
  local _list_0 = note.episemata
  for _index_0 = 1, #_list_0 do
    local episema = _list_0[_index_0]
    if episema.positionHint == MarkingPositionHint.Above then
      return true
    end
  end
  return false
end
local fusedShift
fusedShift = function(glyphs, index, fusedToNext)
  if fusedToNext == nil then
    fusedToNext = false
  end
  local glyph = glyphs[index + 1]
  local previous = glyphs[index]
  if not (glyph and previous and glyph.fused) then
    return 0
  end
  local first = glyph.notes[1]
  local last = previous.notes[#previous.notes]
  local nextIsFused
  if index + 1 < #glyphs then
    nextIsFused = glyphs[index + 2].fused
  else
    nextIsFused = fusedToNext
  end
  if band(last.liquescent, bit.bnot(LiquescentType.InitioDebilis)) ~= 0 then
    return 0
  end
  local kind = glyph.kind
  if kind == "pes" or kind == "porrectus" then
    if nextIsFused then
      return 0
    end
  elseif kind == "virgaReversa" then
    return 0
  end
  if first.shape == NoteShape.Quilisma or first.quilismaQuadratum then
    return 0
  end
  local pkind = previous.kind
  if not (pkind == "punctum" or pkind == "flexus" or pkind == "virgaReversa") then
    return 0
  end
  local shift = gabcStaffPosition(first) - gabcStaffPosition(last)
  if math.abs(shift) > 5 then
    return 0
  end
  if shift > 0 and pkind == "virgaReversa" then
    return 0
  end
  if shift < 0 then
    if kind == "pes" then
      if band(glyph.notes[2].liquescent, LiquescentType.Small) ~= 0 or first.shape == NoteShape.Oriscus then
        return shift
      end
      return 0
    end
    if (nextIsFused and kind == "flexus") or kind == "porrectus" or (pkind == "punctum" and previous.notes[1].liquescent == LiquescentType.InitioDebilis) then
      return 0
    end
  end
  return shift
end
local joinsPrevious
joinsPrevious = function(glyphs, index, fusedToNext)
  local shift = fusedShift(glyphs, index, fusedToNext)
  if shift > 0 then
    return true
  end
  if shift == 0 then
    return false
  end
  local previous = glyphs[index]
  return previous.kind ~= "flexus" and previous.notes[1].shape ~= NoteShape.Quilisma and not previous.notes[1].quilismaQuadratum
end
local apostrophaGlyphCode
apostrophaGlyphCode = function(note)
  if note.shape == NoteShape.Stropha then
    if band(note.liquescent, bit.bor(LiquescentType.Ascending, LiquescentType.Descending)) ~= 0 then
      return GlyphCode.StrophaLiquescent
    end
    return GlyphCode.Stropha
  end
  return auctusHead(note, GlyphCode.PunctumQuadratum)
end
local NeumeBuilder = oop.extend(nil, {
  init = function(self, ctxt, neume, startingX)
    if startingX == nil then
      startingX = 0
    end
    self.ctxt = ctxt
    self.neume = neume
    self.x = startingX
    self.lastNote = nil
    self.lineIsHanging = false
    self.minX = 0
  end,
  lineFrom = function(self, note)
    local previousNotation = self.ctxt.notations[self.ctxt.currNotationIndex]
    if self.x == 0 and previousNotation and previousNotation.notes and previousNotation.trailingSpace == 0 and not self.neume.notes[1].fused then
      self.lastNote = previousNotation.notes[#previousNotation.notes]
      self.minX = -self.ctxt.neumeLineWeight
    else
      self.lastNote = note
      self.lineIsHanging = true
    end
    return self
  end,
  needsLineTo = function(self, note, withStem)
    return self.lastNote ~= nil and (self.ctxt.glyphMultiplier < 1 or self.lineIsHanging or (withStem and band(note.shapeModifiers, NoteShapeModifiers.Stemmed) ~= 0) or (self.lastNote.glyphVisualizer and self.lastNote.glyphVisualizer.align == "right") or math.abs(self.lastNote.staffPosition - note.staffPosition) > 1)
  end,
  addLineTo = function(self, note)
    local line = NeumeLineVisualizer.new(self.ctxt, self.lastNote, note, self.lineIsHanging)
    line.bounds.x = math.max(self.minX, self.x - line.bounds.width)
    self.neume:addVisualizer(line)
    return line
  end,
  withSalicusStart = function(self, first, second)
    self:noteAt(first, GlyphCode.PunctumQuadratum)
    if band(second.shapeModifiers, NoteShapeModifiers.Stemmed) == 0 then
      self:advanceBy(self.ctxt.intraNeumeSpacing)
    end
    return self:noteAt(second, orisGetGlyphCode(second, true))
  end,
  noteAt = function(self, note, glyph, withLineTo, withStem)
    if withLineTo == nil then
      withLineTo = true
    end
    if withStem == nil then
      withStem = true
    end
    if not (note) then
      error("NeumeBuilder.noteAt: note must be a valid note")
    end
    if not (glyph) then
      error("NeumeBuilder.noteAt: glyph must be a valid glyph code")
    end
    note:setGlyph(self.ctxt, glyph)
    local noteAlignsRight = note.glyphVisualizer.align == "right"
    if withLineTo and self:needsLineTo(note, withStem) then
      local line = self:addLineTo(note)
      if not (noteAlignsRight) then
        self.x = line.bounds.x
      end
    end
    local xOffset = 0
    if band(note.shapeModifiers, NoteShapeModifiers.Linea) ~= 0 then
      local linea = LineaVisualizer.new(self.ctxt, note)
      self.neume:addVisualizer(linea)
      note.origin.x = note.origin.x + linea.origin.x
      xOffset = linea.origin.x
    end
    if noteAlignsRight and self.lastNote then
      note.bounds.x = self.x - note.bounds.width
    else
      note.bounds.x = self.x + xOffset
      self.x = self.x + (note.bounds.width + xOffset)
    end
    self.neume:addVisualizer(note)
    self.lastNote = note
    self.lineIsHanging = false
    return self
  end,
  virgaAt = function(self, note, withLineTo)
    if withLineTo == nil then
      withLineTo = true
    end
    local glyph
    if band(note.shapeModifiers, NoteShapeModifiers.Reverse) ~= 0 then
      glyph = auctusHead(note, GlyphCode.PunctumQuadratum)
    else
      glyph = GlyphCode.PunctumQuadratum
    end
    self:noteAt(note, glyph)
    local line = VirgaLineVisualizer.new(self.ctxt, note)
    self.x = self.x - line.bounds.width
    if band(note.shapeModifiers, NoteShapeModifiers.Reverse) ~= 0 then
      line.bounds.x = 0
    else
      line.bounds.x = self.x
    end
    self.neume:addVisualizer(line)
    self.lastNote = note
    self.lineIsHanging = false
    return self
  end,
  oriscusAt = function(self, note, glyph, withLineTo, fusedShiftArg)
    if withLineTo == nil then
      withLineTo = true
    end
    if fusedShiftArg == nil then
      fusedShiftArg = 0
    end
    self:noteAt(note, glyph, withLineTo)
    if band(note.shapeModifiers, NoteShapeModifiers.Stemmed) ~= 0 then
      local line = VirgaLineVisualizer.new(self.ctxt, note, fusedShiftArg)
      line.bounds.x = note.bounds.x
      self.neume:addVisualizer(line)
    end
    return self
  end,
  lineaAt = function(self, note)
    note:setGlyph(self.ctxt, GlyphCode.Linea)
    local linea = LineaVisualizer.new(self.ctxt, note, true)
    linea.bounds.x = self.x
    self.neume:addVisualizer(linea)
    note.bounds.x = linea.bounds.x + linea.origin.x
    note.bounds.y = linea.bounds.y + linea.bar.y
    note.bounds.width = linea.bounds.width - linea.origin.x * 2
    note.bounds.height = linea.bar.height
    note.origin.x = linea.origin.x + note.bounds.width / 2
    note.origin.y = note.bounds.height / 2
    self.neume:addVisualizer(note)
    self.x = self.x + linea.bounds.width
    self.lastNote = note
    self.lineIsHanging = false
    return self
  end,
  advanceBy = function(self, x)
    self.lastNote = nil
    self.lineIsHanging = false
    self.x = self.x + x
    return self
  end,
  withLineEndingAt = function(self, note)
    if self.lastNote == nil then
      return self
    end
    local line = NeumeLineVisualizer.new(self.ctxt, self.lastNote, note, true)
    self.x = self.x - line.bounds.width
    line.bounds.x = self.x
    self.neume:addVisualizer(line)
    self.lastNote = note
    return self
  end,
  withPodatus = function(self, lowerNote, upperNote)
    local upperGlyph = nil
    local lowerGlyph = nil
    if lowerNote.liquescent == LiquescentType.InitioDebilis then
      if upperNote.liquescent == LiquescentType.None then
        upperGlyph = GlyphCode.PunctumQuadratum
      else
        upperGlyph = GlyphCode.PunctumQuadratumDesLiquescent
      end
      lowerGlyph = GlyphCode.TerminatingDesLiquescent
    elseif band(upperNote.liquescent, LiquescentType.Small) ~= 0 then
      lowerGlyph = GlyphCode.BeginningAscLiquescent
      upperGlyph = GlyphCode.TerminatingAscLiquescent
    elseif band(upperNote.liquescent, LiquescentType.Ascending) ~= 0 then
      lowerGlyph = GlyphCode.PunctumQuadratum
      upperGlyph = GlyphCode.PunctumQuadratumAscLiquescent
    elseif band(upperNote.liquescent, LiquescentType.Descending) ~= 0 then
      lowerGlyph = GlyphCode.PunctumQuadratum
      upperGlyph = GlyphCode.PunctumQuadratumDesLiquescent
    else
      local diff = upperNote.staffPosition - lowerNote.staffPosition + ((function()
        if self.ctxt.glyphMultiplier <= 0.85 then
          return 1
        else
          return 0
        end
      end)())
      if diff > 1 then
        lowerGlyph = GlyphCode.PodatusLower
      else
        lowerGlyph = GlyphCode.PodatusLowerShort
      end
      if diff > 1 then
        upperGlyph = GlyphCode.PodatusUpper
      else
        upperGlyph = GlyphCode.PodatusUpperShort
      end
    end
    if lowerNote.shape == NoteShape.Quilisma then
      lowerGlyph = GlyphCode.Quilisma
    end
    if lowerNote.quilismaQuadratum and band(upperNote.liquescent, LiquescentType.Small) == 0 then
      upperGlyph = auctusHead(upperNote, GlyphCode.PunctumQuadratum)
    end
    self:noteAt(lowerNote, lowerGlyph):noteAt(upperNote, upperGlyph)
    self.lastNote = nil
    return self
  end,
  withPesQuassus = function(self, lower, upper)
    self:noteAt(lower, ((function()
      if lower.shape == NoteShape.Oriscus then
        return orisGetGlyphCode(lower, true)
      else
        return GlyphCode.PunctumQuadratum
      end
    end)()), true, false)
    if upper.staffPosition - lower.staffPosition == 1 then
      self:virgaAt(upper)
    else
      local glyph
      if upper.liquescent == LiquescentType.LargeDescending then
        glyph = GlyphCode.PunctumQuadratumDesLiquescent
      else
        glyph = GlyphCode.PunctumQuadratum
      end
      self:noteAt(upper, glyph):withLineEndingAt(lower)
    end
    return self
  end,
  withClivisUpper = function(self, upper, lower, glyph)
    if glyph == nil then
      glyph = GlyphCode.PunctumQuadratum
    end
    if upper.shape == NoteShape.Oriscus then
      self:oriscusAt(upper, orisGetGlyphCode(upper, false), false)
    else
      if lower then
        self:lineFrom(lower)
        self.lineIsHanging = lower.staffPosition < upper.staffPosition
        if band(lower.liquescent, LiquescentType.Small) ~= 0 then
          glyph = GlyphCode.BeginningDesLiquescent
        end
      end
      self:noteAt(upper, glyph)
    end
    return self
  end,
  withClivisLower = function(self, lower)
    local lowerGlyph = nil
    if band(lower.liquescent, LiquescentType.Small) ~= 0 then
      lowerGlyph = GlyphCode.TerminatingDesLiquescent
    elseif lower.liquescent == LiquescentType.Ascending then
      lowerGlyph = GlyphCode.PunctumQuadratumAscLiquescent
    elseif lower.liquescent == LiquescentType.Descending then
      lowerGlyph = GlyphCode.PunctumQuadratumDesLiquescent
    else
      lowerGlyph = GlyphCode.PunctumQuadratum
    end
    return self:noteAt(lower, lowerGlyph)
  end,
  withClivis = function(self, upper, lower)
    self:withClivisUpper(upper, lower)
    self:withClivisLower(lower)
    self.lastNote = nil
    return self
  end,
  withInclinata = function(self, notes)
    local staffPosition = notes[1].staffPosition
    local prevStaffPosition = notes[1].staffPosition
    local advanceWidth = Glyphs.PunctumInclinatum.bounds.width * self.ctxt.glyphScaling
    local stemNotes = { }
    local beamCount = nil
    local lastWithBeams = -1
    for i = 1, #notes do
      local _continue_0 = false
      repeat
        local note = notes[i]
        if not (note.inclinataFlags) then
          _continue_0 = true
          break
        end
        beamCount = beamCount or note.inclinataFlags
        lastWithBeams = i - 1
        _continue_0 = true
      until true
      if not _continue_0 then
        break
      end
    end
    for i = 1, #notes do
      local note = notes[i]
      if band(note.liquescent, LiquescentType.Small) ~= 0 then
        note:setGlyph(self.ctxt, GlyphCode.PunctumInclinatumLiquescent)
      elseif band(note.liquescent, LiquescentType.Large) ~= 0 then
        note:setGlyph(self.ctxt, GlyphCode.Stropha)
      else
        note:setGlyph(self.ctxt, inclinatumGlyph(self.ctxt, note))
      end
      staffPosition = note.staffPosition
      local multiple = math.abs(prevStaffPosition - staffPosition)
      if multiple == 0 then
        multiple = 1.1
      else
        multiple = multiple * (((function()
          if multiple >= 1 then
            return 2
          else
            return 4
          end
        end)()) / 3)
      end
      if i > 1 then
        local turn = (inclinatumTurn(notes[i - 1]) or inclinatumTurn(note)) * js.jssign(staffPosition - prevStaffPosition)
        if turn ~= 0 then
          multiple = multiple * (math.tan(inclinatumStepAngle + turn * inclinatumLean) / math.tan(inclinatumStepAngle))
        end
        self.x = self.x + (advanceWidth * multiple)
      end
      note.bounds.x = self.x
      self.neume:addVisualizer(note)
      if i - 1 <= lastWithBeams then
        stemNotes[#stemNotes + 1] = note
      end
      prevStaffPosition = staffPosition
    end
    if #stemNotes > 0 then
      local firstNote = stemNotes[1]
      local lastNote = stemNotes[#stemNotes]
      local stemX
      stemX = function(note)
        return note.bounds.x + inclinatumTopOffset(self.ctxt, note)
      end
      local startCoord = {
        x = stemX(firstNote),
        staffPosition = firstNote.staffPosition + 4
      }
      local endCoord = {
        x = stemX(lastNote),
        staffPosition = lastNote.staffPosition + 4
      }
      local getStaffPositionForX
      getStaffPositionForX = function(x)
        if x == startCoord.x then
          return startCoord.staffPosition
        else
          return startCoord.staffPosition + ((x - startCoord.x) / (endCoord.x - startCoord.x)) * (endCoord.staffPosition - startCoord.staffPosition)
        end
      end
      for _index_0 = 1, #stemNotes do
        local note = stemNotes[_index_0]
        local stem = NeumeLineVisualizer.new(self.ctxt, note, getStaffPositionForX(stemX(note)))
        stem.bounds.x = stemX(note) + (note.bounds.width / 2) - (stem.bounds.width / 2)
        self.neume:addVisualizer(stem)
      end
      while beamCount > 0 do
        beamCount = beamCount - 1
        local beams = NeumeBeamVisualizer.new(self.ctxt, startCoord.x + firstNote.bounds.width / 2, endCoord.x + lastNote.bounds.width / 2, startCoord.staffPosition, endCoord.staffPosition, beamCount)
        self.neume:addVisualizer(beams)
      end
    end
    return self
  end,
  withPorrectusSwash = function(self, start_, end_)
    if self:needsLineTo(start_, false) then
      self.x = self:addLineTo(start_).bounds.x
    end
    start_:setGlyph(self.ctxt, porrectusGlyph(start_, end_))
    start_.bounds.x = self.x
    end_:setGlyph(self.ctxt, GlyphCode.None)
    self.x = start_.bounds:right()
    end_.bounds.x = self.x - end_.bounds.width
    self.neume:addVisualizer(start_)
    self.neume:addVisualizer(end_)
    self.lastNote = end_
    self.lineIsHanging = false
    return self
  end
})
local Neume = oop.extend(ChantNotationElement, {
  className = "Neume",
  init = function(self, notes)
    if notes == nil then
      notes = { }
    end
    ChantNotationElement.init(self)
    self.isNeume = true
    self.notes = notes
    for _index_0 = 1, #notes do
      local note = notes[_index_0]
      note.neume = self
    end
  end,
  addNote = function(self, note)
    note.neume = self
    self.notes[#self.notes + 1] = note
  end,
  performLayout = function(self, ctxt)
    return ChantNotationElement.performLayout(self, ctxt)
  end,
  finishLayout = function(self, ctxt)
    local bracketWidth = self:layoutLeftBracket(ctxt)
    local rightBracketX = self.bounds:right()
    self.ledgerLines = self:drawnLedgerLines(ctxt)
    self:positionMarkings()
    local _list_0 = self.notes
    for _index_0 = 1, #_list_0 do
      local note = _list_0[_index_0]
      local _list_1 = note.episemata
      for _index_1 = 1, #_list_1 do
        local mark = _list_1[_index_1]
        mark:performLayout(ctxt)
        self:addVisualizer(mark)
      end
      local _list_2 = note.morae
      for _index_1 = 1, #_list_2 do
        local mark = _list_2[_index_1]
        mark:performLayout(ctxt)
        self:addVisualizer(mark)
        rightBracketX = math.max(rightBracketX, mark.bounds:right())
      end
      if note.ictus then
        note.ictus:performLayout(ctxt)
        self:addVisualizer(note.ictus)
      end
      if note.accent then
        note.accent:performLayout(ctxt)
        self:addVisualizer(note.accent)
      end
      if note.choralSign then
        note.choralSign:performLayout(ctxt)
        self:addVisualizer(note.choralSign)
      end
      if note.choralNabc then
        note.choralNabc:performLayout(ctxt)
        if note.choralNabc.neumes then
          self:addVisualizer(note.choralNabc)
        end
      end
    end
    self:layoutRightBracket(ctxt, rightBracketX)
    self.origin.x = self.notes[1].origin.x + bracketWidth
    self.origin.y = self.notes[1].origin.y
    return ChantNotationElement.finishLayout(self, ctxt)
  end,
  layoutLeftBracket = function(self, ctxt)
    local ranges = self.notes[1].bracketRanges
    if not (ranges and ranges.start) then
      return 0
    end
    local bracket = NoteBracket.new(ctxt, false, ranges.start.low, ranges.start.high)
    local width = bracket.bounds.width
    local _list_0 = self.visualizers
    for _index_0 = 1, #_list_0 do
      local vis = _list_0[_index_0]
      vis.bounds.x = vis.bounds.x + width
    end
    self.bounds.x = self.bounds.x + width
    self:addVisualizer(bracket)
    return width
  end,
  layoutRightBracket = function(self, ctxt, x)
    local ranges = self.notes[#self.notes].bracketRanges
    if not (ranges and ranges["end"]) then
      return 
    end
    local bracket = NoteBracket.new(ctxt, true, ranges["end"].low, ranges["end"].high)
    bracket.bounds.x = x
    return self:addVisualizer(bracket)
  end,
  drawnLedgerLines = function(self, ctxt)
    local result = { }
    local notes = self.notes or { }
    local isStroke
    isStroke = function(note)
      return js.truthy(note) and js.truthy(note.glyphVisualizer) and js.truthy(note.glyphVisualizer.porrectusNoteDiff)
    end
    local isInsideStaff
    isInsideStaff = function(note)
      return note.staffPosition > ledgerLinePosition(ctxt, false) and note.staffPosition < ledgerLinePosition(ctxt, true)
    end
    for i = 1, #notes do
      local note = notes[i]
      local _list_0 = {
        true,
        false
      }
      for _index_0 = 1, #_list_0 do
        local _continue_0 = false
        repeat
          local isAbove = _list_0[_index_0]
          if not (hasDrawnLedgerLine(note, isAbove)) then
            _continue_0 = true
            break
          end
          local staffPosition = ledgerLinePosition(ctxt, isAbove)
          local line = {
            element = note,
            endElem = note,
            staffPosition = staffPosition
          }
          local punctumWidth = ctxt.glyphPunctumWidth * ctxt.glyphScaling
          if isStroke(note) and self:isClivisStroke(i - 1) then
            line.x1 = note.bounds.x
            line.x2 = note.bounds.x + punctumWidth
          elseif isStroke(notes[i - 1]) and self:isClivisStroke(i - 2) then
            line.x2 = notes[i - 1].bounds:right()
            line.x1 = line.x2 - punctumWidth
          elseif isStroke(notes[i - 1]) then
            local upper = notes[i - 1]
            if not isInsideStaff(upper) or hasDrawnLedgerLine(upper, isAbove) then
              _continue_0 = true
              break
            end
            line.element = upper
            line.endElem = upper
          elseif isStroke(notes[i - 2]) and not self:isClivisStroke(i - 3) then
            if not isAbove or notes[i - 1].staffPosition >= staffPosition then
              _continue_0 = true
              break
            end
          end
          result[#result + 1] = line
          _continue_0 = true
        until true
        if not _continue_0 then
          break
        end
      end
    end
    return result
  end,
  isClivisStroke = function(self, index)
    return index == #self.notes - 2
  end,
  resetDependencies = function(self)
    return nil
  end,
  build = function(self, ctxt)
    return NeumeBuilder.new(ctxt, self)
  end,
  positionEpisemata = function(self, note, position)
    local _list_0 = note.episemata
    for _index_0 = 1, #_list_0 do
      local episema = _list_0[_index_0]
      if episema.positionHint == MarkingPositionHint.Default then
        episema.positionHint = position
      end
    end
    if note.choralSign then
      note.choralSign.positionHint = position
    end
    if note.choralNabc then
      note.choralNabc.positionHint = position
    end
    return #note.episemata
  end,
  positionEpisemataAbove = function(self, note)
    return self:positionEpisemata(note, MarkingPositionHint.Above)
  end,
  positionEpisemataBelow = function(self, note)
    return self:positionEpisemata(note, MarkingPositionHint.Below)
  end,
  positionPodatusEpisemata = function(self, bottomNote, topNote)
    self:positionEpisemataBelow(bottomNote)
    self:positionEpisemataAbove(topNote)
    if topNote.ictus then
      topNote.ictus.positionHint = MarkingPositionHint.Above
    end
  end,
  positionInclinataMorae = function(self, notes)
    local sliced = { }
    if #notes >= 2 then
      sliced = {
        notes[#notes - 1],
        notes[#notes]
      }
    elseif #notes == 1 then
      sliced = {
        notes[1]
      }
    end
    notes = sliced
    if #notes < 2 or notes[2].staffPosition > notes[1].staffPosition then
      return 
    end
    local bottomNote = notes[2]
    local topNote = notes[1]
    if math.abs(js.jsmod(bottomNote.staffPosition, 2)) == 1 and topNote.staffPosition - bottomNote.staffPosition == 1 and #bottomNote.morae > 0 then
      local mark = bottomNote.morae[#bottomNote.morae]
      if mark and mark.positionHint == MarkingPositionHint.Default then
        mark.positionHint = MarkingPositionHint.Below
      end
    end
  end,
  positionPodatusMorae = function(self, bottomNote, topNote)
    local mark = nil
    if math.abs(js.jsmod(bottomNote.staffPosition, 2)) == 1 then
      if #bottomNote.morae == 1 then
        mark = bottomNote.morae[1]
      elseif #topNote.morae > 1 then
        mark = topNote.morae[1]
      end
      if mark and mark.positionHint == MarkingPositionHint.Default then
        mark.positionHint = MarkingPositionHint.Below
      end
    end
    if #bottomNote.morae > 0 and #topNote.morae == 0 then
      bottomNote.morae[1].ignoreBounds = true
    end
  end,
  positionPodatusMarkings = function(self, bottomNote, topNote)
    self:positionPodatusEpisemata(bottomNote, topNote)
    return self:positionPodatusMorae(bottomNote, topNote)
  end,
  positionTorculusMarkings = function(self, firstNote, secondNote, thirdNote)
    local hasTopEpisema = self:positionClivisMarkings(secondNote, thirdNote)
    local n = self:positionEpisemata(firstNote, ((function()
      if js.truthy(hasTopEpisema) then
        return MarkingPositionHint.Above
      else
        return MarkingPositionHint.Below
      end
    end)()))
    if js.truthy(n) then
      hasTopEpisema = hasTopEpisema
    else
      hasTopEpisema = n
    end
    return hasTopEpisema
  end,
  positionClivisMorae = function(self, firstNote, secondNote)
    local morae = { }
    local _list_0 = firstNote.morae
    for _index_0 = 1, #_list_0 do
      local m = _list_0[_index_0]
      morae[#morae + 1] = m
    end
    local _list_1 = secondNote.morae
    for _index_0 = 1, #_list_1 do
      local m = _list_1[_index_0]
      morae[#morae + 1] = m
    end
    if #secondNote.morae > 0 and firstNote.staffPosition - secondNote.staffPosition == 1 and math.abs(js.jsmod(secondNote.staffPosition, 2)) == 1 then
      morae[#morae].positionHint = MarkingPositionHint.Below
    end
  end,
  positionClivisEpisemata = function(self, firstNote, secondNote)
    local hasTopEpisema = self:positionEpisemataAbove(firstNote)
    self:positionEpisemata(secondNote, ((function()
      if js.truthy(hasTopEpisema) then
        return MarkingPositionHint.Above
      else
        return MarkingPositionHint.Below
      end
    end)()))
    return hasTopEpisema
  end,
  positionClivisMarkings = function(self, firstNote, secondNote)
    self:positionClivisMorae(firstNote, secondNote)
    return self:positionClivisEpisemata(firstNote, secondNote)
  end,
  positionPorrectusMarkings = function(self, firstNote, secondNote, thirdNote)
    self:positionClivisEpisemata(firstNote, secondNote)
    return self:positionPodatusMarkings(secondNote, thirdNote)
  end,
  positionPorrectusFlexusMarkings = function(self, first, second, third, fourth)
    local hasTopEpisema = self:positionEpisemataAbove(first)
    local r = self:positionClivisMarkings(third, fourth)
    if js.truthy(r) then
      hasTopEpisema = r
    else
      hasTopEpisema = hasTopEpisema
    end
    return self:positionEpisemata(second, ((function()
      if js.truthy(hasTopEpisema) then
        return MarkingPositionHint.Above
      else
        return MarkingPositionHint.Below
      end
    end)()))
  end,
  positionMarkings = function(self)
    return nil
  end
})
local Apostropha = oop.extend(Neume, {
  className = "Apostropha",
  positionMarkings = function(self)
    local positionHint = MarkingPositionHint.Above
    local _list_0 = self.notes[1].episemata
    for _index_0 = 1, #_list_0 do
      local episema = _list_0[_index_0]
      if episema.positionHint == MarkingPositionHint.Default then
        episema.positionHint = positionHint
      else
        positionHint = episema.positionHint
      end
      if positionHint == MarkingPositionHint.Above then
        positionHint = MarkingPositionHint.Below
      else
        positionHint = MarkingPositionHint.Above
      end
    end
  end,
  performLayout = function(self, ctxt)
    Neume.performLayout(self, ctxt)
    self:build(ctxt):noteAt(self.notes[1], apostrophaGlyphCode(self.notes[1]))
    return self:finishLayout(ctxt)
  end
})
Apostropha.getNoteGlyphCode = apostrophaGlyphCode
local Bivirga = oop.extend(Neume, {
  className = "Bivirga",
  positionMarkings = function(self)
    self:positionEpisemataAbove(self.notes[1])
    return self:positionEpisemataAbove(self.notes[2])
  end,
  performLayout = function(self, ctxt)
    Neume.performLayout(self, ctxt)
    self:build(ctxt):virgaAt(self.notes[1]):advanceBy(ctxt.intraNeumeSpacing):virgaAt(self.notes[2])
    return self:finishLayout(ctxt)
  end
})
local Trivirga = oop.extend(Neume, {
  className = "Trivirga",
  positionMarkings = function(self)
    self:positionEpisemataAbove(self.notes[1])
    self:positionEpisemataAbove(self.notes[2])
    return self:positionEpisemataAbove(self.notes[3])
  end,
  performLayout = function(self, ctxt)
    Neume.performLayout(self, ctxt)
    self:build(ctxt):virgaAt(self.notes[1]):advanceBy(ctxt.intraNeumeSpacing):virgaAt(self.notes[2]):advanceBy(ctxt.intraNeumeSpacing):virgaAt(self.notes[3])
    return self:finishLayout(ctxt)
  end
})
local Climacus = oop.extend(Neume, {
  className = "Climacus",
  positionMarkings = function(self)
    local _list_0 = self.notes
    for _index_0 = 1, #_list_0 do
      local note = _list_0[_index_0]
      self:positionEpisemataAbove(note)
    end
    return self:positionInclinataMorae(self.notes)
  end,
  performLayout = function(self, ctxt)
    Neume.performLayout(self, ctxt)
    local rest = { }
    for i = 2, #self.notes do
      rest[#rest + 1] = self.notes[i]
    end
    self:build(ctxt):virgaAt(self.notes[1]):advanceBy(ctxt.intraNeumeSpacing):withInclinata(rest)
    return self:finishLayout(ctxt)
  end
})
local Clivis = oop.extend(Neume, {
  className = "Clivis",
  positionMarkings = function(self)
    return self:positionClivisMarkings(self.notes[1], self.notes[2])
  end,
  performLayout = function(self, ctxt)
    Neume.performLayout(self, ctxt)
    local upper = self.notes[1]
    local lower = self.notes[2]
    if hasStrokeHint(upper, lower) then
      self:build(ctxt):lineFrom(lower):withPorrectusSwash(upper, lower)
    else
      self:build(ctxt):withClivis(upper, lower)
    end
    return self:finishLayout(ctxt)
  end
})
local Ancus = oop.extend(Neume, {
  className = "Ancus",
  positionMarkings = function(self)
    self:positionClivisMarkings(self.notes[1], self.notes[3])
    return self:positionClivisMarkings(self.notes[2], self.notes[3])
  end,
  performLayout = function(self, ctxt)
    Neume.performLayout(self, ctxt)
    local upper = self.notes[1]
    local middle = self.notes[2]
    local lower = self.notes[3]
    local builder = self:build(ctxt)
    builder:withClivisUpper(upper, middle)
    local middleGlyph = GlyphCode.PunctumQuadratum
    if band(lower.liquescent, LiquescentType.Small) ~= 0 then
      middleGlyph = GlyphCode.BeginningDesLiquescent
    end
    if upper.staffPosition - middle.staffPosition > 1 then
      builder:withClivisUpper(middle, upper, middleGlyph)
    else
      builder:withClivisUpper(middle, nil, middleGlyph)
    end
    builder:withClivisLower(lower)
    builder.lastNote = nil
    return self:finishLayout(ctxt)
  end
})
local Distropha = oop.extend(Neume, {
  className = "Distropha",
  positionMarkings = function(self)
    self:positionEpisemataAbove(self.notes[1])
    return self:positionEpisemataAbove(self.notes[2])
  end,
  performLayout = function(self, ctxt)
    Neume.performLayout(self, ctxt)
    local glyphCodes = { }
    local _list_0 = self.notes
    for _index_0 = 1, #_list_0 do
      local note = _list_0[_index_0]
      glyphCodes[#glyphCodes + 1] = apostrophaGlyphCode(note)
    end
    local glyphAdvance = ctxt.intraNeumeSpacing
    for i = 1, math.min(2, #glyphCodes) do
      if glyphCodes[i] == GlyphCode.Stropha or glyphCodes[i] == GlyphCode.StrophaLiquescent then
        glyphAdvance = glyphAdvance - (ctxt.intraNeumeSpacing / 4)
      end
    end
    self:build(ctxt):noteAt(self.notes[1], glyphCodes[1]):advanceBy(glyphAdvance):noteAt(self.notes[2], glyphCodes[2])
    return self:finishLayout(ctxt)
  end
})
local FusedGlyphKind = {
  Punctum = "punctum",
  Flexus = "flexus",
  Pes = "pes",
  Porrectus = "porrectus",
  Virga = "virga",
  VirgaReversa = "virgaReversa"
}
local FusedNeume = oop.extend(Neume, {
  className = "FusedNeume",
  init = function(self, glyphs)
    if glyphs == nil then
      glyphs = { }
    end
    local notes = { }
    for _index_0 = 1, #glyphs do
      local glyph = glyphs[_index_0]
      local _list_0 = glyph.notes
      for _index_1 = 1, #_list_0 do
        local note = _list_0[_index_1]
        notes[#notes + 1] = note
      end
    end
    Neume.init(self, notes)
    self.glyphs = glyphs
    self.fusedToNext = false
    self.fusedToPrevious = false
  end,
  isClivisStroke = function(self, index)
    local note = self.notes[index + 1]
    local i = -1
    for gi = 1, #self.glyphs do
      if self.glyphs[gi].notes[1] == note then
        i = gi - 1
        break
      end
    end
    return i >= 0 and self.glyphs[i + 1].kind == FusedGlyphKind.Flexus and fusedShift(self.glyphs, i + 1, self.fusedToNext) <= 0
  end,
  positionMarkings = function(self)
    local glyphs = self.glyphs
    for i = #glyphs, 1, -1 do
      local gi = i - 1
      local notes = glyphs[i].notes
      local nxt = glyphs[i + 1]
      local kind = glyphs[i].kind
      if kind == FusedGlyphKind.Punctum then
        if ((function()
          if gi == 0 then
            return not self.fusedToPrevious
          else
            return fusedShift(glyphs, gi, self.fusedToNext) < 0
          end
        end)()) and fusedShift(glyphs, gi + 1, self.fusedToNext) > 0 then
          self:positionEpisemata(notes[1], ((function()
            if hasEpisemaAbove(nxt.notes[1]) then
              return MarkingPositionHint.Above
            else
              return MarkingPositionHint.Below
            end
          end)()))
        else
          self:positionEpisemataAbove(notes[1])
        end
      elseif kind == FusedGlyphKind.Flexus then
        if joinsPrevious(glyphs, gi + 1, self.fusedToNext) and hasEpisemaAbove(nxt.notes[1]) then
          self:positionEpisemataAbove(notes[2])
        end
        self:positionClivisMarkings(notes[1], notes[2])
      elseif kind == FusedGlyphKind.Pes then
        self:positionPodatusMarkings(notes[1], notes[2])
      elseif kind == FusedGlyphKind.Porrectus then
        self:positionPorrectusMarkings(notes[1], notes[2], notes[3])
      else
        self:positionEpisemataAbove(notes[1])
      end
    end
  end,
  performLayout = function(self, ctxt)
    Neume.performLayout(self, ctxt)
    local builder = self:build(ctxt)
    local glyphs = self.glyphs
    for i = 1, #glyphs do
      local gi = i - 1
      local glyph = glyphs[i]
      local notes = glyph.notes
      if not (joinsPrevious(glyphs, gi, self.fusedToNext)) then
        builder.lastNote = nil
      end
      local kind = glyph.kind
      if kind == FusedGlyphKind.Punctum then
        if notes[1].linea then
          builder:lineaAt(notes[1])
        elseif not glyph.fused and notes[1].shape == NoteShape.Oriscus then
          builder:oriscusAt(notes[1], self:getNoteGlyphCode(ctxt, notes[1]), true, fusedShift(glyphs, gi + 1, self.fusedToNext))
        else
          builder:noteAt(notes[1], self:getNoteGlyphCode(ctxt, notes[1]), true, false)
        end
      elseif kind == FusedGlyphKind.Virga then
        builder:virgaAt(notes[1])
        builder.x = notes[1].bounds:right()
      elseif kind == FusedGlyphKind.VirgaReversa then
        builder:noteAt(notes[1], GlyphCode.PunctumQuadratum)
        local stem = VirgaLineVisualizer.new(ctxt, notes[1], fusedShift(glyphs, gi + 1, self.fusedToNext))
        stem.bounds.x = notes[1].bounds.x
        self:addVisualizer(stem)
      elseif kind == FusedGlyphKind.Flexus then
        self:withFlexus(builder, glyph, fusedShift(glyphs, gi + 1, self.fusedToNext))
      elseif kind == FusedGlyphKind.Pes then
        self:withPes(builder, notes[1], notes[2])
      elseif kind == FusedGlyphKind.Porrectus then
        if not (glyph.fused) then
          builder:lineFrom(notes[2])
        end
        builder:withPorrectusSwash(notes[1], notes[2]):noteAt(notes[3], porrectusThirdGlyph(notes[2], notes[3]))
      end
    end
    return self:finishLayout(ctxt)
  end,
  withFlexus = function(self, builder, glyph, shiftToNext)
    local upper = glyph.notes[1]
    local lower = glyph.notes[2]
    if (shiftToNext > 0 and upper.shape ~= NoteShape.Oriscus) or (shiftToNext == 0 and hasStrokeHint(upper, lower)) then
      if not (glyph.fused) then
        builder:lineFrom(lower)
      end
      builder:withPorrectusSwash(upper, lower)
      return 
    end
    if not glyph.fused then
      builder:withClivisUpper(upper, lower)
    elseif upper.shape == NoteShape.Oriscus then
      builder:noteAt(upper, orisGetGlyphCode(upper, false), true, false)
    else
      builder:noteAt(upper, ((function()
        if band(lower.liquescent, LiquescentType.Small) ~= 0 then
          return GlyphCode.BeginningDesLiquescent
        else
          return GlyphCode.PunctumQuadratum
        end
      end)()))
    end
    return builder:withClivisLower(lower)
  end,
  withPes = function(self, builder, lower, upper)
    if lower.shape ~= NoteShape.Oriscus then
      builder:withPodatus(lower, upper)
    else
      builder:withPesQuassus(lower, upper)
    end
    builder.lastNote = nil
  end,
  getNoteGlyphCode = function(self, ctxt, note)
    if note.shape == NoteShape.Oriscus and note.liquescent == LiquescentType.None then
      local position = self:nextPositionInNeume(note)
      if position == nil then
        return orisGetLastNoteGlyphCode(ctxt, note)
      end
      return orisGetGlyphCode(note, position > gabcStaffPosition(note))
    end
    return punctumGlyphCode(note)
  end,
  nextPositionInNeume = function(self, note)
    local position = gabcStaffPosition(note)
    local start = js.arr_indexof(self.notes, note)
    for i = start + 1, #self.notes - 1 do
      local nextPosition = gabcStaffPosition(self.notes[i + 1])
      if nextPosition ~= position then
        return nextPosition
      end
    end
    return nil
  end,
  resetDependencies = function(self)
    local _list_0 = self.notes
    for _index_0 = 1, #_list_0 do
      local note = _list_0[_index_0]
      if note.shape == NoteShape.Oriscus and orisPointsToNextNeume(note) and self:nextPositionInNeume(note) == nil then
        self.needsLayout = true
      end
    end
  end
})
FusedNeume.fusedShift = fusedShift
FusedNeume.joinsPrevious = joinsPrevious
local Oriscus = oop.extend(Neume, {
  className = "Oriscus",
  positionMarkings = function(self)
    return self:positionEpisemataAbove(self.notes[1])
  end,
  performLayout = function(self, ctxt)
    Neume.performLayout(self, ctxt)
    local note = self.notes[1]
    local glyph = nil
    if note.liquescent ~= LiquescentType.None then
      glyph = GlyphCode.OriscusLiquescent
    else
      glyph = orisGetLastNoteGlyphCode(ctxt, note)
    end
    self:build(ctxt):oriscusAt(note, glyph)
    return self:finishLayout(ctxt)
  end,
  resetDependencies = function(self)
    if orisPointsToNextNeume(self.notes[1]) then
      self.needsLayout = true
    end
  end
})
Oriscus.getGlyphCode = orisGetGlyphCode
Oriscus.getLastNoteGlyphCode = orisGetLastNoteGlyphCode
Oriscus.pointsToNextNeume = orisPointsToNextNeume
local PesOriscus = oop.extend(Neume, {
  className = "PesOriscus",
  positionMarkings = function(self)
    return self:positionPodatusMarkings(self.notes[1], self.notes[2])
  end,
  performLayout = function(self, ctxt)
    Neume.performLayout(self, ctxt)
    local lower = self.notes[1]
    local upper = self.notes[2]
    self:build(ctxt):noteAt(lower, GlyphCode.PunctumQuadratum):noteAt(upper, orisGetLastNoteGlyphCode(ctxt, upper))
    return self:finishLayout(ctxt)
  end,
  resetDependencies = function(self)
    if orisPointsToNextNeume(self.notes[2]) then
      self.needsLayout = true
    end
  end
})
local PesQuadratum = oop.extend(Neume, {
  className = "PesQuadratum",
  positionMarkings = function(self)
    return self:positionPodatusMarkings(self.notes[1], self.notes[2])
  end,
  performLayout = function(self, ctxt)
    Neume.performLayout(self, ctxt)
    local lower = self.notes[1]
    local upper = self.notes[2]
    if upper.liquescent ~= LiquescentType.None then
      self:build(ctxt):withPodatus(lower, upper)
    else
      local glyph
      if lower.liquescent == LiquescentType.InitioDebilis then
        glyph = GlyphCode.TerminatingDesLiquescent
      else
        glyph = GlyphCode.PunctumQuadratum
      end
      self:build(ctxt):noteAt(lower, glyph):virgaAt(upper)
    end
    return self:finishLayout(ctxt)
  end
})
local PesQuassus = oop.extend(Neume, {
  className = "PesQuassus",
  performLayout = function(self, ctxt)
    Neume.performLayout(self, ctxt)
    self:build(ctxt):withPesQuassus(self.notes[1], self.notes[2])
    return self:finishLayout(ctxt)
  end
})
local PesSubpunctis = oop.extend(Neume, {
  className = "PesSubpunctis",
  positionMarkings = function(self)
    self:positionPodatusEpisemata(self.notes[1], self.notes[2])
    for i = 3, #self.notes do
      self:positionEpisemataAbove(self.notes[i])
    end
    local rest = { }
    for i = 2, #self.notes do
      rest[#rest + 1] = self.notes[i]
    end
    return self:positionInclinataMorae(rest)
  end,
  performLayout = function(self, ctxt)
    Neume.performLayout(self, ctxt)
    local rest = { }
    for i = 3, #self.notes do
      rest[#rest + 1] = self.notes[i]
    end
    self:build(ctxt):withPodatus(self.notes[1], self.notes[2]):advanceBy(ctxt.intraNeumeSpacing * 0.68):withInclinata(rest)
    return self:finishLayout(ctxt)
  end
})
local Podatus = oop.extend(Neume, {
  className = "Podatus",
  positionMarkings = function(self)
    return self:positionPodatusMarkings(self.notes[1], self.notes[2])
  end,
  performLayout = function(self, ctxt)
    Neume.performLayout(self, ctxt)
    self:build(ctxt):withPodatus(self.notes[1], self.notes[2])
    return self:finishLayout(ctxt)
  end
})
local Porrectus = oop.extend(Neume, {
  className = "Porrectus",
  positionMarkings = function(self)
    return self:positionPorrectusMarkings(self.notes[1], self.notes[2], self.notes[3])
  end,
  performLayout = function(self, ctxt)
    Neume.performLayout(self, ctxt)
    local first = self.notes[1]
    local second = self.notes[2]
    local third = self.notes[3]
    self:build(ctxt):lineFrom(second):withPorrectusSwash(first, second):noteAt(third, porrectusThirdGlyph(second, third))
    return self:finishLayout(ctxt)
  end
})
local PorrectusFlexus = oop.extend(Neume, {
  className = "PorrectusFlexus",
  positionMarkings = function(self)
    return self:positionPorrectusFlexusMarkings(self.notes[1], self.notes[2], self.notes[3], self.notes[4])
  end,
  performLayout = function(self, ctxt)
    Neume.performLayout(self, ctxt)
    local first = self.notes[1]
    local second = self.notes[2]
    local third = self.notes[3]
    local fourth = self.notes[4]
    self:build(ctxt):lineFrom(second):withPorrectusSwash(first, second):noteAt(third, beforeFlexusEndGlyph(fourth)):noteAt(fourth, flexusEndGlyph(fourth))
    return self:finishLayout(ctxt)
  end
})
local PunctaInclinata = oop.extend(Neume, {
  className = "PunctaInclinata",
  positionMarkings = function(self)
    return self:positionInclinataMorae(self.notes)
  end,
  performLayout = function(self, ctxt)
    Neume.performLayout(self, ctxt)
    self:build(ctxt):withInclinata(self.notes)
    return self:finishLayout(ctxt)
  end
})
local Punctum = oop.extend(Neume, {
  className = "Punctum",
  positionMarkings = function(self)
    return self:positionEpisemataAbove(self.notes[1])
  end,
  performLayout = function(self, ctxt)
    Neume.performLayout(self, ctxt)
    local note = self.notes[1]
    if note.linea then
      self:build(ctxt):lineaAt(note)
      self:finishLayout(ctxt)
      return 
    end
    self:build(ctxt):noteAt(note, punctumGlyphCode(note))
    return self:finishLayout(ctxt)
  end
})
local Salicus = oop.extend(Neume, {
  className = "Salicus",
  positionMarkings = function(self)
    local _list_0 = self.notes
    for _index_0 = 1, #_list_0 do
      local note = _list_0[_index_0]
      self:positionEpisemataBelow(note)
    end
  end,
  performLayout = function(self, ctxt)
    Neume.performLayout(self, ctxt)
    local first = self.notes[1]
    local second = self.notes[2]
    local third = self.notes[3]
    local builder = self:build(ctxt):withSalicusStart(first, second)
    if band(third.liquescent, LiquescentType.Small) ~= 0 then
      builder:noteAt(third, GlyphCode.TerminatingAscLiquescent)
    elseif third.liquescent == LiquescentType.Ascending then
      builder:noteAt(third, GlyphCode.PunctumQuadratumAscLiquescent)
    elseif third.liquescent == LiquescentType.Descending then
      builder:noteAt(third, GlyphCode.PunctumQuadratumDesLiquescent)
    else
      builder:virgaAt(third)
    end
    return self:finishLayout(ctxt)
  end
})
local SalicusFlexus = oop.extend(Neume, {
  className = "SalicusFlexus",
  positionMarkings = function(self)
    local hasTopEpisema = self:positionTorculusMarkings(self.notes[2], self.notes[3], self.notes[4])
    return self:positionEpisemata(self.notes[1], ((function()
      if js.truthy(hasTopEpisema) then
        return MarkingPositionHint.Above
      else
        return MarkingPositionHint.Below
      end
    end)()))
  end,
  performLayout = function(self, ctxt)
    Neume.performLayout(self, ctxt)
    local first = self.notes[1]
    local second = self.notes[2]
    local third = self.notes[3]
    local fourth = self.notes[4]
    local builder = self:build(ctxt):withSalicusStart(first, second)
    builder:noteAt(third, beforeFlexusEndGlyph(fourth)):noteAt(fourth, flexusEndGlyph(fourth))
    return self:finishLayout(ctxt)
  end
})
local Scandicus = oop.extend(Neume, {
  className = "Scandicus",
  positionMarkings = function(self)
    if self.notes[3].shape == NoteShape.Virga then
      self:positionPodatusMarkings(self.notes[1], self.notes[2])
      return self:positionEpisemataAbove(self.notes[3])
    else
      self:positionEpisemataBelow(self.notes[1])
      return self:positionPodatusMarkings(self.notes[2], self.notes[3])
    end
  end,
  performLayout = function(self, ctxt)
    Neume.performLayout(self, ctxt)
    local first = self.notes[1]
    local second = self.notes[2]
    local third = self.notes[3]
    if third.shape == NoteShape.Virga then
      self:build(ctxt):withPodatus(first, second):virgaAt(third)
    else
      local glyph
      if first.shape == NoteShape.Quilisma then
        glyph = GlyphCode.Quilisma
      else
        glyph = GlyphCode.PunctumQuadratum
      end
      self:build(ctxt):noteAt(first, glyph):withPodatus(second, third)
    end
    return self:finishLayout(ctxt)
  end
})
local ScandicusFlexus = oop.extend(Neume, {
  className = "ScandicusFlexus",
  positionMarkings = function(self)
    if self.notes[3].shape == NoteShape.Virga then
      self:positionPodatusMarkings(self.notes[1], self.notes[2])
      return self:positionClivisMarkings(self.notes[3], self.notes[4])
    else
      self:positionEpisemataBelow(self.notes[1])
      self:positionPodatusMarkings(self.notes[2], self.notes[3])
      return self:positionEpisemataAbove(self.notes[4])
    end
  end,
  performLayout = function(self, ctxt)
    Neume.performLayout(self, ctxt)
    local first = self.notes[1]
    local second = self.notes[2]
    local third = self.notes[3]
    local fourth = self.notes[4]
    if third.shape == NoteShape.Virga then
      self:build(ctxt):withPodatus(first, second):advanceBy(ctxt.intraNeumeSpacing):withClivis(third, fourth)
    else
      local fourthGlyph = GlyphCode.PunctumQuadratum
      if band(fourth.liquescent, LiquescentType.Ascending) ~= 0 then
        fourthGlyph = GlyphCode.PunctumQuadratumAscLiquescent
      elseif band(fourth.liquescent, LiquescentType.Descending) ~= 0 then
        fourthGlyph = GlyphCode.PunctumQuadratumDesLiquescent
      end
      self:build(ctxt):noteAt(first, GlyphCode.PunctumQuadratum):withPodatus(second, third):advanceBy(ctxt.intraNeumeSpacing):noteAt(fourth, fourthGlyph)
    end
    return self:finishLayout(ctxt)
  end
})
local Torculus = oop.extend(Neume, {
  className = "Torculus",
  positionMarkings = function(self)
    return self:positionTorculusMarkings(self.notes[1], self.notes[2], self.notes[3])
  end,
  performLayout = function(self, ctxt)
    Neume.performLayout(self, ctxt)
    self:build(ctxt):noteAt(self.notes[1], firstNoteGlyph(self.notes[1])):noteAt(self.notes[2], GlyphCode.PunctumQuadratum):noteAt(self.notes[3], flexusEndGlyph(self.notes[3]))
    return self:finishLayout(ctxt)
  end
})
local TorculusResupinus = oop.extend(Neume, {
  className = "TorculusResupinus",
  positionMarkings = function(self)
    self:positionPorrectusMarkings(self.notes[2], self.notes[3], self.notes[4])
    return self:positionClivisEpisemata(self.notes[2], self.notes[1])
  end,
  performLayout = function(self, ctxt)
    Neume.performLayout(self, ctxt)
    local first = self.notes[1]
    local second = self.notes[2]
    local third = self.notes[3]
    local fourth = self.notes[4]
    self:build(ctxt):noteAt(first, firstNoteGlyph(first)):withPorrectusSwash(second, third):noteAt(fourth, porrectusThirdGlyph(third, fourth))
    return self:finishLayout(ctxt)
  end
})
local TorculusResupinusFlexus = oop.extend(Neume, {
  className = "TorculusResupinusFlexus",
  positionMarkings = function(self)
    self:positionPorrectusFlexusMarkings(self.notes[2], self.notes[3], self.notes[4], self.notes[5])
    return self:positionClivisEpisemata(self.notes[2], self.notes[1])
  end,
  performLayout = function(self, ctxt)
    Neume.performLayout(self, ctxt)
    local first = self.notes[1]
    local second = self.notes[2]
    local third = self.notes[3]
    local fourth = self.notes[4]
    local fifth = self.notes[5]
    self:build(ctxt):noteAt(first, firstNoteGlyph(first)):withPorrectusSwash(second, third):noteAt(fourth, beforeFlexusEndGlyph(fifth)):noteAt(fifth, flexusEndGlyph(fifth))
    return self:finishLayout(ctxt)
  end
})
local Tristropha = oop.extend(Neume, {
  className = "Tristropha",
  positionMarkings = function(self)
    self:positionEpisemataAbove(self.notes[1])
    self:positionEpisemataAbove(self.notes[2])
    return self:positionEpisemataAbove(self.notes[3])
  end,
  performLayout = function(self, ctxt)
    Neume.performLayout(self, ctxt)
    local glyphCodes = { }
    local _list_0 = self.notes
    for _index_0 = 1, #_list_0 do
      local note = _list_0[_index_0]
      glyphCodes[#glyphCodes + 1] = apostrophaGlyphCode(note)
    end
    local glyphAdvance
    if glyphCodes[1] == GlyphCode.Stropha or glyphCodes[1] == GlyphCode.StrophaLiquescent then
      glyphAdvance = ctxt.intraNeumeSpacing / 2
    else
      glyphAdvance = ctxt.intraNeumeSpacing
    end
    self:build(ctxt):noteAt(self.notes[1], glyphCodes[1]):advanceBy(glyphAdvance):noteAt(self.notes[2], glyphCodes[2]):advanceBy(glyphAdvance):noteAt(self.notes[3], glyphCodes[3])
    return self:finishLayout(ctxt)
  end
})
local Virga = oop.extend(Neume, {
  className = "Virga",
  positionMarkings = function(self)
    return self:positionEpisemataAbove(self.notes[1])
  end,
  performLayout = function(self, ctxt)
    Neume.performLayout(self, ctxt)
    self:build(ctxt):virgaAt(self.notes[1])
    return self:finishLayout(ctxt)
  end
})
return {
  Neume = Neume,
  NeumeBuilder = NeumeBuilder,
  Apostropha = Apostropha,
  Bivirga = Bivirga,
  Trivirga = Trivirga,
  Climacus = Climacus,
  Clivis = Clivis,
  Ancus = Ancus,
  Distropha = Distropha,
  FusedNeume = FusedNeume,
  FusedGlyphKind = FusedGlyphKind,
  Oriscus = Oriscus,
  PesOriscus = PesOriscus,
  PesQuadratum = PesQuadratum,
  PesQuassus = PesQuassus,
  PesSubpunctis = PesSubpunctis,
  Podatus = Podatus,
  Porrectus = Porrectus,
  PorrectusFlexus = PorrectusFlexus,
  PunctaInclinata = PunctaInclinata,
  Punctum = Punctum,
  Salicus = Salicus,
  SalicusFlexus = SalicusFlexus,
  Scandicus = Scandicus,
  ScandicusFlexus = ScandicusFlexus,
  Torculus = Torculus,
  TorculusResupinus = TorculusResupinus,
  TorculusResupinusFlexus = TorculusResupinusFlexus,
  Tristropha = Tristropha,
  Virga = Virga,
  gabcStaffPosition = gabcStaffPosition,
  punctumGlyphCode = punctumGlyphCode,
  inclinatumGlyph = inclinatumGlyph
}
