local js = require("exsurge.js")
local R = require("exsurge.regex")
local oop = require("exsurge.oop")
local core = require("exsurge.core")
local getCssForProperties, Point, Rect
getCssForProperties, Point, Rect = core.getCssForProperties, core.Point, core.Rect
local Glyphs = require("exsurge.glyphs")
local glyphfuncs = require("exsurge.glyphfuncs")
local porrectusSwash = glyphfuncs.porrectusSwash
local porrectusSwashWidth = glyphfuncs.porrectusSwashWidth
local tex = require("exsurge.texlengths")
local addaccent = require("exsurge.addaccent")
local addAccent = addaccent.addAccent
local gabcEscapes = require("exsurge.gabcescapes")
local restoreEscapes = gabcEscapes.restoreEscapes
local unescapeText = gabcEscapes.unescapeText
local greextraGlyphs = require("exsurge.greextraglyphs")
local ledgerLines = require("exsurge.ledgerlines")
local textmod = require("exsurge.text")
local unicode = require("exsurge.unicode")
local nabc = require("exsurge.nabc")
local stemQueue = ledgerLines.stemQueue
local makeLig = require("exsurge.makeligature")
local makeLigature = makeLig.makeLigature
local D = { }
D.defaultLanguage = textmod.language.latin
local canAccessDOM = false
local textStyleVersion = 0
local property_of
property_of = function(properties, key)
  local value = properties[key]
  if value ~= nil then
    return value
  end
  for _index_0 = 1, #properties do
    local pair = properties[_index_0]
    if pair[1] == key then
      return pair[2]
    end
  end
  return nil
end
local font_face
font_face = function(properties)
  if properties == nil then
    properties = { }
  end
  local italic
  if property_of(properties, "font-style") == "italic" then
    italic = "Italic"
  else
    italic = ""
  end
  local bold
  if property_of(properties, "font-weight") == "bold" then
    bold = "Bold"
  else
    bold = ""
  end
  if italic ~= "" or bold ~= "" then
    return bold .. italic
  else
    return "Regular"
  end
end
local getFontFilenameForProperties
getFontFilenameForProperties = function(properties, url)
  if url == nil then
    url = "{}"
  end
  return js.replace_literal(url, "{}", font_face(properties), false)
end
local MarkingPositionHint = {
  Default = 0,
  Above = 1,
  Below = 2
}
local textTypeOrder = {
  "supertitle",
  "title",
  "subtitle",
  "leftRight",
  "annotation",
  "dropCap",
  "al",
  "choralSign",
  "lyric",
  "translation"
}
local textTypeDefinitions = {
  supertitle = {
    display = "Supertitle",
    defaultSize = function(size)
      return (size * 7) / 6
    end,
    containedInScore = function(score)
      return score.titles:hasSupertitle()
    end,
    getFromScore = function(score)
      return score.titles.supertitle
    end
  },
  title = {
    display = "Title",
    defaultSize = function(size)
      return (size * 3) / 2
    end,
    containedInScore = function(score)
      return score.titles:hasTitle()
    end,
    getFromScore = function(score)
      return score.titles.title
    end
  },
  subtitle = {
    display = "Subtitle",
    defaultSize = function(size)
      return size
    end,
    containedInScore = function(score)
      return score.titles:hasSubtitle()
    end,
    getFromScore = function(score)
      return score.titles.subtitle
    end
  },
  leftRight = {
    display = "Left / Right Text",
    cssClass = "textLeftRight",
    defaultSize = function(size)
      return size * 0.9
    end,
    containedInScore = function(score)
      return score.titles:hasTextLeft() or score.titles:hasTextRight()
    end,
    getFromScore = function(score, elem)
      return score.titles[elem.extraClass]
    end,
    getFromSvgElem = function(score, elem)
      return score.titles[(function()
        if elem.classList:contains("textRight") then
          return "textRight"
        else
          return "textLeft"
        end
      end)()]
    end
  },
  annotation = {
    display = "Annotation",
    defaultSize = function(size)
      return (size * 2) / 3
    end,
    containedInScore = function(score)
      return js.truthy(score.annotation)
    end,
    getFromScore = function(score, elem)
      local elementIndex
      if elem and elem.elementIndex ~= nil then
        elementIndex = elem.elementIndex
      else
        elementIndex = 0
      end
      return score.annotation and ((function()
        if score.annotation.annotations then
          return score.annotation.annotations[elementIndex + 1]
        else
          return score.annotation
        end
      end)())
    end,
    getFromSvgElem = function(score, elem)
      return error("DOM non porté")
    end
  },
  dropCap = {
    display = "Drop Cap",
    defaultSize = function(size)
      return size * 4
    end,
    containedInScore = function(score)
      return js.truthy(score.dropCap)
    end,
    getFromScore = function(score)
      return score.dropCap
    end
  },
  al = {
    display = "Above Staff",
    cssClass = "aboveLinesText",
    defaultSize = function(size)
      return size
    end,
    containedInScore = function(score)
      return score.hasAboveLinesText
    end,
    getFromScore = function(score, elem)
      return score.notations[elem.notation.notationIndex + 1].alText[elem.alIndex + 1]
    end,
    getFromSvgElem = function(score, elem)
      return D.getNeumeFromSvgElem(score, elem).alText[tonumber(elem.getAttribute("al-index") or 0) + 1]
    end
  },
  choralSign = {
    display = "Choral Sign",
    size = function(ctxt)
      return (ctxt.staffInterval or 0 / 0) * 1.5
    end,
    containedInScore = function(score)
      return false
    end,
    getFromScore = function(score, elem)
      return score.notes[elem.note.elementIndex + 1].choralSign
    end
  },
  lyric = {
    display = "Lyric",
    defaultSize = function(size)
      return size * 0.9
    end,
    containedInScore = function(score)
      return score.hasLyrics
    end,
    getFromScore = function(score, elem)
      return score.notations[elem.notation.notationIndex + 1].lyrics[elem.lyricIndex + 1]
    end,
    getFromSvgElem = function(score, elem)
      return D.getNeumeFromSvgElem(score, elem).lyrics[tonumber(elem.getAttribute("lyric-index") or 0) + 1]
    end
  },
  translation = {
    display = "Translation",
    defaultSize = function(size)
      return size * 0.75
    end,
    containedInScore = function(score)
      return score.hasTranslations
    end,
    getFromScore = function(score, elem)
      return score.notations[elem.notation.notationIndex + 1].translationText[elem.translationIndex + 1]
    end,
    getFromSvgElem = function(score, elem)
      return D.getNeumeFromSvgElem(score, elem).translationText[tonumber(elem.getAttribute("translation-index") or 0) + 1]
    end
  }
}
local TextTypes = textTypeDefinitions
local TextTypesByClass = { }
for _index_0 = 1, #textTypeOrder do
  local key = textTypeOrder[_index_0]
  local entry = TextTypes[key]
  entry.cssClass = entry.cssClass or key
  entry.key = key
  TextTypesByClass[entry.cssClass] = entry
end
local cssIdentifier
cssIdentifier = function(s)
  local re1 = R.compile("[^\\w\\-\\u0080-\\uffff]", "g")
  local re2 = R.compile("^(-?)(\\d)", "")
  s = R.replace(re1, s, function(m)
    local c = m.text
    if c < " " or c == "\x7f" then
      return "\\" .. string.format("%x", c:byte()) .. " "
    else
      return "\\" .. c
    end
  end)
  return R.replace(re2, s, function(m)
    return m[1] .. "\\3" .. m[2] .. " "
  end)
end
local texLength
texLength = function(length)
  return tex.texLengthToStaffIntervals(length)
end
local NabcDimensions = {
  pointsPerStaffInterval = 1 / texLength("1pt"),
  interElementSpace = texLength("0.06927cm"),
  largerSpace = texLength("0.10938cm"),
  aboveLinesRaise = texLength("0.17351cm"),
  aboveLinesHeight = texLength("0.3cm"),
  belowLinesHeight = texLength("0.6cm"),
  aboveThreshold = 4,
  belowThreshold = 1
}
local DefaultTrailingSpace = setmetatable({
  isDefault = true
}, {
  __call = function(self, ctxt)
    return ctxt.intraNeumeSpacing * ctxt.interSyllabicMultiplier
  end
})
local glyphNames = {
  "None",
  "Linea",
  "AcuteAccent",
  "GraveAccent",
  "Circle",
  "Semicircle",
  "ReversedSemicircle",
  "Stropha",
  "StrophaLiquescent",
  "BeginningAscLiquescent",
  "BeginningDesLiquescent",
  "CustosDescLong",
  "CustosDescShort",
  "CustosLong",
  "CustosShort",
  "DoClef",
  "FaClef",
  "TrebleClef",
  "TrebleClefSmall",
  "ChiRhoClef",
  "ChiRhoClefSans",
  "Flat",
  "Mora",
  "Natural",
  "OriscusAsc",
  "OriscusDes",
  "OriscusLiquescent",
  "PodatusLower",
  "PodatusUpper",
  "PodatusLowerShort",
  "PodatusUpperShort",
  "Porrectus1",
  "Porrectus2",
  "Porrectus3",
  "Porrectus4",
  "Porrectus5",
  "PunctumCavum",
  "PunctumQuadratum",
  "PunctumQuadratumLiquescent",
  "PunctumQuadratumAscLiquescent",
  "PunctumQuadratumDesLiquescent",
  "PunctumInclinatum",
  "PunctumInclinatumAscendens",
  "PunctumInclinatumDescendens",
  "PunctumInclinatumAuctus",
  "PunctumInclinatumLiquescent",
  "Quilisma",
  "Sharp",
  "TerminatingAscLiquescent",
  "TerminatingDesLiquescent",
  "VerticalEpisemaAbove",
  "VerticalEpisemaBelow",
  "VirgaLong",
  "VirgaShort",
  "Virgula",
  "OpenParenthesis",
  "CloseParenthesis",
  "UpperBrace",
  "OriscusAscCavum",
  "OriscusDesCavum",
  "OriscusLiquescentCavum",
  "PodatusLowerCavum",
  "PodatusUpperCavum",
  "PodatusLowerShortCavum",
  "PodatusUpperShortCavum",
  "Porrectus1Cavum",
  "Porrectus2Cavum",
  "Porrectus3Cavum",
  "Porrectus4Cavum",
  "Porrectus5Cavum",
  "PunctumQuadratumLiquescentCavum",
  "PunctumQuadratumAscLiquescentCavum",
  "PunctumQuadratumDesLiquescentCavum",
  "PunctumInclinatumCavum",
  "PunctumInclinatumAscendensCavum",
  "PunctumInclinatumDescendensCavum",
  "PunctumInclinatumAuctusCavum",
  "PunctumInclinatumLiquescentCavum",
  "QuilismaCavum",
  "StrophaCavum",
  "StrophaLiquescentCavum",
  "TerminatingAscLiquescentCavum",
  "TerminatingDesLiquescentCavum"
}
local GlyphCode = { }
for _index_0 = 1, #glyphNames do
  local name = glyphNames[_index_0]
  GlyphCode[name] = name
end
local porrectusGlyphCode
porrectusGlyphCode = function(interval, hollow)
  if hollow == nil then
    hollow = false
  end
  return "Porrectus" .. js.numstr(js.jsround(interval * 1000) / 1000) .. ((function()
    if hollow then
      return "Cavum"
    else
      return ""
    end
  end)())
end
local porrectusGlyphs = { }
local porrectusGlyph
porrectusGlyph = function(glyphId, interval, glyphMultiplier, hollow)
  local glyph = Glyphs[glyphId]
  if glyph then
    return glyph
  end
  glyph = porrectusGlyphs[glyphId]
  if glyph then
    return glyph
  end
  glyph = porrectusSwash((100 * interval) / glyphMultiplier, porrectusSwashWidth(interval), hollow)
  porrectusGlyphs[glyphId] = glyph
  return glyph
end
local CavumGlyphCode = {
  BeginningAscLiquescent = "PunctumQuadratumAscLiquescentCavum",
  BeginningDesLiquescent = "PunctumQuadratumDesLiquescentCavum",
  OriscusAsc = "OriscusAscCavum",
  OriscusDes = "OriscusDesCavum",
  OriscusLiquescent = "OriscusLiquescentCavum",
  PodatusLower = "PodatusLowerCavum",
  PodatusUpper = "PodatusUpperCavum",
  PodatusLowerShort = "PodatusLowerShortCavum",
  PodatusUpperShort = "PodatusUpperShortCavum",
  Porrectus1 = "Porrectus1Cavum",
  Porrectus2 = "Porrectus2Cavum",
  Porrectus3 = "Porrectus3Cavum",
  Porrectus4 = "Porrectus4Cavum",
  Porrectus5 = "Porrectus5Cavum",
  PunctumQuadratum = "PunctumCavum",
  PunctumQuadratumLiquescent = "PunctumQuadratumLiquescentCavum",
  PunctumQuadratumAscLiquescent = "PunctumQuadratumAscLiquescentCavum",
  PunctumQuadratumDesLiquescent = "PunctumQuadratumDesLiquescentCavum",
  PunctumInclinatum = "PunctumInclinatumCavum",
  PunctumInclinatumAscendens = "PunctumInclinatumAscendensCavum",
  PunctumInclinatumDescendens = "PunctumInclinatumDescendensCavum",
  PunctumInclinatumAuctus = "PunctumInclinatumAuctusCavum",
  PunctumInclinatumLiquescent = "PunctumInclinatumLiquescentCavum",
  Quilisma = "QuilismaCavum",
  Stropha = "StrophaCavum",
  StrophaLiquescent = "StrophaLiquescentCavum",
  TerminatingAscLiquescent = "TerminatingAscLiquescentCavum",
  TerminatingDesLiquescent = "TerminatingDesLiquescentCavum"
}
local InclinatumGlyphTurn = {
  PunctumInclinatum = 0,
  PunctumInclinatumAscendens = 1,
  PunctumInclinatumDescendens = -1,
  PunctumInclinatumAuctus = 0,
  PunctumInclinatumCavum = 0,
  PunctumInclinatumAscendensCavum = 1,
  PunctumInclinatumDescendensCavum = -1,
  PunctumInclinatumAuctusCavum = 0
}
local subsForAttributeValues = { }
subsForAttributeValues["&"] = "&amp;"
subsForAttributeValues["<"] = "&lt;"
subsForAttributeValues['"'] = "&quot;"
local escapeAttributeValue
escapeAttributeValue = function(value)
  if not js.includes16(value, "&") and not js.includes16(value, "<") and not js.includes16(value, '"') then
    return value
  else
    local re = R.compile([==[[&<"]==], "g")
    return R.replace(re, value, function(m)
      return subsForAttributeValues[m.text]
    end)
  end
end
local A
A = function(...)
  local t = { }
  local i = 1
  while i <= select("#", ...) do
    t[#t + 1] = {
      select(i, ...),
      select(i + 1, ...)
    }
    i = i + 2
  end
  return t
end
local put
put = function(attrs, key, val)
  for _index_0 = 1, #attrs do
    local entry = attrs[_index_0]
    if entry[1] == key then
      entry[2] = val
      return attrs
    end
  end
  attrs[#attrs + 1] = {
    key,
    val
  }
  return attrs
end
local QuickSvg = {
  ns = "http://www.w3.org/2000/svg",
  xmlns = "http://www.w3.org/2000/xmlns/",
  xlink = "http://www.w3.org/1999/xlink"
}
QuickSvg.hasDOMAccess = function()
  return canAccessDOM
end
QuickSvg.createFragment = function(name, attributes, child)
  if child == nil then
    child = ""
  end
  local fragment = "<" .. name .. " "
  local _list_0 = (attributes or { })
  for _index_0 = 1, #_list_0 do
    local _continue_0 = false
    repeat
      local entry = _list_0[_index_0]
      local attr = entry[1]
      local value = entry[2]
      if value == nil then
        _continue_0 = true
        break
      end
      local shown
      if type(value) == "string" then
        shown = escapeAttributeValue(value)
      else
        shown = js.jsstring(value)
      end
      fragment = fragment .. attr .. '="' .. shown .. '" '
      _continue_0 = true
    until true
    if not _continue_0 then
      break
    end
  end
  return fragment .. ">" .. child .. "</" .. name .. ">"
end
QuickSvg.svgFragmentForGlyph = function(glyph, negativeFillColor)
  if negativeFillColor == nil then
    negativeFillColor = "#fff"
  end
  local src = { }
  local _list_0 = glyph.paths
  for _index_0 = 1, #_list_0 do
    local path = _list_0[_index_0]
    local hasData = js.truthy(path.data)
    local attrs = A("d", ((function()
      if hasData then
        return path.data
      else
        return nil
      end
    end)()), "fill", ((function()
      if path.type == "negative" then
        return negativeFillColor
      else
        return nil
      end
    end)()))
    src[#src + 1] = QuickSvg.createFragment(((function()
      if hasData then
        return "path"
      else
        return "g"
      end
    end)()), attrs)
  end
  return table.concat(src)
end
local joinFragments
joinFragments = function(fragments)
  local joined = ""
  for _index_0 = 1, #fragments do
    local f = fragments[_index_0]
    joined = joined .. f
  end
  return joined
end
local SvgOutputs = {
  fragment = {
    method = "createSvgFragment",
    element = function(name, attributes, children)
      put(attributes, "key", nil)
      put(attributes, "source", nil)
      return QuickSvg.createFragment(name, attributes, children and joinFragments(children))
    end
  }
}
local TextMeasuringStrategy = {
  Svg = 0,
  Canvas = 1,
  OpenTypeJS = 2
}
local LyricTieSpecials = {
  space = nil,
  undertie = "ut",
  overtie = "ot",
  doubletie = "dt"
}
local ChantContext = oop.extend(nil, {
  init = function(self, textMeasuringStrategy)
    if textMeasuringStrategy == nil then
      if QuickSvg.hasDOMAccess() then
        textMeasuringStrategy = TextMeasuringStrategy.Canvas
      else
        textMeasuringStrategy = TextMeasuringStrategy.OpenTypeJS
      end
    end
    self.fontDictionary = nil
    self.textMetricsCache = { }
    self.textMetricsCacheSize = 0
    self.fontLoadGeneration = 0
    self.staffLineCount = 4
    self.textMeasuringStrategy = textMeasuringStrategy
    self.getFontFilenameForProperties = getFontFilenameForProperties
    self.defs = { }
    self.defOrder = { }
    self.makeDefs = { }
    self.textStyles = { }
    self.textColor = "#000"
    self.annotationColor = nil
    self:setFont("'Palatino Linotype', 'Book Antiqua', Palatino, serif", 16)
    self.rubricColor = "#d00"
    self.specialCharProperties = A("font-family", "'Exsurge Characters'", "fill", self.rubricColor, "class", "rubric")
    self.textBeforeSpecialChar = ""
    self.textAfterSpecialChar = "."
    self.specialCharMap = { }
    self.specialCharMap["℣"] = "v"
    self.specialCharMap["℟"] = "r"
    self.specialCharMap["+"] = "+"
    self.specialCharMap["*"] = "*"
    self.specials = {
      ot = "⁀",
      ut = "‿",
      dt = "⁀‿"
    }
    self.specials["*"] = "*"
    self.specials["+"] = "†"
    self.specials["-"] = ""
    self.specials["\\"] = "\\"
    self.specials["&"] = "&"
    self.specials["#"] = "#"
    self.specials["_"] = "_"
    self.specials["%"] = "%"
    self.plusProperties = { }
    self.asteriskProperties = { }
    self.specialCharText = function(char)
      return self.specialCharMap[char] or char
    end
    self.fontStyleDictionary = {
      b = A("font-weight", "bold"),
      i = A("font-style", "italic"),
      u = A("text-decoration", "underline"),
      ul = A("text-decoration", "underline"),
      c = A("fill", self.rubricColor, "class", "rubric"),
      sc = A("font-variant", "small-caps"),
      tt = A("font-family", "monospace"),
      v = A(),
      e = A("font-style", "italic", "font-size", "90%")
    }
    self.markupSymbolDictionary = { }
    self.markupSymbolDictionary["*"] = "b"
    self.markupSymbolDictionary["_"] = "i"
    self.markupSymbolDictionary["^"] = "c"
    self.markupSymbolDictionary["%"] = "sc"
    self.textStyles.al.prefix = "<i>"
    self.textStyles.translation.prefix = "<i>"
    self.textStyles.dropCap.padding = 1
    self.textStyles.annotation.padding = 1
    self.textStyles.annotation.separation = 0.25
    self.minLedgerSeparation = 0
    self.ledgerLineHeuristic = true
    self.minSpaceAboveStaff = 2
    self.minSpaceBelowStaff = 1
    self.spaceBetweenSystems = 1.5
    self.glyphPunctumWidth = Glyphs.PunctumQuadratum.bounds.width
    self.glyphPunctumHeight = Glyphs.PunctumQuadratum.bounds.height
    self.inclinatumLeaning = true
    self.maxExtraSpaceInStaffIntervals = 0.5
    self.activeClef = nil
    self.neumeLineColor = "#000"
    self.staffLineColor = "#000"
    self.dividerLineColor = "#000"
    self.negativeFillColor = "#fff"
    self.clefVisibility = "visible"
    self.modeNumberSystem = "roman-majuscule"
    self.dropCapLines = 1
    self.dropCapPosition = "lastbaseline"
    self.dropCapAnchor = "baseline"
    self.defaultLanguage = D.defaultLanguage
    self.lyricCentering = "vowel"
    self.italicMeansElision = true
    self.lyricTie = "space"
    self.repeatVerseNumbers = true
    self.firstWordStyle = { }
    self.firstSyllableStyle = { }
    self.firstSyllableInitialStyle = { }
    self.translationCentering = "left"
    self.defaultProtrusionFactor = 1
    self.pixelRatio = 1.0
    self.syllableConnector = "-"
    self.fontLoadTimeout = 3000
    self.scaleDefs = true
    self:setGlyphScaling(1.0 / 16.0)
    self.interSyllabicMultiplier = 2.5
    self.accidentalSpaceMultiplier = 2
    self.interVerbalMultiplier = 1
    self.neumeSpaceMultipliers = {
      ["/0"] = 0.5,
      ["/!"] = 1,
      ["/"] = 1,
      ["//"] = 2,
      [" "] = 2
    }
    self.drawGuides = false
    self.drawDebuggingBounds = true
    self.activeNotations = nil
    self.currNotationIndex = -1
    self.minSyllablesLastLine = 0
    self.minNotesLastLine = 0
    self.condensingTolerance = 0.3
    self.eolCustos = "auto"
    self.lineBreaking = "greedy"
    self.unisonBreakBehavior = "unbreakable"
    self.unbreakableSyllableNotes = 10
    self.unbreakableInitialNotes = 4
    self.unbreakableFinalNotes = 4
    self.finalHyphenDemerits = 0
    self.autoColor = true
    self.useExtraTextOnly = true
    self.noteIdPrefix = "note-"
    self.defIdPrefix = ""
    self.nabcLines = 0
    self.lyricLines = 0
    self.nabcFonts = { }
    self.nabcSize = 8 / NabcDimensions.pointsPerStaffInterval
    self.nabcAlignment = "full"
    self.nabcVisibility = {
      "visible",
      "visible"
    }
    self:insertFontsInDoc()
    return self:setMergeAnnotationWithTextLeft(true)
  end,
  convertStaffPositionToSymmetric = function(self, staffPosition)
    return staffPosition - self.staffLineCount
  end,
  convertSymmetricStaffPosition = function(self, staffPositionSymmetric)
    return staffPositionSymmetric + self.staffLineCount
  end,
  getFontForProperties = function(self, properties, fontFamily)
    if properties == nil then
      properties = { }
    end
    if not (self.fontDictionary) then
      return nil
    end
    local keyWithFontFamily = self.getFontFilenameForProperties(properties, fontFamily)
    local font = self.fontDictionary[keyWithFontFamily] or self.fontDictionary[fontFamily]
    font = font or self.fontDictionary[font_face(properties)]
    return font or self.fontDictionary.Regular
  end,
  setFont = function(self, font, size, baseStyle, fontDictionary)
    if size == nil then
      size = 16
    end
    if baseStyle == nil then
      baseStyle = { }
    end
    for _index_0 = 1, #textTypeOrder do
      local key = textTypeOrder[_index_0]
      local textType = TextTypes[key]
      local textStyle = self.textStyles[key]
      if not (textStyle) then
        textStyle = { }
        self.textStyles[key] = textStyle
      end
      if textType.defaultSize then
        textStyle.size = textType.defaultSize(size, self)
      else
        textStyle.size = textType.size(self)
      end
      textStyle.font = font
      textStyle.color = self.textColor or "#000"
    end
    self.setFontDropCapStyle = self.textStyles.dropCap
    self.dropCapSizeManuallySet = false
    self.baseTextStyle = baseStyle
    if fontDictionary then
      self.textMeasuringStrategy = TextMeasuringStrategy.OpenTypeJS
      self.fontDictionary = fontDictionary
    end
    return self:clearTextCache()
  end,
  hasDefaultDropCapSize = function(self)
    return not self.dropCapSizeManuallySet
  end,
  setRubricColor = function(self, color)
    self.rubricColor = color
    put(self.specialCharProperties, "fill", color)
    put(self.fontStyleDictionary.c, "fill", color)
    return self:clearTextCache()
  end,
  setAccentColor = function(self, color)
    self:setRubricColor(color)
    put(self.asteriskProperties, "fill", color)
    self.annotationColor = color
  end,
  clearTextCache = function(self)
    self.textMetricsCache = { }
    self.textMetricsCacheSize = 0
    self.fontLoadGeneration = 0
    textStyleVersion = textStyleVersion + 1
  end,
  noticeFontChanges = function(self)
    return nil
  end,
  getTextMetricsCache = function(self, measurer)
    if self.textMetricsCacheSize >= 20000 then
      self:clearTextCache()
    end
    local cache = self.textMetricsCache[measurer]
    if not (cache) then
      cache = { }
      self.textMetricsCache[measurer] = cache
    end
    return cache
  end,
  cacheTextMetrics = function(self, cache, key, metrics)
    cache[key] = metrics
    self.textMetricsCacheSize = self.textMetricsCacheSize + 1
    return metrics
  end,
  layoutFontkitText = function(self, font, text, smallCaps)
    local cache = self:getTextMetricsCache(font)
    local key = ((function()
      if smallCaps then
        return "c"
      else
        return "-"
      end
    end)()) .. text
    local metrics = cache[key]
    if not (metrics) then
      local features = {
        liga = true
      }
      if smallCaps then
        features.smcp = true
      end
      local run = font.layout(text, features)
      metrics = self:cacheTextMetrics(cache, key, {
        advanceWidth = run.advanceWidth,
        bbox = run.bbox
      })
    end
    return metrics
  end,
  measureOpenTypeText = function(self, font, text, fontSize, smallCaps)
    local cache = self:getTextMetricsCache(font)
    local key = js.numstr(fontSize) .. "," .. ((function()
      if smallCaps then
        return "c"
      else
        return "-"
      end
    end)()) .. "," .. text
    local metrics = cache[key]
    if not (metrics) then
      local options = {
        features = {
          liga = true
        }
      }
      if smallCaps then
        options.features.smcp = true
      end
      local path = font.getPath(text, 0, 0, fontSize, options)
      metrics = self:cacheTextMetrics(cache, key, {
        bbox = path:getBoundingBox(),
        advanceWidth = font.getAdvanceWidth(text, fontSize, options)
      })
    end
    return metrics
  end,
  setMergeAnnotationWithTextLeft = function(self, merge)
    if merge then
      self.mergeAnnotationWithTextLeft = D.mergeAnnotationWithTextLeft
    else
      self.mergeAnnotationWithTextLeft = nil
    end
  end,
  setScaleDefs = function(self, scaleDefs)
    scaleDefs = js.truthy(scaleDefs)
    if self.scaleDefs ~= scaleDefs then
      self.scaleDefs = scaleDefs
      return self:setGlyphScaling(self.glyphScaling)
    end
  end,
  getSvgClass = function(self)
    return "Exsurge ChantScore" .. ((function()
      if self.defIdPrefix ~= "" then
        return " " .. self.defIdPrefix .. "ChantScore"
      else
        return ""
      end
    end)())
  end,
  createStyleCss = function(self)
    local style = { }
    local svgSelector
    if self.defIdPrefix ~= "" then
      svgSelector = "svg.Exsurge." .. cssIdentifier(self.defIdPrefix .. "ChantScore")
    else
      svgSelector = "svg.Exsurge"
    end
    for _index_0 = 1, #textTypeOrder do
      local key = textTypeOrder[_index_0]
      local textType = TextTypes[key]
      local cssClass = textType.cssClass
      local textStyle = self.textStyles[key]
      local color, font, size = textStyle.color, textStyle.font, textStyle.size
      if textType.size then
        size = textType.size(self)
      end
      style[#style + 1] = tostring(svgSelector) .. " ." .. tostring(cssClass) .. "{fill:" .. tostring(color) .. ";font-family:" .. tostring(font) .. ";font-size:" .. tostring(js.numstr(size)) .. "px;font-kerning:normal}"
    end
    return table.concat(style)
  end,
  createStyleNode = function(self)
    return error("DOM non porté")
  end,
  createStyleTree = function(self)
    return error("DOM non porté")
  end,
  createStyle = function(self)
    return "<style>" .. self:createStyleCss() .. "</style>"
  end,
  updateHyphenWidth = function(self)
    local hyphen = D.Lyric.new(self, self.syllableConnector, D.LyricType.SingleSyllable)
    if self.hyphenWidth ~= nil and self.hyphenWidth > 0 and self.minLyricWordSpacing ~= nil and self.minLyricWordSpacing >= 0 then
      self.minLyricWordSpacingRatio = self.minLyricWordSpacing / self.hyphenWidth
    end
    self.hyphenWidth = hyphen.bounds.width
    local ratio = 1
    if self.minLyricWordSpacingRatio ~= nil and self.minLyricWordSpacingRatio >= 0 then
      ratio = self.minLyricWordSpacingRatio
    end
    self.minLyricWordSpacing = ratio * self.hyphenWidth
  end,
  setStaffHeight = function(self, staffHeight, glyphMultiplier)
    if glyphMultiplier == nil then
      glyphMultiplier = 1
    end
    return self:setGlyphScaling(staffHeight / 600, glyphMultiplier)
  end,
  setGlyphScaling = function(self, glyphScaling, glyphMultiplier)
    if glyphMultiplier == nil then
      glyphMultiplier = 1
    end
    self.glyphMultiplier = glyphMultiplier
    self.glyphScaling = glyphScaling * glyphMultiplier
    self.staffInterval = self.glyphPunctumWidth * glyphScaling
    self.staffLineWeight = math.ceil((5 * self.staffInterval) / 8) / 5
    self.neumeLineWeight = self.staffLineWeight
    self.dividerLineWeight = self.neumeLineWeight
    self.episemaLineWeight = self.neumeLineWeight * 1.25
    self.intraNeumeSpacing = self.staffInterval / 2.0
    self:clearTextCache()
    for _index_0 = 1, #textTypeOrder do
      local key = textTypeOrder[_index_0]
      local textType = TextTypes[key]
      if textType.size and self.textStyles[key] then
        self.textStyles[key].size = textType.size(self)
      end
    end
    for i = 1, #self.makeDefs do
      self.makeDefs[i]()
    end
    return self:updateHyphenWidth()
  end,
  calculateHeightFromStaffPosition = function(self, staffPosition)
    return -staffPosition * self.staffInterval
  end,
  insertFontsInDoc = function(self)
    return nil
  end,
  findNextNeume = function(self)
    if self.currNotationIndex == nil then
      error("findNextNeume() called without a valid currNotationIndex set")
    end
    local i = self.currNotationIndex + 1
    while i < #self.notations do
      local notation = self.notations[i + 1]
      if notation.isNeume and not notation.hasNoWidth then
        return notation
      end
      i = i + 1
    end
    return nil
  end,
  makeCanvasIfNeeded = function(self)
    return error("canvas non porté")
  end,
  setCanvasSize = function(self, width, height, scale)
    return error("canvas non porté")
  end,
  measureCanvasText = function(self, font, text)
    return error("canvas non porté")
  end,
  measureSvgText = function(self, node)
    return error("DOM non porté")
  end
})
local ordered_get
ordered_get = function(attrs, key)
  for _index_0 = 1, #attrs do
    local entry = attrs[_index_0]
    if entry[1] == key then
      return entry[2]
    end
  end
  return nil
end
local merge_property_dicts
merge_property_dicts = function(dicts)
  local out = { }
  local seen = { }
  for _index_0 = 1, #dicts do
    local _continue_0 = false
    repeat
      local dict = dicts[_index_0]
      if not (dict) then
        _continue_0 = true
        break
      end
      for _index_1 = 1, #dict do
        local pair = dict[_index_1]
        local key, value = pair[1], pair[2]
        if not (seen[key]) then
          seen[key] = true
          out[#out + 1] = {
            key,
            value
          }
        else
          for _index_2 = 1, #out do
            local entry = out[_index_2]
            if entry[1] == key then
              entry[2] = value
              break
            end
          end
        end
      end
      _continue_0 = true
    until true
    if not _continue_0 then
      break
    end
  end
  return out
end
local splice_replace
splice_replace = function(arr, start, count, items)
  local removed = { }
  for i = 1, count do
    removed[#removed + 1] = table.remove(arr, start + 1)
  end
  for i = #items, 1, -1 do
    table.insert(arr, start + 1, items[i])
  end
  return removed
end
local copy_props
copy_props = function(props)
  local out = { }
  for _index_0 = 1, #props do
    local entry = props[_index_0]
    out[#out + 1] = {
      entry[1],
      entry[2]
    }
  end
  return out
end
local remove_prop
remove_prop = function(props, key)
  for i = #props, 1, -1 do
    if props[i][1] == key then
      table.remove(props, i)
    end
  end
end
local ChantLayoutElement = oop.extend(nil, {
  init = function(self)
    self.bounds = Rect.new()
    self.origin = Point.new(0, 0)
    self.selected = false
    self.highlighted = false
  end,
  draw = function(self)
    return error("ChantLayout Elements must implement draw(ctxt)")
  end,
  createSvgNode = function(self)
    return error("ChantLayout Elements must implement createSvgNode(ctxt)")
  end,
  createSvgFragment = function(self)
    return error("ChantLayout Elements must implement createSvgFragment(ctxt)")
  end
})
local SvgShape = oop.extend(ChantLayoutElement, {
  createSvgNode = function(self, ctxt)
    return error("DOM non porté")
  end,
  createSvgFragment = function(self, ctxt)
    return QuickSvg.createFragment(self.svgTag, self:getSvgProps(ctxt))
  end
})
local VerticalLineVisualizer = oop.extend(SvgShape, {
  svgTag = "rect",
  getSvgProps = function(self, ctxt)
    local style = self:lineStyle(ctxt)
    return A("x", self.bounds.x, "y", self.bounds.y, "width", style.weight, "height", self.bounds.height, "fill", style.color, "class", style.cssClass)
  end
})
local neumeLineStyle
neumeLineStyle = function(ctxt)
  return {
    weight = ctxt.neumeLineWeight,
    color = ctxt.neumeLineColor,
    cssClass = "neumeLine"
  }
end
local DividerLineVisualizer = oop.extend(VerticalLineVisualizer, {
  init = function(self, ctxt, staffPosition0, staffPosition1, divider)
    ChantLayoutElement.init(self)
    self.divider = divider
    local y0 = ctxt:calculateHeightFromStaffPosition(staffPosition0)
    local y1 = ctxt:calculateHeightFromStaffPosition(staffPosition1)
    if y0 > y1 then
      local temp = y0
      y0 = y1
      y1 = temp
    end
    self.bounds.x = 0
    self.bounds.y = y0
    self.bounds.width = ctxt.dividerLineWeight
    self.bounds.height = y1 - y0
    self.origin.x = self.bounds.width / 2
    self.origin.y = y0
  end,
  lineStyle = function(self, ctxt)
    return {
      weight = ctxt.dividerLineWeight,
      color = ctxt.dividerLineColor,
      cssClass = "dividerLine"
    }
  end,
  getSvgProps = function(self, ctxt)
    local props = VerticalLineVisualizer.getSvgProps(self, ctxt)
    if self.divider then
      local cls = ordered_get(props, "class")
      if self.divider.selected then
        cls = cls .. " selected"
      end
      put(props, "class", cls)
      put(props, "source-index", self.divider.sourceIndex)
      put(props, "element-index", self.divider.elementIndex)
      put(props, "source", self.divider)
    end
    return props
  end
})
local NeumeLineVisualizer = oop.extend(VerticalLineVisualizer, {
  init = function(self, ctxt, note0, note1, hanging)
    ChantLayoutElement.init(self)
    local staffPosition0 = note0.staffPosition
    local staffPosition1 = nil
    if type(note1) == "number" then
      staffPosition1 = note1
    elseif note1 then
      staffPosition1 = note1.staffPosition
    else
      staffPosition1 = note0.staffPosition + 4
    end
    local upperNote = note0
    local lowerNote
    if type(note1) == "table" then
      lowerNote = note1
    else
      lowerNote = nil
    end
    if staffPosition0 < staffPosition1 then
      local temp = staffPosition0
      staffPosition0 = staffPosition1
      staffPosition1 = temp
      upperNote, lowerNote = lowerNote, upperNote
    end
    if hanging and staffPosition0 - staffPosition1 > 4 then
      staffPosition1 = staffPosition0 - 4
    end
    local y0 = ctxt:calculateHeightFromStaffPosition(staffPosition0)
    local y1 = 0
    if hanging then
      local queue
      if upperNote and lowerNote then
        queue = stemQueue(lowerNote, upperNote)
      else
        queue = nil
      end
      local extendStem = false
      if queue == nil then
        extendStem = math.abs(staffPosition0) % 2 == 1 and staffPosition1 > -3
      else
        extendStem = queue == ledgerLines.StemQueue.OnSpaceAboveBottomLine
      end
      if staffPosition0 - staffPosition1 == 1 and extendStem then
        staffPosition1 = staffPosition1 - 1
      end
      y1 = y1 + ((ctxt.glyphPunctumHeight * ctxt.glyphScaling) / 2.2)
    end
    y1 = y1 + ctxt:calculateHeightFromStaffPosition(staffPosition1)
    self.bounds.x = 0
    self.bounds.y = y0
    self.bounds.width = ctxt.neumeLineWeight
    self.bounds.height = y1 - y0
    self.origin.x = 0
    self.origin.y = 0
  end,
  lineStyle = function(self, ctxt)
    return neumeLineStyle(ctxt)
  end
})
local NeumeBeamVisualizer = oop.extend(SvgShape, {
  svgTag = "polygon",
  init = function(self, ctxt, x0, x1, staffPosition0, staffPosition1, yOffset)
    ChantLayoutElement.init(self)
    if yOffset == nil then
      yOffset = 0
    end
    local y0 = ctxt:calculateHeightFromStaffPosition(staffPosition0)
    local y1 = ctxt:calculateHeightFromStaffPosition(staffPosition1)
    if y0 == y1 and x0 == x1 then
      y0 = y0 - (ctxt.staffInterval / 2)
      x0 = x0 - (ctxt.staffInterval * 2 / 3)
    end
    self.bounds.x = x0
    self.bounds.y = y0 + (yOffset * ctxt.neumeLineWeight * 6)
    self.bounds.width = x1 - x0
    self.bounds.height = y1 - y0
    self.origin.x = 0
    self.origin.y = 0
  end,
  getPoints = function(self, ctxt)
    local lineHeight = ctxt.neumeLineWeight * 3
    return {
      x0 = self.bounds.x - ctxt.neumeLineWeight / 2,
      x1 = self.bounds.x + self.bounds.width + ctxt.neumeLineWeight / 2,
      y0 = self.bounds.y,
      y1 = self.bounds.y + self.bounds.height,
      height = lineHeight
    }
  end,
  getSvgProps = function(self, ctxt)
    local p = self:getPoints(ctxt)
    local points = js.numstr(p.x0) .. "," .. js.numstr(p.y0 + p.height / 2) .. " " .. js.numstr(p.x0) .. "," .. js.numstr(p.y0 - p.height / 2) .. " " .. js.numstr(p.x1) .. "," .. js.numstr(p.y1 - p.height / 2) .. " " .. js.numstr(p.x1) .. "," .. js.numstr(p.y1 + p.height / 2)
    return A("points", points, "fill", ctxt.neumeLineColor, "class", "neumeBeam")
  end
})
local VirgaLineVisualizer = oop.extend(VerticalLineVisualizer, {
  init = function(self, ctxt, note, fusedShift)
    ChantLayoutElement.init(self)
    if fusedShift == nil then
      fusedShift = 0
    end
    local staffPosition = note.staffPosition
    local y0 = ctxt:calculateHeightFromStaffPosition(staffPosition)
    local queue = stemQueue(note, note, math.min(fusedShift, 0))
    local long = false
    if queue == nil then
      long = math.abs(js.jsmod(staffPosition, 2)) ~= 0
    elseif fusedShift == -1 then
      long = queue == ledgerLines.StemQueue.OnSpaceAboveBottomLine
    elseif fusedShift < 0 then
      long = queue == ledgerLines.StemQueue.OnBottomLine or queue == ledgerLines.StemQueue.OnLineAboveBottomLine
    else
      long = queue == ledgerLines.StemQueue.OnLineAboveBottomLine
    end
    local y1 = nil
    if not long then
      y1 = y0 + ctxt.staffInterval * 1.8
    else
      y1 = y0 + ctxt.staffInterval * 2.7
    end
    self.bounds.x = 0
    self.bounds.y = y0
    self.bounds.width = ctxt.neumeLineWeight
    self.bounds.height = y1 - y0
    self.origin.x = 0
    self.origin.y = 0
  end,
  lineStyle = function(self, ctxt)
    return neumeLineStyle(ctxt)
  end
})
local LineaVisualizer = oop.extend(ChantLayoutElement, {
  init = function(self, ctxt, note, bar)
    ChantLayoutElement.init(self)
    if bar == nil then
      bar = false
    end
    local staffPosition = note.staffPosition
    if bar then
      local punctumHeight = Glyphs.PunctumQuadratum.bounds.height * ctxt.glyphScaling
      local barHeight = punctumHeight * 0.75
      local overhang = punctumHeight / 4
      self.bar = {
        y = overhang,
        height = barHeight
      }
      self.bounds.x = 0
      self.bounds.y = ctxt:calculateHeightFromStaffPosition(staffPosition) - barHeight / 2 - overhang
      self.bounds.width = Glyphs.PunctumQuadratum.bounds.width * ctxt.glyphScaling * 2.4 + ctxt.neumeLineWeight * 2
      self.bounds.height = barHeight + overhang * 2
      self.origin.x = ctxt.neumeLineWeight
      self.origin.y = 0
      return 
    end
    self.bar = nil
    local y0 = ctxt:calculateHeightFromStaffPosition(staffPosition) - note.origin.y
    local y1 = y0 + note.bounds.height
    self.bounds.x = 0
    self.bounds.y = y0
    self.bounds.width = ctxt.neumeLineWeight * 5 + note.bounds.width
    self.bounds.height = y1 - y0
    self.origin.x = ctxt.neumeLineWeight * 2.5
    self.origin.y = 0
  end,
  getRects = function(self, ctxt)
    local rects = { }
    local _list_0 = {
      self.bounds.x,
      self.bounds.x + self.bounds.width - ctxt.neumeLineWeight
    }
    for _index_0 = 1, #_list_0 do
      local x = _list_0[_index_0]
      rects[#rects + 1] = {
        x = x,
        y = self.bounds.y,
        width = ctxt.neumeLineWeight,
        height = self.bounds.height
      }
    end
    if self.bar then
      rects[#rects + 1] = {
        x = self.bounds.x + ctxt.neumeLineWeight,
        y = self.bounds.y + self.bar.y,
        width = self.bounds.width - ctxt.neumeLineWeight * 2,
        height = self.bar.height
      }
    end
    return rects
  end,
  getSvgProps = function(self, ctxt, rect)
    return A("x", rect.x, "y", rect.y, "width", rect.width, "height", rect.height, "fill", ctxt.neumeLineColor, "class", "neumeLine")
  end,
  createSvgFragment = function(self, ctxt)
    local parts = { }
    local _list_0 = self:getRects(ctxt)
    for _index_0 = 1, #_list_0 do
      local rect = _list_0[_index_0]
      parts[#parts + 1] = QuickSvg.createFragment("rect", self:getSvgProps(ctxt, rect))
    end
    return QuickSvg.createFragment("g", nil, table.concat(parts))
  end
})
local porrectusGlyphCodeRegex = R.compile([[^Porrectus([\d.]+)(Cavum)?$]], "")
local GlyphVisualizer = oop.extend(ChantLayoutElement, {
  init = function(self, ctxt, glyphCode, glyph)
    ChantLayoutElement.init(self)
    self.scale = 1
    self.glyph = nil
    return self:setGlyph(ctxt, glyphCode, glyph)
  end,
  setGlyph = function(self, ctxt, glyphCode, ownGlyph)
    if glyphCode == nil or glyphCode == "" then
      glyphCode = GlyphCode.None
    end
    local swash = nil
    if js.startswith16(glyphCode, "Porrectus") then
      swash = R.exec_at(porrectusGlyphCodeRegex, glyphCode, 0)
    end
    local glyphId = nil
    if swash and ctxt.glyphMultiplier ~= 1 then
      glyphId = "Porrectus" .. swash[1] .. "x" .. js.numstr(ctxt.glyphMultiplier) .. (swash[2] or "")
    else
      glyphId = glyphCode
    end
    if self.glyphId ~= glyphId then
      self.glyphCode = glyphCode
      self.glyphId = glyphId
      local glyph = ownGlyph
      if not (glyph) then
        if swash then
          glyph = porrectusGlyph(glyphId, tonumber(swash[1]), ctxt.glyphMultiplier, js.truthy(swash[2]))
        else
          glyph = Glyphs[glyphCode]
        end
      end
      self.glyph = glyph
      if swash then
        self.porrectusNoteDiff = tonumber(swash[1])
      else
        self.porrectusNoteDiff = 0
      end
      if ctxt.defs[glyphId] == nil then
        local getDefProps
        getDefProps = function()
          local attrs = A("id", ctxt.defIdPrefix .. glyphId, "class", "glyph")
          if ctxt.scaleDefs == true then
            put(attrs, "transform", "scale(" .. js.numstr(ctxt.glyphScaling) .. ")")
          end
          return attrs
        end
        ctxt.defOrder[#ctxt.defOrder + 1] = glyphId
        local makeDef
        makeDef = function()
          ctxt.defs[glyphId] = QuickSvg.createFragment("g", getDefProps(), QuickSvg.svgFragmentForGlyph(glyph, ctxt.negativeFillColor))
        end
        makeDef()
        ctxt.makeDefs[#ctxt.makeDefs + 1] = makeDef
      end
      self.align = glyph.align
    end
    local glyphScaling = ctxt.glyphScaling * self.scale
    self.origin.x = self.glyph.origin.x * glyphScaling
    self.origin.y = self.glyph.origin.y * glyphScaling
    self.bounds.x = 0
    self.bounds.y = -self.origin.y
    self.bounds.width = self.glyph.bounds.width * glyphScaling
    self.bounds.height = self.glyph.bounds.height * glyphScaling
  end,
  setStaffPosition = function(self, ctxt, staffPosition)
    self.bounds.y = ctxt:calculateHeightFromStaffPosition(staffPosition) - self.origin.y
  end,
  getSvgAttributes = function(self, ctxt, source)
    local className = ""
    if self.porrectusNoteDiff ~= 0 then
      local notes = source.neume.notes
      local noteIndex = js.arr_indexof(notes, source)
      local nextNote = notes[noteIndex + 2]
      if source.selected then
        if nextNote.selected then
          className = "selected"
        else
          className = "selectedA"
        end
      else
        if nextNote.selected then
          className = "selectedB"
        else
          className = ""
        end
      end
    else
      local isSelected = source and (source.selected or (source.model and source.model.selected))
      if isSelected then
        className = "selected"
      else
        className = ""
      end
    end
    local result = A("xlink:href", "#" .. ctxt.defIdPrefix .. self.glyphId, "class", className)
    if source then
      put(result, "source-index", source.sourceIndex)
      put(result, "element-index", source.elementIndex)
      if source.noteIndex ~= nil then
        put(result, "class", (ordered_get(result, "class")) .. " note")
        put(result, "id", ctxt.noteIdPrefix .. js.numstr(source.noteIndex + 1))
        if source.neume then
          local glyphCode = source.glyphVisualizer.glyphCode
          if self.porrectusNoteDiff ~= 0 then
            put(result, "class", (ordered_get(result, "class")) .. " porrectus porrectus-start")
          elseif glyphCode == "None" then
            put(result, "class", (ordered_get(result, "class")) .. " porrectus porrectus-end")
          end
        end
      end
    end
    if ctxt.scaleDefs == true then
      local x = self.bounds.x + self.origin.x
      local y = self.bounds.y + self.origin.y
      local scaleTransform = nil
      if self.scale ~= 1 then
        scaleTransform = "scale(" .. js.numstr(self.scale) .. ")"
        x = x / self.scale
        y = y / self.scale
      end
      put(result, "x", x)
      put(result, "y", y)
      if scaleTransform then
        put(result, "transform", scaleTransform)
      end
    else
      local glyphScaling = ctxt.glyphScaling * self.scale
      put(result, "x", (self.bounds.x + self.origin.x) / glyphScaling)
      put(result, "y", (self.bounds.y + self.origin.y) / glyphScaling)
      put(result, "transform", "scale(" .. js.numstr(glyphScaling) .. "," .. js.numstr(glyphScaling) .. ")")
    end
    return result
  end,
  createSvgFragment = function(self, ctxt, source)
    return QuickSvg.createFragment("use", self:getSvgAttributes(ctxt, source))
  end
})
local __nabcFonts = setmetatable({ }, {
  __mode = "k"
})
local __nabcFontNames = { }
local nabcFont
nabcFont = function(font)
  local drawn = __nabcFonts[font]
  if not (drawn) then
    local count = (__nabcFontNames[font.name] or 0) + 1
    __nabcFontNames[font.name] = count
    drawn = {
      id = ((function()
        if count > 1 then
          return tostring(font.name) .. "-" .. tostring(count)
        else
          return font.name
        end
      end)()),
      glyphs = { }
    }
    __nabcFonts[font] = drawn
  end
  return drawn
end
local nabcGlyph
nabcGlyph = function(font, name)
  local glyphs = nabcFont(font).glyphs
  if not (glyphs[name] ~= nil) then
    local width, height, depth, data = font.glyphs[name][1], font.glyphs[name][2], font.glyphs[name][3], font.glyphs[name][4]
    glyphs[name] = {
      paths = {
        {
          type = "positive",
          data = data
        }
      },
      bounds = {
        x = 0,
        y = -height,
        width = width,
        height = height + depth
      },
      origin = {
        x = 0,
        y = height
      }
    }
  end
  return glyphs[name]
end
local NabcNeumes = oop.extend(ChantLayoutElement, {
  init = function(self, ctxt, items, voice, font, phantom)
    ChantLayoutElement.init(self)
    self.voice = voice
    self.phantom = phantom or false
    self.xOffset = 0
    local unit = (ctxt.nabcSize * ctxt.staffInterval) / font.unitsPerEm
    self.unit = unit
    local layout = nabc.layoutNabc(items, font, {
      interElementSpace = (NabcDimensions.interElementSpace * ctxt.staffInterval) / unit,
      largerSpace = (NabcDimensions.largerSpace * ctxt.staffInterval) / unit,
      alignment = ctxt.nabcAlignment,
      errorWidth = font.unitsPerEm * 0.6 * 2
    })
    self.layout = layout
    local fontId = nabcFont(font).id
    self.glyphs = { }
    if not (self.phantom) then
      local _list_0 = layout.glyphs
      for _index_0 = 1, #_list_0 do
        local placed = _list_0[_index_0]
        local id = "Nabc-" .. tostring(fontId) .. "-" .. tostring(nabc.glyphNameOfNabc(placed.name))
        local glyph = nabcGlyph(font, placed.name)
        local visualizer = GlyphVisualizer.new(ctxt, id, glyph)
        visualizer.scale = unit / ctxt.glyphScaling
        visualizer:setGlyph(ctxt, id, glyph)
        visualizer.bounds.x = placed.x * unit
        self.glyphs[#self.glyphs + 1] = visualizer
      end
    end
    local right = layout.width
    local _list_0 = layout.glyphs
    for _index_0 = 1, #_list_0 do
      local placed = _list_0[_index_0]
      right = math.max(right, placed.x + font.glyphs[placed.name][1])
    end
    self.bounds.x = layout.left * unit
    self.bounds.width = (right - layout.left) * unit
    self.bounds.height = (layout.height + layout.depth) * unit
    return self:setBaseline(0)
  end,
  moveBy = function(self, dx)
    self.xOffset = self.xOffset + dx
    self.bounds.x = self.bounds.x + dx
    local _list_0 = self.glyphs
    for _index_0 = 1, #_list_0 do
      local glyph = _list_0[_index_0]
      glyph.bounds.x = glyph.bounds.x + dx
    end
  end,
  setBaseline = function(self, baseline)
    self.baseline = baseline
    self.bounds.y = baseline - self.layout.height * self.unit
    for i = 1, #self.glyphs do
      local visualizer = self.glyphs[i]
      visualizer.bounds.y = baseline - self.layout.glyphs[i].y * self.unit - visualizer.origin.y
    end
  end,
  errorAttributes = function(self, ctxt, x)
    local family = R.replace((R.compile([["]], "g")), ctxt.textStyles.lyric.font, "'")
    return A("class", "nabcError", "x", self.xOffset + x * self.unit, "y", self.baseline, "font-family", family, "font-size", 0.6 * ctxt.nabcSize * ctxt.staffInterval, "fill", ctxt.neumeLineColor)
  end,
  getSvgAttributes = function(self)
    return A("class", "nabc nabc-" .. (self.voice + 1))
  end,
  createSvgFragment = function(self, ctxt)
    local inner = { }
    local _list_0 = self.glyphs
    for _index_0 = 1, #_list_0 do
      local glyph = _list_0[_index_0]
      inner[#inner + 1] = glyph:createSvgFragment(ctxt)
    end
    local _list_1 = self.layout.errors
    for _index_0 = 1, #_list_1 do
      local x = _list_1[_index_0]
      inner[#inner + 1] = QuickSvg.createFragment("text", self:errorAttributes(ctxt, x), "ERR")
    end
    return QuickSvg.createFragment("g", self:getSvgAttributes(), table.concat(inner))
  end
})
local BraceVisualizer = oop.extend(ChantLayoutElement, {
  getSvgPathProps = function(self, ctxt)
    return A("d", self:generatePathString(), "stroke", ctxt.neumeLineColor, "stroke-width", js.numstr(ctxt.staffLineWeight) .. "px", "fill", "none", "class", "brace")
  end,
  createSvgFragment = function(self, ctxt)
    local fragment = QuickSvg.createFragment("path", self:getSvgPathProps(ctxt))
    if self.accent then
      fragment = fragment .. self.accent:createSvgFragment(ctxt)
      return QuickSvg.createFragment("g", A("class", "accentedBrace"), fragment)
    end
    return fragment
  end
})
local RoundBraceVisualizer = oop.extend(BraceVisualizer, {
  init = function(self, ctxt, x1, x2, y, isAbove)
    ChantLayoutElement.init(self)
    self.ignoreBounds = true
    if x1 > x2 then
      local temp = x1
      x1 = x2
      x2 = temp
    end
    self.isAbove = isAbove
    self.braceHeight = (3 * ctxt.staffInterval) / 2
    self.bounds = Rect.new(x1, ((function()
      if isAbove then
        return y - self.braceHeight
      else
        return y
      end
    end)()), x2 - x1, self.braceHeight)
    self.origin.x = 0
    self.origin.y = 0
  end,
  getPathPoints = function(self)
    local x1 = self.bounds.x
    local x2 = self.bounds:right()
    local width = self.bounds.width
    local dx = width / 6
    local dy = self.bounds.height
    local y = nil
    if self.isAbove then
      y = self.bounds:bottom()
      dy = -dy
    else
      y = self.bounds.y
    end
    local cx1 = x1 + dx
    local cy = y + dy
    local cx2 = x2 - dx
    return {
      x1 = x1,
      x2 = x2,
      y = y,
      cx1 = cx1,
      cx2 = cx2,
      cy = cy
    }
  end,
  generatePathString = function(self)
    local p = self:getPathPoints()
    local dp = 2
    return "M " .. js.tofixed(p.x1, dp) .. " " .. js.tofixed(p.y, dp) .. " C " .. js.tofixed(p.cx1, dp) .. " " .. js.tofixed(p.cy, dp) .. " " .. js.tofixed(p.cx2, dp) .. " " .. js.tofixed(p.cy, dp) .. " " .. js.tofixed(p.x2, dp) .. " " .. js.tofixed(p.y, dp)
  end
})
local CurlyBraceVisualizer = oop.extend(BraceVisualizer, {
  init = function(self, ctxt, x1, x2, y, isAbove, addAcuteAccent)
    ChantLayoutElement.init(self)
    if isAbove == nil then
      isAbove = true
    end
    if addAcuteAccent == nil then
      addAcuteAccent = false
    end
    if x1 > x2 then
      local temp = x1
      x1 = x2
      x2 = temp
    end
    self.isAbove = isAbove
    self.braceHeight = ctxt.staffInterval / 2
    if isAbove then
      y = y - self.braceHeight
    end
    self.braceBounds = Rect.new(x1, y, x2 - x1, self.braceHeight)
    local bounds = self.braceBounds:clone()
    if addAcuteAccent and isAbove then
      self.accent = GlyphVisualizer.new(ctxt, GlyphCode.AcuteAccent)
      self.accent.bounds.x = self.accent.bounds.x + (bounds.x + (x2 - x1) / 2)
      self.accent.bounds.y = self.accent.bounds.y + (bounds.y - ctxt.staffInterval / 4)
      bounds:union(self.accent.bounds)
    end
    self.bounds = bounds
    self.origin.x = 0
    self.origin.y = 0
  end,
  generatePathString = function(self)
    local q = 0.6
    local x1 = self.braceBounds.x
    local x2 = self.braceBounds:right()
    local width = self.braceBounds.width
    local y = nil
    local h = nil
    if self.isAbove then
      y = self.braceBounds:bottom()
      h = -self.braceHeight
    else
      y = self.braceBounds.y
      h = self.braceHeight
    end
    local qy1 = y + q * h
    local qx2 = x1 + 0.25 * width
    local qy2 = y + (1 - q) * h
    local tx1 = x1 + 0.5 * width
    local ty1 = y + h
    local qy3 = y + q * h
    local qx4 = x1 + 0.75 * width
    local qy4 = y + (1 - q) * h
    local dp = 2
    return "M " .. js.tofixed(x1, dp) .. " " .. js.tofixed(y, dp) .. " Q " .. js.tofixed(x1, dp) .. " " .. js.tofixed(qy1, dp) .. " " .. js.tofixed(qx2, dp) .. " " .. js.tofixed(qy2, dp) .. " T " .. js.tofixed(tx1, dp) .. " " .. js.tofixed(ty1, dp) .. " M " .. js.tofixed(x2, dp) .. " " .. js.tofixed(y, dp) .. " Q " .. js.tofixed(x2, dp) .. " " .. js.tofixed(qy3, dp) .. " " .. js.tofixed(qx4, dp) .. " " .. js.tofixed(qy4, dp) .. " T " .. js.tofixed(tx1, dp) .. " " .. js.tofixed(ty1, dp)
  end
})
local TextSpan = oop.extend(nil, {
  init = function(self, text, propertyArray, activeTags, index, extraProps)
    if propertyArray == nil then
      propertyArray = { }
    end
    if index == nil then
      index = 0
    end
    self.text = text
    self.propertyArray = propertyArray
    self.activeTags = activeTags or { }
    self.index = index
    self.newLineSet = false
    if extraProps then
      if extraProps.xOffset ~= nil then
        self.xOffset = extraProps.xOffset
      end
      if extraProps.newLine ~= nil then
        self.newLine = extraProps.newLine
        self.newLineSet = true
      end
    end
  end,
  mergedProperties = function(self)
    if self.propertiesVersion ~= textStyleVersion then
      self.propertiesVersion = textStyleVersion
      self.cachedProperties = merge_property_dicts(self.propertyArray)
      self.cachedCss = nil
    end
    return self.cachedProperties
  end,
  properties = function(self)
    local result = { }
    local _list_0 = self:mergedProperties()
    for _index_0 = 1, #_list_0 do
      local pair = _list_0[_index_0]
      result[#result + 1] = {
        pair[1],
        pair[2]
      }
    end
    if self.xOffset ~= nil then
      result[#result + 1] = {
        "xOffset",
        self.xOffset
      }
    end
    if self.newLineSet then
      result[#result + 1] = {
        "newLine",
        self.newLine
      }
    end
    return result
  end,
  getCss = function(self)
    if self.cachedCss == nil then
      self.cachedCss = getCssForProperties(self:mergedProperties())
    end
    local css = self.cachedCss
    if js.truthy(self.xOffset) then
      css = css .. "xOffset: " .. js.jsstring(self.xOffset) .. ";"
    end
    if js.truthy(self.newLine) then
      css = css .. "newLine: " .. js.jsstring(self.newLine) .. ";"
    end
    return css
  end,
  clone = function(self)
    local result = getmetatable(self).new(self.text, self.propertyArray, self.activeTags, self.index)
    if self.xOffset ~= nil then
      result.xOffset = self.xOffset
    end
    if self.newLineSet then
      result.newLine = self.newLine
      result.newLineSet = true
    end
    if self.wrappedSpace ~= nil then
      result.wrappedSpace = self.wrappedSpace
    end
    return result
  end
})
local MarkupStackFrame = oop.extend(nil, {
  init = function(self, tagName, startIndex, propertyArray, symbol)
    if propertyArray == nil then
      propertyArray = { }
    end
    self.tagName = tagName
    self.startIndex = startIndex
    self.propertyArray = propertyArray
    if js.truthy(symbol) then
      self.symbol = symbol
    end
  end
})
MarkupStackFrame.createStackFrame = function(ctxt, tagName, startIndex, extraProperties, symbol)
  if extraProperties == nil then
    extraProperties = { }
  end
  if symbol == nil then
    symbol = ""
  end
  return MarkupStackFrame.new(tagName, startIndex, {
    ctxt.fontStyleDictionary[tagName],
    extraProperties
  }, symbol)
end
local subsForTspans = { }
subsForTspans["&"] = "&amp;"
subsForTspans["<"] = "&lt;"
subsForTspans[">"] = "&gt;"
local parseNewLine
parseNewLine = function(newLine)
  return js.parseint(newLine)
end
local markupRegexSource = [==[(<br\/?>)|<v>([\s\S]*?)(?:<\/v>|$)|(\*)(?=\s*\*|[^*]*(?:$|<v>))|(\+)|<sp>(?:(~)|(')?([ao]e|[æœaeiouy]))<\/sp>|<sp>([arv])\/<\/sp>\.?|([arv])\/\.|([℣℟])\.?|(?:([*_^%])|<(\/)?([bceiuv]|ul|sc|tt|font)(?:\s+(?:family="([^"]+)"|fill="([^"]+)"|class="([^"]+)"))*>)(?=(?:(.+?)(?:\11|<\/\13>))?)|<sp>([^<]*?)<\/sp>]==] .. "|(" .. gabcEscapes.escapedSource .. ")"
local markupRegex = R.compile(markupRegexSource, "gi")
local vTagRegex = R.compile([===[\{greextra\}\{([^}]*)\}|\{?(\\?')?(?:\\([ao]e|æœaeiouy))\}?|\\'\{?([æœaeiouy])\}?|\\([a-z@]+)\*?((?:\s*(?:\[[^\]]*\]|\{(?:[^{}]|\{[^{}]*\})*\}))*)|\\([&%$#_{}])|[{}]]===], "gi")
local capitalTagRegex = R.compile([==[^<\/?[a-z]*[A-Z]|<\/[a-z]*[A-Z][a-z]*>$]==], "")
local greextraCommands = {
  grecross = "Cross",
  grealtcross = "Cross.alt",
  gredagger = "Dagger",
  greheightstar = "StarHeight",
  gresixstar = "StarSix",
  grestar = "StarSix",
  gothrbar = "RWithBarGoth",
  gothvbar = "VWithBarGoth"
}
local texCommandsWithoutText = R.compile([==[^(?:gre|[hv]space$|[hv]skip$|kern$|rule$|[hv]?phantom$|color$|label$|(?:set|addto)length$)]==], "i")
local greextraNameRegex = R.compile([==[^greextra$]==], "i")
local braceArgsRegex = R.compile([==[\{([^{}]*)\}]==], "")
local whitespaceRunRegex = R.compile("\\s+", "g")
local breakRegex = R.compile("\\s+|$", "g")
local tspanEscapeRegex = R.compile([==[[&<>]]==], "g")
local escapeForTspan
escapeForTspan = function(v)
  local str = js.jsstring(v)
  return R.replace(tspanEscapeRegex, str, function(m)
    return subsForTspans[m.text]
  end)
end
local TextElement = oop.extend(ChantLayoutElement, {
  init = function(self, ctxt, text, fontFamily, fontSize, textAnchor, sourceIndex, sourceGabc, textType, measure)
    ChantLayoutElement.init(self)
    if measure == nil then
      measure = true
    end
    self.bounds.x = 0
    self.bounds.y = 0
    self.bounds.width = 0
    self.bounds.height = 0
    self.origin.x = 0
    self.origin.y = 0
    self.fontFamily = fontFamily
    self.fontSize = fontSize
    self.textAnchor = textAnchor
    self.sourceIndex = sourceIndex
    if sourceGabc ~= nil then
      self.sourceGabc = restoreEscapes(sourceGabc)
    end
    self.dominantBaseline = "baseline"
    if textType then
      self.textType = textType
    end
    self:generateSpansFromText(ctxt, text)
    if measure then
      return self:recalculateMetrics(ctxt)
    end
  end,
  getFromScore = function(self, score)
    return self.textType.getFromScore(score, self)
  end,
  generateSpansFromText = function(self, ctxt, text)
    text = R.replace(whitespaceRunRegex, text, " ")
    self.text = ""
    self.spans = { }
    self.wrappedSpans = nil
    if text == "*" or text == "+" or text == "†" then
      local properties = nil
      if text == "*" then
        properties = {
          ctxt.asteriskProperties
        }
      elseif text == "+" then
        properties = {
          ctxt.plusProperties
        }
      end
      text = js.jsor(ctxt.specialCharText(text), text)
      self.spans[1] = TextSpan.new(text, properties)
      return 
    end
    local markupStack = { }
    local spanStartIndex = 0
    local newLineInNextSpan = 0
    local closeSpan
    closeSpan = function(spanText, index, extraProperties)
      if spanText == "" and not self.dropCap then
        return 
      end
      self.text = self.text .. spanText
      local properties = { }
      for _index_0 = 1, #markupStack do
        local frame = markupStack[_index_0]
        local _list_0 = frame.propertyArray
        for _index_1 = 1, #_list_0 do
          local d = _list_0[_index_1]
          properties[#properties + 1] = d
        end
      end
      if extraProperties then
        properties[#properties + 1] = extraProperties
      end
      local tags = { }
      for _index_0 = 1, #markupStack do
        local frame = markupStack[_index_0]
        tags[#tags + 1] = frame.tagName
      end
      local span = TextSpan.new(spanText, properties, tags, index)
      self.spans[#self.spans + 1] = span
      if newLineInNextSpan ~= 0 then
        span.newLine = newLineInNextSpan
        span.newLineSet = true
        newLineInNextSpan = 0
      end
    end
    local closeCurrentSpan
    closeCurrentSpan = function(index)
      return closeSpan(js.substring16(text, spanStartIndex, index), spanStartIndex)
    end
    local openedAsterisk = false
    local last = 0
    while true do
      local _continue_0 = false
      repeat
        local m = R.exec_at(markupRegex, text, last)
        if not (m) then
          break
        end
        local newLine = m[1]
        local vTag = m[2]
        local asterisk = m[3]
        local plus = m[4]
        local tilde = m[5]
        local accent = m[6]
        local vowelLigature = m[7]
        local specialChar = m[8]
        local specialChar2 = m[9]
        local specialChar3 = m[10]
        local markupSymbol = m[11]
        local closingTag = m[12]
        local tagName = m[13]
        local family = m[14]
        local fill = m[15]
        local cssClass = m[16]
        local enclosedText = m[17]
        local special = m[18]
        local escaped = m[19]
        specialChar = specialChar or specialChar2 or specialChar3
        if capitalTagRegex and R.test(capitalTagRegex, m.text) then
          last = m.index + 1
          _continue_0 = true
          break
        end
        if newLine then
          if m.index > spanStartIndex then
            closeCurrentSpan(m.index)
          end
          newLineInNextSpan = newLineInNextSpan + 1
        elseif vTag then
          closeCurrentSpan(m.index)
          local vLast = 0
          local iOffset = 0
          while true do
            local vMatch = R.exec_at(vTagRegex, vTag, vLast)
            if not (vMatch) then
              break
            end
            if vLast < vMatch.index then
              closeSpan(js.slice16(vTag, vLast, vMatch.index), m.index + vLast + iOffset)
              iOffset = 3
            end
            local greextra = vMatch[1]
            local vaccent = vMatch[2]
            local diphthong = vMatch[3]
            local accentedVowel = vMatch[4]
            local command = vMatch[5]
            local args = vMatch[6]
            local vescaped = vMatch[7]
            local char = ""
            local adjusted = false
            local braceIndex = -1
            if diphthong then
              char = makeLigature(diphthong)
              if vaccent then
                char = addAccent(char)
              end
              closeSpan(char, m.index + vMatch.index + iOffset)
            elseif accentedVowel then
              closeSpan(addAccent(accentedVowel), m.index + vMatch.index + iOffset)
            elseif vescaped then
              closeSpan(vescaped, m.index + vMatch.index + iOffset)
            else
              if command then
                if R.test(greextraNameRegex, command) then
                  local bm = R.exec_at(braceArgsRegex, args, 0)
                  greextra = bm and bm[1] or nil
                else
                  greextra = greextraCommands[js.lower(command)]
                end
                braceIndex = js.indexof16(args, "{", 0)
                adjusted = not greextra and braceIndex >= 0 and not R.test(texCommandsWithoutText, command)
              end
              char = greextra and greextraGlyphs[greextra] or nil
              if char then
                closeSpan(char, m.index + vMatch.index + iOffset, A("font-family", "greextra"))
              end
            end
            vLast = vMatch.endpos
            if adjusted then
              vLast = vLast - (js.length16(args) - braceIndex)
            end
            iOffset = 3
          end
          if vLast < js.length16(vTag) then
            closeSpan(js.slice16(vTag, vLast), m.index + vLast + iOffset)
          end
        elseif asterisk then
          closeCurrentSpan(m.index)
          if #markupStack > 0 and markupStack[#markupStack].symbol == asterisk then
            table.remove(markupStack)
          else
            closeSpan(js.jsor(ctxt.specialCharText(asterisk), "*"), m.index, ctxt.asteriskProperties)
          end
        elseif plus then
          closeCurrentSpan(m.index)
          closeSpan(js.jsor(ctxt.specialCharText(plus), "+"), m.index, ctxt.plusProperties)
        elseif tilde then
          closeCurrentSpan(m.index)
          closeSpan("∼", m.index)
        elseif vowelLigature then
          local vowel = makeLigature(vowelLigature)
          if accent then
            vowel = addAccent(vowel)
          end
          closeCurrentSpan(m.index)
          closeSpan(vowel, m.index)
        elseif specialChar then
          closeCurrentSpan(m.index)
          closeSpan(ctxt.textBeforeSpecialChar .. ctxt.specialCharText(specialChar) .. ctxt.textAfterSpecialChar, m.index, ctxt.specialCharProperties)
        elseif escaped then
          closeCurrentSpan(m.index)
          closeSpan(unescapeText(escaped), m.index)
        elseif special ~= nil then
          closeCurrentSpan(m.index)
          local specialText
          if ctxt.specials[special] ~= nil then
            specialText = ctxt.specials[special]
          else
            specialText = special
          end
          if specialText == "*" then
            closeSpan(js.jsor(ctxt.specialCharText("*"), "*"), m.index, ctxt.asteriskProperties)
          elseif specialText == "+" then
            closeSpan(js.jsor(ctxt.specialCharText("+"), "+"), m.index, ctxt.plusProperties)
          else
            closeSpan(specialText, m.index)
          end
        else
          if markupSymbol == "*" then
            if enclosedText and R.test((R.compile([==[[^\s*]]==], "")), enclosedText) then
              openedAsterisk = true
            elseif openedAsterisk then
              openedAsterisk = false
            else
              last = m.endpos
              _continue_0 = true
              break
            end
          end
          if markupSymbol then
            tagName = ctxt.markupSymbolDictionary[markupSymbol]
            if #markupStack > 0 and markupStack[#markupStack].tagName == tagName and markupStack[#markupStack].symbol == markupSymbol then
              closingTag = true
            end
          end
          if #markupStack > 0 and markupStack[#markupStack].tagName == tagName then
            closeCurrentSpan(m.index)
            if closingTag then
              table.remove(markupStack)
            end
          else
            closeCurrentSpan(m.index)
            if closingTag then
              local found = -1
              for i = 1, #markupStack do
                if markupStack[i].tagName == tagName then
                  found = i
                  break
                end
              end
              if found > 0 then
                table.remove(markupStack, found)
              end
            else
              local extraProperties = A()
              if family then
                put(extraProperties, "font-family", family)
              end
              if fill then
                put(extraProperties, "fill", fill)
              end
              if cssClass then
                put(extraProperties, "class", cssClass)
              end
              markupStack[#markupStack + 1] = MarkupStackFrame.createStackFrame(ctxt, tagName, m.index, extraProperties, markupSymbol)
            end
          end
        end
        last = m.endpos
        spanStartIndex = m.index + js.length16(m.text)
        _continue_0 = true
      until true
      if not _continue_0 then
        break
      end
    end
    if spanStartIndex < js.length16(text) or #self.spans == 0 then
      return closeSpan(js.slice16(text, spanStartIndex), spanStartIndex)
    end
  end,
  fontSizeForProperties = function(self, ctxt, properties)
    if properties == nil then
      properties = { }
    end
    local size = ordered_get(properties, "font-size")
    if size == nil then
      return self.fontSize(ctxt) * (self.resize or 1)
    end
    local fontSize = js.parsefloat(size)
    if not fontSize then
      fontSize = self.fontSize(ctxt)
    end
    if type(size) == "string" and js.endswith16(size, "%") then
      fontSize = fontSize * (self.fontSize(ctxt) / 100)
    end
    return fontSize * (self.resize or 1)
  end,
  lineSpacing = function(self, ctxt)
    if self.textType and ctxt.textStyles[self.textType.key].lineHeight ~= nil then
      return ctxt.textStyles[self.textType.key].lineHeight
    else
      return 1.1
    end
  end,
  lineBreakHeight = function(self, ctxt, span, properties)
    if properties == nil then
      properties = span:mergedProperties()
    end
    return self:lineSpacing(ctxt) * self:fontSizeForProperties(ctxt, properties) * (parseNewLine(span.newLine) or 1)
  end,
  getCanvasFontForProperties = function(self, ctxt, properties)
    if properties == nil then
      properties = { }
    end
    local font = ""
    if ordered_get(properties, "font-style") == "italic" then
      font = font .. "italic "
    end
    if ordered_get(properties, "font-variant") == "small-caps" then
      font = font .. "small-caps "
    end
    if ordered_get(properties, "font-weight") == "bold" then
      font = font .. "bold "
    end
    font = font .. js.numstr(self:fontSizeForProperties(ctxt, properties)) .. "px "
    return font .. (ordered_get(properties, "font-family") or self.fontFamily(ctxt))
  end,
  measureSubstringBBox = function(self, ctxt, length)
    return self:measureSubstring(ctxt, length, true)
  end,
  measureSubstring = function(self, ctxt, length, returnBBox, lastLineOnly, strategy)
    if returnBBox == nil then
      returnBBox = false
    end
    if lastLineOnly == nil then
      lastLineOnly = false
    end
    if strategy == nil then
      strategy = ctxt.textMeasuringStrategy
    end
    if length == 0 then
      return 0
    end
    if not length then
      length = math.huge
    end
    local lines = nil
    if length < 0 then
      lines = -length
      length = math.huge
    end
    local width = 0
    local widths = { }
    local newLineSpans = {
      self.spans[1]
    }
    local subStringLength = 0
    local fontSize = self.fontSize(ctxt) * (self.resize or 1)
    local baseline = 0
    local bbox = Rect.new(0, 0, 0, 0)
    for i = 1, #self.spans do
      local span = self.spans[i]
      local myText = js.slice16(span.text, 0, length - subStringLength)
      if js.truthy(span.newLine) then
        baseline = baseline + self:lineBreakHeight(ctxt, span)
        if not lines and self.rightAligned == true and length == math.huge then
          newLineSpans[#newLineSpans].xOffset = self.firstLineMaxWidth - width
          newLineSpans[#newLineSpans + 1] = span
        else
          if lines then
            lines = lines - 1
            if lines == 0 then
              break
            end
          end
        end
        widths[#widths + 1] = width
        width = 0
      end
      if strategy == TextMeasuringStrategy.Canvas then
        error("canvas non porté")
      elseif strategy == TextMeasuringStrategy.OpenTypeJS and ctxt.fontDictionary then
        local properties = span:mergedProperties()
        local font = ctxt:getFontForProperties(properties, (ordered_get(properties, "font-family") or self.fontFamily(ctxt)))
        local smallCaps = ordered_get(properties, "font-variant") == "small-caps"
        local spanFontSize = self:fontSizeForProperties(ctxt, properties)
        if not (font.getPath) then
          local run = ctxt:layoutFontkitText(font, myText, smallCaps)
          local multiplier = spanFontSize / font.unitsPerEm
          local subBbox = run.bbox
          local subWidth = run.advanceWidth * multiplier
          bbox:unionWith(width + subBbox.minX * multiplier, baseline - subBbox.maxY * multiplier, subWidth - subBbox.minX * multiplier, subBbox.height * multiplier)
          width = width + subWidth
          if js.isa(self, D.DropCap) then
            width = width - (subBbox.minX * multiplier)
          end
        else
          local measured = ctxt:measureOpenTypeText(font, myText, spanFontSize, smallCaps)
          local subBbox = measured.bbox
          local subWidth = measured.advanceWidth
          bbox:unionWith(width + subBbox.x1, baseline + subBbox.y1, subWidth - subBbox.x1, subBbox.y2 - subBbox.y1)
          width = width + subWidth
          if js.isa(self, D.DropCap) then
            width = width - subBbox.x1
          end
        end
      elseif strategy == TextMeasuringStrategy.Svg then
        error("DOM non porté")
      end
      subStringLength = subStringLength + js.length16(myText)
      if subStringLength == length then
        break
      end
    end
    if not lines and js.truthy(width) and #newLineSpans > 0 and self.rightAligned == true and length == math.huge then
      newLineSpans[#newLineSpans].xOffset = self.firstLineMaxWidth - width
    end
    if not (lastLineOnly) then
      width = js.jsmax(width, unpack(widths))
    end
    if returnBBox == true then
      return {
        width = width,
        height = bbox.height,
        x = bbox.x,
        y = bbox.y
      }
    end
    return width
  end,
  getLines = function(self)
    local lines = { }
    local index = 0
    local textIndex = 0
    for i = 1, #self.spans do
      local span = self.spans[i]
      if i == 1 or js.truthy(span.newLine) then
        if span.newLine == true then
          textIndex = textIndex + js.length16(span.wrappedSpace or " ")
        end
        lines[#lines + 1] = {
          start = index,
          ["end"] = index,
          textStart = textIndex,
          xOffset = span.xOffset or 0
        }
      end
      index = index + js.length16(span.text)
      textIndex = textIndex + js.length16(span.text)
      lines[#lines]["end"] = index
    end
    return lines
  end,
  unwrap = function(self)
    local wrapped = self.wrappedSpans
    if not (wrapped) then
      return 
    end
    for i = #wrapped, 1, -1 do
      splice_replace(self.spans, wrapped[i].index, wrapped[i].count, wrapped[i].spans)
    end
    self.wrappedSpans = nil
  end,
  recalculateMetrics = function(self, ctxt, resetNewLines)
    if resetNewLines == nil then
      resetNewLines = true
    end
    if resetNewLines then
      self.maxWidth = nil
      self.firstLineMaxWidth = nil
      self.rightAligned = nil
      self.resize = nil
      self.numLines = nil
      self:unwrap()
      local _list_0 = self.spans
      for _index_0 = 1, #_list_0 do
        local span = _list_0[_index_0]
        span.xOffset = nil
      end
    end
    self.bounds.x = 0
    self.bounds.y = 0
    self.origin.x = 0
    local bbox = self:measureSubstringBBox(ctxt)
    self.bounds.width = bbox.width
    self.bounds.height = bbox.height
    self.origin.y = -bbox.y
    self.origin.x = -bbox.x
    local num = 1
    local _list_0 = self.spans
    for _index_0 = 1, #_list_0 do
      local span = _list_0[_index_0]
      num = num + ((function()
        if span.newLine then
          return (parseNewLine(span.newLine) or 1)
        else
          return 0
        end
      end)())
    end
    self.numLines = num
  end,
  setMaxWidth = function(self, ctxt, maxWidth, firstLineMaxWidth)
    if firstLineMaxWidth == nil then
      firstLineMaxWidth = maxWidth
    end
    if self.wrappedSpans then
      self:recalculateMetrics(ctxt)
    end
    if self.bounds.width > maxWidth then
      self.maxWidth = maxWidth
      local percentage = maxWidth / self.bounds.width
      if js.isa(self, D.Lyric) and percentage >= 0.85 then
        self.resize = percentage
        self.needsLayout = true
      else
        if firstLineMaxWidth < 0 then
          firstLineMaxWidth = maxWidth
        end
        self.firstLineMaxWidth = firstLineMaxWidth
        local matches = { }
        local last = 0
        while true do
          local m = R.exec_at(breakRegex, self.text, last)
          if not (m) then
            break
          end
          if #matches > 0 and m.index <= matches[#matches].index then
            break
          end
          matches[#matches + 1] = {
            index = m.index,
            text = m.text,
            forced = false
          }
          if m.endpos == m.index then
            last = m.index + 1
          else
            last = m.endpos
          end
        end
        if #matches > 1 and matches[1].index == 0 then
          table.remove(matches, 1)
        end
        if #matches > 1 and matches[#matches - 1].index + js.length16(matches[#matches - 1].text) == js.length16(self.text) then
          table.remove(matches)
        end
        local position = 0
        for i = 1, #self.spans do
          local span = self.spans[i]
          if i > 1 and js.truthy(span.newLine) then
            local j = 1
            while j <= #matches and matches[j].index + js.length16(matches[j].text) < position do
              j = j + 1
            end
            if matches[j] and matches[j].index <= position then
              matches[j].forced = true
            else
              table.insert(matches, j, {
                index = position,
                text = "",
                forced = true
              })
            end
          end
          position = position + js.length16(span.text)
        end
        local max = firstLineMaxWidth
        local lineStart = 0
        local removed = 0
        while lineStart < #matches do
          local _continue_0 = false
          repeat
            local lineEnd = lineStart
            while lineEnd < #matches - 1 and not matches[lineEnd + 1].forced do
              lineEnd = lineEnd + 1
            end
            local index = self:findFirstMatchWiderThan(ctxt, matches, lineStart + 1, max, removed, lineEnd + 1)
            if index > lineEnd then
              max = maxWidth
              lineStart = lineEnd + 1
              _continue_0 = true
              break
            end
            local lastMatch = matches[index]
            local match = matches[index + 1]
            local breakStart = lastMatch.index - removed
            local breakEnd = breakStart + js.length16(lastMatch.text)
            local spanIndex = 0
            local length = 0
            while spanIndex < #self.spans - 1 and length + js.length16(self.spans[spanIndex + 1].text) <= breakStart do
              spanIndex = spanIndex + 1
              length = length + js.length16(self.spans[spanIndex].text)
            end
            local splitSpan = self.spans[spanIndex + 1]
            local textLeft = js.slice16(splitSpan.text, 0, breakStart - length)
            local endIndex = spanIndex
            while endIndex < #self.spans - 1 and length + js.length16(self.spans[endIndex + 1].text) < breakEnd do
              endIndex = endIndex + 1
              length = length + js.length16(self.spans[endIndex].text)
            end
            local endSpan = self.spans[endIndex + 1]
            local nextSpan = self.spans[endIndex + 2]
            local textRight = js.slice16(endSpan.text, breakEnd - length)
            local newSpans = { }
            self.rightAligned = max == firstLineMaxWidth and firstLineMaxWidth ~= maxWidth
            removed = removed + js.length16(lastMatch.text)
            if textLeft ~= "" then
              local extra = nil
              if splitSpan.newLineSet then
                extra = {
                  newLine = splitSpan.newLine
                }
              end
              local left = TextSpan.new(textLeft, splitSpan.propertyArray, splitSpan.activeTags, nil, extra)
              if splitSpan.wrappedSpace ~= nil then
                left.wrappedSpace = splitSpan.wrappedSpace
              end
              newSpans[#newSpans + 1] = left
            end
            if textRight ~= "" then
              local right = TextSpan.new(textRight, endSpan.propertyArray, endSpan.activeTags, nil, {
                newLine = true
              })
              right.wrappedSpace = lastMatch.text
              newSpans[#newSpans + 1] = right
            elseif nextSpan then
              local nxt = nextSpan:clone()
              nxt.newLine = true
              nxt.newLineSet = true
              nxt.wrappedSpace = lastMatch.text
              newSpans[#newSpans + 1] = nxt
              endIndex = endIndex + 1
            end
            local removedSpans = splice_replace(self.spans, spanIndex, endIndex - spanIndex + 1, newSpans)
            self.wrappedSpans = self.wrappedSpans or { }
            self.wrappedSpans[#self.wrappedSpans + 1] = {
              index = spanIndex,
              count = #newSpans,
              spans = removedSpans
            }
            self.needsLayout = true
            max = maxWidth
            if match.index == js.length16(self.text) or self:measureSubstring(ctxt) <= maxWidth then
              break
            end
            lineStart = index
            _continue_0 = true
          until true
          if not _continue_0 then
            break
          end
        end
        return self:recalculateMetrics(ctxt, false)
      end
    end
  end,
  findFirstMatchWiderThan = function(self, ctxt, matches, start, max, removed, endp)
    if removed == nil then
      removed = 0
    end
    if endp == nil then
      endp = #matches
    end
    local isWider
    isWider = function(i)
      return self:measureSubstring(ctxt, matches[i + 1].index - removed, false, true) > max
    end
    local low = start
    local high = start
    local step = 1
    while high < endp and not isWider(high) do
      low = high + 1
      high = high + step
      step = step * 2
    end
    high = math.min(high, endp)
    while low < high do
      local mid = math.floor((low + high) / 2)
      if isWider(mid) then
        high = mid
      else
        low = mid + 1
      end
    end
    return low
  end,
  getCssClasses = function(self)
    return ((function()
      if self.textType then
        return self.textType.cssClass
      else
        return ""
      end
    end)()) or ""
  end,
  getExtraStyleProperties = function(self, ctxt)
    return ctxt.baseTextStyle or { }
  end,
  getSvgProps = function(self)
    return A("source-index", self.sourceIndex, "x", self.bounds.x, "y", self.bounds.y, "class", js.trim16(self:getCssClasses()), "text-anchor", self.textAnchor)
  end,
  getSpanOptions = function(self, span, ctxt, useStyleObject)
    if useStyleObject == nil then
      useStyleObject = false
    end
    local properties = span:mergedProperties()
    local options = A("source-index", span.index, "class", (ordered_get(properties, "class")), "style", ((function()
      if useStyleObject then
        return span:properties()
      else
        return span:getCss()
      end
    end)()))
    if js.truthy(span.newLine) then
      local xOffset = span.xOffset or 0
      put(options, "dy", js.numstr(self:lineSpacing(ctxt) * (parseNewLine(span.newLine) or 1)) .. "em")
      put(options, "x", self.bounds.x + xOffset)
    elseif js.truthy(span.xOffset) then
      put(options, "x", self.bounds.x + span.xOffset)
    end
    if js.truthy(span.textLength) then
      put(options, "textLength", span.textLength)
      put(options, "lengthAdjust", "spacingAndGlyphs")
      put(options, "y", self.bounds.y)
    end
    if js.truthy(self.resize) then
      put(options, "font-size", self:fontSizeForProperties(ctxt, properties))
      if ordered_get(properties, "font-size") then
        local style = copy_props(span:properties())
        remove_prop(style, "font-size")
        put(options, "style", ((function()
          if useStyleObject then
            return style
          else
            return getCssForProperties(style)
          end
        end)()))
      end
    end
    return options
  end,
  createSvgFragment = function(self, ctxt)
    local spans = { }
    local _list_0 = self.spans
    for _index_0 = 1, #_list_0 do
      local span = _list_0[_index_0]
      local options = self:getSpanOptions(span, ctxt)
      spans[#spans + 1] = QuickSvg.createFragment("tspan", options, escapeForTspan(span.text))
    end
    local options = self:getSvgProps()
    local extraStyleProperties = self:getExtraStyleProperties(ctxt)
    put(options, "style", getCssForProperties(extraStyleProperties))
    if #extraStyleProperties > 0 then
      local cls = ordered_get(extraStyleProperties, "class")
      if cls then
        put(options, "class", cls .. " " .. ordered_get(options, "class"))
      end
    end
    if ctxt.setFontFamilyAttributes then
      put(options, "font-size", self.fontSize(ctxt))
    end
    return QuickSvg.createFragment("text", options, table.concat(spans))
  end
})
local LyricType = {
  SingleSyllable = 0,
  BeginningSyllable = 1,
  MiddleSyllable = 2,
  EndingSyllable = 3,
  Directive = 4
}
local LyricArray = { }
LyricArray.getLeft = function(lyricArray)
  if #lyricArray == 0 then
    return 0 / 0
  end
  local x = 1.7976931348623157e308
  for _index_0 = 1, #lyricArray do
    local lyric = lyricArray[_index_0]
    if lyric then
      x = math.min(x, lyric:getLeft())
    end
  end
  return x
end
LyricArray.getRight = function(lyricArray, presumeConnectorNeeded, lessProtrusion)
  if #lyricArray == 0 then
    return 0 / 0
  end
  local x = -math.huge
  for _index_0 = 1, #lyricArray do
    local l = lyricArray[_index_0]
    if l then
      local extra = 0
      if presumeConnectorNeeded and l:allowsConnector() and not l.preventConnector and not l.needsConnector then
        extra = l:getConnectorWidth()
      end
      local less
      if lessProtrusion then
        less = (l.protrusionWidth or 0)
      else
        less = 0
      end
      x = math.max(x, l.notation.bounds.x + l.bounds.x + l.bounds.width + extra - less)
    end
  end
  return x
end
LyricArray.hasOnlyOneLyric = function(lyricArray)
  local n = 0
  for _index_0 = 1, #lyricArray do
    local l = lyricArray[_index_0]
    if l.originalText then
      n = n + 1
    end
  end
  return n == 1
end
LyricArray.indexOfLyric = function(lyricArray)
  for i = 1, #lyricArray do
    if lyricArray[i].originalText then
      return i - 1
    end
  end
  return -1
end
LyricArray.mergeIn = function(lyricArray, newLyrics)
  for i = 1, #newLyrics do
    if newLyrics[i].originalText or not lyricArray[i] then
      lyricArray[i] = newLyrics[i]
    end
  end
end
LyricArray.mergeInArray = function(lyricArray, notations)
  for _index_0 = 1, #notations do
    local notation = notations[_index_0]
    LyricArray.mergeIn(lyricArray, notation.lyrics)
  end
end
LyricArray.alignVerseNumbers = function(ctxt, lyricArray)
  local any = false
  for _index_0 = 1, #lyricArray do
    local lyric = lyricArray[_index_0]
    if lyric:shownVerseNumber() then
      any = true
    end
  end
  if not (any) then
    return 
  end
  local numbered = { }
  local rights = { }
  for _index_0 = 1, #lyricArray do
    local lyric = lyricArray[_index_0]
    if lyric:shownVerseNumber() then
      numbered[#numbered + 1] = lyric
    end
    if lyric.text ~= "" or lyric:shownVerseNumber() then
      rights[#rights + 1] = lyric.bounds.x
    end
  end
  local right = js.jsmin(unpack(rights)) - ctxt.minLyricWordSpacing
  for _index_0 = 1, #numbered do
    local lyric = numbered[_index_0]
    lyric.verseNumberX = right - lyric:shownVerseNumber().bounds.width - lyric.bounds.x
  end
end
LyricArray.setNotation = function(lyricArray, notation)
  notation.lyrics = lyricArray
  for _index_0 = 1, #lyricArray do
    local lyric = lyricArray[_index_0]
    lyric.notation = notation
  end
end
local letterRegex = R.compile([==[[a-záéíóúýäëïöüÿàèìòùỳāēīōūȳăĕĭŏŭ]]==], "i")
local letterRunRegex = R.compile([==[[a-z]+]==], "i")
local dropCapStartRegex = R.compile([==[^(?:<\/?[^>]+>)*.?(?:<\/[^>]+>)*]==], "")
local Lyric = oop.extend(TextElement, {
  init = function(self, ctxt, text, lyricType, notation, notations, sourceIndex, openStyles, measure)
    if openStyles == nil then
      openStyles = ""
    end
    if measure == nil then
      measure = true
    end
    TextElement.init(self, ctxt, (ctxt.textStyles.lyric.prefix or "") .. openStyles .. text, (function(c)
      return c.textStyles.lyric.font
    end), (function(c)
      return c.textStyles.lyric.size
    end), "start", sourceIndex, text, TextTypes.lyric, false)
    self.originalText = text
    if openStyles ~= "" then
      self.openStyles = openStyles
      self:shiftSpansPastOpenStyles()
    end
    self.notation = notation
    self.notations = notations
    if lyricType == nil or lyricType == "" then
      self.lyricType = LyricType.SingleSyllable
    else
      self.lyricType = lyricType
    end
    self.centerStartIndex = -1
    self.centerLength = js.length16(text)
    self.needsConnector = false
    self.preventConnector = false
    self.widthWithoutConnector = 0
    self.connectorWidth = 0
    self.defaultConnectorWidth = 0
    self.language = nil
    self.verseNumberX = 0
    if self:allowsConnector() then
      self.connectorSpan = TextSpan.new(ctxt.syllableConnector)
    end
    if measure then
      return self:recalculateMetrics(ctxt)
    end
  end,
  allowsConnector = function(self)
    return self.lyricType == LyricType.BeginningSyllable or self.lyricType == LyricType.MiddleSyllable
  end,
  setForceConnector = function(self, force)
    self.forceConnector = force and self:allowsConnector()
  end,
  setPreventConnector = function(self, prevent)
    self.preventConnector = prevent and self:allowsConnector()
  end,
  setNeedsConnector = function(self, needs, width)
    if (needs == true or self.forceConnector) and not self.preventConnector then
      self.needsConnector = true
      if width ~= nil then
        self:setConnectorWidth(width)
      else
        self.bounds.width = self.widthWithoutConnector + self:getConnectorWidth()
      end
      if #self.spans > 0 and self.spans[#self.spans] ~= self.connectorSpan then
        self.spans[#self.spans + 1] = self.connectorSpan
      end
    else
      self:clearConnectorWidth()
      self.needsConnector = false
      self.bounds.width = self.widthWithoutConnector
      local span = table.remove(self.spans)
      if span and span ~= self.connectorSpan then
        self.spans[#self.spans + 1] = span
      end
    end
  end,
  setConnectorWidth = function(self, width)
    self.connectorWidth = width
    self.connectorSpan.textLength = width
    if self.needsConnector then
      self.bounds.width = self.widthWithoutConnector + self:getConnectorWidth()
    end
  end,
  clearConnectorWidth = function(self)
    self.connectorWidth = 0
    if self.connectorSpan and js.truthy(self.connectorSpan.textLength) then
      self.connectorSpan.textLength = 0
    end
  end,
  resetConnector = function(self)
    local needs = js.truthy(self.forceConnector) and not self.preventConnector
    if self.needsConnector == needs and not js.truthy(self.connectorWidth) and self.bounds.width == self.widthWithoutConnector then
      return 
    end
    local last = self.spans[#self.spans]
    self.needsConnector = needs
    if self.needsConnector then
      if last and last ~= self.connectorSpan then
        self.spans[#self.spans + 1] = self.connectorSpan
      end
    elseif last and last == self.connectorSpan then
      table.remove(self.spans)
    end
    self:clearConnectorWidth()
    self.bounds.width = self.widthWithoutConnector
  end,
  getConnectorWidth = function(self)
    if js.truthy(self.connectorWidth) then
      return self.connectorWidth
    else
      return self.defaultConnectorWidth
    end
  end,
  getLeft = function(self)
    return self.notation.bounds.x + self:leftOffset()
  end,
  leftOffset = function(self)
    return self.bounds.x + ((function()
      if self:shownVerseNumber() then
        return math.min(0, self.verseNumberX)
      else
        return 0
      end
    end)())
  end,
  shownVerseNumber = function(self)
    return ((function()
      if self.dropCap then
        return nil
      else
        return self.verseNumber
      end
    end)()) or self.repeatedVerseNumber
  end,
  getRepeatedVerseNumber = function(self, ctxt)
    if self.verseNumberInEffect and not self.verseNumberCopy then
      self.verseNumberCopy = self.verseNumberInEffect:copy(ctxt)
    end
    return self.verseNumberCopy
  end,
  placeVerseNumber = function(self)
    local verseNumber = self:shownVerseNumber()
    if verseNumber then
      verseNumber.bounds.x = self.bounds.x + self.verseNumberX
      verseNumber.bounds.y = self.bounds.y
    end
    return verseNumber
  end,
  getRight = function(self)
    return self.notation.bounds.x + self.bounds.x + self.bounds.width
  end,
  recalculateMetrics = function(self, ctxt, resetNewLines)
    if resetNewLines == nil then
      resetNewLines = true
    end
    self:setNeedsConnector()
    TextElement.recalculateMetrics(self, ctxt, resetNewLines)
    if self.verseNumber then
      self.verseNumber:recalculateMetrics(ctxt)
    end
    if self.verseNumberCopy then
      self.verseNumberCopy:recalculateMetrics(ctxt)
    end
    self.widthWithoutConnector = self.bounds.width
    self:clearConnectorWidth()
    self.defaultConnectorWidth = ctxt.hyphenWidth
    local activeLanguage = self.language or ctxt.defaultLanguage
    local offset = self.widthWithoutConnector / 2
    local x1 = nil
    local x2 = nil
    local vowelSegmentWidth = self.widthWithoutConnector
    local lines = self:getLines()
    local lineAt
    lineAt = function(index)
      local result = lines[1]
      for _index_0 = 1, #lines do
        local line = lines[_index_0]
        if line.textStart <= index then
          result = line
        end
      end
      return result
    end
    local measure
    measure = function(line, index)
      return line.xOffset + ((function()
        if index <= line.start then
          return 0
        else
          return self:measureSubstring(ctxt, index, false, true)
        end
      end)())
    end
    local measureOnLine
    measureOnLine = function(index, length)
      local line = lineAt(index)
      local start = math.min(line["end"], line.start + index - line.textStart)
      return {
        measure(line, start),
        measure(line, math.min(line["end"], start + length))
      }
    end
    if self.centerStartIndex >= 0 and (self.centerStartIndex >= js.length16(self.text) or self.centerLength < 0 or self.centerStartIndex + self.centerLength > js.length16(self.text)) then
      self.centerStartIndex = -1
    end
    if js.length16(self.text) == 0 then
      if self.dropCap and self.originalText then
        offset = ctxt.hyphenWidth / 2
        vowelSegmentWidth = ctxt.hyphenWidth
      end
    elseif self.centerStartIndex >= 0 then
      local points = measureOnLine(self.centerStartIndex, self.centerLength)
      x1, x2 = points[1], points[2]
      offset = (x1 + x2) / 2
      vowelSegmentWidth = x2 - x1
    else
      if self.lyricType ~= LyricType.Directive then
        local startIndex = js.lastindexof16(self.text, " ") + 1
        if startIndex > 0 and not R.test(letterRegex, js.slice16(self.text, startIndex)) then
          startIndex = 0
        end
        local textStartIndex = startIndex
        local elisions = { }
        local index = 0
        local _list_0 = self.spans
        for _index_0 = 1, #_list_0 do
          local span = _list_0[_index_0]
          local endIndex = index + js.length16(span.text)
          if js.arr_includes(span.activeTags, "e") and endIndex > startIndex then
            if index <= startIndex then
              startIndex = endIndex
            else
              elisions[#elisions + 1] = {
                index = index,
                endIndex = endIndex
              }
            end
          end
          index = endIndex
        end
        local ignore = { }
        for _index_0 = 1, #elisions do
          local range = elisions[_index_0]
          ignore[#ignore + 1] = {
            index = range.index - startIndex,
            endIndex = range.endIndex - startIndex
          }
        end
        local result = nil
        if ctxt.lyricCentering == "syllable" then
          result = {
            found = true,
            startIndex = 0,
            length = js.length16(self.text)
          }
        elseif ctxt.lyricCentering == "firstletter" then
          local first = js.chars(self.text)[1]
          result = {
            found = true,
            startIndex = 0,
            length = js.length16(first)
          }
        else
          result = activeLanguage:findVowelSegment(self.text, startIndex, ignore)
        end
        if result.found ~= true then
          startIndex = textStartIndex
          local match = R.exec_at(letterRunRegex, js.slice16(self.text, startIndex), 0)
          if match then
            result.startIndex = startIndex + match.index
            result.length = js.length16(match.text)
          else
            result.startIndex = startIndex
            result.length = js.length16(self.text) - startIndex
          end
        end
        local points = measureOnLine(result.startIndex, result.length)
        x1, x2 = points[1], points[2]
        offset = (x1 + x2) / 2
        vowelSegmentWidth = x2 - x1
      end
    end
    self.vowelSegmentWidth = vowelSegmentWidth
    self.protrusionWidth = 0
    local protrusionIndex
    if self.protrusion then
      protrusionIndex = math.max(0, self.protrusion.textIndex - ((function()
        if self.dropCap then
          return 1
        else
          return 0
        end
      end)()))
    else
      protrusionIndex = 0
    end
    if self.protrusion and protrusionIndex < js.length16(self.text) and not (self:allowsConnector() and not self.preventConnector) then
      local factor = self.protrusion.factor
      if factor == nil then
        factor = ctxt.defaultProtrusionFactor
      end
      local line = lineAt(protrusionIndex)
      local lineIndex = js.arr_indexof(lines, line)
      local before = { }
      for i = 1, lineIndex do
        local b = lines[i]
        before[#before + 1] = measure(b, b["end"])
      end
      local offsets = { }
      for _index_0 = 1, #lines do
        local each = lines[_index_0]
        offsets[#offsets + 1] = each.xOffset
      end
      local start = js.jsmax(measureOnLine(protrusionIndex, 0)[1], unpack(before)) - js.jsmin(unpack(offsets))
      self.protrusionWidth = js.jsmax(0, math.min(1, factor)) * (self.widthWithoutConnector - start)
    end
    self.bounds.x = -offset
    self.bounds.y = 0
    self.origin.x = offset
  end,
  generateDropCap = function(self, ctxt)
    if self.dropCap then
      return self.dropCap
    end
    self:unwrap()
    if ordered_get(self.spans[1]:mergedProperties(), "font-family") == ordered_get(ctxt.specialCharProperties, "font-family") then
      return nil
    end
    local dropCapSpan = self.spans[1]:clone()
    local first = js.charat16(dropCapSpan.text, 0)
    dropCapSpan.text = unicode.upper(first)
    local dropCapLowerCase = unicode.lower(dropCapSpan.text)
    if dropCapSpan.text == dropCapLowerCase then
      return nil
    end
    if js.arr_includes(dropCapSpan.activeTags, "sc") then
      dropCapSpan.text = dropCapLowerCase
    end
    local dropCap = D.DropCap.new(ctxt, "", self.sourceIndex)
    self.dropCap = dropCap
    dropCap.spans = {
      dropCapSpan
    }
    local m = R.exec_at(dropCapStartRegex, self.sourceGabc, 0)
    local dropCapSourceGabcLength = js.length16(m.text)
    dropCap.sourceGabc = js.slice16(self.sourceGabc, 0, dropCapSourceGabcLength)
    self.sourceIndex = (self.sourceIndex or 0 / 0) + js.length16(dropCap.sourceGabc)
    self.sourceGabc = js.slice16(self.sourceGabc, dropCapSourceGabcLength)
    self.spans[1].text = js.slice16(self.spans[1].text, 1)
    self.text = js.slice16(self.text, 1)
    self.centerStartIndex = self.centerStartIndex - 1
    return dropCap
  end,
  removeDropCap = function(self, ctxt)
    if not (self.dropCap) then
      return 
    end
    self:setFirstWordStyles(ctxt, nil)
    self.sourceIndex = (self.sourceIndex or 0 / 0) - js.length16(self.dropCap.sourceGabc)
    self.sourceGabc = self.dropCap.sourceGabc .. self.sourceGabc
    self.centerStartIndex = self.centerStartIndex + 1
    self.dropCap = nil
    return self:generateLyricSpans(ctxt)
  end,
  generateLyricSpans = function(self, ctxt)
    self:generateSpansFromText(ctxt, (ctxt.textStyles.lyric.prefix or "") .. (self.openStyles or "") .. self.originalText)
    return self:shiftSpansPastOpenStyles()
  end,
  shiftSpansPastOpenStyles = function(self)
    local length = js.length16(self.openStyles or "")
    if length ~= 0 then
      local _list_0 = self.spans
      for _index_0 = 1, #_list_0 do
        local span = _list_0[_index_0]
        span.index = math.max(0, span.index - length)
      end
    end
  end,
  setFirstWordStyles = function(self, ctxt, part)
    local hasProperties
    hasProperties = function(style)
      return js.truthy(style) and #style > 0
    end
    local styles = { }
    local initialStyle = nil
    if part then
      styles = {
        ctxt.firstWordStyle
      }
      if part == "syllable" then
        styles[#styles + 1] = ctxt.firstSyllableStyle
        initialStyle = ctxt.firstSyllableInitialStyle
      end
      local filtered = { }
      for _index_0 = 1, #styles do
        local style = styles[_index_0]
        if hasProperties(style) then
          filtered[#filtered + 1] = style
        end
      end
      styles = filtered
      if initialStyle and not hasProperties(initialStyle) then
        initialStyle = nil
      end
    end
    local applied = self.firstWordStyles or { }
    local same = #applied == #styles + 1
    if same then
      for i = 1, #styles do
        if applied[i] ~= styles[i] then
          same = false
        end
      end
      if applied[#styles + 1] ~= initialStyle then
        same = false
      end
    end
    if same then
      return false
    end
    if #applied == 0 and #styles == 0 and not initialStyle then
      return false
    end
    if #applied > 0 then
      local dropCap = self.dropCap
      self.dropCap = nil
      self:generateLyricSpans(ctxt)
      self.dropCap = dropCap
      if self.dropCap then
        self.spans[1].text = js.slice16(self.spans[1].text, 1)
        self.text = js.slice16(self.text, 1)
      end
    end
    if #styles > 0 or initialStyle then
      self.firstWordStyles = { }
      for _index_0 = 1, #styles do
        local style = styles[_index_0]
        self.firstWordStyles[#self.firstWordStyles + 1] = style
      end
      self.firstWordStyles[#self.firstWordStyles + 1] = initialStyle
    else
      self.firstWordStyles = nil
    end
    if not (self.firstWordStyles) then
      return true
    end
    self:unwrap()
    local spans = { }
    local _list_0 = self.spans
    for _index_0 = 1, #_list_0 do
      local _continue_0 = false
      repeat
        local span = _list_0[_index_0]
        if span == self.connectorSpan then
          _continue_0 = true
          break
        end
        local propertyArray = { }
        for _index_1 = 1, #styles do
          local style = styles[_index_1]
          propertyArray[#propertyArray + 1] = style
        end
        local _list_1 = span.propertyArray
        for _index_1 = 1, #_list_1 do
          local dict = _list_1[_index_1]
          propertyArray[#propertyArray + 1] = dict
        end
        if initialStyle and js.length16(span.text) > 0 then
          local initial = js.chars(span.text)[1]
          local initialSpan = span:clone()
          initialSpan.text = initial
          initialSpan.propertyArray = { }
          for _index_1 = 1, #styles do
            local style = styles[_index_1]
            initialSpan.propertyArray[#initialSpan.propertyArray + 1] = style
          end
          initialSpan.propertyArray[#initialSpan.propertyArray + 1] = initialStyle
          local _list_2 = span.propertyArray
          for _index_1 = 1, #_list_2 do
            local dict = _list_2[_index_1]
            initialSpan.propertyArray[#initialSpan.propertyArray + 1] = dict
          end
          spans[#spans + 1] = initialSpan
          initialStyle = nil
          if js.length16(span.text) == js.length16(initial) then
            _continue_0 = true
            break
          end
          span = span:clone()
          span.text = js.slice16(span.text, js.length16(initial))
          span.index = span.index + js.length16(initial)
          span.newLine = nil
          span.newLineSet = false
          span.wrappedSpace = nil
        else
          span = span:clone()
        end
        span.propertyArray = propertyArray
        spans[#spans + 1] = span
        _continue_0 = true
      until true
      if not _continue_0 then
        break
      end
    end
    self.spans = spans
    return true
  end,
  getCssClasses = function(self)
    local classes
    if self.lyricType == LyricType.Directive then
      classes = "directive "
    else
      classes = ""
    end
    return classes .. TextElement.getCssClasses(self)
  end,
  getExtraStyleProperties = function(self, ctxt)
    local props = TextElement.getExtraStyleProperties(self, ctxt)
    if self.lyricType == LyricType.Directive and ctxt.autoColor == true then
      local out = copy_props(props)
      put(out, "fill", ctxt.rubricColor)
      props = out
    end
    return props
  end
})
local VerseNumber = oop.extend(TextElement, {
  init = function(self, ctxt, text, sourceIndex)
    TextElement.init(self, ctxt, (ctxt.textStyles.lyric.prefix or "") .. text, (function(c)
      return c.textStyles.lyric.font
    end), (function(c)
      return c.textStyles.lyric.size
    end), "start", sourceIndex, text, TextTypes.lyric)
    self.gabcText = text
  end,
  copy = function(self, ctxt, sourceIndex)
    return getmetatable(self).new(ctxt, self.gabcText, sourceIndex)
  end,
  getCssClasses = function(self)
    return "verseNumber " .. TextElement.getCssClasses(self)
  end
})
local choralSignStaffPosition
choralSignStaffPosition = function(note, positionHint)
  local staffPosition = 0
  if positionHint == MarkingPositionHint.Below then
    local offset = -1
    staffPosition = note.staffPosition + 2 * offset
    staffPosition = staffPosition + (function()
      if js.jsmod(staffPosition, 2) == 0 then
        return 0.3
      else
        return 1
      end
    end)()
  else
    local offset = 1
    staffPosition = note.staffPosition + 2 * offset
    staffPosition = staffPosition + (function()
      if js.jsmod(staffPosition, 2) == 0 then
        return 0.3
      else
        return -0.4
      end
    end)()
  end
  return staffPosition
end
local ChoralSign = oop.extend(TextElement, {
  init = function(self, ctxt, text, note, sourceIndex)
    TextElement.init(self, ctxt, (ctxt.textStyles.choralSign.prefix or "") .. text, (function(c)
      return c.textStyles.choralSign.font
    end), TextTypes.choralSign.size, "start", sourceIndex, text, TextTypes.choralSign)
    self.positionHint = MarkingPositionHint.Default
    self.note = note
  end,
  performLayout = function(self, ctxt)
    self:recalculateMetrics(ctxt)
    self.bounds.x = self.note.bounds.x + math.max(0, (ctxt.staffInterval - self.bounds.width) / 2)
    self.bounds.y = ctxt:calculateHeightFromStaffPosition(choralSignStaffPosition(self.note, self.positionHint)) + self.origin.y
  end
})
local NabcChoralSign = oop.extend(ChantLayoutElement, {
  init = function(self, nabcText, note, sourceIndex)
    ChantLayoutElement.init(self)
    self.nabc = nabcText
    self.items = nabc.parseNabc(nabcText)
    self.note = note
    self.sourceIndex = sourceIndex
    self.positionHint = MarkingPositionHint.Default
  end,
  performLayout = function(self, ctxt)
    local font = ctxt.nabcFonts[1]
    if font then
      self.neumes = NabcNeumes.new(ctxt, self.items, 0, font)
    else
      self.neumes = nil
    end
    if not (self.neumes) then
      self.bounds = Rect.new()
      return 
    end
    local neumes = self.neumes
    neumes:moveBy(self.note.bounds.x + math.max(0, (ctxt.staffInterval - neumes.bounds.width) / 2) - neumes.bounds.x)
    neumes:setBaseline(ctxt:calculateHeightFromStaffPosition(choralSignStaffPosition(self.note, self.positionHint)))
    self.bounds = neumes.bounds:clone()
  end,
  createSvgFragment = function(self, ctxt)
    if self.neumes then
      return self.neumes:createSvgFragment(ctxt)
    else
      return ""
    end
  end
})
local AboveLinesText = oop.extend(TextElement, {
  init = function(self, ctxt, text, notation, sourceIndex)
    TextElement.init(self, ctxt, (ctxt.textStyles.al.prefix or "") .. text, (function(c)
      return c.textStyles.al.font
    end), (function(c)
      return c.textStyles.al.size
    end), "start", sourceIndex, text, TextTypes.al)
    self.notation = notation
    self.padding = ctxt.staffInterval / 2
  end
})
local TranslationText = oop.extend(TextElement, {
  init = function(self, ctxt, text, notation, sourceIndex)
    local gabcSource = text
    local anchor = "start"
    if text == "/" then
      text = ""
      anchor = "end"
    else
      text = (ctxt.textStyles.translation.prefix or "") .. text
    end
    TextElement.init(self, ctxt, text, (function(c)
      return c.textStyles.translation.font
    end), (function(c)
      return c.textStyles.translation.size
    end), anchor, sourceIndex, gabcSource, TextTypes.translation)
    self.notation = notation
    self.padding = ctxt.staffInterval / 2
  end
})
local DropCap = oop.extend(TextElement, {
  init = function(self, ctxt, text, sourceIndex)
    TextElement.init(self, ctxt, (ctxt.textStyles.dropCap.prefix or "") .. text, (function(c)
      return c.textStyles.dropCap.font
    end), (function(c)
      return c.textStyles.dropCap.size
    end), "middle", sourceIndex, text, TextTypes.dropCap)
    self.fontSize = function(c)
      return self.sizeForLines or c.textStyles.dropCap.size
    end
    self.padding = ctxt.staffInterval * ctxt.textStyles.dropCap.padding
  end,
  measureAtSize = function(self, ctxt, size)
    if size then
      self.sizeForLines = size
    else
      self.sizeForLines = nil
    end
    return self:recalculateMetrics(ctxt)
  end,
  fitBoundsToLetter = function(self, ctxt)
    local strategy = ctxt.textMeasuringStrategy
    local span = self.spans[1]
    if not (span and (strategy == TextMeasuringStrategy.Svg or strategy == TextMeasuringStrategy.Canvas)) then
      return 
    end
    local h = self.fontSize(ctxt) * 0.7
    self.origin.y = h
    self.bounds.height = h
  end,
  getExtraStyleProperties = function(self, ctxt)
    local properties = TextElement.getExtraStyleProperties(self, ctxt)
    if not (self.sizeForLines) then
      return properties
    end
    local out = copy_props(properties)
    put(out, "font-size", js.numstr(self.sizeForLines) .. "px")
    return out
  end
})
local TitleTextElement = oop.extend(TextElement, {
  init = function(self, ctxt, text, fontFamily, fontSize, textAnchor, sourceIndex, sourceGabc, textType, measure)
    return TextElement.init(self, ctxt, text, fontFamily, fontSize, textAnchor, sourceIndex, sourceGabc, textType, measure)
  end
})
local CenteredTitle = oop.extend(TitleTextElement, {
  init = function(self, ctxt, text, key, sourceIndex)
    TitleTextElement.init(self, ctxt, (ctxt.textStyles[key].prefix or "") .. text, (function(c)
      return c.textStyles[key].font
    end), (function(c)
      return c.textStyles[key].size
    end), "middle", sourceIndex, text, TextTypes[key])
    self.padding = function(c)
      return (js.parsefloat(c.textStyles[key].padding) or 1) * c.textStyles[key].size / 3
    end
  end
})
local Supertitle = oop.extend(CenteredTitle, {
  init = function(self, ctxt, text, sourceIndex)
    return CenteredTitle.init(self, ctxt, text, "supertitle", sourceIndex)
  end
})
local Title = oop.extend(CenteredTitle, {
  init = function(self, ctxt, text, sourceIndex)
    return CenteredTitle.init(self, ctxt, text, "title", sourceIndex)
  end
})
local Subtitle = oop.extend(CenteredTitle, {
  init = function(self, ctxt, text, sourceIndex)
    return CenteredTitle.init(self, ctxt, text, "subtitle", sourceIndex)
  end
})
local TextLeftRight = oop.extend(TitleTextElement, {
  init = function(self, ctxt, text, type, sourceIndex)
    TitleTextElement.init(self, ctxt, (ctxt.textStyles.leftRight.prefix or "") .. text, (function(c)
      return c.textStyles.leftRight.font
    end), (function(c)
      return c.textStyles.leftRight.size
    end), ((function()
      if type == "textLeft" then
        return "start"
      else
        return "end"
      end
    end)()), sourceIndex, text, TextTypes.leftRight, false)
    if type == "textLeft" then
      self.extraClass = "textLeft"
    else
      self.extraClass = "textRight"
    end
    if type == "textLeft" then
      self.headerKey = "text-left"
    else
      self.headerKey = "text-right"
    end
    self.padding = function(c)
      return (js.parsefloat(c.textStyles.leftRight.padding) or 1) * c.textStyles.leftRight.size / 5
    end
    return self:recalculateMetrics(ctxt)
  end,
  getCssClasses = function(self)
    return self.extraClass .. " " .. TextElement.getCssClasses(self)
  end
})
local Annotation = oop.extend(TextElement, {
  init = function(self, ctxt, text, elementIndex)
    TextElement.init(self, ctxt, (ctxt.textStyles.annotation.prefix or "") .. text, (function(c)
      return c.textStyles.annotation.font
    end), (function(c)
      return c.textStyles.annotation.size
    end), "middle", nil, text, TextTypes.annotation)
    if type(elementIndex) == "number" then
      self.elementIndex = elementIndex
    end
    self.padding = ctxt.staffInterval * ctxt.textStyles.annotation.padding
    self.dominantBaseline = "hanging"
    if ctxt.annotationColor then
      local _list_0 = self.spans
      for _index_0 = 1, #_list_0 do
        local span = _list_0[_index_0]
        span.propertyArray[#span.propertyArray + 1] = A("fill", ctxt.annotationColor)
      end
      return ctxt:clearTextCache()
    end
  end,
  letterBounds = function(self, ctxt)
    local strategy = ctxt.textMeasuringStrategy
    if strategy == TextMeasuringStrategy.OpenTypeJS then
      if not (ctxt.fontDictionary) then
        return nil
      end
    else
      return nil
    end
    if strategy == TextMeasuringStrategy.Svg then
      return nil
    end
    return {
      top = -self.origin.y,
      bottom = self.bounds.height - self.origin.y
    }
  end
})
local Annotations = oop.extend(ChantLayoutElement, {
  init = function(self, ctxt, ...)
    ChantLayoutElement.init(self)
    self.annotations = { }
    for i = 1, select("#", ...) do
      self.annotations[i] = Annotation.new(ctxt, select(i, ...), i - 1)
    end
    local pads = { }
    local _list_0 = self.annotations
    for _index_0 = 1, #_list_0 do
      local annotation = _list_0[_index_0]
      pads[#pads + 1] = annotation.padding
    end
    self.padding = js.jsmax(unpack(pads))
  end,
  updateBounds = function(self, multiplier)
    if not multiplier then
      multiplier = 1
    end
    local _list_0 = self.annotations
    for _index_0 = 1, #_list_0 do
      local annotation = _list_0[_index_0]
      annotation.bounds.x = annotation.bounds.x + (self.bounds.x * multiplier)
      annotation.bounds.y = annotation.bounds.y + (self.bounds.y * multiplier)
    end
  end,
  recalculateMetrics = function(self, ctxt)
    self.bounds.x = 0
    self.bounds.y = 0
    self.bounds.width = 0
    self.bounds.height = 0
    self.origin.x = 0
    self.origin.y = 0
    local byLetters = not (self.lineHeight or ctxt.textStyles.annotation.lineHeight)
    local y = 0
    local lettersBottom = 0
    for i = 1, #self.annotations do
      local annotation = self.annotations[i]
      annotation:recalculateMetrics(ctxt)
      local fontSize = annotation.fontSize(ctxt) * (annotation.resize or 1)
      local letters
      if byLetters then
        letters = annotation:letterBounds(ctxt)
      else
        letters = nil
      end
      if letters and i > 1 then
        y = lettersBottom + fontSize * ctxt.textStyles.annotation.separation - letters.top
      end
      self.bounds.width = math.max(self.bounds.width, annotation.bounds.width)
      annotation.bounds.y = annotation.bounds.y + y
      if i == 1 then
        self.origin.y = annotation.origin.y
      end
      self.bounds.height = math.max(self.bounds.height, self.origin.y + y - annotation.origin.y + annotation.bounds.height)
      if letters then
        lettersBottom = y + letters.bottom
      else
        local _list_0 = annotation.spans
        for _index_0 = 1, #_list_0 do
          local span = _list_0[_index_0]
          if span.newLine then
            y = y + annotation:lineBreakHeight(ctxt, span)
          end
        end
        y = y + (fontSize * (self.lineHeight or annotation:lineSpacing(ctxt)))
      end
    end
  end,
  createSvgFragment = function(self, ctxt)
    self:updateBounds()
    local result = { }
    local _list_0 = self.annotations
    for _index_0 = 1, #_list_0 do
      local annotation = _list_0[_index_0]
      result[#result + 1] = annotation:createSvgFragment(ctxt)
    end
    self:updateBounds(-1)
    return table.concat(result)
  end
})
local lastLayoutId = 0
local newLayoutId
newLayoutId = function()
  lastLayoutId = lastLayoutId + 1
end
local ChantNotationElement = oop.extend(ChantLayoutElement, {
  className = "ChantNotationElement",
  init = function(self)
    ChantLayoutElement.init(self)
    self.leadingSpace = 0.0
    self.trailingSpace = DefaultTrailingSpace
    self.keepWithNext = false
    self.needsLayout = true
    self.lyrics = { }
    self.score = nil
    self.line = nil
    self.visualizers = { }
  end,
  hasLyrics = function(self)
    return #self.lyrics ~= 0
  end,
  getAllLyricsLeft = function(self)
    if #self.lyrics == 0 then
      return self.bounds:right()
    end
    local x = 1.7976931348623157e308
    local _list_0 = self.lyrics
    for _index_0 = 1, #_list_0 do
      local lyric = _list_0[_index_0]
      if lyric then
        x = math.min(x, lyric:leftOffset())
      end
    end
    return self.bounds.x + x
  end,
  getAllLyricsRight = function(self)
    if #self.lyrics == 0 then
      return self.bounds.x
    end
    local x = -math.huge
    local _list_0 = self.lyrics
    for _index_0 = 1, #_list_0 do
      local lyric = _list_0[_index_0]
      if lyric then
        x = math.max(x, lyric.bounds.x + lyric.bounds.width)
      end
    end
    return self.bounds.x + x
  end,
  addVisualizer = function(self, element)
    if not (element.ignoreBounds) then
      if self.bounds:isEmpty() then
        self.bounds = element.bounds:clone()
      else
        self.bounds:union(element.bounds)
      end
    end
    self.visualizers[#self.visualizers + 1] = element
  end,
  prependVisualizer = function(self, element)
    if self.bounds:isEmpty() then
      self.bounds = element.bounds:clone()
    else
      self.bounds:union(element.bounds)
    end
    return table.insert(self.visualizers, 1, element)
  end,
  parsedNabc = function(self)
    if not (self.nabc) then
      return nil
    end
    local read = self.readNabc
    if not (read and #read.nabc == #self.nabc) then
      local same = read ~= nil
      if same then
        for i = 1, #self.nabc do
          if read.nabc[i] ~= self.nabc[i] then
            same = false
          end
        end
      end
      if not (same) then
        local copy = { }
        for i = 1, #self.nabc do
          copy[i] = self.nabc[i]
        end
        read = {
          nabc = copy,
          items = { }
        }
        for i = 1, #self.nabc do
          read.items[i] = nabc.parseNabc(self.nabc[i])
        end
        self.readNabc = read
      end
    end
    return read.items
  end,
  performLayout = function(self, ctxt)
    self.layoutId = newLayoutId()
    if js.is_callable(self.trailingSpace) then
      self.calculatedTrailingSpace = self.trailingSpace(ctxt)
    else
      self.calculatedTrailingSpace = self.trailingSpace
    end
    self.visualizers = { }
    self.bounds = Rect.new(math.huge, math.huge, -math.huge, -math.huge)
    local _list_0 = self.lyrics
    for _index_0 = 1, #_list_0 do
      local lyric = _list_0[_index_0]
      lyric:recalculateMetrics(ctxt)
    end
    if self.alText then
      local _list_1 = self.alText
      for _index_0 = 1, #_list_1 do
        local text = _list_1[_index_0]
        text:recalculateMetrics(ctxt)
      end
    end
    if self.translationText then
      local _list_1 = self.translationText
      for _index_0 = 1, #_list_1 do
        local text = _list_1[_index_0]
        text:recalculateMetrics(ctxt)
      end
    end
    local parsed = self:parsedNabc()
    if parsed and #ctxt.nabcFonts > 0 then
      self.nabcNeumes = { }
      for voice = 1, math.min(2, #parsed) do
        local items = parsed[voice]
        local visibility = ctxt.nabcVisibility[voice] or "visible"
        if #items == 0 or visibility == "invisible" then
          self.nabcNeumes[voice] = nil
        else
          local font = ctxt.nabcFonts[voice] or ctxt.nabcFonts[1]
          self.nabcNeumes[voice] = NabcNeumes.new(ctxt, items, voice - 1, font, visibility == "phantom")
        end
      end
      local any = false
      local _list_1 = self.nabcNeumes
      for _index_0 = 1, #_list_1 do
        local n = _list_1[_index_0]
        if n then
          any = true
        end
      end
      if not (any) then
        self.nabcNeumes = nil
      end
    else
      self.nabcNeumes = nil
    end
  end,
  resetDependencies = function(self)
    return nil
  end,
  finishLayout = function(self, ctxt)
    self.bounds.x = 0
    self.layoutTrailingSpace = self.calculatedTrailingSpace
    self:alignLyrics(ctxt)
    self.needsLayout = false
  end,
  alignLyrics = function(self, ctxt)
    local language = (self.lyrics[1] and self.lyrics[1].language) or ctxt.defaultLanguage
    if language.centerNeume then
      local _list_0 = self.lyrics
      for _index_0 = 1, #_list_0 do
        local lyric = _list_0[_index_0]
        if self.bounds.width + ctxt.staffInterval < lyric.vowelSegmentWidth then
          lyric.bounds.x = self.bounds.width / 2 - lyric.origin.x
        else
          lyric.bounds.x = self.origin.x - lyric.origin.x
        end
      end
    else
      local _list_0 = self.lyrics
      for _index_0 = 1, #_list_0 do
        local lyric = _list_0[_index_0]
        lyric.bounds.x = self.origin.x - lyric.origin.x
      end
    end
    return LyricArray.alignVerseNumbers(ctxt, self.lyrics)
  end,
  getSvgProps = function(self)
    return A("class", "ChantNotationElement " .. (self.cssClass or self.className), "transform", "translate(" .. js.numstr(self.bounds.x) .. "," .. js.numstr(0) .. ")")
  end,
  createSvgFragment = function(self, ctxt)
    local inner = { }
    local _list_0 = self.lyrics
    for _index_0 = 1, #_list_0 do
      local lyric = _list_0[_index_0]
      local verseNumber = lyric:placeVerseNumber()
      if verseNumber then
        inner[#inner + 1] = verseNumber:createSvgFragment(ctxt)
      end
      inner[#inner + 1] = lyric:createSvgFragment(ctxt)
    end
    if self.translationText then
      local _list_1 = self.translationText
      for _index_0 = 1, #_list_1 do
        local text = _list_1[_index_0]
        inner[#inner + 1] = text:createSvgFragment(ctxt)
      end
    end
    if self.alText then
      local _list_1 = self.alText
      for _index_0 = 1, #_list_1 do
        local text = _list_1[_index_0]
        inner[#inner + 1] = text:createSvgFragment(ctxt)
      end
    end
    if self.nabcNeumes then
      local _list_1 = self.nabcNeumes
      for _index_0 = 1, #_list_1 do
        local n = _list_1[_index_0]
        if n and not n.phantom then
          inner[#inner + 1] = n:createSvgFragment(ctxt)
        end
      end
    end
    if #self.visualizers > 0 then
      local visualizers = { }
      local _list_1 = self.visualizers
      for _index_0 = 1, #_list_1 do
        local visualizer = _list_1[_index_0]
        visualizers[#visualizers + 1] = visualizer:createSvgFragment(ctxt, self)
      end
      inner[#inner + 1] = QuickSvg.createFragment("g", A("class", "Notations"), table.concat(visualizers))
    end
    return QuickSvg.createFragment("g", self:getSvgProps(), table.concat(inner))
  end
})
local connectorSpan = TextSpan.new(" • ")
local mergeAnnotationWithTextLeft
mergeAnnotationWithTextLeft = function(...)
  local result = { }
  for i = 1, select("#", ...) do
    local spans = select(i, ...)
    if #result > 0 then
      if spans and #spans > 0 then
        result[#result + 1] = connectorSpan
        for _index_0 = 1, #spans do
          local span = spans[_index_0]
          result[#result + 1] = span
        end
      end
    elseif spans and #spans > 0 then
      for _index_0 = 1, #spans do
        local span = spans[_index_0]
        result[#result + 1] = span
      end
    end
  end
  return result
end
D.mergeAnnotationWithTextLeft = mergeAnnotationWithTextLeft
D.DropCap = DropCap
D.Lyric = Lyric
D.LyricType = LyricType
D.getNeumeFromSvgElem = function(score, elem)
  return error("DOM non porté")
end
return {
  ChantContext = ChantContext,
  QuickSvg = QuickSvg,
  GlyphCode = GlyphCode,
  CavumGlyphCode = CavumGlyphCode,
  InclinatumGlyphTurn = InclinatumGlyphTurn,
  TextTypes = TextTypes,
  TextTypesByClass = TextTypesByClass,
  textTypeOrder = textTypeOrder,
  SvgOutputs = SvgOutputs,
  TextMeasuringStrategy = TextMeasuringStrategy,
  LyricTieSpecials = LyricTieSpecials,
  MarkingPositionHint = MarkingPositionHint,
  DefaultTrailingSpace = DefaultTrailingSpace,
  NabcDimensions = NabcDimensions,
  porrectusGlyphCode = porrectusGlyphCode,
  porrectusGlyph = porrectusGlyph,
  joinFragments = joinFragments,
  A = A,
  put = put,
  cssIdentifier = cssIdentifier,
  escapeAttributeValue = escapeAttributeValue,
  getFontFilenameForProperties = getFontFilenameForProperties,
  ChantLayoutElement = ChantLayoutElement,
  SvgShape = SvgShape,
  VerticalLineVisualizer = VerticalLineVisualizer,
  DividerLineVisualizer = DividerLineVisualizer,
  NeumeLineVisualizer = NeumeLineVisualizer,
  NeumeBeamVisualizer = NeumeBeamVisualizer,
  VirgaLineVisualizer = VirgaLineVisualizer,
  LineaVisualizer = LineaVisualizer,
  GlyphVisualizer = GlyphVisualizer,
  NabcNeumes = NabcNeumes,
  BraceVisualizer = BraceVisualizer,
  RoundBraceVisualizer = RoundBraceVisualizer,
  CurlyBraceVisualizer = CurlyBraceVisualizer,
  TextSpan = TextSpan,
  MarkupStackFrame = MarkupStackFrame,
  TextElement = TextElement,
  LyricType = LyricType,
  LyricArray = LyricArray,
  Lyric = Lyric,
  VerseNumber = VerseNumber,
  ChoralSign = ChoralSign,
  NabcChoralSign = NabcChoralSign,
  AboveLinesText = AboveLinesText,
  TranslationText = TranslationText,
  DropCap = DropCap,
  TitleTextElement = TitleTextElement,
  CenteredTitle = CenteredTitle,
  Supertitle = Supertitle,
  Title = Title,
  Subtitle = Subtitle,
  TextLeftRight = TextLeftRight,
  Annotation = Annotation,
  Annotations = Annotations,
  ChantNotationElement = ChantNotationElement,
  newLayoutId = newLayoutId,
  choralSignStaffPosition = choralSignStaffPosition,
  markupRegex = markupRegex,
  vTagRegex = vTagRegex,
  capitalTagRegex = capitalTagRegex
}
