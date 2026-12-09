local js = require("exsurge.js")
local oop = require("exsurge.oop")
local core = require("exsurge.core")
local Rect, Step
Rect, Step = core.Rect, core.Step
local D = require("exsurge.drawing")
local ChantNotationElement, DividerLineVisualizer, GlyphCode, GlyphVisualizer, RoundBraceVisualizer
ChantNotationElement, DividerLineVisualizer, GlyphCode, GlyphVisualizer, RoundBraceVisualizer = D.ChantNotationElement, D.DividerLineVisualizer, D.GlyphCode, D.GlyphVisualizer, D.RoundBraceVisualizer
local addInParentheses
addInParentheses = function(ctxt, notation, sign, drawnOffset)
  if drawnOffset == nil then
    drawnOffset = 0
  end
  local middle = sign.bounds.y + sign.bounds.height / 2
  local height = math.max(sign.bounds.height, ctxt.staffInterval * 1.5)
  local gap = ctxt.staffInterval / 8
  local make
  make = function(glyphCode)
    local parenthesis = GlyphVisualizer.new(ctxt, glyphCode)
    parenthesis.scale = height / (parenthesis.glyph.bounds.height * ctxt.glyphScaling)
    parenthesis:setGlyph(ctxt, glyphCode)
    parenthesis.bounds.y = middle - parenthesis.bounds.height / 2
    return parenthesis
  end
  local open = make(GlyphCode.OpenParenthesis)
  local close = make(GlyphCode.CloseParenthesis)
  open.bounds.x = sign.bounds.x + drawnOffset
  sign.bounds.x = open.bounds:right() + gap - drawnOffset
  close.bounds.x = sign.bounds:right() + drawnOffset + gap
  notation:addVisualizer(open)
  notation:addVisualizer(sign)
  notation:addVisualizer(close)
  return {
    x1 = open.bounds.x,
    x2 = close.bounds:right()
  }
end
local addHighBar
addHighBar = function(ctxt, divider, sign, drawnOffset)
  if drawnOffset == nil then
    drawnOffset = 0
  end
  local extent = {
    x1 = sign.bounds.x + drawnOffset,
    x2 = sign.bounds:right() + drawnOffset
  }
  if divider.parenthesized then
    extent = addInParentheses(ctxt, divider, sign, drawnOffset)
  else
    divider:addVisualizer(sign)
  end
  if divider.high then
    divider.ledgerLineExtent = extent
  end
end
local Custos = oop.extend(ChantNotationElement, {
  className = "Custos",
  init = function(self, auto)
    if auto == nil then
      auto = false
    end
    ChantNotationElement.init(self)
    self.auto = auto
    self.staffPosition = 2
  end,
  performLayout = function(self, ctxt)
    ChantNotationElement.performLayout(self, ctxt)
    if self.auto then
      local neume = ctxt:findNextNeume()
      if neume then
        self.staffPosition = getmetatable(self).automaticStaffPosition(ctxt.activeClef, neume.notes[1].pitch, ctxt.staffLineCount)
      else
        self.staffPosition = 2
      end
    end
    local glyph = GlyphVisualizer.new(ctxt, getmetatable(self).getGlyphCode(self.staffPosition, ctxt.staffLineCount))
    glyph:setStaffPosition(ctxt, self.staffPosition)
    self:addVisualizer(glyph)
    return self:finishLayout(ctxt)
  end,
  resetDependencies = function(self)
    if self.auto then
      self.needsLayout = true
    end
  end
})
Custos.automaticStaffPosition = function(clef, pitch, staffLineCount)
  local staffPosition = clef:pitchToStaffPosition(pitch)
  while staffPosition < -2 do
    staffPosition = staffPosition + 7
  end
  while staffPosition > 2 * staffLineCount + 2 do
    staffPosition = staffPosition - 7
  end
  return staffPosition
end
Custos.getGlyphCode = function(staffPosition, staffLineCount)
  if staffLineCount == nil then
    staffLineCount = 4
  end
  if staffPosition <= staffLineCount * 2 - 2 then
    if math.abs(js.jsmod(staffPosition, 2)) == 1 then
      return GlyphCode.CustosLong
    else
      return GlyphCode.CustosShort
    end
  else
    if math.abs(js.jsmod(staffPosition, 2)) == 1 then
      return GlyphCode.CustosDescLong
    else
      return GlyphCode.CustosDescShort
    end
  end
end
local Divider = oop.extend(ChantNotationElement, {
  className = "Divider",
  init = function(self, withCarryover, high)
    ChantNotationElement.init(self)
    if withCarryover == nil then
      withCarryover = false
    end
    if high == nil then
      high = false
    end
    self.isDivider = true
    self.hasCarryover = withCarryover or false
    self.hasVerticalEpisema = false
    self.high = high
    self.resetsAccidentals = true
  end,
  performLayout = function(self, ctxt)
    ChantNotationElement.performLayout(self, ctxt)
    self.ledgerLineExtent = nil
    if self.hasCarryover then
      local top = ctxt.staffLineCount * 2 + ((function()
        if self.high then
          return 2
        else
          return 0
        end
      end)())
      local y = ctxt:calculateHeightFromStaffPosition(top)
      return self:addVisualizer(RoundBraceVisualizer.new(ctxt, -ctxt.staffInterval * 1.5, ctxt.staffInterval * 1.5, y, true))
    end
  end,
  finishLayout = function(self, ctxt)
    if self.hasVerticalEpisema then
      local episema = GlyphVisualizer.new(ctxt, GlyphCode.VerticalEpisemaBelow)
      episema:setStaffPosition(ctxt, 0)
      episema.bounds.x = self.origin.x - episema.origin.x
      episema.bounds.y = episema.bounds.y - (ctxt.staffInterval * 0.2)
      self:addVisualizer(episema)
    end
    return ChantNotationElement.finishLayout(self, ctxt)
  end
})
local QuarterBar = oop.extend(Divider, {
  className = "QuarterBar",
  performLayout = function(self, ctxt)
    Divider.performLayout(self, ctxt)
    local top = ctxt.staffLineCount * 2 + ((function()
      if self.high then
        return 2
      else
        return 0
      end
    end)())
    addHighBar(ctxt, self, DividerLineVisualizer.new(ctxt, top - 2, top, self))
    self.origin.x = self.bounds.width / 2
    return self:finishLayout(ctxt)
  end
})
local DivisioMinimis = oop.extend(Divider, {
  className = "DivisioMinimis",
  performLayout = function(self, ctxt)
    Divider.performLayout(self, ctxt)
    local line = ctxt.staffLineCount * 2 - 1 + ((function()
      if self.high then
        return 2
      else
        return 0
      end
    end)())
    addHighBar(ctxt, self, DividerLineVisualizer.new(ctxt, line + 0.5, line + 1.5, self))
    self.origin.x = self.bounds.width / 2
    return self:finishLayout(ctxt)
  end
})
local HalfBar = oop.extend(Divider, {
  className = "HalfBar",
  performLayout = function(self, ctxt)
    Divider.performLayout(self, ctxt)
    local offset
    if ctxt.staffLineCount == 2 then
      offset = 1.5
    else
      offset = 2
    end
    self:addVisualizer(DividerLineVisualizer.new(ctxt, offset, ctxt.staffLineCount * 2 - offset, self))
    self.origin.x = self.bounds.width / 2
    return self:finishLayout(ctxt)
  end
})
local FullBar = oop.extend(Divider, {
  className = "FullBar",
  init = function(self, withCarryover, dotted)
    if withCarryover == nil then
      withCarryover = false
    end
    if dotted == nil then
      dotted = false
    end
    Divider.init(self, withCarryover)
    self.dotted = dotted
  end,
  performLayout = function(self, ctxt)
    Divider.performLayout(self, ctxt)
    local top = ctxt.staffLineCount * 2 - 1
    if self.dotted then
      local center = 0.75
      while center < top + 0.5 do
        self:addVisualizer(DividerLineVisualizer.new(ctxt, center - 0.125, center + 0.125, self))
        center = center + 0.5
      end
    else
      self:addVisualizer(DividerLineVisualizer.new(ctxt, 1, top, self))
    end
    self.origin.x = self.bounds.width / 2
    return self:finishLayout(ctxt)
  end
})
local InsertionCursor = oop.extend(Divider, {
  className = "InsertionCursor",
  performLayout = function(self, ctxt)
    Divider.performLayout(self, ctxt)
    self.cssClass = "InsertionCursor"
    self:addVisualizer(DividerLineVisualizer.new(ctxt, 0, ctxt.staffLineCount * 2))
    self.origin.x = self.bounds.width / 2
    self.bounds.width = 0
    self.bounds.height = 0
    return self:finishLayout(ctxt)
  end
})
local DominicanBar = oop.extend(Divider, {
  className = "DominicanBar",
  init = function(self, staffPosition)
    Divider.init(self)
    local parity = js.jsmod(staffPosition + 1, 2)
    self.staffPosition = staffPosition - 2 * parity
  end,
  performLayout = function(self, ctxt)
    Divider.performLayout(self, ctxt)
    self:addVisualizer(DividerLineVisualizer.new(ctxt, self.staffPosition, self.staffPosition + 3, self))
    self.origin.x = self.bounds.width / 2
    return self:finishLayout(ctxt)
  end
})
local DoubleBar = oop.extend(Divider, {
  className = "DoubleBar",
  performLayout = function(self, ctxt)
    Divider.performLayout(self, ctxt)
    local top = ctxt.staffLineCount * 2 - 1
    local line0 = DividerLineVisualizer.new(ctxt, 1, top, self)
    line0.bounds.x = 0
    self:addVisualizer(line0)
    local line1 = DividerLineVisualizer.new(ctxt, 1, top, self)
    line1.bounds.x = ctxt.intraNeumeSpacing * 2 - line1.bounds.width
    self:addVisualizer(line1)
    self.origin.x = self.bounds.width / 2
    return self:finishLayout(ctxt)
  end
})
local AccidentalType = {
  Flat = -1,
  Natural = 0,
  Sharp = 1
}
local Accidental = oop.extend(ChantNotationElement, {
  className = "Accidental",
  init = function(self, staffPosition, accidentalType, soft)
    ChantNotationElement.init(self)
    if soft == nil then
      soft = false
    end
    self.isAccidental = true
    self.keepWithNext = true
    self.staffPosition = staffPosition
    self.accidentalType = accidentalType
    self.soft = soft
    self.hidden = false
  end,
  performLayout = function(self, ctxt)
    ChantNotationElement.performLayout(self, ctxt)
    if self.hidden then
      self.calculatedTrailingSpace = 0
      self.bounds = Rect.new(0, ctxt:calculateHeightFromStaffPosition(self.staffPosition), 0, 0)
    elseif self.parenthesized then
      addInParentheses(ctxt, self, self:createGlyphVisualizer(ctxt))
    else
      self:addVisualizer(self:createGlyphVisualizer(ctxt))
    end
    return self:finishLayout(ctxt)
  end,
  setHidden = function(self, ctxt, hidden)
    if self.hidden == hidden then
      return 
    end
    self.hidden = hidden
    return self:performLayout(ctxt)
  end,
  createGlyphVisualizer = function(self, ctxt)
    local glyphCode = GlyphCode.Flat
    local _exp_0 = self.accidentalType
    if AccidentalType.Natural == _exp_0 then
      glyphCode = GlyphCode.Natural
    elseif AccidentalType.Sharp == _exp_0 then
      glyphCode = GlyphCode.Sharp
    else
      glyphCode = GlyphCode.Flat
    end
    local glyph = GlyphVisualizer.new(ctxt, glyphCode)
    glyph:setStaffPosition(ctxt, self.staffPosition)
    return glyph
  end,
  adjustStep = function(self, step)
    local _exp_0 = self.accidentalType
    if AccidentalType.Flat == _exp_0 then
      if step == Step.Ti then
        return Step.Te
      end
      if step == Step.Mi then
        return Step.Me
      end
    elseif AccidentalType.Sharp == _exp_0 then
      if step == Step.Do then
        return Step.Du
      end
      if step == Step.Fa then
        return Step.Fu
      end
    elseif AccidentalType.Natural == _exp_0 then
      if step == Step.Te then
        return Step.Ti
      end
      if step == Step.Me then
        return Step.Mi
      end
      if step == Step.Du then
        return Step.Do
      end
      if step == Step.Fu then
        return Step.Fa
      end
    end
    return step
  end,
  applyToPitch = function(self, pitch)
    if self.pitch.octave ~= pitch.octave then
      return 
    end
    pitch.step = self:adjustStep(pitch.step)
  end
})
local Virgula = oop.extend(Divider, {
  className = "Virgula",
  init = function(self, withCarryover, high)
    if withCarryover == nil then
      withCarryover = false
    end
    if high == nil then
      high = false
    end
    Divider.init(self, withCarryover, high)
    self.resetsAccidentals = false
    if high then
      self.staffPosition = 9
    else
      self.staffPosition = 7
    end
  end,
  performLayout = function(self, ctxt)
    Divider.performLayout(self, ctxt)
    if self.high then
      self.staffPosition = ctxt.staffLineCount * 2 + 1
    end
    local glyph = GlyphVisualizer.new(ctxt, GlyphCode.Virgula)
    glyph:setStaffPosition(ctxt, self.staffPosition)
    addHighBar(ctxt, self, glyph, -glyph.bounds.width / 2)
    self.origin.x = self.bounds.width / 2
    return self:finishLayout(ctxt)
  end
})
return {
  Custos = Custos,
  Divider = Divider,
  QuarterBar = QuarterBar,
  DivisioMinimis = DivisioMinimis,
  HalfBar = HalfBar,
  FullBar = FullBar,
  InsertionCursor = InsertionCursor,
  DominicanBar = DominicanBar,
  DoubleBar = DoubleBar,
  Accidental = Accidental,
  AccidentalType = AccidentalType,
  Virgula = Virgula
}
