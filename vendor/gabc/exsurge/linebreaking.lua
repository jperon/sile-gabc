local js = require("exsurge.js")
local R = require("exsurge.regex")
local bit = require("bit")
local CT = require("exsurge.chantconst")
local NoteShape
NoteShape = CT.NoteShape
local D = require("exsurge.drawing")
local Glyphs = require("exsurge.glyphs")
local C = require("exsurge.chant")
local ChantLineBreak, TextOnly
ChantLineBreak, TextOnly = C.ChantLineBreak, C.TextOnly
local S = require("exsurge.signs")
local Custos
Custos = S.Custos
local CL = require("exsurge.chantline")
local ChantLine, allowsCustosBefore, copyBeginningLyrics, goesBelowLyrics, isClefLineBreak, isHiddenAccidental, isTextOnlyBeforeDivider, resetNotation, startsTextOnlyLine, startsWordWithLyrics, breakableSpaceRegex, isUnbreakableBefore, noteCounts
ChantLine, allowsCustosBefore, copyBeginningLyrics, goesBelowLyrics, isClefLineBreak, isHiddenAccidental, isTextOnlyBeforeDivider, resetNotation, startsTextOnlyLine, startsWordWithLyrics, breakableSpaceRegex, isUnbreakableBefore, noteCounts = CL.ChantLine, CL.allowsCustosBefore, CL.copyBeginningLyrics, CL.goesBelowLyrics, CL.isClefLineBreak, CL.isHiddenAccidental, CL.isTextOnlyBeforeDivider, CL.resetNotation, CL.startsTextOnlyLine, CL.startsWordWithLyrics, CL.breakableSpaceRegex, CL.isUnbreakableBefore, CL.noteCounts
local LyricArray
LyricArray = D.LyricArray
local isClass
isClass = function(obj, cls)
  return type(obj) == "table" and getmetatable(obj) == cls
end
local penalties = {
  endOfWord = -100,
  endOfSyllable = -50,
  endOfElement = -50,
  afterBar = -200,
  clefChange = -200
}
local infinitePenalty = 10000
local overlongAreaPenalty = 5000
local pretolerance = 100
local tolerance = 9000
local looseness = -1
local linePenalty = 10
local adjDemerits = 10000
local infiniteBadness = 10000
local infinitelyLoose = js.jscbrt(infiniteBadness / 100)
local veryLoose = 0
local loose = 1
local decent = 2
local tight = 3
local wordStretch = 0.05 / 0.287
local barStretch = 0.22787 / 0.287
local lineEndSize = 8
local endAt = 0
local rightAt = 1
local rightWithCustosAt = 2
local reachAt = 3
local shrinkAt = 4
local stretchAt = 5
local penaltyAt = 6
local flagsAt = 7
local custosKinds = {
  "never",
  "allowed",
  "always",
  "own"
}
local custosMask = 3
local nextStartsWordFlag = 4
local raggedFlag = 8
local readFrom
readFrom = function(start)
  return math.max(0, start - 1)
end
local readTo
readTo = function(last, notationCount)
  return math.min(notationCount, last + 3)
end
local isReadUpToDate
isReadUpToDate = function(notations, startIndex, line)
  local read = line.read
  if line.toEnd ~= (startIndex + #read == #notations) or startIndex + #read > #notations then
    return false
  end
  for k = 1, #read do
    local notation = notations[startIndex + k]
    if notation ~= read[k] or notation.layoutId ~= line.layoutIds[k] then
      return false
    end
  end
  local ends = line.translationEnds
  local k = 1
  while k <= #ends do
    if ends[k].translationText[1].endNeume ~= ends[k + 1] then
      return false
    end
    k = k + 2
  end
  return true
end
local contextState = {
  currNotationIndex = true,
  textMetricsCacheSize = true,
  minLyricWordSpacingRatio = true
}
local layoutSettings
layoutSettings = function(score, ctxt)
  local settings = {
    "useDropCap=" .. js.jsstring(score.useDropCap)
  }
  for key, value in pairs(ctxt) do
    if type(value) ~= "table" and type(value) ~= "function" and not contextState[key] then
      settings[#settings + 1] = key .. "=" .. js.jsstring(value)
    end
  end
  return table.concat(settings, ";")
end
local trialLines = setmetatable({ }, {
  __mode = "k"
})
local cloneStretch
cloneStretch = function(stretch)
  return {
    prev = stretch.prev,
    prevLyrics = {
      unpack(stretch.prevLyrics)
    },
    accidental = stretch.accidental,
    sum = stretch.sum,
    custos = stretch.custos,
    sumWithoutCustos = stretch.sumWithoutCustos
  }
end
local copyList
copyList = function(list)
  return {
    unpack(list)
  }
end
local LineBreaker = { }
LineBreaker.__index = LineBreaker
LineBreaker.new = function(score, ctxt, width)
  return setmetatable({
    score = score,
    ctxt = ctxt,
    width = width,
    extraLines = 2,
    plannedEnds = { },
    lineEnds = { },
    touchedFrom = math.huge
  }, LineBreaker)
end
LineBreaker.plannedEnd = function(self, lineIndex, start)
  local key = lineIndex .. ":" .. start
  if self.plannedEnds[key] == nil and not (lineIndex == 0 and start == 0 and self:planAgain()) then
    local activeClef = self.ctxt.activeClef
    local ok, err = pcall(function()
      return self:plan(lineIndex, start)
    end)
    self.ctxt.activeClef = activeClef
    if not (ok) then
      error(err)
    end
  end
  return self.plannedEnds[key]
end
LineBreaker.planAgain = function(self)
  local cache = self:getTrialLines()
  local score = self.score
  local notations = score.notations
  local extent = self:getLineExtent(0, 0)
  local key = table.concat({
    js.numstr(self.width),
    js.numstr(extent.staffLeft) .. "," .. js.numstr(extent.paddingLeft) .. "," .. js.numstr(extent.staffRight),
    js.numstr(score:linesBesideDropCap()),
    js.numstr(self.extraLines)
  }, ";")
  local translationEnds = { }
  for i, notation in ipairs(notations) do
    local endNeume = notation.translationText and notation.translationText[1] and notation.translationText[1].endNeume
    translationEnds[i] = endNeume
  end
  local same
  same = function(plan)
    if not (plan.key == key) then
      return false
    end
    if not (plan.startingClef == score.startingClef) then
      return false
    end
    if not (#plan.notations == #notations) then
      return false
    end
    for k = 1, #notations do
      local notation = notations[k]
      if not (notation == plan.notations[k] and notation.layoutId == plan.layoutIds[k] and translationEnds[k] == plan.translationEnds[k]) then
        return false
      end
    end
    return true
  end
  local plan = nil
  local _list_0 = cache.plans
  for _index_0 = 1, #_list_0 do
    local candidate = _list_0[_index_0]
    if same(candidate) then
      plan = candidate
      break
    end
  end
  if plan then
    self.plannedEnds = plan.plannedEnds
    return true
  end
  local kept = { }
  local _list_1 = cache.plans
  for _index_0 = 1, #_list_1 do
    local candidate = _list_1[_index_0]
    if candidate.key ~= key then
      kept[#kept + 1] = candidate
    end
  end
  if #kept >= 1 then
    kept = {
      kept[#kept]
    }
  end
  kept[#kept + 1] = {
    key = key,
    startingClef = score.startingClef,
    notations = copyList(notations),
    layoutIds = (function()
      local _accum_0 = { }
      local _len_0 = 1
      for _index_0 = 1, #notations do
        local notation = notations[_index_0]
        _accum_0[_len_0] = notation.layoutId
        _len_0 = _len_0 + 1
      end
      return _accum_0
    end)(),
    translationEnds = translationEnds,
    plannedEnds = self.plannedEnds
  }
  cache.plans = kept
  return false
end
LineBreaker.plan = function(self, lineIndex, start)
  local final = nil
  local reached = nil
  local _list_0 = {
    pretolerance,
    tolerance,
    math.huge
  }
  for _index_0 = 1, #_list_0 do
    local threshold = _list_0[_index_0]
    local result = self:findBreaks(lineIndex, start, threshold)
    local best, bestLooser, farthest = result.best, result.bestLooser, result.farthest
    reached = farthest
    if best then
      final = (bestLooser or best)
    end
    if bestLooser or (best and threshold >= tolerance) then
      break
    end
  end
  local node = final or reached
  local path = { }
  while node and node.previous do
    table.insert(path, 1, node)
    node = node.previous
  end
  local previousEnd = start
  for _index_0 = 1, #path do
    local node = path[_index_0]
    self.plannedEnds[node.previous.line .. ":" .. previousEnd] = node.position
    previousEnd = node.position
  end
end
LineBreaker.findBreaks = function(self, lineIndex, start, threshold)
  local notations = self.score.notations
  local nodes = { }
  local startNode = {
    position = start,
    line = lineIndex,
    fitness = decent,
    demerits = 0,
    previous = nil
  }
  nodes[start + 1] = {
    startNode
  }
  local farthest = startNode
  local besideDropCap = self.score:linesBesideDropCap()
  local position = start
  while position < #notations do
    local here = nodes[position + 1]
    if here then
      nodes[position + 1] = nil
      local fewestLines = math.huge
      local leastDemerits = { }
      local fits = { }
      local fitted = nil
      for _index_0 = 1, #here do
        local node = here[_index_0]
        if node.line >= besideDropCap then
          fewestLines = math.min(fewestLines, node.line)
          local least = leastDemerits[node.fitness]
          if not least or node.demerits < least.demerits then
            leastDemerits[node.fitness] = node
          end
        end
      end
      for _index_0 = 1, #here do
        local _continue_0 = false
        repeat
          local node = here[_index_0]
          if node.line >= besideDropCap and node.line > fewestLines + self.extraLines then
            local close = false
            for _, least in pairs(leastDemerits) do
              if math.abs(node.line - least.line) <= self.extraLines then
                close = true
                break
              end
            end
            if not (close) then
              _continue_0 = true
              break
            end
          end
          if node.position > farthest.position or (node.position == farthest.position and node.demerits < farthest.demerits) then
            farthest = node
          end
          local lineEnds = self:getLineEnds(node.line, position)
          if lineEnds ~= fitted then
            fitted = lineEnds
            fits = self:fitLineEnds(position, lineEnds, threshold)
          end
          local f = 1
          while f <= #fits do
            local endIndex = fits[f]
            local fitness = fits[f + 1]
            local demerits = fits[f + 2]
            if math.abs(fitness - node.fitness) > 1 then
              demerits = demerits + adjDemerits
            end
            if endIndex == #notations and position > 0 and not self:startsWord(position) then
              demerits = demerits + self.ctxt.finalHyphenDemerits
            end
            demerits = node.demerits + demerits
            local lineIndexThere = node.line + 1
            local there = nodes[endIndex + 1]
            if not (there) then
              there = { }
              nodes[endIndex + 1] = there
            end
            local k = 1
            while k <= #there and (there[k].line ~= lineIndexThere or there[k].fitness ~= fitness) do
              k = k + 1
            end
            if k > #there or demerits < there[k].demerits then
              there[k] = {
                position = endIndex,
                line = lineIndexThere,
                fitness = fitness,
                demerits = demerits,
                previous = node
              }
            end
            f = f + 3
          end
          _continue_0 = true
        until true
        if not _continue_0 then
          break
        end
      end
    end
    position = position + 1
  end
  local ends = nodes[#notations + 1] or { }
  local best = nil
  local bestLooser = nil
  for _index_0 = 1, #ends do
    local node = ends[_index_0]
    if not best or node.demerits < best.demerits then
      best = node
    end
  end
  for _index_0 = 1, #ends do
    local node = ends[_index_0]
    if node.line - best.line == looseness and (not bestLooser or node.demerits < bestLooser.demerits) then
      bestLooser = node
    end
  end
  return {
    best = best,
    bestLooser = bestLooser,
    farthest = farthest
  }
end
LineBreaker.fit = function(self, ends, k, hasCustos, threshold)
  local flags = ends[k + flagsAt]
  local badness = nil
  local fitness = nil
  local space = self.width - ends[k + ((function()
    if hasCustos then
      return rightWithCustosAt
    else
      return rightAt
    end
  end)())]
  if math.abs(space) < 0.5 then
    space = 0
  end
  if space >= 0 then
    local stretch = ends[k + stretchAt]
    if hasCustos and bit.band(flags, nextStartsWordFlag) ~= 0 then
      stretch = stretch + (wordStretch * self.ctxt.staffInterval)
    end
    if bit.band(flags, raggedFlag) ~= 0 or space == 0 then
      badness = 0
    elseif stretch <= 0 then
      badness = infiniteBadness
    else
      badness = math.min(infiniteBadness, 100 * (space / stretch) ^ 3)
    end
    if threshold == math.huge and badness >= infiniteBadness then
      local loosest = infinitelyLoose * math.max(stretch, wordStretch * self.ctxt.staffInterval)
      badness = infiniteBadness * math.max(1, space / loosest)
    end
    if badness > 99 then
      fitness = veryLoose
    elseif badness > 12 then
      fitness = loose
    else
      fitness = decent
    end
  else
    local shrink = ends[k + shrinkAt]
    if -space > shrink then
      return nil
    end
    badness = 100 * (-space / shrink) ^ 3
    if badness > 12 then
      fitness = tight
    else
      fitness = decent
    end
  end
  if badness > threshold then
    return nil
  end
  return {
    badness = badness,
    fitness = fitness
  }
end
LineBreaker.fitLineEnds = function(self, start, ends, threshold)
  local fits = { }
  local k = 1
  while k <= #ends and not (ends[k + reachAt] > self.width) do
    local _continue_0 = false
    repeat
      local endIndex = start + ends[k + endAt]
      local penalty = ends[k + penaltyAt]
      if penalty > -infinitePenalty then
        local blocked = self:isBlockedAt(endIndex)
        if blocked == true then
          k = k + lineEndSize
          _continue_0 = true
          break
        end
        if blocked == "overlongArea" then
          penalty = penalty + overlongAreaPenalty
        end
      end
      local fit = self:fit(ends, k, self:hasCustos(bit.band(ends[k + flagsAt], custosMask), endIndex), threshold)
      if not (fit) then
        k = k + lineEndSize
        _continue_0 = true
        break
      end
      local demerits = linePenalty + fit.badness
      if demerits >= 10000 and threshold < math.huge then
        demerits = 100000000
      else
        demerits = demerits * demerits
      end
      if penalty > 0 then
        demerits = demerits + (penalty * penalty)
      elseif penalty > -infinitePenalty then
        demerits = demerits - (penalty * penalty)
      end
      fits[#fits + 1] = endIndex
      fits[#fits + 1] = fit.fitness
      fits[#fits + 1] = demerits
      k = k + lineEndSize
      _continue_0 = true
    until true
    if not _continue_0 then
      break
    end
  end
  return fits
end
LineBreaker.getLineExtent = function(self, lineIndex, start)
  local score = self.score
  if start == 0 then
    lineIndex = 0
  end
  local extent = score:lineExtent(self.ctxt, lineIndex, self.width)
  local paddingLeft
  if lineIndex == 0 and score.dropCap then
    paddingLeft = (extent.left - score.dropCap.bounds.width) / 2
  else
    paddingLeft = 0
  end
  return {
    staffLeft = extent.left,
    paddingLeft = paddingLeft,
    staffRight = extent.right
  }
end
LineBreaker.getLineEnds = function(self, lineIndex, start)
  local extent = self:getLineExtent(lineIndex, start)
  local k = 1
  while k <= #self.lineEnds do
    local other = self.lineEnds[k].extent
    if other.staffLeft == extent.staffLeft and other.paddingLeft == extent.paddingLeft and other.staffRight == extent.staffRight then
      break
    end
    k = k + 1
  end
  if k > #self.lineEnds then
    self.lineEnds[#self.lineEnds + 1] = {
      extent = extent,
      ends = { }
    }
  end
  local ends = self.lineEnds[k].ends
  if not (ends[start + 1]) then
    ends[start + 1] = self:getTrialLine(start, extent).ends
  end
  return ends[start + 1]
end
LineBreaker.getTrialLine = function(self, start, extent)
  local cache = self:getTrialLines()
  local notation = self.score.notations[start + 1]
  local lines = cache.lines[notation] or { }
  for k = #lines, 1, -1 do
    local line = lines[k]
    if line.staffLeft == extent.staffLeft and line.paddingLeft == extent.paddingLeft and line.narrowest <= self.width and self.width <= line.widest and self:isUpToDate(line, start) then
      return line
    end
  end
  local laidOut = self:layOutLineFrom(start, extent)
  local kept = { }
  for _index_0 = 1, #lines do
    local line = lines[_index_0]
    if line.staffLeft ~= extent.staffLeft or line.paddingLeft ~= extent.paddingLeft or line.narrowest < laidOut.narrowest or line.widest > laidOut.widest then
      kept[#kept + 1] = line
    end
  end
  if #kept > 3 then
    local trimmed = { }
    for i = #kept - 2, #kept do
      trimmed[#trimmed + 1] = kept[i]
    end
    kept = trimmed
  end
  kept[#kept + 1] = laidOut
  cache.lines[notation] = kept
  return laidOut
end
LineBreaker.isUpToDate = function(self, line, start)
  if not (isReadUpToDate(self.score.notations, readFrom(start), line)) then
    return false
  end
  local clef = self:clefAt(start)
  return clef == line.clef and clef.layoutId == line.clefLayoutId
end
LineBreaker.getTrialLines = function(self)
  if not (self.trialLines) then
    local settings = self:getSettings()
    local notations = self.score.notations
    self.trialLines = trialLines[self.score]
    if not (self.trialLines and self.trialLines.settings == settings) then
      self.trialLines = {
        settings = settings,
        lines = { },
        plans = { }
      }
      trialLines[self.score] = self.trialLines
    end
    for notation in pairs(self.trialLines.lines) do
      local index = notation.notationIndex
      if index == nil or notations[index + 1] ~= notation then
        self.trialLines.lines[notation] = nil
      end
    end
  end
  return self.trialLines
end
LineBreaker.getSettings = function(self)
  return layoutSettings(self.score, self.ctxt)
end
LineBreaker.layOutLineFrom = function(self, start, extent)
  self.touchedFrom = math.min(self.touchedFrom, start - 1)
  local ctxt = self.ctxt
  local score = self.score
  local notations = score.notations
  local ends = { }
  local line = ChantLine.new(score)
  line.notationsStartIndex = start
  line.staffLeft = extent.staffLeft
  line.paddingLeft = extent.paddingLeft
  line.staffRight = extent.staffRight
  line.extraTextOnlyIndex = nil
  line.extraTextOnlyLyricIndex = 0
  local beginningLyrics
  if start > 0 then
    beginningLyrics = copyBeginningLyrics(ctxt, notations[start])
  else
    beginningLyrics = nil
  end
  local i = start
  local clef = self:clefAt(start)
  ctxt.activeClef = clef
  local startsWithClefChange = clef == notations[i + 1]
  if startsWithClefChange then
    if self:isClefLineBreak(i) then
      i = i + 1
    end
    i = i + 1
    line.notationsStartIndex = i
  end
  line.startingClef = ctxt.activeClef:clone()
  line.startingClef:performLayout(ctxt)
  if ctxt.clefVisibility ~= "visible" and not startsWithClefChange then
    line.startingClef:hide(ctxt)
  end
  line.startingClef.bounds.x = line.staffLeft
  local curr = line.startingClef
  if beginningLyrics then
    LyricArray.setNotation(beginningLyrics, curr)
  end
  if curr:hasLyrics() then
    LyricArray.mergeIn(line.lastLyrics, curr.lyrics)
  end
  local condensableSpaces = {
    sum = 0
  }
  local stretch = {
    prev = nil,
    prevLyrics = { },
    accidental = nil,
    sum = 0,
    custos = nil,
    sumWithoutCustos = 0
  }
  local prevNeume = curr
  local translationStart = nil
  local reach = -math.huge
  local laidOut = start - 1
  local widest = math.huge
  local fitted = false
  local translationEnds = { }
  local addLineEnd
  addLineEnd = function(endIndex, penalty, ragged)
    return self:addLineEnd(ends, start, line, endIndex, condensableSpaces.sum, reach, stretch, penalty, ragged)
  end
  local beforeTextOnly = nil
  local beforeTextOnlyRun = nil
  while i < #notations do
    local _continue_0 = false
    repeat
      if not (isHiddenAccidental(curr) or isClass(curr, TextOnly)) then
        prevNeume = curr
      end
      curr = notations[i + 1]
      local below = line.extraTextOnlyIndex ~= nil
      if line.numNotationsOnLine > 0 then
        if self:isClefLineBreak(i) then
          line.clefLineBreak = notations[i + 2]
          addLineEnd(i, -infinitePenalty, not line.clefLineBreak.justify)
          break
        end
        if not (below and isClass(curr, TextOnly)) then
          local penalty = self:getPenalty(i, translationStart)
          if penalty < infinitePenalty then
            addLineEnd(i, penalty, false)
          end
        end
        if below and not isClass(curr, TextOnly) and not isClass(curr, ChantLineBreak) and not isClass(curr, Custos) and curr:hasLyrics() then
          break
        end
      end
      resetNotation(ctxt, curr)
      line:repeatVerseNumbers(ctxt, i)
      if curr.isAccidental and curr.soft then
        curr:setHidden(ctxt, not line:isSoftAccidentalVisible(i))
      elseif curr.isNeume then
        line:spaceNeumeBeforeSoftAccidental(ctxt, i)
      end
      if isClass(curr, TextOnly) and not below and ctxt.useExtraTextOnly then
        beforeTextOnly = {
          index = i,
          condensable = #condensableSpaces,
          condensableSum = condensableSpaces.sum,
          stretch = cloneStretch(stretch),
          lastLyrics = copyList(line.lastLyrics),
          reach = reach,
          numNotationsOnLine = line.numNotationsOnLine,
          translationStart = translationStart,
          translationEnds = #translationEnds
        }
        if not beforeTextOnlyRun or not notations[beforeTextOnlyRun.index + 1]:hasLyrics() then
          beforeTextOnlyRun = beforeTextOnly
        end
      elseif not isClass(curr, TextOnly) then
        beforeTextOnlyRun = nil
      end
      local goesBelow = not below and goesBelowLyrics(ctxt, notations, i, line.notationsStartIndex)
      local fits = true
      if isHiddenAccidental(curr) then
        curr.bounds.x = prevNeume.bounds:right() + prevNeume.calculatedTrailingSpace
      else
        fits = line:positionNotationElement(ctxt, line.lastLyrics, prevNeume, curr, ((function()
          if goesBelow then
            return line.staffRight
          else
            return math.huge
          end
        end)()), ((function()
          if below then
            return {
              sum = 0
            }
          else
            return condensableSpaces
          end
        end)()))
      end
      if isClass(curr, TextOnly) and (#curr.lyrics == 1 or goesBelow) then
        fitted = true
      end
      laidOut = i
      if goesBelow and not fits then
        local fromRun = ctxt.startExtraTextOnlyFromFirst and beforeTextOnlyRun.index ~= line.notationsStartIndex
        local restart
        if fromRun then
          restart = beforeTextOnlyRun
        else
          restart = beforeTextOnly
        end
        for j = #condensableSpaces, restart.condensable + 1, -1 do
          condensableSpaces[j] = nil
        end
        condensableSpaces.sum = restart.condensableSum
        stretch = cloneStretch(restart.stretch)
        reach = restart.reach
        line.numNotationsOnLine = restart.numNotationsOnLine
        translationStart = restart.translationStart
        for j = #translationEnds, restart.translationEnds + 1, -1 do
          translationEnds[j] = nil
        end
        line.extraTextOnlyIndex = restart.index
        line.extraTextOnlyLyricIndex = LyricArray.indexOfLyric(curr.lyrics)
        local lyricsBefore = restart.lastLyrics
        if not (fromRun) then
          lyricsBefore = { }
          local k = restart.index - 1
          while k >= line.notationsStartIndex do
            if notations[k + 1]:hasLyrics() then
              lyricsBefore = copyList(notations[k + 1].lyrics)
              break
            end
            k = k - 1
          end
        end
        line.lastLyricsBeforeTextOnly = lyricsBefore
        line.lastLyrics = { }
        i = restart.index - 1
        i = i + 1
        _continue_0 = true
        break
      end
      if curr:hasLyrics() then
        LyricArray.mergeIn(line.lastLyrics, curr.lyrics)
      end
      if translationStart and curr == translationStart.translationText[1].endNeume then
        translationStart = nil
      elseif curr.translationText and #curr.translationText > 0 and curr.translationText[1].endNeume then
        translationStart = curr
      end
      if curr.translationText and #curr.translationText > 0 then
        translationEnds[#translationEnds + 1] = curr
        translationEnds[#translationEnds + 1] = curr.translationText[1].endNeume
      end
      line.numNotationsOnLine = line.numNotationsOnLine + 1
      if not (below) then
        self:addToStretch(line, stretch, i)
      end
      if curr.isClef then
        ctxt.activeClef = curr
      end
      if isClass(curr, ChantLineBreak) then
        addLineEnd(i + 1, -infinitePenalty, not curr.justify)
        break
      end
      if isClass(curr, Custos) then
        line.custos = curr
      elseif curr.isNeume then
        line.custos = nil
      end
      if below and isClass(curr, TextOnly) then
        i = i + 1
        _continue_0 = true
        break
      end
      local right = curr.bounds:right()
      if curr:hasLyrics() then
        right = math.max(right, LyricArray.getRight(curr.lyrics, false, true))
      end
      reach = math.max(reach, right - condensableSpaces.sum)
      if reach > line.staffRight then
        widest = line.staffRight
        break
      end
      i = i + 1
      _continue_0 = true
    until true
    if not _continue_0 then
      break
    end
  end
  if i == #notations then
    addLineEnd(#notations, -infinitePenalty, true)
  end
  local fromIndex = readFrom(start)
  local to = readTo(laidOut, #notations)
  local read = { }
  for k = fromIndex + 1, to do
    read[#read + 1] = notations[k]
  end
  local layoutIds = { }
  for _index_0 = 1, #read do
    local notation = read[_index_0]
    layoutIds[#layoutIds + 1] = notation.layoutId
  end
  return {
    staffLeft = extent.staffLeft,
    paddingLeft = extent.paddingLeft,
    clef = clef,
    clefLayoutId = clef.layoutId,
    read = read,
    layoutIds = layoutIds,
    toEnd = to == #notations,
    translationEnds = translationEnds,
    widest = ((function()
      if fitted then
        return extent.staffRight
      else
        return widest
      end
    end)()),
    narrowest = ((function()
      if fitted then
        return extent.staffRight
      else
        return 0
      end
    end)()),
    ends = copyList(ends)
  }
end
LineBreaker.addToStretch = function(self, line, stretch, index)
  local notation = self.score.notations[index + 1]
  local curr = notation
  if stretch.accidental then
    curr = stretch.accidental
    stretch.accidental = nil
  elseif notation.isAccidental then
    stretch.accidental = notation
    return 
  end
  local prev = stretch.prev
  stretch.prev = notation
  if not (prev) then
    return 
  end
  LyricArray.mergeIn(stretch.prevLyrics, prev.lyrics)
  if not (line:canJustifyBefore(prev, curr, notation, index, stretch.prevLyrics)) then
    return 
  end
  local amount = self:getStretchBefore(curr)
  if not notation:hasLyrics() and isClass(notation, Custos) then
    stretch.custos = notation
    stretch.sumWithoutCustos = stretch.sum
  else
    stretch.sumWithoutCustos = stretch.sumWithoutCustos + amount
  end
  stretch.sum = stretch.sum + amount
end
LineBreaker.getStretchBefore = function(self, notation)
  local notations = self.score.notations
  local index = notation.notationIndex or js.arr_indexof(notations, notation)
  local nextToBar = notation.isDivider or (index > 0 and notations[index].isDivider)
  return ((function()
    if nextToBar then
      return barStretch
    else
      return wordStretch
    end
  end)()) * self.ctxt.staffInterval
end
LineBreaker.clefAt = function(self, index)
  local notation = self.score.notations[index + 1]
  if notation.isClef then
    return notation
  else
    return self:clefBefore(index)
  end
end
LineBreaker.clefBefore = function(self, index)
  if not (self.clefs) then
    local clef = self.score.startingClef
    self.clefs = { }
    local _list_0 = self.score.notations
    for _index_0 = 1, #_list_0 do
      local notation = _list_0[_index_0]
      local before = clef
      if notation.isClef then
        clef = notation
      end
      self.clefs[#self.clefs + 1] = before
    end
  end
  return self.clefs[index + 1]
end
LineBreaker.isClefLineBreak = function(self, index)
  return isClefLineBreak(self.score.notations, index)
end
LineBreaker.getPenalty = function(self, index, translationStart)
  local notations = self.score.notations
  local prev = notations[index]
  local next = notations[index + 1]
  local firstNote = next.notes and next.notes[1]
  if next.isDivider or isClass(next, Custos) or isClass(next, ChantLineBreak) or prev.firstWithNoWidth or translationStart or (firstNote and (firstNote.shape == NoteShape.Quilisma or firstNote.shape == NoteShape.Inclinatum)) or (prev.keepWithNext and not prev.allowLineBreakBeforeNext) then
    return infinitePenalty
  end
  if next.isClef then
    return penalties.clefChange
  end
  if prev.isDivider then
    return penalties.afterBar
  end
  if next.firstOfParentheses then
    if self:startsWord(index) then
      return penalties.endOfWord
    else
      return penalties.endOfSyllable
    end
  end
  local lastNote = prev.notes and prev.notes[#prev.notes]
  if not prev.allowLineBreakBeforeNext or not lastNote or not R.test(breakableSpaceRegex, lastNote.sourceGabc) then
    return infinitePenalty
  end
  return penalties.endOfElement
end
LineBreaker.isBlocked = function(self, index)
  local notations = self.score.notations
  local prev = notations[index]
  local next = notations[index + 1]
  if isTextOnlyBeforeDivider(notations, index) or startsTextOnlyLine(self.ctxt, notations, index) or self:leavesTooLittleForLastLine(index) then
    return true
  end
  local inArea = self:keepsInArea(index - 1)
  if inArea and not self:isOverlongArea(self:areaStart(index - 1)) then
    return true
  end
  if isUnbreakableBefore(self.ctxt, self.score, index) then
    return true
  end
  if inArea then
    return "overlongArea"
  end
  return false
end
LineBreaker.keepsInArea = function(self, index)
  if not (self.areaLine) then
    self.areaLine = ChantLine.new(self.score)
  end
  return self.areaLine:keepsInArea(index)
end
LineBreaker.areaStart = function(self, index)
  while index > 0 and self:keepsInArea(index - 1) do
    index = index - 1
  end
  return index
end
LineBreaker.isOverlongArea = function(self, start)
  if not (self.overlongAreas) then
    self.overlongAreas = { }
  end
  local overlong = self.overlongAreas[start]
  if overlong == nil then
    local last = start
    while self:keepsInArea(last) do
      last = last + 1
    end
    local lineIndex
    if start == 0 then
      lineIndex = 0
    else
      lineIndex = math.max(1, self.score:linesBesideDropCap())
    end
    local ends = self:getLineEnds(lineIndex, start)
    overlong = true
    local k = 1
    while k <= #ends and not (ends[k + reachAt] > self.width) do
      if start + ends[k + endAt] > last then
        overlong = false
        break
      end
      k = k + lineEndSize
    end
    self.overlongAreas[start] = overlong
  end
  return overlong
end
LineBreaker.startsWord = function(self, index)
  local notations = self.score.notations
  local prev = notations[index]
  local next = notations[index + 1]
  if next.mapping and prev.mapping then
    return next.mapping ~= prev.mapping
  end
  return startsWordWithLyrics(next)
end
LineBreaker.leavesTooLittleForLastLine = function(self, index)
  local ctxt = self.ctxt
  if not (js.truthy(ctxt.minSyllablesLastLine) and js.truthy(ctxt.minNotesLastLine)) then
    return false
  end
  local counts = self:getNoteCounts()
  return counts.syllablesFrom[index + 1] < ctxt.minSyllablesLastLine and counts.notesFrom[index + 1] < ctxt.minNotesLastLine
end
LineBreaker.getNoteCounts = function(self)
  return noteCounts(self.score)
end
LineBreaker.addLineEnd = function(self, ends, start, line, endIndex, shrink, reach, stretchable, penalty, ragged)
  local ctxt = self.ctxt
  local notations = self.score.notations
  local last = notations[endIndex]
  if line.extraTextOnlyIndex ~= nil and isClass(last, TextOnly) then
    last = notations[line.extraTextOnlyIndex]
  end
  local neumeRight = last.bounds:right() + last.calculatedTrailingSpace
  local lastLyrics = line.lastLyricsBeforeTextOnly or line.lastLyrics
  local lyricRight
  if #lastLyrics > 0 then
    lyricRight = LyricArray.getRight(lastLyrics, true, true)
  else
    lyricRight = 0
  end
  local custos = "never"
  if line.custos then
    custos = "own"
    neumeRight = neumeRight + (line.custos.bounds.width + line.custos.leadingSpace)
    if line.custos:hasLyrics() then
      lyricRight = LyricArray.getRight(line.custos.lyrics, false, true)
    end
  elseif endIndex < #notations then
    custos = line:eolCustos(ctxt)
  end
  local right = math.max(lyricRight, neumeRight)
  local next = notations[endIndex + 1]
  local nextStartsWord = next and startsWordWithLyrics(next)
  local rightWithCustos
  if custos == "own" then
    rightWithCustos = right
  else
    rightWithCustos = math.max(lyricRight, neumeRight + Glyphs.CustosLong.bounds.width * ctxt.glyphScaling)
  end
  local flags = bit.bor(js.arr_indexof(custosKinds, custos), ((function()
    if nextStartsWord then
      return nextStartsWordFlag
    else
      return 0
    end
  end)()), ((function()
    if ragged then
      return raggedFlag
    else
      return 0
    end
  end)()))
  ends[#ends + 1] = endIndex - start
  ends[#ends + 1] = right
  ends[#ends + 1] = rightWithCustos
  ends[#ends + 1] = reach
  ends[#ends + 1] = shrink
  ends[#ends + 1] = self:getStretch(line, stretchable)
  ends[#ends + 1] = penalty
  ends[#ends + 1] = flags
end
LineBreaker.getStretch = function(self, line, stretchable)
  if stretchable.accidental then
    local stretch = 0
    line:findNeumesToJustify({ })
    local _list_0 = line.toJustify
    for _index_0 = 1, #_list_0 do
      local notation = _list_0[_index_0]
      if notation then
        stretch = stretch + self:getStretchBefore(notation)
      end
    end
    return stretch
  end
  if stretchable.custos and stretchable.custos == line.custos then
    return stretchable.sumWithoutCustos
  else
    return stretchable.sum
  end
end
LineBreaker.getAfter = function(self)
  if not (self.after) then
    self.after = {
      blocked = { },
      custos = { }
    }
  end
  return self.after
end
LineBreaker.isBlockedAt = function(self, endIndex)
  local after = self:getAfter()
  local value = after.blocked[endIndex]
  if not (value) then
    local blocked = self:isBlocked(endIndex)
    if blocked == true then
      value = 2
    elseif blocked == "overlongArea" then
      value = 3
    else
      value = 1
    end
    after.blocked[endIndex] = value
  end
  if value == 1 then
    return false
  elseif value == 2 then
    return true
  else
    return "overlongArea"
  end
end
LineBreaker.hasCustos = function(self, custos, endIndex)
  local kind = custosKinds[custos + 1]
  if kind == "own" or kind == "never" then
    return kind == "own"
  end
  local after = self:getAfter()
  local notations = self.score.notations
  if not (after.custos[endIndex]) then
    local neume = false
    local k = endIndex
    while k < #notations and not neume do
      neume = notations[k + 1].isNeume and true or false
      k = k + 1
    end
    if not neume then
      after.custos[endIndex] = 1
    elseif allowsCustosBefore(notations, endIndex) then
      after.custos[endIndex] = 3
    else
      after.custos[endIndex] = 2
    end
  end
  if kind == "always" then
    return after.custos[endIndex] > 1
  else
    return after.custos[endIndex] == 3
  end
end
return {
  penalties = penalties,
  infinitePenalty = infinitePenalty,
  overlongAreaPenalty = overlongAreaPenalty,
  pretolerance = pretolerance,
  tolerance = tolerance,
  looseness = looseness,
  linePenalty = linePenalty,
  adjDemerits = adjDemerits,
  infiniteBadness = infiniteBadness,
  infinitelyLoose = infinitelyLoose,
  veryLoose = veryLoose,
  loose = loose,
  decent = decent,
  tight = tight,
  wordStretch = wordStretch,
  barStretch = barStretch,
  unbreakableSyllableNotes = unbreakableSyllableNotes,
  unbreakableInitialNotes = unbreakableInitialNotes,
  unbreakableFinalNotes = unbreakableFinalNotes,
  readFrom = readFrom,
  readTo = readTo,
  isReadUpToDate = isReadUpToDate,
  layoutSettings = layoutSettings,
  LineBreaker = LineBreaker
}
