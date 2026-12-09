local env = require("gabc_env")
local Exsurge = nil
local Mupdf = nil
local DrawContext = nil
local Gabc_font = nil
local load_mupdf
load_mupdf = function()
  if not (Mupdf) then
    Mupdf, DrawContext = (env.get()).load_mupdf()
  end
  return Mupdf, DrawContext
end
local parse_size
parse_size = function(svg)
  local w = tonumber((svg:match('<svg[^>]-width="([%d%.]+)"')))
  local h = tonumber((svg:match('<svg[^>]-height="([%d%.]+)"')))
  local vb = svg:match('<svg[^>]-viewBox="([^"]+)"')
  if vb then
    local nums
    do
      local _accum_0 = { }
      local _len_0 = 1
      for n in vb:gmatch("[%-%d%.]+") do
        _accum_0[_len_0] = tonumber(n)
        _len_0 = _len_0 + 1
      end
      nums = _accum_0
    end
    if not (w or #nums < 3) then
      w = nums[3]
    end
    if not (h or #nums < 4) then
      h = nums[4]
    end
  end
  if not (w and w > 0) then
    w = 400
  end
  if not (h and h > 0) then
    h = 0
  end
  return w, h
end
local split_header
split_header = function(source)
  local header = source
  local body = source
  local pos = 1
  while pos <= #source do
    local nl = source:find("\n", pos, true)
    local stop = nl or (#source + 1)
    local line = source:sub(pos, stop - 1)
    if line:match("^[ \t]*%%+[ \t\r]*$") then
      header = source:sub(1, pos - 1)
      body = source:sub(stop, #source)
      break
    end
    if not (nl) then
      break
    end
    pos = nl + 1
  end
  return header, body
end
local initial_style
initial_style = function(source)
  local header = split_header(source)
  for line in header:gmatch("[^\n]+") do
    local value = line:match("^[ \t]*initial%-style[ \t]*:[ \t]*([%d]+)[ \t]*;")
    if value then
      local n = tonumber(value)
      if n == 0 or n == 1 or n == 2 then
        return n
      end
      break
    end
  end
  return 1
end
local header_values
header_values = function(source, key)
  local header = split_header(source)
  local pattern = key:gsub("([^%w])", "%%%1")
  local values = { }
  for line in header:gmatch("[^\n]+") do
    local value = line:match("^[ \t]*" .. pattern .. "[ \t]*:[ \t]*(.-)[ \t\r]*$")
    if value then
      value = (value:match("^(.-)[ \t]*;[ \t]*$")) or value
      value = (value:match("^%s*(.-)%s*$")) or value
      if value ~= "" then
        values[#values + 1] = value
      end
    end
  end
  return values
end
local annotation_mode
annotation_mode = function(mode)
  if not (mode) then
    return nil
  end
  mode = (tostring(mode)):match("^%s*(.-)%s*$")
  if not (mode and mode ~= "") then
    return nil
  end
  if mode:match("^[1-8]") then
    return mode
  end
  return nil
end
local annotation_for
annotation_for = function(source, style, fallback_mode)
  if style == 0 then
    return nil
  end
  local lines = header_values(source, "annotation")
  if #lines > 0 then
    local annotations = { }
    local limit = math.min(2, #lines)
    for i = 1, limit do
      annotations[#annotations + 1] = lines[i]
    end
    return {
      annotations = annotations
    }
  end
  local modes = header_values(source, "mode")
  local mode = annotation_mode(modes[1])
  if not (mode) then
    mode = annotation_mode(fallback_mode)
  end
  if not (mode) then
    return nil
  end
  local modifiers = header_values(source, "mode-modifier")
  local differentias = header_values(source, "mode-differentia")
  return {
    mode = mode,
    modifier = modifiers[1],
    differentia = differentias[1]
  }
end
local line_positions
line_positions = function(svg)
  local ys = { }
  local seen = { }
  for tag in svg:gmatch("<g[^>]*>") do
    local _continue_0 = false
    repeat
      local cls = tag:match('class="([^"]*)"')
      if not (cls and cls:match("[Cc]hantLine")) then
        _continue_0 = true
        break
      end
      local t = tag:match("translate%([^%,]-,%s*([%-]?[%d%.]+)")
      if not (t) then
        _continue_0 = true
        break
      end
      local y = tonumber(t)
      if not (y and not seen[y]) then
        _continue_0 = true
        break
      end
      seen[y] = true
      table.insert(ys, y)
      _continue_0 = true
    until true
    if not _continue_0 then
      break
    end
  end
  table.sort(ys)
  return ys
end
local page_bounds
page_bounds = function(svg, screen_w, screen_h, reserve)
  local svg_w, svg_h = parse_size(svg)
  local zoom = screen_w / svg_w
  if zoom <= 0 then
    zoom = 0.01
  end
  local capacity = (screen_h - (reserve or 0)) / zoom
  if capacity < 1 then
    capacity = 1
  end
  local lines = line_positions(svg)
  local cuts = {
    0
  }
  local i = 1
  while i < #lines do
    table.insert(cuts, (lines[i] + lines[i + 1]) / 2)
    i = i + 1
  end
  table.insert(cuts, svg_h)
  local expanded = {
    0
  }
  for _index_0 = 1, #cuts do
    local _continue_0 = false
    repeat
      local cut = cuts[_index_0]
      if cut <= 0 then
        _continue_0 = true
        break
      end
      local prev = expanded[#expanded]
      while cut - prev > capacity do
        prev = prev + capacity
        table.insert(expanded, prev)
      end
      if cut > expanded[#expanded] then
        table.insert(expanded, cut)
      end
      _continue_0 = true
    until true
    if not _continue_0 then
      break
    end
  end
  if expanded[#expanded] < svg_h then
    table.insert(expanded, svg_h)
  end
  local bounds = { }
  local start = 0
  while start < svg_h do
    local best = start
    for _index_0 = 1, #expanded do
      local cut = expanded[_index_0]
      if cut > start + capacity then
        break
      end
      if cut > start then
        best = cut
      end
    end
    if best <= start then
      best = math.min(svg_h, start + capacity)
    end
    table.insert(bounds, {
      start,
      best
    })
    start = best
  end
  return bounds
end
local system_bounds
system_bounds = function(lines, svg_h)
  svg_h = tonumber(svg_h) or 0
  if svg_h <= 0 then
    svg_h = 1
  end
  local ordered = { }
  local source_lines = lines or { }
  for _index_0 = 1, #source_lines do
    local line = source_lines[_index_0]
    if line and line.top and line.bottom then
      ordered[#ordered + 1] = line
    end
  end
  table.sort(ordered, function(a, b)
    return a.top < b.top
  end)
  if #ordered == 0 then
    return {
      {
        0,
        svg_h
      }
    }
  end
  local bounds = { }
  for i = 1, #ordered do
    local prev = ordered[i - 1]
    local nxt = ordered[i + 1]
    local top
    if prev then
      top = (prev.bottom + ordered[i].top) / 2
    else
      top = 0
    end
    local bottom
    if nxt then
      bottom = (ordered[i].bottom + nxt.top) / 2
    else
      bottom = svg_h
    end
    if top < 0 then
      top = 0
    end
    if bottom > svg_h then
      bottom = svg_h
    end
    if bottom <= top then
      bottom = top + 0.001
    end
    bounds[#bounds + 1] = {
      top,
      bottom
    }
  end
  return bounds
end
local line_page_bounds
line_page_bounds = function(lines, svg_h, capacity)
  if not capacity or capacity < 1 then
    capacity = 1
  end
  if not svg_h or svg_h < 0 then
    svg_h = 0
  end
  local bounds = { }
  local start = 0
  local i = 1
  local guard = 0
  while start < svg_h - 0.001 and guard < 10000 do
    guard = guard + 1
    while i <= #lines and lines[i].bottom <= start + 0.001 do
      i = i + 1
    end
    local fit = nil
    local j = i
    while j <= #lines and lines[j].bottom - start <= capacity + 0.001 do
      fit = j
      j = j + 1
    end
    local cut = nil
    if fit then
      if fit < #lines then
        cut = math.min(lines[fit + 1].top, start + capacity)
        cut = math.max(cut, lines[fit].bottom)
      else
        cut = svg_h
      end
    else
      local line = lines[i]
      if line then
        cut = math.max(line.bottom, start + 0.001)
      else
        cut = start + capacity
      end
    end
    cut = math.min(cut, svg_h)
    if cut <= start then
      cut = svg_h
    end
    table.insert(bounds, {
      start,
      cut
    })
    start = cut
  end
  return bounds
end
local svg_for_page
svg_for_page = function(svg, y0, y1)
  local svg_w = parse_size(svg)
  local hh = y1 - y0
  local head = svg:match("<svg[^>]*>")
  if not (head) then
    return svg
  end
  local new_head = head:gsub('height="[^"]*"', 'height="' .. hh .. '"', 1)
  local vb = 'viewBox="([^"]+)"'
  local old = new_head:match(vb)
  if old then
    local nums
    do
      local _accum_0 = { }
      local _len_0 = 1
      for n in old:gmatch("[%-%d%.]+") do
        _accum_0[_len_0] = tonumber(n)
        _len_0 = _len_0 + 1
      end
      nums = _accum_0
    end
    local minx = nums[1] or 0
    local miny = nums[2] or 0
    new_head = new_head:gsub(vb, 'viewBox="' .. minx .. ' ' .. miny + y0 .. ' ' .. svg_w .. ' ' .. hh .. '"', 1)
  else
    new_head = new_head:gsub('>$', ' viewBox="0 ' .. y0 .. ' ' .. svg_w .. ' ' .. hh .. '">', 1)
  end
  local i, j = svg:find(head, 1, true)
  return svg:sub(1, i - 1) .. new_head .. svg:sub(j + 1)
end
local has_note_group
has_note_group = function(source)
  local body = select(2, split_header(source))
  for group in body:gmatch("%(([^%)]*)%)") do
    if group:match("[a-mA-M]") then
      return true
    end
  end
  return false
end
local with_nabc_header
with_nabc_header = function(source)
  local header, body = split_header(source)
  if header:match("nabc%-lines%s*:") then
    return source, false
  end
  for group in body:gmatch("%(([^%)]*)%)") do
    if group:match("|") then
      return "nabc-lines: 1;\n" .. source, true
    end
  end
  return source, false
end
local nabc_segments
nabc_segments = function(source)
  local _, body = split_header(source)
  local segments = { }
  for group in body:gmatch("%(([^%)]*)%)") do
    local part = 0
    local pos = 1
    while pos <= #group do
      local sep = group:find("|", pos, true)
      if not (sep) then
        sep = #group + 1
      end
      part = part + 1
      if part % 2 == 0 then
        segments[#segments + 1] = group:sub(pos, sep - 1)
      end
      pos = sep + 1
    end
  end
  return segments
end
local nabc_font_for
nabc_font_for = function(source)
  local countNabcErrors
  countNabcErrors = require("exsurge.nabc").countNabcErrors
  local gregall = require("exsurge.nabc.gregall")
  local grelaon = require("exsurge.nabc.grelaon")
  local st_gall = 0
  local laon = 0
  local _list_0 = nabc_segments(source)
  for _index_0 = 1, #_list_0 do
    local segment = _list_0[_index_0]
    st_gall = st_gall + countNabcErrors(segment, gregall)
    laon = laon + countNabcErrors(segment, grelaon)
  end
  return laon < st_gall and "grelaon" or "gregall"
end
local resolve_percent_font_sizes
resolve_percent_font_sizes = function(content, size)
  return content:gsub("font%-size%s*:%s*([%d%.]+)%%", function(pct)
    local value = size * (tonumber(pct)) / 100
    return "font-size: " .. (string.format("%.6g", value)) .. "px"
  end)
end
local inline_text_styles
inline_text_styles = function(svg, family)
  local styles = { }
  local css = svg:gsub("{}", "")
  for cls, body in css:gmatch("%.([%w_%-]+)%{([^}]*)}") do
    local size = body:match("font%-size:%s*([%d%.]+)")
    if size then
      styles[cls] = {
        size = size,
        family = body:match("font%-family:%s*([^;]+)")
      }
    end
  end
  svg = svg:gsub("<text([^>]*)>", function(attrs)
    if attrs:match("font%-size%s*=") then
      return "<text" .. attrs .. ">"
    end
    local cls = attrs:match('class="([^"]*)"')
    local style = nil
    if cls then
      for name in cls:gmatch("%S+") do
        style = styles[name] or style
      end
    end
    if not (style) then
      return "<text" .. attrs .. ">"
    end
    local fam = family or style.family or "serif"
    return '<text' .. attrs .. ' font-family="' .. fam .. '" font-size="' .. style.size .. '">'
  end)
  svg = svg:gsub("(<text[^>]*>)(.-)(</text>)", function(open, content, close)
    local size = tonumber(open:match('font%-size="([%d%.]+)"'))
    if size then
      content = resolve_percent_font_sizes(content, size)
    end
    return open .. content .. close
  end)
  return svg
end
local gabc_fragment
gabc_fragment = function(source, msg)
  if not (source) then
    return nil
  end
  local needle = msg:match("Invalid note data: ([^\n]+)")
  if needle then
    needle = (needle:match("^(.-)%s*%(source")) or needle
    local n = 0
    for line in source:gmatch("[^\n]+") do
      n = n + 1
      if line:find(needle, 1, true) then
        local text = (line:gsub("^%s+", "")):gsub("%s+$", "")
        return n, text
      end
    end
  end
  local n = 0
  local body = false
  for line in source:gmatch("[^\n]+") do
    local _continue_0 = false
    repeat
      do
        n = n + 1
        if line:match("^[ \t]*%%+[ \t\r]*$") then
          body = true
        end
        if not (body and line:match("%(")) then
          _continue_0 = true
          break
        end
        local text = (line:gsub("^%s+", "")):gsub("%s+$", "")
        return n, text
      end
      _continue_0 = true
    until true
    if not _continue_0 then
      break
    end
  end
  return nil
end
local readable_error
readable_error = function(err, source)
  local msg = tostring(err)
  msg = msg:gsub("^[^\n]-%:%d+%:%s*", "")
  local first = msg:match("^([^\n]*)")
  msg = first or msg
  if msg:match("^GABC invalide") then
    return msg
  elseif msg:match("NABC") then
    return "NABC non pris en charge : seul le GABC est rendu"
  elseif msg:match("police MuPDF introuvable") then
    return "police de rendu introuvable : fonts/urw manque dans KOReader"
  elseif (msg:match("cannot read")) or (msg:match("impossible de lire")) then
    return msg
  elseif (msg:match("attempt to")) or (msg:match("exsurge/")) then
    local n, text = gabc_fragment(source, msg)
    if n then
      return "GABC invalide : la syntaxe du fichier n'est pas reconnue (ligne " .. tostring(n) .. " : « " .. tostring(text) .. " »)"
    else
      return "GABC invalide : la syntaxe du fichier n'est pas reconnue"
    end
  else
    return "GABC invalide : " .. msg
  end
end
local M = {
  parse_size = parse_size,
  initial_style = initial_style,
  header_values = header_values,
  annotation_mode = annotation_mode,
  annotation_for = annotation_for,
  line_positions = line_positions,
  system_bounds = system_bounds,
  page_bounds = page_bounds,
  line_page_bounds = line_page_bounds,
  svg_for_page = svg_for_page,
  readable_error = readable_error,
  inline_text_styles = inline_text_styles,
  path = nil,
  svg = nil,
  svg_w = 400,
  svg_h = 0,
  zoom = 1,
  margin_x = 0,
  margin_y = 0,
  page_w = 400,
  bounds = { },
  lines = { },
  pages = 0,
  w = 0,
  h = 0,
  reserve = 0,
  note_scale = 1,
  text_scale = 1,
  nabc_scale = 1,
  staff_line_color = nil,
  base_staff = nil,
  base_text = nil,
  cached_index = -1,
  cached_bb = nil,
  cached_h = 0,
  last_error = nil,
  font_time = 0,
  render_time = 0
}
M.set_sizes = function(note, text, nabc)
  if note then
    M.note_scale = note
  end
  if text then
    M.text_scale = text
  end
  if nabc then
    M.nabc_scale = nabc
  end
end
M.set_staff_line_color = function(color)
  M.staff_line_color = color
end
M.set_base_sizes = function(staff, text)
  M.base_staff = staff
  M.base_text = text
end
local render
render = function(source, w, render_opts)
  if not (render_opts) then
    render_opts = { }
  end
  local deps = env.get()
  if not (has_note_group(source)) then
    return nil, nil, (deps.tr)("GABC invalide : aucune note dans le GABC")
  end
  local original_source = source
  local nabc_added
  source, nabc_added = with_nabc_header(source)
  if not (Exsurge) then
    Exsurge = require("exsurge.init")
  end
  local started = os.clock()
  local font = deps.load_font(render_opts.text_font)
  M.font_time = os.clock() - started
  local staff_interval = M.base_staff
  local text_size = M.base_text
  if not (staff_interval) then
    staff_interval, text_size = deps.font_sizes()
    staff_interval = deps.scale(staff_interval)
    text_size = deps.scale(text_size)
  end
  started = os.clock()
  local opts = {
    font = font.dictionary.Regular,
    font_family = font.family,
    font_dictionary = font.dictionary,
    staff_interval = staff_interval / 2,
    note_scale = M.note_scale,
    text_size = text_size,
    text_scale = M.text_scale,
    nabc_scale = M.nabc_scale,
    path = M.path,
    minimumDividerSpace = true
  }
  local staff_color = render_opts.staff_line_color or M.staff_line_color
  if staff_color then
    opts.staff_line_color = staff_color
  end
  if render_opts.unison_break_behavior then
    opts.unisonBreakBehavior = render_opts.unison_break_behavior
  end
  if render_opts.unbreakable_syllable_notes ~= nil then
    opts.unbreakableSyllableNotes = render_opts.unbreakable_syllable_notes
  end
  if render_opts.unbreakable_initial_notes ~= nil then
    opts.unbreakableInitialNotes = render_opts.unbreakable_initial_notes
  end
  if render_opts.unbreakable_final_notes ~= nil then
    opts.unbreakableFinalNotes = render_opts.unbreakable_final_notes
  end
  local style = initial_style(source)
  opts.useDropCap = style ~= 0
  opts.dropCapLines = style
  local annotation = annotation_for(source, style, render_opts.mode)
  if annotation then
    if annotation.annotations then
      opts.annotation = annotation.annotations
    else
      opts.mode = annotation.mode
      opts.mode_modifier = annotation.modifier
      opts.mode_differentia = annotation.differentia
    end
  end
  opts.mode_number_system = "arabic"
  if nabc_added or (source:match("nabc%-lines%s*:%s*[1-9]")) then
    opts.nabcFont = nabc_font_for(source)
  end
  local ok, svg, lines = pcall(Exsurge.render_svg, source, w, opts)
  if not (ok) then
    return nil, nil, readable_error(tostring(svg), original_source)
  end
  svg = inline_text_styles(svg, opts.font_family)
  if render_opts.text_font and font.outline then
    local outlined
    ok, outlined = pcall(font.outline, svg)
    if ok and type(outlined) == "string" then
      svg = outlined
    else
      deps.log.warn("gabc: texte gravé sans la police demandée : " .. tostring(outlined))
    end
  end
  M.render_time = os.clock() - started
  return svg, lines, nil
end
M.render = render
M.with_nabc_header = with_nabc_header
M.open = function(path, w, h, reserve, margin_x, margin_y)
  M.path = path
  M.w = w
  M.h = h
  M.reserve = reserve or 0
  M.margin_x = margin_x or 0
  M.margin_y = margin_y or 0
  local f = io.open(path, "rb")
  if not (f) then
    M.last_error = "impossible de lire " .. tostring(path)
    return nil, M.last_error
  end
  local source = f:read("*a")
  f:close()
  local engrave_w = math.max(1, w - 2 * M.margin_x)
  local svg, lines, err = render(source, engrave_w)
  if not (svg) then
    M.last_error = readable_error(err)
    return nil, M.last_error
  end
  M.svg = svg
  M.lines = lines or { }
  M.svg_w, M.svg_h = parse_size(svg)
  M.zoom = engrave_w / M.svg_w
  if M.zoom <= 0 then
    M.zoom = 0.01
  end
  M.page_w = math.max(1, math.ceil(M.svg_w * M.zoom))
  local capacity = (h - M.reserve - 2 * M.margin_y) / M.zoom
  if #M.lines > 0 then
    M.bounds = line_page_bounds(M.lines, M.svg_h, capacity)
  else
    M.bounds = page_bounds(svg, M.page_w, h - 2 * M.margin_y, M.reserve)
  end
  M.pages = #M.bounds
  M.cached_index = -1
  M.last_error = nil
  return M.pages, nil
end
M.page = function(index, w, h)
  if not (M.svg) then
    return nil, M.last_error
  end
  if not (w) then
    w = M.w
  end
  if not (h) then
    h = M.h
  end
  if index == M.cached_index and M.cached_bb then
    return M.cached_bb, M.cached_h
  end
  local bounds = M.bounds[index + 1]
  if not (bounds) then
    return nil, "page hors limites"
  end
  local y0, y1 = bounds[1], bounds[2]
  local piece = svg_for_page(M.svg, y0, y1)
  Mupdf, DrawContext = load_mupdf()
  if not (Mupdf) then
    M.last_error = tostring(DrawContext or "MuPDF absent")
    return nil, M.last_error
  end
  local ok, doc = pcall(Mupdf.openDocumentFromText, piece, "svg")
  if not (ok) then
    M.last_error = tostring(doc)
    return nil, M.last_error
  end
  local bb, ph
  ok, bb, ph = pcall(function()
    local p = doc:openPage(1)
    local dc = DrawContext.new()
    dc:setZoom(M.zoom)
    ph = math.ceil((y1 - y0) * M.zoom)
    bb = p:draw_new(dc, M.page_w, ph, 0, 0)
    p:close()
    return bb, ph
  end)
  if not (ok) then
    M.last_error = tostring(bb)
    doc:close()
    return nil, M.last_error
  end
  doc:close()
  if M.cached_bb then
    M.cached_bb:free()
  end
  M.cached_bb = bb
  M.cached_h = ph
  M.cached_index = index
  return bb, ph
end
M.close = function()
  if M.cached_bb then
    M.cached_bb:free()
  end
  M.cached_bb = nil
  M.cached_index = -1
  M.cached_h = 0
  M.svg = nil
  M.path = nil
  M.pages = 0
  M.bounds = { }
  M.lines = { }
  return true
end
M.version = function()
  return "gabc viewer"
end
return M
