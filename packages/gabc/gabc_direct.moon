-- gabc_direct: draw one engraved SVG slice with SILE's own outputter.
--
-- The default renderer turns a system into a small PDF (rsvg + Ghostscript)
-- embedded as a Form XObject: each system then carries its own font subsets
-- and redraws its notes as paths. This module draws the slice directly:
-- lyrics, drop cap text and annotation go through SILE's shaper (each face is
-- written once in the whole document), and each musical glyph becomes a glyph
-- of a music font generated from the slice's <defs> (each glyph program once,
-- drawn by its code). Staff lines, stems and bars are plain rules. A drop cap
-- PNG or PDF is decoded once into the cache, under a name made from its
-- content, and drawn by libtexpdf without loss (the external renderer
-- recompresses PNG as JPEG). A slice outside the known SVG subset is left
-- to the external renderer, with a warning.
--
-- The engine writes the whole piece in every slice and shows one system
-- through its viewBox: one document is parsed per piece and each slice draws
-- only the operations touching its window.

gabc_pdf = require "gabc_pdf"
gabc_svg = require "gabc_svg"
gabc_musicfont = require "gabc_musicfont"
gabc_util = require "gabc_util"
gabc_pdf_image = require "gabc_pdf_image"
gabc_sha1 = require "gabc_sha1"

M = {}

atomic_write = gabc_util.atomic_write
file_exists = gabc_util.file_exists

DIRECT_SCALE = 0.75 -- SVG user units (CSS px) to points: 96/72
BLACK = gabc_svg.BLACK
-- The image forms the SVG parser lets through (walk_image).
PNG_URI = "data:image/png;base64,"
PDF_URI = "data:application/pdf;base64,"

music_store = nil
music_store_directory = nil

-- Dernière image préparée (clé directory..extension, puis href) : son
-- décodage base64 ne se refait pas à chaque tranche, et seule elle est
-- gardée pour ne pas retenir les images des autres pièces.
prepared_image_key = nil
prepared_image = nil

music_store_for = (directory) ->
   unless music_store and music_store_directory == directory
      music_store = gabc_musicfont.Store.new {
         directory: directory
         write: (path, data) -> assert atomic_write path, data
         exists: file_exists
      }
      music_store_directory = directory
   music_store

-- Paths of one glyph definition, with the fill inherited from its group.
glyph_paths = (node, inherited_fill) ->
   paths = {}
   fill = (node.attrs and node.attrs.fill) or inherited_fill
   for child in *node.children
      if child.tag == "path"
         paths[#paths + 1] = {
            d: child.attrs.d or ""
            fill: child.attrs.fill or fill or "#000"
         }
      elseif child.tag == "g"
         nested, err = glyph_paths child, fill
         return nil, err unless nested
         for path in *nested
            paths[#paths + 1] = path
      elseif child.tag != "title" and child.tag != "desc"
         return nil, "unsupported <" .. tostring(child.tag) .. "> in a glyph"
   paths

-- Content key of a glyph definition: the id alone is not enough (the same id
-- can carry another outline with another staff size or multiplier).
glyph_key = (id, def, paths) ->
   parts = { id, tostring(def.attrs.transform or "") }
   for path in *paths
      parts[#parts + 1] = tostring(path.fill) .. ":" .. (path.d or "")
   table.concat parts, "\0"

parse_color = gabc_svg.parse_color

-- SILE font options of a generated music font, built once per file.
music_options = {}

music_font_options = (font_path) ->
   cached = music_options[font_path]
   return cached if cached
   options = SILE.font.loadDefaults { size: gabc_musicfont.SIZE_PT }
   options.family = ""
   options.filename = font_path
   music_options[font_path] = options
   options

-- Register every definition of a document in the music font store and record
-- per definition what drawing needs (font, code, x offset, colour, options).
-- The batch closes before drawing, so the font file exists when SILE loads it.
prepare_music = (document, directory) ->
   store = music_store_for directory
   ids = {}
   for id in pairs document.defs
      ids[#ids + 1] = id
   -- Sorted: the font content (and so its file name) is deterministic.
   table.sort ids
   document.glyphs = {}
   prepared = {}
   for id in *ids
      def = document.defs[id]
      paths, err = glyph_paths def
      return nil, err unless paths
      if #paths == 0
         document.glyphs[id] = { empty: true }
         continue
      key = glyph_key id, def, paths
      color, known = parse_color paths[1].fill
      return nil, "unknown colour " .. tostring(paths[1].fill) unless known
      prepared[#prepared + 1] = { id: id, key: key, color: color or BLACK }
      continue if store\lookup key
      matrix = gabc_svg.parse_transform def.attrs.transform
      return nil, "bad glyph transform" unless matrix
      contours, perr = gabc_musicfont.glyph_contours paths, matrix
      return nil, perr unless contours
      store\register key, contours
   store\close_batch!
   for entry in *prepared
      font_path, code, x_offset = store\lookup entry.key
      document.glyphs[entry.id] = {
         font_path: font_path
         code: code
         x_offset: x_offset
         color: entry.color
         options: font_path and music_font_options(font_path)
      }
   true

color_operator = (color, operator) ->
   string.format "%.4f %.4f %.4f %s", color[1] / 255, color[2] / 255, color[3] / 255, operator

fmt = (value) -> string.format "%.3f", value

-- PDF path operators of one parsed path, in the slice's point space.
path_operators = (subpaths, ctm, x0, y0) ->
   parts = {}
   px = (x, y) -> x0 + DIRECT_SCALE * (ctm.a * x + ctm.c * y + ctm.e)
   py = (x, y) -> -(y0 + DIRECT_SCALE * (ctm.b * x + ctm.d * y + ctm.f))
   current_x, current_y = 0, 0
   for subpath in *subpaths
      for segment in *subpath
         switch segment.cmd
            when "M"
               current_x, current_y = segment.x, segment.y
               parts[#parts + 1] = fmt(px current_x, current_y) .. " " ..
                  fmt(py current_x, current_y) .. " m"
            when "L"
               current_x, current_y = segment.x, segment.y
               parts[#parts + 1] = fmt(px current_x, current_y) .. " " ..
                  fmt(py current_x, current_y) .. " l"
            when "C"
               x1, y1 = px(segment.x1, segment.y1), py(segment.x1, segment.y1)
               x2, y2 = px(segment.x2, segment.y2), py(segment.x2, segment.y2)
               current_x, current_y = segment.x, segment.y
               parts[#parts + 1] = fmt(x1) .. " " .. fmt(y1) .. " " .. fmt(x2) .. " " ..
                  fmt(y2) .. " " .. fmt(px current_x, current_y) .. " " ..
                  fmt(py current_x, current_y) .. " c"
            when "Q"
               control_x = current_x + 2 / 3 * (segment.x1 - current_x)
               control_y = current_y + 2 / 3 * (segment.y1 - current_y)
               x1, y1 = px(control_x, control_y), py(control_x, control_y)
               current_x, current_y = segment.x, segment.y
               x2 = current_x + 2 / 3 * (segment.x1 - current_x)
               y2 = current_y + 2 / 3 * (segment.y1 - current_y)
               parts[#parts + 1] = fmt(x1) .. " " .. fmt(y1) .. " " ..
                  fmt(px x2, y2) .. " " .. fmt(py x2, y2) .. " " ..
                  fmt(px current_x, current_y) .. " " .. fmt(py current_x, current_y) .. " c"
            when "Z"
               parts[#parts + 1] = "h"
               current_x, current_y = subpath[1].x, subpath[1].y
   parts

draw_path = (op, x0, y0) ->
   color = parse_color op.fill
   return unless color
   parts = path_operators op.subpaths, op.ctm, x0, y0
   parts[#parts + 1] = op.fill_rule == "evenodd" and "f*" or "f"
   SILE.outputter\drawRaw "q " .. color_operator(color, "rg") .. " " ..
      table.concat(parts, " ") .. " Q"

draw_line = (op, x0, y0) ->
   color = parse_color op.stroke
   return unless color
   px = (x, y) -> x0 + DIRECT_SCALE * (op.ctm.a * x + op.ctm.c * y + op.ctm.e)
   py = (x, y) -> -(y0 + DIRECT_SCALE * (op.ctm.b * x + op.ctm.d * y + op.ctm.f))
   SILE.outputter\drawRaw table.concat {
      "q", color_operator(color, "RG"), fmt(op.stroke_width * DIRECT_SCALE), "w"
      fmt(px(op.x1, op.y1)), fmt(py(op.x1, op.y1)), "m"
      fmt(px(op.x2, op.y2)), fmt(py(op.x2, op.y2)), "l", "S", "Q"
   }, " "

draw_rect = (op, x0, y0) ->
   color = parse_color op.fill
   return unless color
   cx = (x, y) -> op.ctm.a * x + op.ctm.c * y + op.ctm.e
   cy = (x, y) -> op.ctm.b * x + op.ctm.d * y + op.ctm.f
   xa, ya = cx(op.x, op.y), cy(op.x, op.y)
   xb, yb = cx(op.x + op.width, op.y + op.height), cy(op.x + op.width, op.y + op.height)
   left, right = math.min(xa, xb), math.max(xa, xb)
   top, bottom = math.min(ya, yb), math.max(ya, yb)
   SILE.outputter\drawRaw table.concat {
      "q", color_operator(color, "rg")
      fmt(x0 + DIRECT_SCALE * left), fmt(-(y0 + DIRECT_SCALE * bottom))
      fmt(DIRECT_SCALE * (right - left)), fmt(DIRECT_SCALE * (bottom - top))
      "re f Q"
   }, " "

-- The picture's box inside an <image> element, in SVG user units, with SVG's
-- default preserveAspectRatio="xMidYMid meet": it keeps the PNG's own ratio
-- (IHDR) and is centred in the element box, like rsvg. nil when the box or
-- the PNG has no surface.
image_box = (op) ->
   return nil unless op.width > 0 and op.height > 0 and
      op.image_width > 0 and op.image_height > 0
   ratio = op.image_width / op.image_height
   width, height = nil, nil
   if ratio > op.width / op.height
      width = op.width
      height = width / ratio
   else
      height = op.height
      width = height * ratio
   {
      x: op.x + (op.width - width) / 2
      y: op.y + (op.height - height) / 2
      width: width
      height: height
   }

-- Draw one <image>: the PNG or PDF file prepared in the cache, at the slice's scale
-- and offset. y is the top of the image in SILE's page frame (y down), as
-- drawImage expects it. `initialprint` (option gabc.initialprint) remplace
-- la source dessinée sans toucher au rectangle, tiré des dimensions de
-- l'image de contour (initialimage) ni à l'opération gardée au cache de la
-- pièce : le chemin substitué n'est jamais rangé dans l'op.
draw_image = (op, x0, y0, initialprint) ->
   box = image_box op
   return unless box
   cx = (x, y) -> op.ctm.a * x + op.ctm.c * y + op.ctm.e
   cy = (x, y) -> op.ctm.b * x + op.ctm.d * y + op.ctm.f
   points = {
      { box.x, box.y }
      { box.x + box.width, box.y }
      { box.x, box.y + box.height }
      { box.x + box.width, box.y + box.height }
   }
   left, top = math.huge, math.huge
   right, bottom = -math.huge, -math.huge
   for point in *points
      px, py = cx(point[1], point[2]), cy(point[1], point[2])
      left, right = math.min(left, px), math.max(right, px)
      top, bottom = math.min(top, py), math.max(bottom, py)
   -- Page 1, like the other drawImage calls of the package: only a PDF image
   -- uses it to pick a page, a PNG has just one.
   SILE.outputter\drawImage initialprint or op.image_path,
      x0 + DIRECT_SCALE * left,
      y0 + DIRECT_SCALE * top,
      DIRECT_SCALE * (right - left),
      DIRECT_SCALE * (bottom - top),
      1

-- A CSS length ("18px", "0.22em", "12") in SVG user units.
parse_css_length = (text, em) ->
   return nil if not text
   value = tonumber text\match "^%s*([%-+]?%d*%.?%d+)"
   return nil unless value
   if (text\match "em%s*$") and not (text\match "rem%s*$")
      return value * em
   value

style_fields = (style) ->
   fields = {}
   for name, value in (style or "")\gmatch "([%w%-]+)%s*:%s*([^;]+)"
      fields[name] = value\match "^%s*(.-)%s*$"
   fields

-- UTF-8 characters of a string.
utf8_chars = (text) ->
   chars = {}
   for char in text\gmatch "[%z\1-\127\192-\244][\128-\191]*"
      chars[#chars + 1] = char
   chars

-- First name of a CSS font list, unquoted: "'EB Garamond', serif" gives
-- "EB Garamond".
font_family = (value) ->
   return nil if not value
   name = value\match "^%s*([^,]+)"
   return nil unless name
   name = name\gsub("^%s*['\"]", "")\gsub("['\"]%s*$", "")\match "^%s*(.-)%s*$"
   if name == "" then nil else name

-- CSS font-weight as SILE's number: "bold" is 700, "normal" 400.
font_weight = (value) ->
   return nil if not value
   value = value\match "^%s*(.-)%s*$"
   return 700 if value == "bold"
   return 400 if value == "normal"
   tonumber value

-- Texts of the spans of one <text>, whitespace processed over the whole
-- element as SVG says: newlines and tabs become spaces, runs collapse, the
-- edges of the <text> are trimmed, and a space between two pieces is kept
-- once when visible text sits on both sides. librsvg instead trims every
-- <tspan> separately, which glues "son." and "ii." together; xml:space=
-- "preserve" keeps its own text as is.
span_texts = (spans) ->
   texts = {}
   pending = false -- whitespace seen since the last visible piece
   seen = false -- visible text already emitted
   last_space = false -- the last emitted character is a space
   for span in *spans
      pieces = {}
      emit = (piece) ->
         pieces[#pieces + 1] = piece
         last_space = piece\match(" $") != nil
      text = span.text\gsub "[\t\n\r]", " "
      if span.xml_space == "preserve"
         if pending and seen and not last_space and not text\match "^ "
            emit " "
         pending = false
         if text != ""
            emit text
            seen = true
      else
         pos = 1
         while true
            first, last = text\find "%S+", pos
            break unless first
            if (pending or first > pos) and seen and not last_space
               emit " "
            pending = false
            emit text\sub first, last
            seen = true
            pos = last + 1
         pending = true if text\sub(pos)\match "%s"
      texts[#texts + 1] = table.concat pieces
   texts

-- Collect the characters of a <text> element with their effective style,
-- in order, and the layout events (an absolute x or a baseline shift) that
-- break a shaping run. The style of a span is its own, then the <text>'s
-- style, then the <text>'s attributes (as in CSS: style beats attribute).
text_atoms = (op) ->
   atoms = {}
   text_fields = style_fields op.style
   base_size = parse_css_length(text_fields["font-size"], op.size) or op.size
   base_family = font_family(text_fields["font-family"]) or font_family(op.family)
   base_style = text_fields["font-style"] or "normal"
   base_weight = font_weight(text_fields["font-weight"]) or 400
   base_variant = text_fields["font-variant"]
   texts = span_texts op.spans
   for index, span in ipairs op.spans
      fields = style_fields span.style
      size = parse_css_length(fields["font-size"], base_size) or base_size
      style = fields["font-style"] or base_style
      weight = font_weight(fields["font-weight"]) or base_weight
      variant = fields["font-variant"] or base_variant
      family = font_family(fields["font-family"]) or base_family
      color = parse_color fields.fill or text_fields.fill
      text = texts[index]
      dy = parse_css_length span.dy, size
      atoms[#atoms + 1] = { kind: "dy", value: dy } if dy
      atoms[#atoms + 1] = { kind: "x", value: span.x } if span.x
      for char in *utf8_chars text
         atoms[#atoms + 1] = {
            kind: "char", char: char, family: family, size: size
            style: style, weight: weight, variant: variant, color: color
         }
   atoms

font_options = (family, size_px, style, weight, variant) ->
   options = SILE.font.loadDefaults { size: size_px * DIRECT_SCALE }
   if family and family != ""
      options.family = family
      options.filename = nil
   options.style = style or "normal"
   options.weight = weight or 400
   -- HarfBuzz has no variant option: small caps are the smcp feature.
   if variant and variant\match "small%-caps"
      features = options.features or ""
      options.features = features == "" and "+smcp" or features .. ",+smcp"
   options

-- Diacritiques combinants (U+0300-U+036F) et leur équivalent espaçant
-- présent dans la police principale. Clé/valeur en UTF-8.
spacing_accent = {
   "\204\129": "´"  -- U+0301
   "\204\128": "`"  -- U+0300
   "\204\136": "¨"  -- U+0308
   "\204\132": "¯"  -- U+0304
   "\204\130": "ˆ"  -- U+0302
   "\204\131": "˜"  -- U+0303
   "\204\134": "˘"  -- U+0306
   "\204\140": "ˇ"  -- U+030C
}

has_combining = (text) ->
   (text\find("\204[\128-\191]") or text\find("\205[\128-\175]")) != nil

-- Copie superficielle d'un élément de mise en forme (ne pas muter un élément
-- partagé par un cache du shaper).
copy_item = (item) ->
   copied = {}
   for k, v in pairs item
      copied[k] = v
   copied

-- Met en forme un texte. Pour une police sans diacritique combinant mais avec
-- l'accent espaçant, remplace le .notdef du combinant par l'accent espaçant de
-- la police demandée, centré sur la lettre de base, sans avance.
shape_token = (text, options) ->
   normal = -> SILE.shaper\shapeToken text, options
   return normal! unless has_combining text
   hb = require "shapers.harfbuzz"
   items = hb.shapeToken SILE.shaper, text, options
   -- Aucun glyphe manquant : rendu habituel (avec repli SILE éventuel).
   missing = false
   for item in *items
      if item.gid == 0
         missing = true
         break
   return normal! unless missing
   -- Remplace chaque combinant manquant dont l'équivalent espaçant existe.
   result = {}
   for i = 1, #items
      item = items[i]
      -- HarfBuzz donne au .notdef le texte de toute la grappe (« œ́ »).
      mark = item.gid == 0 and item.text and item.text\match "[\204\205][\128-\191]$"
      if mark and spacing_accent[mark]
         accent_char = spacing_accent[mark]
         accent_items = hb.shapeToken SILE.shaper, accent_char, options
         accent = accent_items and accent_items[1]
         if not accent or accent.gid == 0
            return normal!
         -- Largeur de la lettre de base qui précède (œ = la lettre entière).
         base_width = 0
         if i > 1
            prev = items[i - 1]
            base_width = prev.width or prev.glyphAdvance or 0
         accent_width = accent.width or accent.glyphAdvance or 0
         replaced = copy_item item
         replaced.gid = accent.gid
         replaced.width = 0
         replaced.glyphAdvance = 0
         -- Centre l'accent sur la base : le stylo est après la base, on
         -- remonte de (base + accent) / 2 pour aligner les centres.
         replaced.x_offset = -((base_width + accent_width) / 2)
         replaced.y_offset = 0
         -- index conservé, fontOptions absent (police principale).
         replaced.fontOptions = nil
         result[#result + 1] = replaced
      elseif item.gid == 0
         -- Glyphe manquant sans équivalent : repli normal.
         return normal!
      else
         result[#result + 1] = item
   result

-- Shape the characters into runs; a run is broken by a font change, an
-- absolute x or a baseline shift. Returns the runs (with their shaped items
-- and the colour of each item) and the layout events. Cached on the operation:
-- the fallback check shapes a slice before drawing it, and drawing must not
-- shape it a second time.
shape_text = (op) ->
   return op.shaped_events if op.shaped_events
   atoms = text_atoms op
   events = {}
   text_run = nil
   colors = {}
   flush = ->
      if text_run
         text_run.options = font_options text_run.family, text_run.size,
            text_run.style, text_run.weight, text_run.variant
         text_run.items = shape_token text_run.text, text_run.options
         text_run.width = 0
         -- Letter spacing: pango adds it to every glyph advance.
         spacing = (op.letter_spacing or 0) * DIRECT_SCALE
         for item in *text_run.items
            -- glyphAdvance stays the font's advance: the drawing compares both.
            item.width += spacing if spacing != 0
            -- Layout positions are in SVG user units; the shaped width is in
            -- points.
            text_run.width += item.width / DIRECT_SCALE
         text_run.colors = colors
         events[#events + 1] = text_run
      text_run, colors = nil, {}
   for atom in *atoms
      if atom.kind != "char"
         flush!
         events[#events + 1] = atom
         continue
      if not text_run or text_run.family != atom.family or text_run.size != atom.size or
            text_run.style != atom.style or text_run.weight != atom.weight or
            text_run.variant != atom.variant
         flush!
         text_run = {
            kind: "run", family: atom.family, size: atom.size
            style: atom.style, weight: atom.weight, variant: atom.variant, text: ""
         }
      text_run.text = text_run.text .. atom.char
      for byte = 1, #atom.char
         colors[#text_run.text - #atom.char + byte] = atom.color
   flush!
   op.shaped_events = events
   events

-- The first visible cluster shaped to glyph 0 (the font has no glyph for it),
-- with the family of its run: the direct renderer would draw .notdef instead.
-- Whitespace is left out: it has no ink and a font may map it to 0.
missing_glyph = (events) ->
   for event in *events
      if event.kind == "run"
         for item in *event.items
            if item.gid == 0 and item.text and item.text\match "%S"
               return item.text, event.family
   nil

-- The colour of the glyph starting at byte offset `index` (0-based cluster).
text_run_color = (text_run, index) ->
   for offset = index + 1, #text_run.text
      color = text_run.colors[offset]
      return color if color
   BLACK

-- An item from SILE's fallback shaper carries an index relative to the
-- reshaped chunk, not to the whole run: recover its real byte offset.
fallback_index = (text, item, cursor) ->
   if item.text and item.text != ""
      pos = string.find text, item.text, cursor, true
      return (pos - 1), (pos + #item.text) if pos
   (item.index or 0), math.max cursor, (item.index or 0) + 1 + #(item.text or "")

-- Draw one shaped run at (pen_x, pen_y), in SVG coordinates. The current
-- horizontal scale (lyric condensation) is already applied by the caller's
-- coordinate system, so positions are divided by it.
draw_text_run = (text_run, pen_x, pen_y, x0, y0, scale) ->
   groups = {}
   cursor = 1
   for item in *text_run.items
      font = item.fontOptions or text_run.options
      index = item.index
      if item.fontOptions
         index, cursor = fallback_index text_run.text, item, cursor
      color = text_run_color text_run, index
      key = table.concat color, ","
      group = groups[#groups]
      unless group and group.font == font and group.key == key
         group = { font: font, key: key, color: color, items: {}, width: 0 }
         groups[#groups + 1] = group
      group.items[#group.items + 1] = {
         gid: item.gid
         glyphAdvance: item.glyphAdvance
         width: item.width
         x_offset: item.x_offset
         y_offset: item.y_offset
      }
      group.width += item.width
   current_font = nil
   for group in *groups
      if group.font != current_font
         SILE.outputter\setFont group.font
         current_font = group.font
      SILE.outputter\setColor SILE.types.color {
         r: group.color[1] / 255
         g: group.color[2] / 255
         b: group.color[3] / 255
      }
      SILE.outputter\setCursor (x0 + DIRECT_SCALE * pen_x) / scale,
         y0 + DIRECT_SCALE * pen_y
      -- One string for a whole group: SILE's outputter pushes and pops a
      -- colour around every string it draws, so fewer strings also means
      -- fewer colour changes. That string advances by the font's own widths:
      -- kerning, letter spacing and offsets need the item path, as in SILE's
      -- shaper (preAddNodes).
      simple = true
      codes = {}
      for item in *group.items
         if (item.x_offset or 0) != 0 or (item.y_offset or 0) != 0 or item.width != item.glyphAdvance
            simple = false
         codes[#codes + 1] = item.gid
      if simple
         SILE.outputter\drawHbox { glyphString: codes }, group.width
      else
         SILE.outputter\drawHbox {
            glyphString: {}
            complex: true
            items: group.items
         }, group.width
      -- Inside the horizontal scale the drawn advance is scaled too.
      pen_x += group.width / DIRECT_SCALE * scale

-- Draw a <text> element: runs positioned in order, the whole element under a
-- horizontal scale when the lyrics are condensed.
draw_text = (op, x0, y0, lyric_scale) ->
   events = shape_text op
   -- Anchor of the whole element (no absolute x event inside it).
   has_x = false
   for event in *events
      has_x = true if event.kind == "x"
   total = 0
   for event in *events
      total += event.width if event.kind == "run"
   shift = 0
   unless has_x
      shift = -total / 2 if op.anchor == "middle"
      shift = -total if op.anchor == "end"
   scale = 1
   scale = lyric_scale if lyric_scale and lyric_scale != 1 and op.class\match "%f[%w]lyric%f[%W]"
   -- The parser only accepts a translation for text, so the element's
   -- origin is its x/y plus the group offsets. The engine emits 2^53-1 as
   -- "no position" for a repeated directive: rsvg clips it far off the page,
   -- and drawing it would overflow libtexpdf's fixed point coordinates.
   pen_x, pen_y = op.x + shift + op.ctm.e, op.y + op.ctm.f
   if scale != 1
      SILE.outputter\pushColor SILE.types.color { r: 0, g: 0, b: 0 }
      SILE.outputter\drawRaw "q " .. fmt(scale) .. " 0 0 1 0 0 cm"
   for event in *events
      if event.kind == "run"
         draw_text_run event, pen_x, pen_y, x0, y0, scale
         pen_x += event.width * scale
      elseif event.kind == "x"
         pen_x = event.value + op.ctm.e
      elseif event.kind == "dy"
         pen_y += event.value
   if scale != 1
      SILE.outputter\setColor SILE.types.color { r: 0, g: 0, b: 0 }
      SILE.outputter\drawRaw "Q"
      SILE.outputter\popColor!
   true

-- Draw one parsed slice at (x0, y0), its top-left corner in points. The
-- drawing is clipped to the slice, like the inserted image of the default
-- renderer (a slice keeps the next system's content outside its viewBox).
draw_direct = (parsed, x0, y0, lyric_scale, initialprint) ->
   width = parsed.width * DIRECT_SCALE
   height = parsed.height * DIRECT_SCALE
   -- The slice's operations are in the file's coordinates; its viewBox
   -- window starts at (minx, miny).
   ox = x0 - DIRECT_SCALE * parsed.minx
   oy = y0 - DIRECT_SCALE * parsed.miny
   -- Isole les setColor de la tranche : Q restaure le PDF, pas la pile de libtexpdf.
   SILE.outputter\pushColor SILE.types.color { r: 0, g: 0, b: 0 }
   SILE.outputter\drawRaw table.concat {
      "q", fmt(x0), fmt(-(y0 + height)), fmt(width), fmt(height), "re W n"
   }, " "
   -- Everything was validated by direct_slice: drawing cannot fail.
   for op in *parsed.ops
      switch op.kind
         when "path"
            draw_path op, ox, oy
         when "line"
            draw_line op, ox, oy
         when "rect"
            draw_rect op, ox, oy
         when "text"
            draw_text op, ox, oy, lyric_scale
         when "image"
            draw_image op, ox, oy, initialprint
         when "use"
            info = parsed.glyphs[op.id]
            continue if info.empty
            -- The glyph colour is the definition's fill: without it the
            -- previous text's colour (a rubric red) would leak in.
            SILE.outputter\setColor SILE.types.color {
               r: info.color[1] / 255
               g: info.color[2] / 255
               b: info.color[3] / 255
            }
            SILE.outputter\setFont info.options
            -- The font stores each glyph with its left edge at 0: draw at
            -- the ink's left edge, offset included.
            SILE.outputter\setCursor ox + DIRECT_SCALE *
               (op.ctm.a * op.x + op.ctm.c * op.y + op.ctm.e + info.x_offset),
               oy + DIRECT_SCALE * (op.ctm.b * op.x + op.ctm.d * op.y + op.ctm.f)
            -- Keep the note out of the text layer: its glyph has no meaning
            -- as a character. drawRaw ends the text object, so the glyph
            -- string is flushed inside the marked content.
            SILE.outputter\drawRaw "/Span <</ActualText ()>> BDC"
            SILE.outputter\drawHbox { glyphString: { info.code } }, 0
            SILE.outputter\drawRaw "EMC"
   SILE.outputter\setColor SILE.types.color { r: 0, g: 0, b: 0 }
   SILE.outputter\drawRaw "Q"
   SILE.outputter\popColor!

-- Taille du cache des pièces préparées : un livre alterne entre les pièces
-- d'une page, les huit dernières suffisent.
SLICE_CACHE_SIZE = 8

-- Petit cache borné, la moins récemment utilisée de ses entrées évincée en
-- premier ; une clé nil n'est jamais mise en cache. get touche l'entrée.
bounded_cache = (capacity) ->
   entries = {}
   order = {}
   touch = (key) ->
      for index = 1, #order
         if order[index] == key
            table.remove order, index
            break
      order[#order + 1] = key
   get = (key) ->
      return nil unless key
      value = entries[key]
      return nil unless value
      touch key
      value
   put = (key, value) ->
      return unless key
      entries[key] = value
      touch key
      while #order > capacity
         entries[table.remove order, 1] = nil
   { :get, :put }

-- Les dernières pièces préparées. Chaque tranche d'une clé porte le même
-- document SVG (seul son viewBox change) : l'analyse XML et l'enregistrement
-- des glyphes se font une fois par clé, ni une fois par tranche ni deux fois
-- par tranche aux deux passes de SILE.
slice_cache = bounded_cache SLICE_CACHE_SIZE

-- Prepare one piece: parse it once, refuse what the direct renderer leaves to
-- the external one, register its glyphs. Returns the document, its glyph
-- information and the fallback reason (nil when drawable).
prepare_slice = (key, svg, directory) ->
   cached = slice_cache.get key
   return cached.document, cached.reason if cached
   document, err = gabc_svg.parse_document svg
   reason = err
   if document
      -- A <use> has its definition: checking the defs covers every reference.
      for id in pairs document.defs
         if gabc_svg.is_nabc id
            reason = "NABC glyphs are left to the external renderer"
      unless reason
         prepared, perr = prepare_music document, directory
         reason = perr unless prepared
      unless reason
         for op in *document.ops
            unless document.defs[op.id] or op.kind != "use"
               reason = "missing glyph definition " .. tostring(op.id)
               break
            colour = op.fill or op.stroke
            if colour and not select(2, parse_color colour)
               reason = "unknown colour " .. tostring(colour)
               break
            if op.kind == "text"
               for span in *op.spans
                  fill = style_fields(span.style).fill
                  if fill and not select(2, parse_color fill)
                     reason = "unknown colour " .. tostring(fill)
                     break
   slice_cache.put key, { :document, :reason }
   document, reason

-- Decode the PNG or PDF of one <image> operation into the slice cache, once:
-- the file is named after the image content, so the same picture always maps
-- to the same file (libtexpdf then embeds it once), and an already written
-- file is never rewritten. PDF is kept as PDF, never converted to a temporary
-- PNG. Records the file and intrinsic size on the operation.
prepare_image = (op, directory) ->
   return true if op.image_path
   payload, extension, read_size = nil, nil, nil
   if op.href\sub(1, #PNG_URI) == PNG_URI
      payload = op.href\sub #PNG_URI + 1
      extension = ".png"
      read_size = gabc_util.png_size
   elseif op.href\sub(1, #PDF_URI) == PDF_URI
      payload = op.href\sub #PDF_URI + 1
      extension = ".pdf"
      read_size = gabc_pdf_image.size
   else
      return nil, "unreadable image: unsupported data URI"
   if prepared_image and prepared_image_key == directory .. extension and
         prepared_image.href == op.href and file_exists prepared_image.path
      op.image_path = prepared_image.path
      op.image_width = prepared_image.width
      op.image_height = prepared_image.height
      return true
   data, err = gabc_util.base64_decode payload
   return nil, "unreadable image: " .. tostring(err) unless data
   size, size_err = read_size data
   return nil, "unreadable image: " .. tostring(size_err) unless size
   path = directory .. "/image-" .. gabc_sha1(data) .. extension
   unless file_exists path
      written, write_err = atomic_write path, data
      unless written
         return nil, "cannot write image '" .. path .. "': " .. tostring(write_err)
   op.image_path = path
   op.image_width = size.width
   op.image_height = size.height
   prepared_image_key = directory .. extension
   prepared_image = { href: op.href, path: path, width: size.width, height: size.height }
   true

-- The operations one slice shows: its window of the piece, or nil and the
-- reason of the fallback. `key` identifies the piece, shared by its slices.
direct_slice = (svg, directory, key) ->
   document, reason = prepare_slice key, svg, directory
   return nil, reason unless document and not reason
   window = gabc_svg.viewbox svg
   unless window.width > 0 and window.height > 0
      return nil, "slice without width or height"
   ops = gabc_svg.select document, window.minx, window.miny, window.width, window.height
   for op in *ops
      if op.kind == "image"
         prepared, err = prepare_image op, directory
         return nil, err unless prepared
   -- A missing glyph (gid 0) would be drawn as .notdef without a word: let
   -- the external renderer, which does font fallback, take the slice. The runs
   -- are shaped here and cached on the operation, so drawing them later costs
   -- nothing extra.
   for op in *ops
      if op.kind == "text"
         char, family = missing_glyph shape_text op
         if char
            return nil, "missing glyph \"" .. char .. "\" in font \"" ..
               tostring(family) .. "\""
   {
      minx: window.minx
      miny: window.miny
      width: window.width
      height: window.height
      glyphs: document.glyphs
      ops: ops
   }

-- The opening <svg ...> tag alone: a cached piece already holds the whole
-- document, so only the viewBox of the slice is still needed. Reads more
-- until the tag is complete (or the file ends).
read_svg_header = (handle) ->
   data = ""
   while true
      chunk = handle\read 4096
      break unless chunk
      data = data .. chunk
      return data if data\find "<svg[^>]*>"
   data

-- `left` is the slice's left overflow (a drop cap drawn in the margin): the
-- slice is that much wider than the space it occupies, so its drawing starts
-- at cursor minus left while the box keeps the width.
insert_direct_system = (path, width, lyric_scale, left, initialprint) ->
   left = left or 0
   handle = io.open path, "rb"
   return false unless handle
   -- Every slice -N.svg of one piece shares this key.
   key = path\gsub "%-%d+%.svg$", ""
   -- Every slice of a cached piece holds the same document: reading the
   -- whole file again would only repeat what the cache already parsed.
   svg = if slice_cache.get key
      read_svg_header handle
   else
      handle\read "*a"
   handle\close!
   return false unless svg
   directory = (path\match "^(.*)/[^/]*$") or "."
   parsed, err = direct_slice svg, directory, key
   unless parsed
      if err
         SU.warn "gabc: renderer=direct: " .. tostring(err) ..
            "; falling back to the external renderer"
      return false
   height = parsed.height * DIRECT_SCALE
   SILE.typesetter\pushHbox {
      width: SILE.types.length width
      height: SILE.types.length height
      depth: SILE.types.length 0
      outputYourself: (node, typesetter, _) ->
         cursor_x = typesetter.frame.state.cursorX\tonumber!
         cursor_y = typesetter.frame.state.cursorY\tonumber!
         draw_direct parsed, cursor_x - left, cursor_y - height, lyric_scale,
            initialprint
         typesetter.frame\advanceWritingDirection node.width
   }
   true

-- The entry point of init.moon: true when the slice was drawn, false when
-- the external renderer must take it.
M.insert_system = insert_direct_system

-- Le cache borné, exposé pour sa spec.
M.SLICE_CACHE_SIZE = SLICE_CACHE_SIZE
M.bounded_cache = bounded_cache

-- Le décodage et le dessin d'une image, exposés pour leur spec.
M.prepare_image = prepare_image
M.image_box = image_box
M.draw_image = draw_image

-- Exposés pour les specs du dessin de texte.
M.draw_text_run = draw_text_run
M.shape_token = shape_token

M
