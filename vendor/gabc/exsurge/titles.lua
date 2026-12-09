local js = require("exsurge.js")
local oop = require("exsurge.oop")
local core = require("exsurge.core")
local Rect
Rect = core.Rect
local D = require("exsurge.drawing")
local ChantLayoutElement, QuickSvg, Subtitle, Supertitle, TextLeftRight, Title, A
ChantLayoutElement, QuickSvg, Subtitle, Supertitle, TextLeftRight, Title, A = D.ChantLayoutElement, D.QuickSvg, D.Subtitle, D.Supertitle, D.TextLeftRight, D.Title, D.A
local Titles = oop.extend(ChantLayoutElement, {
  init = function(self, ctxt, score, options)
    ChantLayoutElement.init(self)
    if options == nil then
      options = { }
    end
    self.score = score
    self:setSupertitle(ctxt, options.supertitle)
    self:setTitle(ctxt, options.title)
    self:setSubtitle(ctxt, options.subtitle)
    self:setTextLeft(ctxt, options.textLeft)
    return self:setTextRight(ctxt, options.textRight)
  end,
  setBoundsX = function(self, ctxt, elementName, width)
    local element = self[elementName]
    local _exp_0 = ctxt.textStyles[elementName].alignment
    if "left" == _exp_0 then
      element.textAnchor = "start"
      element.bounds.x = 0
    elseif "right" == _exp_0 then
      element.textAnchor = "end"
      element.bounds.x = width
    else
      element.textAnchor = "middle"
      element.bounds.x = width / 2
    end
  end,
  layoutTitles = function(self, ctxt, width)
    self.bounds = Rect.new(0, 0, 0, 0)
    local y = 0
    local _list_0 = {
      "supertitle",
      "title",
      "subtitle"
    }
    for _index_0 = 1, #_list_0 do
      local _continue_0 = false
      repeat
        local key = _list_0[_index_0]
        local element = self[key]
        if not (element) then
          _continue_0 = true
          break
        end
        if y ~= 0 then
          y = y + element.padding(ctxt)
        end
        element:recalculateMetrics(ctxt)
        element:setMaxWidth(ctxt, width)
        self:setBoundsX(ctxt, key, width)
        element.bounds.y = y
        self.bounds:union(element.bounds)
        element.bounds.y = element.bounds.y + element.origin.y
        y = y + (element.bounds.height + element.padding(ctxt))
        _continue_0 = true
      until true
      if not _continue_0 then
        break
      end
    end
    local finalY = y
    local textLeft = self.score.overrideTextLeft or self.textLeft
    if textLeft then
      textLeft:recalculateMetrics(ctxt)
      textLeft.bounds.y = y
      self.bounds:union(textLeft.bounds)
      textLeft.bounds.y = textLeft.bounds.y + textLeft.origin.y
      finalY = y + textLeft.bounds.height + textLeft.padding(ctxt)
    end
    if self.textRight then
      self.textRight:recalculateMetrics(ctxt)
      self.textRight.bounds.x = width
      self.textRight.bounds.y = y
      self.bounds:union(self.textRight.bounds)
      self.textRight.bounds.y = self.textRight.bounds.y + self.textRight.origin.y
      finalY = math.max(finalY, y + self.textRight.bounds.height + self.textRight.padding(ctxt))
    end
    return finalY
  end,
  setSupertitle = function(self, ctxt, text)
    if text then
      self.supertitle = Supertitle.new(ctxt, text)
    else
      self.supertitle = nil
    end
  end,
  setTitle = function(self, ctxt, text)
    if text then
      self.title = Title.new(ctxt, text)
    else
      self.title = nil
    end
  end,
  setSubtitle = function(self, ctxt, text)
    if text then
      self.subtitle = Subtitle.new(ctxt, text)
    else
      self.subtitle = nil
    end
  end,
  setTextLeft = function(self, ctxt, text)
    if text then
      self.textLeft = TextLeftRight.new(ctxt, text, "textLeft")
    else
      self.textLeft = nil
    end
  end,
  setTextRight = function(self, ctxt, text)
    if text then
      self.textRight = TextLeftRight.new(ctxt, text, "textRight")
    else
      self.textRight = nil
    end
  end,
  hasSupertitle = function(self)
    return js.truthy(self.supertitle)
  end,
  hasTitle = function(self)
    return js.truthy(self.title)
  end,
  hasSubtitle = function(self)
    return js.truthy(self.subtitle)
  end,
  hasTextLeft = function(self)
    return js.truthy(self.textLeft)
  end,
  hasTextRight = function(self)
    return js.truthy(self.textRight)
  end,
  elements = function(self)
    return {
      self.supertitle,
      self.title,
      self.subtitle,
      (self.score.overrideTextLeft or self.textLeft),
      self.textRight
    }
  end,
  createSvgFragment = function(self, ctxt)
    local fragment = { }
    local _list_0 = self:elements()
    for _index_0 = 1, #_list_0 do
      local element = _list_0[_index_0]
      if element then
        fragment[#fragment + 1] = element:createSvgFragment(ctxt)
      end
    end
    return QuickSvg.createFragment("g", A("class", "Titles"), table.concat(fragment))
  end
})
return {
  Titles = Titles
}
