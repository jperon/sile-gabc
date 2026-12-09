local js = require("exsurge.js")
local bit = require("bit")
local LedgerLineSpecificity = {
  Supposed = 0,
  Explicit = 1,
  Drawn = 2,
  ExplicitlyDrawn = 3
}
local ledgerLineOverhang = 1.0157
local custosLedgerLineOverhang = 0.6347
local drawsLedgerLine
drawsLedgerLine = function(state)
  return js.truthy(state) and state.line and bit.band(state.specificity, LedgerLineSpecificity.Drawn) ~= 0
end
local hasDrawnLedgerLine
hasDrawnLedgerLine = function(item, isAbove)
  return js.truthy(item.ledgerLineState) and drawsLedgerLine(item.ledgerLineState[(function()
    if isAbove then
      return "above"
    else
      return "below"
    end
  end)()])
end
local isOnOrBeyond
isOnOrBeyond = function(staffPosition, ledgerLine, isAbove)
  if isAbove then
    return staffPosition >= ledgerLine - 0.9
  else
    return staffPosition <= ledgerLine + 0.9
  end
end
local isBeyond
isBeyond = function(staffPosition, ledgerLine, isAbove)
  if isAbove then
    return staffPosition > ledgerLine + 0.9
  else
    return staffPosition < ledgerLine - 0.9
  end
end
local setLedgerLine
setLedgerLine = function(state, specificity, line)
  if specificity > state.specificity then
    state.line = line
    state.specificity = specificity
  end
end
local extendsLedgerLine
extendsLedgerLine = function(item, nxt, ledgerLine, isAbove)
  if nxt.staffPosition < item.staffPosition then
    return true
  end
  if isAbove then
    return isBeyond(nxt.staffPosition, ledgerLine, true) and not isOnOrBeyond(item.staffPosition, ledgerLine, true)
  else
    return not isOnOrBeyond(nxt.staffPosition, ledgerLine, false) and isBeyond(item.staffPosition, ledgerLine, false)
  end
end
local runLedgerLines
runLedgerLines = function(items, ledgerLine, isAbove)
  local side
  if isAbove then
    side = "above"
  else
    side = "below"
  end
  local extend
  extend = function(item, nxt)
    local extended = extendsLedgerLine(item, nxt, ledgerLine, isAbove)
    if extended then
      item.ledgerLineState[side] = {
        line = true,
        specificity = LedgerLineSpecificity.Drawn
      }
    end
    return extended
  end
  local stack = { }
  local running = false
  local previous = nil
  for _index_0 = 1, #items do
    local item = items[_index_0]
    local state = item.ledgerLineState[side]
    if bit.band(state.specificity, LedgerLineSpecificity.Drawn) ~= 0 then
      if state.line then
        local after = item
        while true do
          local before = table.remove(stack)
          if not (before and extend(before, after)) then
            break
          end
          after = before
        end
        running = true
      else
        running = false
      end
      stack = { }
    elseif running then
      if not extend(item, previous) then
        stack[#stack + 1] = item
        running = false
      end
    else
      stack[#stack + 1] = item
    end
    previous = item
  end
end
local sideCode
sideCode = function(side)
  return bit.bor((function()
    if side.line then
      return 1
    else
      return 0, bit.lshift(side.specificity, 1)
    end
  end)())
end
local stateCode
stateCode = function(state)
  if not (state) then
    return -1
  end
  return bit.bor(sideCode(state.above), bit.lshift(sideCode(state.below), 8))
end
local determineLedgerLines
determineLedgerLines = function(ctxt, notations)
  local above = ctxt.staffLineCount * 2 + 1
  local below = -1
  local open = {
    above = false,
    below = false
  }
  local elements = { }
  local allItems = { }
  local owners = { }
  local previousStates = { }
  for _index_0 = 1, #notations do
    local notation = notations[_index_0]
    if not notation.continuesElement or notation.firstOfParentheses or not (notation.isNeume or notation.isAccidental) or #elements == 0 then
      elements[#elements + 1] = { }
    end
    local items = nil
    if notation.isAccidental then
      items = {
        notation
      }
    elseif notation.isNeume then
      items = notation.notes or { }
    else
      items = { }
    end
    for i = 1, #items do
      local item = items[i]
      if i > 1 and item.startsElement then
        elements[#elements + 1] = { }
      end
      allItems[#allItems + 1] = item
      owners[#owners + 1] = notation
      previousStates[#previousStates + 1] = stateCode(item.ledgerLineState)
      local note
      if notation.isNeume then
        note = item
      else
        note = nil
      end
      local lines = (note and note.customLedgerLines) or { }
      for _index_1 = 1, #lines do
        local line = lines[_index_1]
        if line.before and line.kind ~= "fixed" then
          open[(function()
            if line.isAbove then
              return "above"
            else
              return "below"
            end
          end)()] = line.kind == "start"
        end
      end
      local state = item.ledgerLineState
      if not (state) then
        state = {
          above = {
            line = false,
            specificity = LedgerLineSpecificity.Supposed
          },
          below = {
            line = false,
            specificity = LedgerLineSpecificity.Supposed
          }
        }
      end
      state.above.line = false
      state.below.line = false
      state.above.specificity = LedgerLineSpecificity.Supposed
      state.below.specificity = LedgerLineSpecificity.Supposed
      if isOnOrBeyond(item.staffPosition, above, true) then
        setLedgerLine(state.above, LedgerLineSpecificity.Drawn, true)
      elseif open.above then
        setLedgerLine(state.above, LedgerLineSpecificity.Explicit, true)
      end
      if isOnOrBeyond(item.staffPosition, below, false) then
        setLedgerLine(state.below, LedgerLineSpecificity.Drawn, true)
      elseif open.below then
        setLedgerLine(state.below, LedgerLineSpecificity.Explicit, true)
      end
      if note then
        if note.highLedgerLine ~= nil then
          setLedgerLine(state.above, LedgerLineSpecificity.Explicit, note.highLedgerLine)
        end
        if note.lowLedgerLine ~= nil then
          setLedgerLine(state.below, LedgerLineSpecificity.Explicit, note.lowLedgerLine)
        end
        if note.ledgerLineAbove ~= nil then
          setLedgerLine(state.above, LedgerLineSpecificity.ExplicitlyDrawn, note.ledgerLineAbove)
        end
        if note.ledgerLineBelow ~= nil then
          setLedgerLine(state.below, LedgerLineSpecificity.ExplicitlyDrawn, note.ledgerLineBelow)
        end
      end
      item.ledgerLineState = state
      elements[#elements][#elements[#elements] + 1] = item
      for _index_1 = 1, #lines do
        local line = lines[_index_1]
        if not line.before and line.kind ~= "fixed" then
          open[(function()
            if line.isAbove then
              return "above"
            else
              return "below"
            end
          end)()] = line.kind == "start"
        end
      end
    end
  end
  for _index_0 = 1, #elements do
    local items = elements[_index_0]
    runLedgerLines(items, above, true)
    runLedgerLines(items, below, false)
  end
  for i = 1, #allItems do
    if stateCode(allItems[i].ledgerLineState) ~= previousStates[i] then
      owners[i].needsLayout = true
    end
  end
end
local StemQueue = {
  OnSpaceBelowBottomLine = 0,
  OnSpaceAboveBottomLine = 1,
  OnBottomLine = 2,
  OnLineAboveBottomLine = 3
}
local stemQueue
stemQueue = function(note, queueNote, adjustment)
  if queueNote == nil then
    queueNote = note
  end
  if adjustment == nil then
    adjustment = 0
  end
  local position = note.staffPosition + adjustment + 2
  if position ~= js.jsround(position) then
    return nil
  end
  local lowLedgerLine = js.truthy(queueNote.ledgerLineState) and queueNote.ledgerLineState.below.line
  local _exp_0 = position
  if 0 == _exp_0 then
    return StemQueue.OnSpaceBelowBottomLine
  elseif 1 == _exp_0 then
    return StemQueue.OnBottomLine
  elseif 2 == _exp_0 then
    if lowLedgerLine then
      return StemQueue.OnSpaceAboveBottomLine
    else
      return StemQueue.OnSpaceBelowBottomLine
    end
  elseif 3 == _exp_0 then
    if lowLedgerLine then
      return StemQueue.OnLineAboveBottomLine
    else
      return StemQueue.OnBottomLine
    end
  else
    if js.jsmod(position, 2) ~= 0 then
      return StemQueue.OnLineAboveBottomLine
    else
      return StemQueue.OnSpaceAboveBottomLine
    end
  end
end
return {
  LedgerLineSpecificity = LedgerLineSpecificity,
  ledgerLineOverhang = ledgerLineOverhang,
  custosLedgerLineOverhang = custosLedgerLineOverhang,
  drawsLedgerLine = drawsLedgerLine,
  hasDrawnLedgerLine = hasDrawnLedgerLine,
  isOnOrBeyond = isOnOrBeyond,
  determineLedgerLines = determineLedgerLines,
  stateCode = stateCode,
  StemQueue = StemQueue,
  stemQueue = stemQueue
}
