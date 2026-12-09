local js = require("exsurge.js")
local R = require("exsurge.regex")
local oop = require("exsurge.oop")
local D = require("exsurge.drawing")
local ChantLayoutElement, GlyphCode, GlyphVisualizer, InclinatumGlyphTurn, MarkingPositionHint, QuickSvg, SvgShape, A, put
ChantLayoutElement, GlyphCode, GlyphVisualizer, InclinatumGlyphTurn, MarkingPositionHint, QuickSvg, SvgShape, A, put = D.ChantLayoutElement, D.GlyphCode, D.GlyphVisualizer, D.InclinatumGlyphTurn, D.MarkingPositionHint, D.QuickSvg, D.SvgShape, D.A, D.put
local ledger = require("exsurge.ledgerlines")
local isOnOrBeyond, LedgerLineSpecificity
isOnOrBeyond, LedgerLineSpecificity = ledger.isOnOrBeyond, ledger.LedgerLineSpecificity
local isInclinatumGlyph
isInclinatumGlyph = function(glyphCode)
  return InclinatumGlyphTurn[glyphCode] ~= nil
end
local Accent = oop.extend(GlyphVisualizer, {
  init = function(self, ctxt, note, glyphCode)
    if glyphCode == nil then
      glyphCode = GlyphCode.AcuteAccent
    end
    GlyphVisualizer.init(self, ctxt, glyphCode)
    self.note = note
    self.positionHint = MarkingPositionHint.Above
  end,
  performLayout = function(self, ctxt)
    self.bounds.x = self.note.bounds.x + self.bounds.width / 2
    return self:setStaffPosition(ctxt, math.max(self.note.staffPosition + 1, 2 * ctxt.staffLineCount))
  end
})
local MusicaFicta = oop.extend(Accent, {
  init = function(self, ctxt, note, glyphCode)
    Accent.init(self, ctxt, note, glyphCode)
    self.scale = 0.75
    return self:setGlyph(ctxt, glyphCode)
  end,
  performLayout = function(self, ctxt)
    self.bounds.x = self.note.bounds.x + (self.note.bounds.width - self.bounds.width) / 2
    self.bounds.y = ctxt:calculateHeightFromStaffPosition(math.max(self.note.staffPosition + 1, 2 * ctxt.staffLineCount)) - self.bounds.height
  end
})
local HorizontalEpisemaAlignment = {
  Default = 0,
  Left = 1,
  Center = 2,
  Right = 3
}
local episemaTuningShifts = {
  m = 0.057,
  ol = -0.285,
  oh = 0.257,
  ul = -0.252,
  uh = 0.32
}
local ledgerLinePosition
ledgerLinePosition = function(ctxt, isAbove)
  if isAbove then
    return ctxt.staffLineCount * 2 + 1
  else
    return -1
  end
end
local HorizontalEpisema = oop.extend(SvgShape, {
  svgTag = "rect",
  init = function(self, note)
    ChantLayoutElement.init(self)
    self.note = note
    self.positionHint = MarkingPositionHint.Default
    self.terminating = false
    self.alignment = HorizontalEpisemaAlignment.Default
  end,
  performLayout = function(self, ctxt)
    local y = 0
    local step = 0
    local minDistanceAway = ctxt.staffInterval * 0.25
    local glyphCode = self.note.glyphVisualizer.glyphCode
    local hasLedgerLineAt
    hasLedgerLineAt = function(s)
      return math.abs(s) == ctxt.staffLineCount + 1 and self:supposesLedgerLine(ctxt, s < 0)
    end
    local punctumInclinatumShorten = false
    if isInclinatumGlyph(glyphCode) then
      local notes = self.note.neume.notes
      local index = js.arr_indexof(notes, self.note)
      local prevNote = notes[index]
      if prevNote and isInclinatumGlyph(prevNote.glyphVisualizer.glyphCode) and prevNote.staffPosition - self.note.staffPosition == 1 then
        punctumInclinatumShorten = true
      end
    end
    local staffLineCountParity = js.jsmod(ctxt.staffLineCount, 2) or 0
    local staffLineCountNonParity = js.jsmod(staffLineCountParity + 1, 2)
    if self.positionHint == MarkingPositionHint.Below then
      y = self.note.bounds:bottom() + minDistanceAway
      y = y + (ctxt.staffLineCount * ctxt.staffInterval)
      if glyphCode == GlyphCode.None then
        y = y + (ctxt.staffInterval / 2)
      end
      step = math.ceil(y / ctxt.staffInterval)
      if math.abs(js.jsmod(step, 2)) == staffLineCountParity then
        step = (step + 3 / 4 + (y - minDistanceAway) / ctxt.staffInterval) / 2
      else
        step = (math.ceil((1.5 * y) / ctxt.staffInterval - 0.5) * 2 + staffLineCountNonParity) / 3
        if math.abs(js.jsmod(step, 2)) == staffLineCountNonParity then
          if math.abs(step) < ctxt.staffLineCount or hasLedgerLineAt(step) then
            step = step + (2 / 3)
          else
            step = step + (1 / 3)
          end
        end
      end
    else
      y = self.note.bounds.y - minDistanceAway
      y = y + (ctxt.staffLineCount * ctxt.staffInterval)
      step = math.floor(y / ctxt.staffInterval)
      if math.abs(js.jsmod(step, 2)) == staffLineCountParity then
        step = (step - 3 / 4 + (y + minDistanceAway) / ctxt.staffInterval) / 2
      else
        step = (math.floor((1.5 * y) / ctxt.staffInterval - 0.5) * 2 + staffLineCountNonParity) / 3
        if math.abs(js.jsmod(step, 2)) == staffLineCountNonParity then
          if math.abs(step) < ctxt.staffLineCount or hasLedgerLineAt(step) then
            step = step - (2 / 3)
          else
            step = step - (1 / 3)
          end
        end
      end
    end
    y = (step - ctxt.staffLineCount) * ctxt.staffInterval
    local width = self.note.bounds.width
    local x = self.note.bounds.x
    if js.truthy(self.note.glyphVisualizer.porrectusNoteDiff) then
      width = ctxt.glyphPunctumWidth * ctxt.glyphScaling
    elseif glyphCode == GlyphCode.None then
      width = ctxt.glyphPunctumWidth * ctxt.glyphScaling
      x = x - width
    elseif punctumInclinatumShorten then
      width = width * (2 / 3)
      x = x + (0.5 * width)
    elseif glyphCode == GlyphCode.PunctumInclinatumLiquescent or glyphCode == GlyphCode.PunctumInclinatumLiquescentCavum then
      width = width * (2 / 3)
      x = x + (0.25 * width)
    end
    if self.alignment == HorizontalEpisemaAlignment.Left then
      width = width * 0.8
    elseif self.alignment == HorizontalEpisemaAlignment.Center then
      x = x + (width * 0.1)
      width = width * 0.8
    elseif self.alignment == HorizontalEpisemaAlignment.Right then
      x = x + (width * 0.2)
      width = width * 0.8
    end
    y = self:tunedY(ctxt, y)
    self.bounds.x = x
    self.bounds.y = y - ctxt.episemaLineWeight / 2
    self.bounds.width = width
    self.bounds.height = ctxt.episemaLineWeight
    self.layoutBounds = self.bounds:clone()
    self.origin.x = 0
    self.origin.y = 0
  end,
  supposesLedgerLine = function(self, ctxt, isAbove)
    if not (ctxt.ledgerLineHeuristic) then
      return true
    end
    local side
    if isAbove then
      side = "above"
    else
      side = "below"
    end
    local state = self.note.ledgerLineState and self.note.ledgerLineState[side]
    if not (state) then
      return false
    end
    if state.line or state.specificity ~= LedgerLineSpecificity.Supposed then
      return state.line
    end
    local ledgerLine = ledgerLinePosition(ctxt, isAbove)
    local hint
    if isAbove then
      hint = MarkingPositionHint.Above
    else
      hint = MarkingPositionHint.Below
    end
    local notes = self.note.neume.notes
    local isUpper
    isUpper = function(i)
      return i > 0 and notes[i + 1].glyphVisualizer ~= nil and notes[i + 1].glyphVisualizer.align == "right" and notes[i + 1].staffPosition > notes[i].staffPosition
    end
    local isLower
    isLower = function(i)
      return i < #notes - 1 and isUpper(i + 1)
    end
    local hasEpisema
    hasEpisema = function(i)
      local _list_0 = notes[i + 1].episemata
      for _index_0 = 1, #_list_0 do
        local episema = _list_0[_index_0]
        if ((function()
          if js.truthy(episema.positionHint) then
            return episema.positionHint
          else
            return MarkingPositionHint.Above
          end
        end)()) == hint then
          return true
        end
      end
      return false
    end
    local isRunOver
    isRunOver = function(i)
      return hasEpisema(i) or ((function()
        if isAbove then
          return isLower(i)
        else
          return isUpper(i)
        end
      end)())
    end
    local first = js.arr_indexof(notes, self.note)
    local last = first
    if first < 0 or not hasEpisema(first) then
      return false
    end
    while first > 0 and isRunOver(first - 1) do
      first = first - 1
    end
    while last < #notes - 1 and isRunOver(last + 1) do
      last = last + 1
    end
    while not hasEpisema(first) do
      first = first + 1
    end
    while not hasEpisema(last) do
      last = last - 1
    end
    for i = first, last do
      if isOnOrBeyond(notes[i + 1].staffPosition, ledgerLine, isAbove) then
        return true
      end
    end
    local items = { }
    local notations = ctxt.notations or { }
    local neume = self.note.neume
    local index
    if notations[neume.notationIndex + 1] == neume then
      index = neume.notationIndex
    else
      index = js.arr_indexof(notations, neume)
    end
    local start = index
    local endp = index + 1
    while start > 0 and not notations[start + 1].firstOfParentheses do
      start = start - 1
    end
    while endp < #notations and not notations[endp + 1].firstOfParentheses do
      endp = endp + 1
    end
    for i = start + 1, endp do
      local notation = notations[i]
      if notation.isAccidental then
        items[#items + 1] = notation
      elseif notation.isNeume then
        local _list_0 = notation.notes
        for _index_0 = 1, #_list_0 do
          local note = _list_0[_index_0]
          items[#items + 1] = note
        end
      end
    end
    local hasLine
    hasLine = function(item)
      return js.truthy(item) and js.truthy(item.ledgerLineState) and item.ledgerLineState[side].line
    end
    local before = js.arr_indexof(items, notes[first + 1]) - 1
    local after = js.arr_indexof(items, notes[last + 1]) + 1
    return hasLine(items[before + 1]) or (isUpper(first) and hasLine(items[before])) or hasLine(items[after + 1]) or (isLower(last) and hasLine(items[after + 2]))
  end,
  tunedY = function(self, ctxt, y)
    local isAbove = self.positionHint ~= MarkingPositionHint.Below
    local tuning = self.note.episemaTuning and self.note.episemaTuning[(function()
      if isAbove then
        return "above"
      else
        return "below"
      end
    end)()]
    if not (tuning) then
      return y
    end
    if tuning.position then
      local staffPosition
      if isAbove then
        staffPosition = math.floor(self.note.staffPosition) + 1
      else
        staffPosition = math.ceil(self.note.staffPosition) - 1
      end
      local isOnLine = math.abs(js.jsmod(staffPosition, 2)) == 1 and ((staffPosition > 0 and staffPosition < 2 * ctxt.staffLineCount) or (staffPosition == ledgerLinePosition(ctxt, isAbove) and self:supposesLedgerLine(ctxt, isAbove)))
      if isOnLine then
        staffPosition = staffPosition + (function()
          if isAbove then
            return 1
          else
            return -1
          end
        end)()
      end
      local position = tuning.position
      if position == "l" or position == "h" then
        position = ((function()
          if isAbove then
            return "o"
          else
            return "u"
          end
        end)()) .. position
      end
      y = ctxt:calculateHeightFromStaffPosition(staffPosition + episemaTuningShifts[position])
    end
    if tuning.nudge then
      y = y - (tuning.nudge * ctxt.staffInterval)
    end
    return y
  end,
  getSvgProps = function(self, ctxt)
    return A("x", self.bounds.x, "y", self.bounds.y, "width", self.bounds.width, "height", self.bounds.height, "fill", ctxt.neumeLineColor, "class", "horizontalEpisema")
  end
})
local Ictus = oop.extend(GlyphVisualizer, {
  init = function(self, ctxt, note)
    GlyphVisualizer.init(self, ctxt, GlyphCode.VerticalEpisemaAbove)
    self.note = note
    self.positionHint = MarkingPositionHint.Default
  end,
  performLayout = function(self, ctxt)
    local glyphCode = self.note.glyphVisualizer.glyphCode
    local positionHint
    if js.truthy(self.positionHint) then
      positionHint = self.positionHint
    else
      positionHint = MarkingPositionHint.Below
    end
    local staffPosition = self.note.staffPosition + ((function()
      if positionHint == MarkingPositionHint.Above then
        return 1
      else
        return -1
      end
    end)())
    local collisionWithEpisema = #self.note.episemata > 0 and ((function()
      if js.truthy(self.note.episemata[1].positionHint) then
        return self.note.episemata[1].positionHint
      else
        return MarkingPositionHint.Above
      end
    end)()) == positionHint
    local horizontalOffset = 0
    local verticalOffset = 1
    local shortOffset = -0.2
    local extraOffset = 0
    local onLedgerLine = false
    if self.note.neume.ledgerLines then
      local _list_0 = self.note.neume.ledgerLines
      for _index_0 = 1, #_list_0 do
        local ll = _list_0[_index_0]
        if ll.staffPosition == staffPosition then
          onLedgerLine = true
        end
      end
    end
    local collisionWithStaffLine = js.jsmod(staffPosition, 2) ~= 0 and (math.abs(ctxt:convertStaffPositionToSymmetric(staffPosition)) < ctxt.staffLineCount or onLedgerLine)
    if js.truthy(self.note.glyphVisualizer.porrectusNoteDiff) then
      horizontalOffset = (ctxt.glyphPunctumWidth * ctxt.glyphScaling) / 2
    elseif glyphCode == GlyphCode.None then
      horizontalOffset = -(ctxt.glyphPunctumWidth * ctxt.glyphScaling) / 2
    else
      horizontalOffset = self.note.bounds.width / 2
      if isInclinatumGlyph(glyphCode) and not collisionWithStaffLine and not collisionWithEpisema then
        extraOffset = 0.3
      elseif positionHint == MarkingPositionHint.Below and (glyphCode == GlyphCode.StrophaLiquescent or glyphCode == GlyphCode.StrophaLiquescentCavum) then
        extraOffset = 0.2
      end
    end
    if self.positionHint == MarkingPositionHint.Above then
      glyphCode = GlyphCode.VerticalEpisemaAbove
      verticalOffset = verticalOffset * -1
    else
      glyphCode = GlyphCode.VerticalEpisemaBelow
    end
    if collisionWithEpisema then
      extraOffset = 0.4
    end
    verticalOffset = verticalOffset * (ctxt.staffInterval * (extraOffset + ((function()
      if collisionWithStaffLine then
        return 0.3
      else
        return shortOffset
      end
    end)())))
    self:setGlyph(ctxt, glyphCode)
    self:setStaffPosition(ctxt, staffPosition)
    self.bounds.x = self.note.bounds.x + horizontalOffset - self.origin.x
    self.bounds.y = self.bounds.y + verticalOffset
  end
})
local Mora = oop.extend(GlyphVisualizer, {
  init = function(self, ctxt, note)
    GlyphVisualizer.init(self, ctxt, GlyphCode.Mora)
    self.note = note
    self.positionHint = MarkingPositionHint.Default
    self.horizontalOffset = ctxt.staffInterval / 2 + self.origin.x
  end,
  performLayout = function(self, ctxt)
    self:setGlyph(ctxt, self.glyphCode)
    self.horizontalOffset = ctxt.staffInterval / 2 + self.origin.x
    local staffPosition = self.note.staffPosition
    self:setStaffPosition(ctxt, staffPosition)
    local verticalOffset = 0
    local noteIndex = js.arr_indexof(self.note.neume.notes, self.note)
    local nextNote = nil
    if noteIndex >= 0 then
      noteIndex = noteIndex + 1
      if #self.note.neume.notes > noteIndex then
        nextNote = self.note.neume.notes[noteIndex + 1]
        if nextNote.morae and #nextNote.morae > 0 and #self.note.neume.notes == noteIndex + 1 then
          self.horizontalOffset = self.horizontalOffset + (nextNote.bounds:right() - self.note.bounds:right())
        elseif nextNote.bounds:right() > self.note.bounds:right() then
          self.horizontalOffset = (nextNote.bounds:right() - self.note.bounds:right() - self.bounds:right()) / 2
        else
          nextNote = nil
        end
      elseif #self.note.neume.notes == noteIndex then
        if self.note.neume.trailingSpace == 0 then
          local notations = self.note.neume.score.notations
          local notationIndex
          if notations[ctxt.currNotationIndex + 1] == self.note.neume then
            notationIndex = ctxt.currNotationIndex
          else
            notationIndex = js.arr_indexof(notations, self.note.neume)
          end
          if notationIndex >= 0 then
            local nextNotation = notations[notationIndex + 2]
            if nextNotation and nextNotation.notes then
              nextNote = nextNotation.notes[1]
            end
          end
        elseif self.note.shape ~= D.NoteShape.Inclinatum then
          self.note.neume.calculatedTrailingSpace = self.note.neume.calculatedTrailingSpace + self.origin.x
        end
      end
    end
    if self.positionHint == MarkingPositionHint.Above then
      if js.jsmod(staffPosition, 2) == 0 then
        verticalOffset = verticalOffset - (ctxt.staffInterval * 1.75)
      else
        verticalOffset = verticalOffset - (ctxt.staffInterval * 0.75)
      end
    elseif self.positionHint == MarkingPositionHint.Below then
      if js.jsmod(staffPosition, 2) == 0 then
        verticalOffset = verticalOffset + (ctxt.staffInterval * 1.75)
      else
        verticalOffset = verticalOffset + (ctxt.staffInterval * 0.75)
      end
    else
      if js.jsmod(staffPosition, 2) == 0 then
        if nextNote and nextNote.staffPosition == staffPosition - 1 then
          verticalOffset = verticalOffset - (ctxt.staffInterval * 0.25)
        end
      else
        verticalOffset = verticalOffset - (ctxt.staffInterval * 0.75)
      end
    end
    self.bounds.x = self.horizontalOffset + self.note.bounds:right()
    self.bounds.y = self.bounds.y + verticalOffset
  end
})
local NoteBracket = oop.extend(SvgShape, {
  svgTag = "path",
  init = function(self, ctxt, isRight, lowStaffPosition, highStaffPosition)
    ChantLayoutElement.init(self)
    self.isRight = isRight
    self.lineWeight = ctxt.neumeLineWeight
    local low = js.jsround(lowStaffPosition)
    local high = js.jsround(highStaffPosition)
    local isOnLine
    isOnLine = function(sp)
      return math.abs(js.jsmod(sp, 2)) == 1
    end
    local isBelowStaff
    isBelowStaff = function(sp)
      return sp <= 0
    end
    local isAboveStaff
    isAboveStaff = function(sp)
      return sp >= 2 * ctxt.staffLineCount
    end
    local top = 1.556
    if not isBelowStaff(low) and not isOnLine(low) then
      if not isAboveStaff(high) and not isOnLine(high) then
        top = 2.056
      end
    elseif isAboveStaff(high) or isOnLine(high) then
      top = 1.056
    end
    local lowIsOnStaffLine = isOnLine(low) and not isBelowStaff(low) and not isAboveStaff(low)
    local shift
    if lowIsOnStaffLine or isBelowStaff(low) then
      shift = 0.209
    else
      shift = -0.279
    end
    local y0 = ctxt:calculateHeightFromStaffPosition(high + top + shift)
    local y1 = ctxt:calculateHeightFromStaffPosition(low - 1.444 + shift)
    self.bounds.x = 0
    self.bounds.y = y0
    self.bounds.width = (83 / 157.5) * ctxt.staffInterval
    self.bounds.height = y1 - y0
    self.origin.x = 0
    self.origin.y = 0
  end,
  getPoints = function(self)
    local x, y, width, height = self.bounds.x, self.bounds.y, self.bounds.width, self.bounds.height
    local w = self.lineWeight
    local pts = {
      {
        0,
        0
      },
      {
        width,
        0
      },
      {
        width,
        w
      },
      {
        w,
        w
      },
      {
        w,
        height - w
      },
      {
        width,
        height - w
      },
      {
        width,
        height
      },
      {
        0,
        height
      }
    }
    local out = { }
    for _index_0 = 1, #pts do
      local p = pts[_index_0]
      out[#out + 1] = {
        x + ((function()
          if self.isRight then
            return width - p[1]
          else
            return p[1]
          end
        end)()),
        y + p[2]
      }
    end
    return out
  end,
  getSvgProps = function(self, ctxt)
    local parts = { }
    local _list_0 = self:getPoints()
    for _index_0 = 1, #_list_0 do
      local p = _list_0[_index_0]
      parts[#parts + 1] = js.tofixed(p[1], 2) .. " " .. js.tofixed(p[2], 2)
    end
    return A("d", "M " .. table.concat(parts, " L ") .. " Z", "fill", ctxt.neumeLineColor, "class", "bracket")
  end
})
local cubicTurningPoints
cubicTurningPoints = function(p0, p1, p2, p3)
  local a = -p0 + 3 * p1 - 3 * p2 + p3
  local b = 2 * (p0 - 2 * p1 + p2)
  local c = p1 - p0
  local roots = { }
  if math.abs(a) < 1e-9 then
    if math.abs(b) < 1e-9 then
      roots = { }
    else
      roots = {
        -c / b
      }
    end
  else
    local discriminant = b * b - 4 * a * c
    if discriminant < 0 then
      return { }
    end
    local root = math.sqrt(discriminant)
    roots = {
      (-b - root) / (2 * a),
      (-b + root) / (2 * a)
    }
  end
  local out = { }
  for _index_0 = 1, #roots do
    local t = roots[_index_0]
    if t > 0 and t < 1 then
      out[#out + 1] = t
    end
  end
  return out
end
local slurPointOnNote
slurPointOnNote = function(ctxt, note, mark)
  local shift = ((function()
    if mark.shift == 0 then
      return 0
    elseif mark.shift == 1 then
      return 1
    else
      return 0.5
    end
  end)())
  local x = note.neume.bounds.x + note.bounds:right() - shift * ctxt.staffInterval
  local y = ctxt:calculateHeightFromStaffPosition(note.staffPosition + ((function()
    if mark.isAbove then
      return 0.904
    else
      return -1.375
    end
  end)()))
  return {
    x = x,
    y = y
  }
end
local Slur = oop.extend(SvgShape, {
  svgTag = "path",
  init = function(self, ctxt, x0, y0, x1, y1, isAbove)
    ChantLayoutElement.init(self)
    self.isAbove = isAbove
    self.start = {
      x = x0,
      y = y0
    }
    self["end"] = {
      x = x1,
      y = y1
    }
    local c1, c2
    do
      local _obj_0 = self:getControlPoints(ctxt, true)
      c1, c2 = _obj_0[1], _obj_0[2]
    end
    local ts = {
      0,
      1
    }
    local _list_0 = cubicTurningPoints(x0, c1.x, c2.x, x1)
    for _index_0 = 1, #_list_0 do
      local t = _list_0[_index_0]
      ts[#ts + 1] = t
    end
    local _list_1 = cubicTurningPoints(y0, c1.y, c2.y, y1)
    for _index_0 = 1, #_list_1 do
      local t = _list_1[_index_0]
      ts[#ts + 1] = t
    end
    local xs = { }
    local ys = { }
    for _index_0 = 1, #ts do
      local t = ts[_index_0]
      local p = self:pointOnOuterCurve(ctxt, t)
      xs[#xs + 1] = p.x
      ys[#ys + 1] = p.y
    end
    local pen = self:getPenWidth(ctxt) / 2
    self.bounds.x = js.jsmin(unpack(xs))
    self.bounds.y = js.jsmin(unpack(ys)) - pen
    self.bounds.width = js.jsmax(unpack(xs)) - self.bounds.x
    self.bounds.height = js.jsmax(unpack(ys)) + pen - self.bounds.y
  end,
  getControlPoints = function(self, ctxt, outer)
    local length = js.jshypot(self["end"].x - self.start.x, self["end"].y - self.start.y)
    if length == 0 then
      length = 1
    end
    local ux = (self["end"].x - self.start.x) / length
    local uy = (self["end"].y - self.start.y) / length
    local direction
    if self.isAbove then
      direction = 1
    else
      direction = -1
    end
    local nx = uy * direction
    local ny = -ux * direction
    local offset = ((function()
      if outer then
        return 0.22
      else
        return 0.2
      end
    end)()) * (1000 / 157.5) * ctxt.staffInterval
    local out = { }
    local _list_0 = {
      0.3,
      0.7
    }
    for _index_0 = 1, #_list_0 do
      local t = _list_0[_index_0]
      out[#out + 1] = {
        x = self.start.x + t * length * ux + offset * nx,
        y = self.start.y + t * length * uy + offset * ny
      }
    end
    return out
  end,
  pointOnOuterCurve = function(self, ctxt, t)
    local c1, c2
    do
      local _obj_0 = self:getControlPoints(ctxt, true)
      c1, c2 = _obj_0[1], _obj_0[2]
    end
    local bezier
    bezier = function(p0, p1, p2, p3)
      return (1 - t) ^ 3 * p0 + 3 * (1 - t) ^ 2 * t * p1 + 3 * (1 - t) * t ^ 2 * p2 + t ^ 3 * p3
    end
    return {
      x = bezier(self.start.x, c1.x, c2.x, self["end"].x),
      y = bezier(self.start.y, c1.y, c2.y, self["end"].y)
    }
  end,
  getPenWidth = function(self, ctxt)
    return 0.074 * ctxt.staffInterval
  end,
  getSvgProps = function(self, ctxt)
    local c1, c2
    do
      local _obj_0 = self:getControlPoints(ctxt, false)
      c1, c2 = _obj_0[1], _obj_0[2]
    end
    local d1, d2
    do
      local _obj_0 = self:getControlPoints(ctxt, true)
      d1, d2 = _obj_0[1], _obj_0[2]
    end
    local point
    point = function(p)
      return js.tofixed(p.x, 2) .. " " .. js.tofixed(p.y, 2)
    end
    local first = { }
    local _list_0 = {
      c1,
      c2,
      self["end"]
    }
    for _index_0 = 1, #_list_0 do
      local p = _list_0[_index_0]
      first[#first + 1] = point(p)
    end
    local second = { }
    local _list_1 = {
      d2,
      d1,
      self.start
    }
    for _index_0 = 1, #_list_1 do
      local p = _list_1[_index_0]
      second[#second + 1] = point(p)
    end
    return A("d", "M " .. point(self.start) .. " C " .. table.concat(first, " ") .. " C " .. table.concat(second, " ") .. " Z", "fill", ctxt.neumeLineColor, "stroke", ctxt.neumeLineColor, "stroke-width", self:getPenWidth(ctxt), "stroke-linejoin", "round", "class", "slur")
  end
})
Slur.cubicTurningPoints = cubicTurningPoints
Slur.pointOnNote = slurPointOnNote
local BraceShape = {
  RoundBrace = 0,
  CurlyBrace = 1,
  AccentedCurlyBrace = 2
}
local BraceAttachment = {
  Left = 0,
  Right = 1
}
local BracePoint = oop.extend(ChantLayoutElement, {
  init = function(self, note, isAbove, shape, attachment)
    ChantLayoutElement.init(self)
    self.note = note
    self.isAbove = isAbove
    self.shape = shape
    self.attachment = attachment
  end,
  getAttachmentX = function(self, note)
    if note == nil then
      note = self.note
    end
    if self.attachment == BraceAttachment.Left then
      return (((function()
        if note.neume then
          return note.neume.bounds.x
        else
          return 0
        end
      end)())) + note.bounds.x
    else
      return (((function()
        if note.neume then
          return note.neume.bounds.x
        else
          return 0
        end
      end)())) + note.bounds:right()
    end
  end
})
return {
  Accent = Accent,
  MusicaFicta = MusicaFicta,
  HorizontalEpisemaAlignment = HorizontalEpisemaAlignment,
  HorizontalEpisema = HorizontalEpisema,
  Ictus = Ictus,
  Mora = Mora,
  NoteBracket = NoteBracket,
  Slur = Slur,
  BracePoint = BracePoint,
  BraceShape = BraceShape,
  BraceAttachment = BraceAttachment,
  ledgerLinePosition = ledgerLinePosition,
  cubicTurningPoints = cubicTurningPoints,
  isInclinatumGlyph = isInclinatumGlyph
}
