local gabc_pdf = require("gabc_pdf")
local gabc_svg = require("gabc_svg")
local gabc_musicfont = require("gabc_musicfont")
local gabc_util = require("gabc_util")
local gabc_pdf_image = require("gabc_pdf_image")
local gabc_sha1 = require("gabc_sha1")
local M = { }
local atomic_write = gabc_util.atomic_write
local file_exists = gabc_util.file_exists
local DIRECT_SCALE = 0.75
local BLACK = gabc_svg.BLACK
local PNG_URI = "data:image/png;base64,"
local PDF_URI = "data:application/pdf;base64,"
local music_store = nil
local music_store_directory = nil
local prepared_image_key = nil
local prepared_image = nil
local music_store_for
music_store_for = function(directory)
  if not (music_store and music_store_directory == directory) then
    music_store = gabc_musicfont.Store.new({
      directory = directory,
      write = function(path, data)
        return assert(atomic_write(path, data))
      end,
      exists = file_exists
    })
    music_store_directory = directory
  end
  return music_store
end
local glyph_paths
glyph_paths = function(node, inherited_fill)
  local paths = { }
  local fill = (node.attrs and node.attrs.fill) or inherited_fill
  local _list_0 = node.children
  for _index_0 = 1, #_list_0 do
    local child = _list_0[_index_0]
    if child.tag == "path" then
      paths[#paths + 1] = {
        d = child.attrs.d or "",
        fill = child.attrs.fill or fill or "#000"
      }
    elseif child.tag == "g" then
      local nested, err = glyph_paths(child, fill)
      if not (nested) then
        return nil, err
      end
      for _index_1 = 1, #nested do
        local path = nested[_index_1]
        paths[#paths + 1] = path
      end
    elseif child.tag ~= "title" and child.tag ~= "desc" then
      return nil, "unsupported <" .. tostring(child.tag) .. "> in a glyph"
    end
  end
  return paths
end
local glyph_key
glyph_key = function(id, def, paths)
  local parts = {
    id,
    tostring(def.attrs.transform or "")
  }
  for _index_0 = 1, #paths do
    local path = paths[_index_0]
    parts[#parts + 1] = tostring(path.fill) .. ":" .. (path.d or "")
  end
  return table.concat(parts, "\0")
end
local parse_color = gabc_svg.parse_color
local music_options = { }
local music_font_options
music_font_options = function(font_path)
  local cached = music_options[font_path]
  if cached then
    return cached
  end
  local options = SILE.font.loadDefaults({
    size = gabc_musicfont.SIZE_PT
  })
  options.family = ""
  options.filename = font_path
  music_options[font_path] = options
  return options
end
local prepare_music
prepare_music = function(document, directory)
  local store = music_store_for(directory)
  local ids = { }
  for id in pairs(document.defs) do
    ids[#ids + 1] = id
  end
  table.sort(ids)
  document.glyphs = { }
  local prepared = { }
  for _index_0 = 1, #ids do
    local _continue_0 = false
    repeat
      local id = ids[_index_0]
      local def = document.defs[id]
      local paths, err = glyph_paths(def)
      if not (paths) then
        return nil, err
      end
      if #paths == 0 then
        document.glyphs[id] = {
          empty = true
        }
        _continue_0 = true
        break
      end
      local key = glyph_key(id, def, paths)
      local color, known = parse_color(paths[1].fill)
      if not (known) then
        return nil, "unknown colour " .. tostring(paths[1].fill)
      end
      prepared[#prepared + 1] = {
        id = id,
        key = key,
        color = color or BLACK
      }
      if store:lookup(key) then
        _continue_0 = true
        break
      end
      local matrix = gabc_svg.parse_transform(def.attrs.transform)
      if not (matrix) then
        return nil, "bad glyph transform"
      end
      local contours, perr = gabc_musicfont.glyph_contours(paths, matrix)
      if not (contours) then
        return nil, perr
      end
      store:register(key, contours)
      _continue_0 = true
    until true
    if not _continue_0 then
      break
    end
  end
  store:close_batch()
  for _index_0 = 1, #prepared do
    local entry = prepared[_index_0]
    local font_path, code, x_offset = store:lookup(entry.key)
    document.glyphs[entry.id] = {
      font_path = font_path,
      code = code,
      x_offset = x_offset,
      color = entry.color,
      options = font_path and music_font_options(font_path)
    }
  end
  return true
end
local color_operator
color_operator = function(color, operator)
  return string.format("%.4f %.4f %.4f %s", color[1] / 255, color[2] / 255, color[3] / 255, operator)
end
local fmt
fmt = function(value)
  return string.format("%.3f", value)
end
local path_operators
path_operators = function(subpaths, ctm, x0, y0)
  local parts = { }
  local px
  px = function(x, y)
    return x0 + DIRECT_SCALE * (ctm.a * x + ctm.c * y + ctm.e)
  end
  local py
  py = function(x, y)
    return -(y0 + DIRECT_SCALE * (ctm.b * x + ctm.d * y + ctm.f))
  end
  local current_x, current_y = 0, 0
  for _index_0 = 1, #subpaths do
    local subpath = subpaths[_index_0]
    for _index_1 = 1, #subpath do
      local segment = subpath[_index_1]
      local _exp_0 = segment.cmd
      if "M" == _exp_0 then
        current_x, current_y = segment.x, segment.y
        parts[#parts + 1] = fmt(px(current_x, current_y)) .. " " .. fmt(py(current_x, current_y)) .. " m"
      elseif "L" == _exp_0 then
        current_x, current_y = segment.x, segment.y
        parts[#parts + 1] = fmt(px(current_x, current_y)) .. " " .. fmt(py(current_x, current_y)) .. " l"
      elseif "C" == _exp_0 then
        local x1, y1 = px(segment.x1, segment.y1), py(segment.x1, segment.y1)
        local x2, y2 = px(segment.x2, segment.y2), py(segment.x2, segment.y2)
        current_x, current_y = segment.x, segment.y
        parts[#parts + 1] = fmt(x1) .. " " .. fmt(y1) .. " " .. fmt(x2) .. " " .. fmt(y2) .. " " .. fmt(px(current_x, current_y)) .. " " .. fmt(py(current_x, current_y)) .. " c"
      elseif "Q" == _exp_0 then
        local control_x = current_x + 2 / 3 * (segment.x1 - current_x)
        local control_y = current_y + 2 / 3 * (segment.y1 - current_y)
        local x1, y1 = px(control_x, control_y), py(control_x, control_y)
        current_x, current_y = segment.x, segment.y
        local x2 = current_x + 2 / 3 * (segment.x1 - current_x)
        local y2 = current_y + 2 / 3 * (segment.y1 - current_y)
        parts[#parts + 1] = fmt(x1) .. " " .. fmt(y1) .. " " .. fmt(px(x2, y2)) .. " " .. fmt(py(x2, y2)) .. " " .. fmt(px(current_x, current_y)) .. " " .. fmt(py(current_x, current_y)) .. " c"
      elseif "Z" == _exp_0 then
        parts[#parts + 1] = "h"
        current_x, current_y = subpath[1].x, subpath[1].y
      end
    end
  end
  return parts
end
local draw_path
draw_path = function(op, x0, y0)
  local color = parse_color(op.fill)
  if not (color) then
    return 
  end
  local parts = path_operators(op.subpaths, op.ctm, x0, y0)
  parts[#parts + 1] = op.fill_rule == "evenodd" and "f*" or "f"
  return SILE.outputter:drawRaw("q " .. color_operator(color, "rg") .. " " .. table.concat(parts, " ") .. " Q")
end
local draw_line
draw_line = function(op, x0, y0)
  local color = parse_color(op.stroke)
  if not (color) then
    return 
  end
  local px
  px = function(x, y)
    return x0 + DIRECT_SCALE * (op.ctm.a * x + op.ctm.c * y + op.ctm.e)
  end
  local py
  py = function(x, y)
    return -(y0 + DIRECT_SCALE * (op.ctm.b * x + op.ctm.d * y + op.ctm.f))
  end
  return SILE.outputter:drawRaw(table.concat({
    "q",
    color_operator(color, "RG"),
    fmt(op.stroke_width * DIRECT_SCALE),
    "w",
    fmt(px(op.x1, op.y1)),
    fmt(py(op.x1, op.y1)),
    "m",
    fmt(px(op.x2, op.y2)),
    fmt(py(op.x2, op.y2)),
    "l",
    "S",
    "Q"
  }, " "))
end
local draw_rect
draw_rect = function(op, x0, y0)
  local color = parse_color(op.fill)
  if not (color) then
    return 
  end
  local cx
  cx = function(x, y)
    return op.ctm.a * x + op.ctm.c * y + op.ctm.e
  end
  local cy
  cy = function(x, y)
    return op.ctm.b * x + op.ctm.d * y + op.ctm.f
  end
  local xa, ya = cx(op.x, op.y), cy(op.x, op.y)
  local xb, yb = cx(op.x + op.width, op.y + op.height), cy(op.x + op.width, op.y + op.height)
  local left, right = math.min(xa, xb), math.max(xa, xb)
  local top, bottom = math.min(ya, yb), math.max(ya, yb)
  return SILE.outputter:drawRaw(table.concat({
    "q",
    color_operator(color, "rg"),
    fmt(x0 + DIRECT_SCALE * left),
    fmt(-(y0 + DIRECT_SCALE * bottom)),
    fmt(DIRECT_SCALE * (right - left)),
    fmt(DIRECT_SCALE * (bottom - top)),
    "re f Q"
  }, " "))
end
local image_box
image_box = function(op)
  if not (op.width > 0 and op.height > 0 and op.image_width > 0 and op.image_height > 0) then
    return nil
  end
  local ratio = op.image_width / op.image_height
  local width, height = nil, nil
  if ratio > op.width / op.height then
    width = op.width
    height = width / ratio
  else
    height = op.height
    width = height * ratio
  end
  return {
    x = op.x + (op.width - width) / 2,
    y = op.y + (op.height - height) / 2,
    width = width,
    height = height
  }
end
local draw_image
draw_image = function(op, x0, y0, initialprint)
  local box = image_box(op)
  if not (box) then
    return 
  end
  local cx
  cx = function(x, y)
    return op.ctm.a * x + op.ctm.c * y + op.ctm.e
  end
  local cy
  cy = function(x, y)
    return op.ctm.b * x + op.ctm.d * y + op.ctm.f
  end
  local points = {
    {
      box.x,
      box.y
    },
    {
      box.x + box.width,
      box.y
    },
    {
      box.x,
      box.y + box.height
    },
    {
      box.x + box.width,
      box.y + box.height
    }
  }
  local left, top = math.huge, math.huge
  local right, bottom = -math.huge, -math.huge
  for _index_0 = 1, #points do
    local point = points[_index_0]
    local px, py = cx(point[1], point[2]), cy(point[1], point[2])
    left, right = math.min(left, px), math.max(right, px)
    top, bottom = math.min(top, py), math.max(bottom, py)
  end
  return SILE.outputter:drawImage(initialprint or op.image_path, x0 + DIRECT_SCALE * left, y0 + DIRECT_SCALE * top, DIRECT_SCALE * (right - left), DIRECT_SCALE * (bottom - top), 1)
end
local parse_css_length
parse_css_length = function(text, em)
  if not text then
    return nil
  end
  local value = tonumber(text:match("^%s*([%-+]?%d*%.?%d+)"))
  if not (value) then
    return nil
  end
  if (text:match("em%s*$")) and not (text:match("rem%s*$")) then
    return value * em
  end
  return value
end
local style_fields
style_fields = function(style)
  local fields = { }
  for name, value in (style or ""):gmatch("([%w%-]+)%s*:%s*([^;]+)") do
    fields[name] = value:match("^%s*(.-)%s*$")
  end
  return fields
end
local utf8_chars
utf8_chars = function(text)
  local chars = { }
  for char in text:gmatch("[%z\1-\127\192-\244][\128-\191]*") do
    chars[#chars + 1] = char
  end
  return chars
end
local font_family
font_family = function(value)
  if not value then
    return nil
  end
  local name = value:match("^%s*([^,]+)")
  if not (name) then
    return nil
  end
  name = name:gsub("^%s*['\"]", ""):gsub("['\"]%s*$", ""):match("^%s*(.-)%s*$")
  if name == "" then
    return nil
  else
    return name
  end
end
local font_weight
font_weight = function(value)
  if not value then
    return nil
  end
  value = value:match("^%s*(.-)%s*$")
  if value == "bold" then
    return 700
  end
  if value == "normal" then
    return 400
  end
  return tonumber(value)
end
local span_texts
span_texts = function(spans)
  local texts = { }
  local pending = false
  local seen = false
  local last_space = false
  for _index_0 = 1, #spans do
    local span = spans[_index_0]
    local pieces = { }
    local emit
    emit = function(piece)
      pieces[#pieces + 1] = piece
      last_space = piece:match(" $") ~= nil
    end
    local text = span.text:gsub("[\t\n\r]", " ")
    if span.xml_space == "preserve" then
      if pending and seen and not last_space and not text:match("^ ") then
        emit(" ")
      end
      pending = false
      if text ~= "" then
        emit(text)
        seen = true
      end
    else
      local pos = 1
      while true do
        local first, last = text:find("%S+", pos)
        if not (first) then
          break
        end
        if (pending or first > pos) and seen and not last_space then
          emit(" ")
        end
        pending = false
        emit(text:sub(first, last))
        seen = true
        pos = last + 1
      end
      if text:sub(pos):match("%s") then
        pending = true
      end
    end
    texts[#texts + 1] = table.concat(pieces)
  end
  return texts
end
local text_atoms
text_atoms = function(op)
  local atoms = { }
  local text_fields = style_fields(op.style)
  local base_size = parse_css_length(text_fields["font-size"], op.size) or op.size
  local base_family = font_family(text_fields["font-family"]) or font_family(op.family)
  local base_style = text_fields["font-style"] or "normal"
  local base_weight = font_weight(text_fields["font-weight"]) or 400
  local base_variant = text_fields["font-variant"]
  local texts = span_texts(op.spans)
  for index, span in ipairs(op.spans) do
    local fields = style_fields(span.style)
    local size = parse_css_length(fields["font-size"], base_size) or base_size
    local style = fields["font-style"] or base_style
    local weight = font_weight(fields["font-weight"]) or base_weight
    local variant = fields["font-variant"] or base_variant
    local family = font_family(fields["font-family"]) or base_family
    local color = parse_color(fields.fill or text_fields.fill)
    local text = texts[index]
    local dy = parse_css_length(span.dy, size)
    if dy then
      atoms[#atoms + 1] = {
        kind = "dy",
        value = dy
      }
    end
    if span.x then
      atoms[#atoms + 1] = {
        kind = "x",
        value = span.x
      }
    end
    local _list_0 = utf8_chars(text)
    for _index_0 = 1, #_list_0 do
      local char = _list_0[_index_0]
      atoms[#atoms + 1] = {
        kind = "char",
        char = char,
        family = family,
        size = size,
        style = style,
        weight = weight,
        variant = variant,
        color = color
      }
    end
  end
  return atoms
end
local font_options
font_options = function(family, size_px, style, weight, variant)
  local options = SILE.font.loadDefaults({
    size = size_px * DIRECT_SCALE
  })
  if family and family ~= "" then
    options.family = family
    options.filename = nil
  end
  options.style = style or "normal"
  options.weight = weight or 400
  if variant and variant:match("small%-caps") then
    local features = options.features or ""
    options.features = features == "" and "+smcp" or features .. ",+smcp"
  end
  return options
end
local spacing_accent = {
  ["\204\129"] = "´",
  ["\204\128"] = "`",
  ["\204\136"] = "¨",
  ["\204\132"] = "¯",
  ["\204\130"] = "ˆ",
  ["\204\131"] = "˜",
  ["\204\134"] = "˘",
  ["\204\140"] = "ˇ"
}
local has_combining
has_combining = function(text)
  return (text:find("\204[\128-\191]") or text:find("\205[\128-\175]")) ~= nil
end
local copy_item
copy_item = function(item)
  local copied = { }
  for k, v in pairs(item) do
    copied[k] = v
  end
  return copied
end
local shape_token
shape_token = function(text, options)
  local normal
  normal = function()
    return SILE.shaper:shapeToken(text, options)
  end
  if not (has_combining(text)) then
    return normal()
  end
  local hb = require("shapers.harfbuzz")
  local items = hb.shapeToken(SILE.shaper, text, options)
  local missing = false
  for _index_0 = 1, #items do
    local item = items[_index_0]
    if item.gid == 0 then
      missing = true
      break
    end
  end
  if not (missing) then
    return normal()
  end
  local result = { }
  for i = 1, #items do
    local item = items[i]
    local mark = item.gid == 0 and item.text and item.text:match("[\204\205][\128-\191]$")
    if mark and spacing_accent[mark] then
      local accent_char = spacing_accent[mark]
      local accent_items = hb.shapeToken(SILE.shaper, accent_char, options)
      local accent = accent_items and accent_items[1]
      if not accent or accent.gid == 0 then
        return normal()
      end
      local base_width = 0
      if i > 1 then
        local prev = items[i - 1]
        base_width = prev.width or prev.glyphAdvance or 0
      end
      local accent_width = accent.width or accent.glyphAdvance or 0
      local replaced = copy_item(item)
      replaced.gid = accent.gid
      replaced.width = 0
      replaced.glyphAdvance = 0
      replaced.x_offset = -((base_width + accent_width) / 2)
      replaced.y_offset = 0
      replaced.fontOptions = nil
      result[#result + 1] = replaced
    elseif item.gid == 0 then
      return normal()
    else
      result[#result + 1] = item
    end
  end
  return result
end
local shape_text
shape_text = function(op)
  if op.shaped_events then
    return op.shaped_events
  end
  local atoms = text_atoms(op)
  local events = { }
  local text_run = nil
  local colors = { }
  local flush
  flush = function()
    if text_run then
      text_run.options = font_options(text_run.family, text_run.size, text_run.style, text_run.weight, text_run.variant)
      text_run.items = shape_token(text_run.text, text_run.options)
      text_run.width = 0
      local spacing = (op.letter_spacing or 0) * DIRECT_SCALE
      local _list_0 = text_run.items
      for _index_0 = 1, #_list_0 do
        local item = _list_0[_index_0]
        if spacing ~= 0 then
          item.width = item.width + spacing
          item.glyphAdvance = item.glyphAdvance + spacing
        end
        text_run.width = text_run.width + (item.width / DIRECT_SCALE)
      end
      text_run.colors = colors
      events[#events + 1] = text_run
    end
    text_run, colors = nil, { }
  end
  for _index_0 = 1, #atoms do
    local _continue_0 = false
    repeat
      local atom = atoms[_index_0]
      if atom.kind ~= "char" then
        flush()
        events[#events + 1] = atom
        _continue_0 = true
        break
      end
      if not text_run or text_run.family ~= atom.family or text_run.size ~= atom.size or text_run.style ~= atom.style or text_run.weight ~= atom.weight or text_run.variant ~= atom.variant then
        flush()
        text_run = {
          kind = "run",
          family = atom.family,
          size = atom.size,
          style = atom.style,
          weight = atom.weight,
          variant = atom.variant,
          text = ""
        }
      end
      text_run.text = text_run.text .. atom.char
      for byte = 1, #atom.char do
        colors[#text_run.text - #atom.char + byte] = atom.color
      end
      _continue_0 = true
    until true
    if not _continue_0 then
      break
    end
  end
  flush()
  op.shaped_events = events
  return events
end
local missing_glyph
missing_glyph = function(events)
  for _index_0 = 1, #events do
    local event = events[_index_0]
    if event.kind == "run" then
      local _list_0 = event.items
      for _index_1 = 1, #_list_0 do
        local item = _list_0[_index_1]
        if item.gid == 0 and item.text and item.text:match("%S") then
          return item.text, event.family
        end
      end
    end
  end
  return nil
end
local text_run_color
text_run_color = function(text_run, index)
  for offset = index + 1, #text_run.text do
    local color = text_run.colors[offset]
    if color then
      return color
    end
  end
  return BLACK
end
local fallback_index
fallback_index = function(text, item, cursor)
  if item.text and item.text ~= "" then
    local pos = string.find(text, item.text, cursor, true)
    if pos then
      return (pos - 1), (pos + #item.text)
    end
  end
  return (item.index or 0), math.max(cursor, (item.index or 0) + 1 + #(item.text or ""))
end
local draw_text_run
draw_text_run = function(text_run, pen_x, pen_y, x0, y0, scale)
  local groups = { }
  local cursor = 1
  local _list_0 = text_run.items
  for _index_0 = 1, #_list_0 do
    local item = _list_0[_index_0]
    local font = item.fontOptions or text_run.options
    local index = item.index
    if item.fontOptions then
      index, cursor = fallback_index(text_run.text, item, cursor)
    end
    local color = text_run_color(text_run, index)
    local key = table.concat(color, ",")
    local group = groups[#groups]
    if not (group and group.font == font and group.key == key) then
      group = {
        font = font,
        key = key,
        color = color,
        items = { },
        width = 0
      }
      groups[#groups + 1] = group
    end
    group.items[#group.items + 1] = {
      gid = item.gid,
      glyphAdvance = item.glyphAdvance,
      width = item.width,
      x_offset = item.x_offset,
      y_offset = item.y_offset
    }
    group.width = group.width + item.width
  end
  local current_font = nil
  for _index_0 = 1, #groups do
    local group = groups[_index_0]
    if group.font ~= current_font then
      SILE.outputter:setFont(group.font)
      current_font = group.font
    end
    SILE.outputter:setColor(SILE.types.color({
      r = group.color[1] / 255,
      g = group.color[2] / 255,
      b = group.color[3] / 255
    }))
    SILE.outputter:setCursor((x0 + DIRECT_SCALE * pen_x) / scale, y0 + DIRECT_SCALE * pen_y)
    local simple = true
    local codes = { }
    local _list_1 = group.items
    for _index_1 = 1, #_list_1 do
      local item = _list_1[_index_1]
      if (item.x_offset or 0) ~= 0 or (item.y_offset or 0) ~= 0 then
        simple = false
      end
      codes[#codes + 1] = item.gid
    end
    if simple then
      SILE.outputter:drawHbox({
        glyphString = codes
      }, group.width)
    else
      SILE.outputter:drawHbox({
        glyphString = { },
        complex = true,
        items = group.items
      }, group.width)
    end
    pen_x = pen_x + (group.width / DIRECT_SCALE * scale)
  end
end
local draw_text
draw_text = function(op, x0, y0, lyric_scale)
  local events = shape_text(op)
  local has_x = false
  for _index_0 = 1, #events do
    local event = events[_index_0]
    if event.kind == "x" then
      has_x = true
    end
  end
  local total = 0
  for _index_0 = 1, #events do
    local event = events[_index_0]
    if event.kind == "run" then
      total = total + event.width
    end
  end
  local shift = 0
  if not (has_x) then
    if op.anchor == "middle" then
      shift = -total / 2
    end
    if op.anchor == "end" then
      shift = -total
    end
  end
  local scale = 1
  if lyric_scale and lyric_scale ~= 1 and op.class:match("%f[%w]lyric%f[%W]") then
    scale = lyric_scale
  end
  local pen_x, pen_y = op.x + shift + op.ctm.e, op.y + op.ctm.f
  if scale ~= 1 then
    SILE.outputter:pushColor(SILE.types.color({
      r = 0,
      g = 0,
      b = 0
    }))
    SILE.outputter:drawRaw("q " .. fmt(scale) .. " 0 0 1 0 0 cm")
  end
  for _index_0 = 1, #events do
    local event = events[_index_0]
    if event.kind == "run" then
      draw_text_run(event, pen_x, pen_y, x0, y0, scale)
      pen_x = pen_x + (event.width * scale)
    elseif event.kind == "x" then
      pen_x = event.value + op.ctm.e
    elseif event.kind == "dy" then
      pen_y = pen_y + event.value
    end
  end
  if scale ~= 1 then
    SILE.outputter:setColor(SILE.types.color({
      r = 0,
      g = 0,
      b = 0
    }))
    SILE.outputter:drawRaw("Q")
    SILE.outputter:popColor()
  end
  return true
end
local draw_direct
draw_direct = function(parsed, x0, y0, lyric_scale, initialprint)
  local width = parsed.width * DIRECT_SCALE
  local height = parsed.height * DIRECT_SCALE
  local ox = x0 - DIRECT_SCALE * parsed.minx
  local oy = y0 - DIRECT_SCALE * parsed.miny
  SILE.outputter:pushColor(SILE.types.color({
    r = 0,
    g = 0,
    b = 0
  }))
  SILE.outputter:drawRaw(table.concat({
    "q",
    fmt(x0),
    fmt(-(y0 + height)),
    fmt(width),
    fmt(height),
    "re W n"
  }, " "))
  local _list_0 = parsed.ops
  for _index_0 = 1, #_list_0 do
    local _continue_0 = false
    repeat
      local op = _list_0[_index_0]
      local _exp_0 = op.kind
      if "path" == _exp_0 then
        draw_path(op, ox, oy)
      elseif "line" == _exp_0 then
        draw_line(op, ox, oy)
      elseif "rect" == _exp_0 then
        draw_rect(op, ox, oy)
      elseif "text" == _exp_0 then
        draw_text(op, ox, oy, lyric_scale)
      elseif "image" == _exp_0 then
        draw_image(op, ox, oy, initialprint)
      elseif "use" == _exp_0 then
        local info = parsed.glyphs[op.id]
        if info.empty then
          _continue_0 = true
          break
        end
        SILE.outputter:setColor(SILE.types.color({
          r = info.color[1] / 255,
          g = info.color[2] / 255,
          b = info.color[3] / 255
        }))
        SILE.outputter:setFont(info.options)
        SILE.outputter:setCursor(ox + DIRECT_SCALE * (op.ctm.a * op.x + op.ctm.c * op.y + op.ctm.e + info.x_offset), oy + DIRECT_SCALE * (op.ctm.b * op.x + op.ctm.d * op.y + op.ctm.f))
        SILE.outputter:drawRaw("/Span <</ActualText ()>> BDC")
        SILE.outputter:drawHbox({
          glyphString = {
            info.code
          }
        }, 0)
        SILE.outputter:drawRaw("EMC")
      end
      _continue_0 = true
    until true
    if not _continue_0 then
      break
    end
  end
  SILE.outputter:setColor(SILE.types.color({
    r = 0,
    g = 0,
    b = 0
  }))
  SILE.outputter:drawRaw("Q")
  return SILE.outputter:popColor()
end
local SLICE_CACHE_SIZE = 8
local bounded_cache
bounded_cache = function(capacity)
  local entries = { }
  local order = { }
  local touch
  touch = function(key)
    for index = 1, #order do
      if order[index] == key then
        table.remove(order, index)
        break
      end
    end
    order[#order + 1] = key
  end
  local get
  get = function(key)
    if not (key) then
      return nil
    end
    local value = entries[key]
    if not (value) then
      return nil
    end
    touch(key)
    return value
  end
  local put
  put = function(key, value)
    if not (key) then
      return 
    end
    entries[key] = value
    touch(key)
    while #order > capacity do
      entries[table.remove(order, 1)] = nil
    end
  end
  return {
    get = get,
    put = put
  }
end
local slice_cache = bounded_cache(SLICE_CACHE_SIZE)
local prepare_slice
prepare_slice = function(key, svg, directory)
  local cached = slice_cache.get(key)
  if cached then
    return cached.document, cached.reason
  end
  local document, err = gabc_svg.parse_document(svg)
  local reason = err
  if document then
    for id in pairs(document.defs) do
      if gabc_svg.is_nabc(id) then
        reason = "NABC glyphs are left to the external renderer"
      end
    end
    if not (reason) then
      local prepared, perr = prepare_music(document, directory)
      if not (prepared) then
        reason = perr
      end
    end
    if not (reason) then
      local _list_0 = document.ops
      for _index_0 = 1, #_list_0 do
        local op = _list_0[_index_0]
        if not (document.defs[op.id] or op.kind ~= "use") then
          reason = "missing glyph definition " .. tostring(op.id)
          break
        end
        local colour = op.fill or op.stroke
        if colour and not select(2, parse_color(colour)) then
          reason = "unknown colour " .. tostring(colour)
          break
        end
        if op.kind == "text" then
          local _list_1 = op.spans
          for _index_1 = 1, #_list_1 do
            local span = _list_1[_index_1]
            local fill = style_fields(span.style).fill
            if fill and not select(2, parse_color(fill)) then
              reason = "unknown colour " .. tostring(fill)
              break
            end
          end
        end
      end
    end
  end
  slice_cache.put(key, {
    document = document,
    reason = reason
  })
  return document, reason
end
local prepare_image
prepare_image = function(op, directory)
  if op.image_path then
    return true
  end
  local payload, extension, read_size = nil, nil, nil
  if op.href:sub(1, #PNG_URI) == PNG_URI then
    payload = op.href:sub(#PNG_URI + 1)
    extension = ".png"
    read_size = gabc_util.png_size
  elseif op.href:sub(1, #PDF_URI) == PDF_URI then
    payload = op.href:sub(#PDF_URI + 1)
    extension = ".pdf"
    read_size = gabc_pdf_image.size
  else
    return nil, "unreadable image: unsupported data URI"
  end
  if prepared_image and prepared_image_key == directory .. extension and prepared_image.href == op.href and file_exists(prepared_image.path) then
    op.image_path = prepared_image.path
    op.image_width = prepared_image.width
    op.image_height = prepared_image.height
    return true
  end
  local data, err = gabc_util.base64_decode(payload)
  if not (data) then
    return nil, "unreadable image: " .. tostring(err)
  end
  local size, size_err = read_size(data)
  if not (size) then
    return nil, "unreadable image: " .. tostring(size_err)
  end
  local path = directory .. "/image-" .. gabc_sha1(data) .. extension
  if not (file_exists(path)) then
    local written, write_err = atomic_write(path, data)
    if not (written) then
      return nil, "cannot write image '" .. path .. "': " .. tostring(write_err)
    end
  end
  op.image_path = path
  op.image_width = size.width
  op.image_height = size.height
  prepared_image_key = directory .. extension
  prepared_image = {
    href = op.href,
    path = path,
    width = size.width,
    height = size.height
  }
  return true
end
local direct_slice
direct_slice = function(svg, directory, key)
  local document, reason = prepare_slice(key, svg, directory)
  if not (document and not reason) then
    return nil, reason
  end
  local window = gabc_svg.viewbox(svg)
  if not (window.width > 0 and window.height > 0) then
    return nil, "slice without width or height"
  end
  local ops = gabc_svg.select(document, window.minx, window.miny, window.width, window.height)
  for _index_0 = 1, #ops do
    local op = ops[_index_0]
    if op.kind == "image" then
      local prepared, err = prepare_image(op, directory)
      if not (prepared) then
        return nil, err
      end
    end
  end
  for _index_0 = 1, #ops do
    local op = ops[_index_0]
    if op.kind == "text" then
      local char, family = missing_glyph(shape_text(op))
      if char then
        return nil, "missing glyph \"" .. char .. "\" in font \"" .. tostring(family) .. "\""
      end
    end
  end
  return {
    minx = window.minx,
    miny = window.miny,
    width = window.width,
    height = window.height,
    glyphs = document.glyphs,
    ops = ops
  }
end
local read_svg_header
read_svg_header = function(handle)
  local data = ""
  while true do
    local chunk = handle:read(4096)
    if not (chunk) then
      break
    end
    data = data .. chunk
    if data:find("<svg[^>]*>") then
      return data
    end
  end
  return data
end
local insert_direct_system
insert_direct_system = function(path, width, lyric_scale, left, initialprint)
  left = left or 0
  local handle = io.open(path, "rb")
  if not (handle) then
    return false
  end
  local key = path:gsub("%-%d+%.svg$", "")
  local svg
  if slice_cache.get(key) then
    svg = read_svg_header(handle)
  else
    svg = handle:read("*a")
  end
  handle:close()
  if not (svg) then
    return false
  end
  local directory = (path:match("^(.*)/[^/]*$")) or "."
  local parsed, err = direct_slice(svg, directory, key)
  if not (parsed) then
    if err then
      SU.warn("gabc: renderer=direct: " .. tostring(err) .. "; falling back to the external renderer")
    end
    return false
  end
  local height = parsed.height * DIRECT_SCALE
  SILE.typesetter:pushHbox({
    width = SILE.types.length(width),
    height = SILE.types.length(height),
    depth = SILE.types.length(0),
    outputYourself = function(node, typesetter, _)
      local cursor_x = typesetter.frame.state.cursorX:tonumber()
      local cursor_y = typesetter.frame.state.cursorY:tonumber()
      draw_direct(parsed, cursor_x - left, cursor_y - height, lyric_scale, initialprint)
      return typesetter.frame:advanceWritingDirection(node.width)
    end
  })
  return true
end
M.insert_system = insert_direct_system
M.SLICE_CACHE_SIZE = SLICE_CACHE_SIZE
M.bounded_cache = bounded_cache
M.prepare_image = prepare_image
M.image_box = image_box
M.draw_image = draw_image
M.draw_text_run = draw_text_run
M.shape_token = shape_token
return M
