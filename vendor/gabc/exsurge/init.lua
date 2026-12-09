local js = require("exsurge.js")
local Gabc = require("exsurge.gabc")
local Drawing = require("exsurge.drawing")
local Chant = require("exsurge.chant")
local Text = require("exsurge.text")
local Core = require("exsurge.core")
local Markings = require("exsurge.markings")
local Signs = require("exsurge.signs")
local Neumes = require("exsurge.neumes")
local Titles = require("exsurge.titles")
local LedgerLines = require("exsurge.ledgerlines")
local fakeFont = {
  unitsPerEm = 1000,
  layout = function(text)
    return {
      advanceWidth = 500 * js.length16(text),
      bbox = {
        minX = 0,
        maxY = 700,
        height = 900
      }
    }
  end
}
local applyOptions
applyOptions = function(ctxt, opts)
  if not (opts) then
    return 
  end
  if opts.nabcFont then
    ctxt.nabcFonts = {
      require("exsurge.nabc." .. tostring(opts.nabcFont))
    }
  end
  if opts.nabcFonts then
    ctxt.nabcFonts = opts.nabcFonts
  end
  if opts.nabcAlignment ~= nil then
    ctxt.nabcAlignment = opts.nabcAlignment
  end
  if opts.nabcVisibility ~= nil then
    ctxt.nabcVisibility = opts.nabcVisibility
  end
  if opts.lineBreaking ~= nil then
    ctxt.lineBreaking = opts.lineBreaking
  end
  if opts.minimumDividerSpace ~= nil then
    ctxt.minimumDividerSpace = opts.minimumDividerSpace
  end
  if opts.unisonBreakBehavior ~= nil then
    ctxt.unisonBreakBehavior = opts.unisonBreakBehavior
  end
  if opts.unbreakableSyllableNotes ~= nil then
    ctxt.unbreakableSyllableNotes = opts.unbreakableSyllableNotes
  end
  if opts.unbreakableInitialNotes ~= nil then
    ctxt.unbreakableInitialNotes = opts.unbreakableInitialNotes
  end
  if opts.unbreakableFinalNotes ~= nil then
    ctxt.unbreakableFinalNotes = opts.unbreakableFinalNotes
  end
  if opts.staff_line_color then
    local color = opts.staff_line_color
    if color ~= "#000" and color ~= "#000000" then
      ctxt.staffLineColor = color
    end
    ctxt:setAccentColor(color)
  end
  if opts.dropCapLines ~= nil then
    ctxt.dropCapLines = opts.dropCapLines
  end
  if opts.mode_number_system then
    ctxt.modeNumberSystem = opts.mode_number_system
  end
  if opts.translationCentering ~= nil then
    ctxt.translationCentering = opts.translationCentering
  end
  if opts.eolCustos ~= nil then
    ctxt.eolCustos = opts.eolCustos
  end
  if opts.minSyllablesLastLine ~= nil then
    ctxt.minSyllablesLastLine = opts.minSyllablesLastLine
  end
  if opts.minNotesLastLine ~= nil then
    ctxt.minNotesLastLine = opts.minNotesLastLine
  end
  if opts.staffHeight then
    ctxt:setStaffHeight(opts.staffHeight[1], opts.staffHeight[2])
  end
  if opts.hyphenThird then
    ctxt:updateHyphenWidth()
    ctxt.minLyricWordSpacing = ctxt.hyphenWidth / 3
  end
end
local line_extents
line_extents = function(score)
  local out = { }
  local _list_0 = score.lines
  for _index_0 = 1, #_list_0 do
    local line = _list_0[_index_0]
    local nb = line.notationBounds
    local top = line.bounds.y + (nb and nb.y or 0)
    local height = nb and nb.height or line.bounds.height
    out[#out + 1] = {
      top = top,
      bottom = top + height
    }
  end
  return out
end
local place_annotation
place_annotation = function(score, ctxt, opts)
  if not (opts) then
    return 
  end
  local texts = { }
  local annotation = opts.annotation
  if type(annotation) == "table" then
    for _index_0 = 1, #annotation do
      local text = annotation[_index_0]
      if text and text ~= "" then
        texts[#texts + 1] = text
      end
    end
  elseif annotation and annotation ~= "" then
    texts[#texts + 1] = annotation
  end
  if #texts == 0 and opts.mode and opts.mode ~= "" then
    local text = Gabc.modeText(ctxt, opts.mode, opts.mode_modifier, opts.mode_differentia)
    if text and text ~= "" then
      texts[1] = text
    end
  end
  if #texts == 0 then
    return 
  end
  if #texts == 1 then
    score.annotation = Drawing.Annotation.new(ctxt, texts[1])
  else
    score.annotation = Drawing.Annotations.new(ctxt, unpack(texts))
  end
end
local render_svg
render_svg = function(source, width, opts)
  local ctxt = Drawing.ChantContext.new()
  local dictionary = opts and opts.font_dictionary
  local font = (opts and opts.font) or (dictionary and dictionary.Regular) or fakeFont
  local family = (opts and opts.font_family) or "Fake"
  local text_size = (opts and opts.text_size) or 16
  local text_scale = (opts and opts.text_scale) or 1
  ctxt:setFont(family, text_size * text_scale, { }, dictionary or {
    Regular = font
  })
  if opts and opts.staff_interval then
    local note_scale = opts.note_scale or 1
    ctxt:setGlyphScaling((opts.staff_interval * note_scale) / ctxt.glyphPunctumWidth)
  end
  local nabc_scale = (opts and opts.nabc_scale) or 1
  ctxt.nabcSize = ctxt.nabcSize * nabc_scale
  applyOptions(ctxt, opts)
  local mappings = Gabc.createMappingsFromSource(ctxt, source)
  local score = Chant.ChantScore.new(ctxt, mappings, js.truthy(opts and opts.useDropCap))
  place_annotation(score, ctxt, opts)
  score:performLayout(ctxt)
  score:layoutChantLines(ctxt, width)
  if opts and opts.relayoutWidths then
    local _list_0 = opts.relayoutWidths
    for _index_0 = 1, #_list_0 do
      local relayoutWidth = _list_0[_index_0]
      score:performLayout(ctxt)
      score:layoutChantLines(ctxt, relayoutWidth)
    end
  end
  local svg = score:createSvg(ctxt)
  return svg, line_extents(score)
end
return {
  render_svg = render_svg,
  ChantContext = Drawing.ChantContext,
  ChantScore = Chant.ChantScore,
  GabcHeader = Gabc.GabcHeader,
  createMappingsFromSource = Gabc.createMappingsFromSource,
  applyHeader = Gabc.applyHeader,
  QuickSvg = Drawing.QuickSvg,
  fakeFont = fakeFont,
  Drawing = Drawing,
  Chant = Chant,
  Text = Text,
  Core = Core,
  Markings = Markings,
  Signs = Signs,
  Neumes = Neumes,
  Titles = Titles,
  LedgerLines = LedgerLines,
  js = js
}
