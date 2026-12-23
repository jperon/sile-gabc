-- Music font for the direct renderer.
--
-- The direct renderer draws the notes of the engine's SVG as glyphs of a
-- TrueType font generated at run time from the <defs> of the engraved slices
-- (each glyph is one <g id=... class="glyph"> with its paths). A glyph is then
-- written once in the PDF font program and each note is a short text draw
-- instead of a repeated path. The fonts are batched: a slice registers all of
-- its definitions at once, and a definition never seen before opens a new
-- font file, so a font already loaded by SILE is never rewritten.
--
-- Plain Lua, no SILE dependency: the TTF writer and the outline conversion
-- are unit-tested under bare LuaJIT.

sha1 = require "gabc_sha1"
gabc_svg = require "gabc_svg"

M = {}

-- Font geometry. One font unit maps to 1/UNITS_PER_PX SVG user unit, so a
-- glyph outline keeps the SVG geometry whatever the definition's own scale.
-- Drawing uses SIZE_PT: SVG px * 0.75 pt per px = 1 font unit * SIZE_PT / UPEM.
-- UNITS_PER_PX bounds the integer-coordinate rounding (< 0.5 unit = 0.011 px
-- = 0.008 pt) while keeping the biggest glyphs inside TrueType's int16 range.
M.UPEM = 1000
M.UNITS_PER_PX = 45
M.SIZE_PT = 0.75 * M.UPEM / M.UNITS_PER_PX

-- ---------------------------------------------------------------------------
-- Small binary writers
-- ---------------------------------------------------------------------------

u8 = (value) -> string.char value % 256
u16 = (value) ->
   value = value % 65536
   string.char math.floor(value / 256), value % 256
i16 = (value) ->
   value = value + 65536 if value < 0
   u16 value
u32 = (value) ->
   value = value % 4294967296
   string.char math.floor(value / 16777216) % 256, math.floor(value / 65536) % 256,
      math.floor(value / 256) % 256, value % 256

pad4 = (data) -> data .. string.rep "\0", (4 - #data % 4) % 4

checksum = (data) ->
   padded = pad4 data
   sum = 0
   for index = 1, #padded, 4
      a, b, c, d = padded\byte index, index + 3
      sum = (sum + a * 16777216 + b * 65536 + c * 256 + d) % 4294967296
   sum

-- ---------------------------------------------------------------------------
-- Geometry
-- ---------------------------------------------------------------------------

M.distance = (p, q) ->
   dx, dy = p[1] - q[1], p[2] - q[2]
   math.sqrt dx * dx + dy * dy

-- Split a cubic at t = 0.5 (de Casteljau), returning the two halves.
split_cubic = (p0, p1, p2, p3) ->
   mid = (a, b) -> { (a[1] + b[1]) / 2, (a[2] + b[2]) / 2 }
   p01, p12, p23 = mid(p0, p1), mid(p1, p2), mid(p2, p3)
   p012, p123 = mid(p01, p12), mid(p12, p23)
   centre = mid p012, p123
   {
      { p0, p01, p012, centre }
      { centre, p123, p23, p3 }
   }

-- Quadratics approximating a cubic, by recursive subdivision: the quadratic
-- with the cubic's endpoints and a midpoint-exact control, refined until it
-- stays within `epsilon` of the cubic between the sampled parameters.
cubic_error = (p0, p1, p2, p3, control) ->
   worst = 0
   for step = 1, 3
      t = step / 4
      u = 1 - t
      exact = {
         u * u * u * p0[1] + 3 * u * u * t * p1[1] + 3 * u * t * t * p2[1] + t * t * t * p3[1]
         u * u * u * p0[2] + 3 * u * u * t * p1[2] + 3 * u * t * t * p2[2] + t * t * t * p3[2]
      }
      approximate = {
         u * u * p0[1] + 2 * u * t * control[1] + t * t * p3[1]
         u * u * p0[2] + 2 * u * t * control[2] + t * t * p3[2]
      }
      worst = math.max worst, M.distance(exact, approximate)
   worst

M.cubic_to_quadratics = (p0, p1, p2, p3, epsilon, out, depth) ->
   out = out or {}
   depth = depth or 0
   control = {
      (3 * (p1[1] + p2[1]) - p0[1] - p3[1]) / 4
      (3 * (p1[2] + p2[2]) - p0[2] - p3[2]) / 4
   }
   if cubic_error(p0, p1, p2, p3, control) <= epsilon or depth >= 12
      out[#out + 1] = { control, p3 }
   else
      for _, half in ipairs split_cubic p0, p1, p2, p3
         M.cubic_to_quadratics half[1], half[2], half[3], half[4], epsilon, out, depth + 1
   out

-- Insert implied on-curve midpoints between consecutive off-curve points and
-- rotate the contour to start on-curve.
M.normalize_contour = (points) ->
   explicit = {}
   count = #points
   for index = 1, count
      point = points[index]
      explicit[#explicit + 1] = point
      following = points[index % count + 1]
      if not point[3] and not following[3]
         explicit[#explicit + 1] = {
            (point[1] + following[1]) / 2
            (point[2] + following[2]) / 2
            true
         }
   first_on = nil
   for index, point in ipairs explicit
      if point[3]
         first_on = index
         break
   return nil unless first_on
   rotated = {}
   for offset = 0, #explicit - 1
      rotated[#rotated + 1] = explicit[(first_on - 1 + offset) % #explicit + 1]
   rotated

-- One SVG subpath (absolute M/L/C/Q/Z segments) to TrueType contours, with
-- the affine `matrix` applied, y flipped, scaled by `scale` and rounded.
M.subpath_contours = (subpath, scale, epsilon, matrix) ->
   contours = {}
   points = {}
   current = { 0, 0 }
   matrix = matrix or { a: 1, b: 0, c: 0, d: 1, e: 0, f: 0 }
   flush = ->
      if #points >= 3
         normalized = M.normalize_contour points
         contours[#contours + 1] = normalized if normalized
      points = {}
   to_font = (x, y) ->
      tx = matrix.a * x + matrix.c * y + matrix.e
      ty = matrix.b * x + matrix.d * y + matrix.f
      { math.floor(tx * scale + 0.5), math.floor(-ty * scale + 0.5) }
   for segment in *subpath
      switch segment.cmd
         when "M"
            flush!
            current = { segment.x, segment.y }
            points[1] = to_font segment.x, segment.y
            points[1][3] = true
         when "L"
            current = { segment.x, segment.y }
            points[#points + 1] = to_font segment.x, segment.y
            points[#points][3] = true
         when "Q"
            points[#points + 1] = to_font segment.x1, segment.y1
            points[#points + 1] = to_font segment.x, segment.y
            points[#points][3] = true
            current = { segment.x, segment.y }
         when "C"
            for quadratic in *M.cubic_to_quadratics current,
                  { segment.x1, segment.y1 }, { segment.x2, segment.y2 },
                  { segment.x, segment.y }, epsilon
               control, endpoint = quadratic[1], quadratic[2]
               points[#points + 1] = to_font control[1], control[2]
               points[#points + 1] = to_font endpoint[1], endpoint[2]
               points[#points][3] = true
            current = { segment.x, segment.y }
         when "Z"
            flush!
   flush!
   contours

-- Reverse a contour's direction (holes of a glyph).
M.reverse_contour = (points) ->
   reversed = {}
   for index = #points, 1, -1
      reversed[#reversed + 1] = points[index]
   M.normalize_contour reversed

M.is_white = (fill) ->
   fill = (fill or "")\lower!
   fill == "#fff" or fill == "#ffffff" or fill == "white" or fill == "rgb(255,255,255)"

-- Glyph definition (the paths of one SVG <g class="glyph">) to font contours.
-- `matrix` is the definition's own transform; white paths are holes, so their
-- direction is reversed (TrueType fills with the non-zero rule). Returns the
-- contours, or nil and a parse error.
M.glyph_contours = (paths, matrix, options) ->
   options = options or {}
   scale = options.scale or M.UNITS_PER_PX
   epsilon = options.epsilon or 0.05
   contours = {}
   for path in *paths
      subpaths, err = gabc_svg.parse_path path.d or ""
      return nil, err unless subpaths
      for subpath in *subpaths
         for _, contour in ipairs M.subpath_contours subpath, scale, epsilon, matrix
            if M.is_white path.fill
               contour = M.reverse_contour contour
            contours[#contours + 1] = contour if contour
   contours

-- ---------------------------------------------------------------------------
-- TrueType writer
-- ---------------------------------------------------------------------------

encode_glyph = (contours) ->
   return "" if #contours == 0
   points = {}
   ends = {}
   xmin, ymin, xmax, ymax = math.huge, math.huge, -math.huge, -math.huge
   for _, contour in ipairs contours
      for _, point in ipairs contour
         points[#points + 1] = point
         xmin = point[1] if point[1] < xmin
         xmax = point[1] if point[1] > xmax
         ymin = point[2] if point[2] < ymin
         ymax = point[2] if point[2] > ymax
      ends[#ends + 1] = #points - 1
   body = { i16(#contours), i16(xmin), i16(ymin), i16(xmax), i16(ymax) }
   for _, ending in ipairs ends
      body[#body + 1] = u16 ending
   body[#body + 1] = u16 0
   flags, xs, ys = {}, {}, {}
   previous_x, previous_y = 0, 0
   for _, point in ipairs points
      x, y, on = point[1], point[2], point[3]
      dx, dy = x - previous_x, y - previous_y
      previous_x, previous_y = x, y
      flag = on and 1 or 0
      if dx == 0
         flag += 0x10
      elseif dx >= -255 and dx <= 255
         flag += 0x02
         flag += 0x10 if dx > 0
         xs[#xs + 1] = u8 math.abs dx
      else
         xs[#xs + 1] = i16 dx
      if dy == 0
         flag += 0x20
      elseif dy >= -255 and dy <= 255
         flag += 0x04
         flag += 0x20 if dy > 0
         ys[#ys + 1] = u8 math.abs dy
      else
         ys[#ys + 1] = i16 dy
      flags[#flags + 1] = flag
   encoded_flags = {}
   index = 1
   while index <= #flags
      value = flags[index]
      last = index
      while last < #flags and flags[last + 1] == value and last - index < 255
         last += 1
      if last > index
         encoded_flags[#encoded_flags + 1] = u8 value + 0x08
         encoded_flags[#encoded_flags + 1] = u8 last - index
      else
         encoded_flags[#encoded_flags + 1] = u8 value
      index = last + 1
   body[#body + 1] = table.concat encoded_flags
   body[#body + 1] = table.concat xs
   body[#body + 1] = table.concat ys
   pad4 table.concat body

name_table = (family) ->
   names = {
      { 1, family }, { 2, "Regular" }, { 3, family .. ";1.0" }
      { 4, family }, { 6, family\gsub "%s+", "" }
   }
   strings, records, offset = {}, {}, 0
   for entry in *names
      utf16 = {}
      for byte in entry[2]\gmatch "." do
         utf16[#utf16 + 1] = u16 byte\byte!
      encoded = table.concat utf16
      records[#records + 1] = u16(3) .. u16(1) .. u16(0x409) .. u16(entry[1]) ..
         u16(#encoded) .. u16(offset)
      strings[#strings + 1] = encoded
      offset += #encoded
   u16(0) .. u16(#records) .. u16(6 + 12 * #records) ..
      table.concat(records) .. table.concat(strings)

cmap_table = (codepoints) ->
   segments = {}
   for index, code in ipairs codepoints
      segments[#segments + 1] = { code, index }
   count = #segments + 1
   end_codes, start_codes, deltas, range_offsets = {}, {}, {}, {}
   for segment in *segments
      end_codes[#end_codes + 1] = u16 segment[1]
      start_codes[#start_codes + 1] = u16 segment[1]
      deltas[#deltas + 1] = u16 (segment[2] - segment[1]) % 65536
      range_offsets[#range_offsets + 1] = u16 0
   end_codes[#end_codes + 1] = u16 0xFFFF
   start_codes[#start_codes + 1] = u16 0xFFFF
   deltas[#deltas + 1] = u16 1
   range_offsets[#range_offsets + 1] = u16 0
   power, selector = 1, 0
   while power * 2 <= count
      power *= 2
      selector += 1
   search_range = 2 * power
   range_shift = 2 * count - search_range
   subtable = u16(4) .. u16(0) .. u16(0) .. u16(2 * count) .. u16(search_range) ..
      u16(selector) .. u16(range_shift) ..
      table.concat(end_codes) .. u16(0) .. table.concat(start_codes) ..
      table.concat(deltas) .. table.concat(range_offsets)
   subtable = u16(4) .. u16(#subtable) .. subtable\sub(5)
   u16(0) .. u16(1) .. u16(3) .. u16(1) .. u32(12) .. subtable

-- Encoded glyf and hmtx entries of every glyph, and the font-wide metrics
-- they imply: maximum points and contours per glyph, and the outline bounds.
glyph_tables = (glyphs) ->
   glyf = { encode_glyph {} }
   hmtx = { u16(0) .. i16(0) }
   max_points, max_contours = 0, 0
   xmin, ymin, xmax, ymax = 0, 0, 0, 0
   for _, contours in ipairs glyphs
      glyf[#glyf + 1] = encode_glyph contours
      count, point_count = #contours, 0
      gxmin, gymin, gxmax, gymax = math.huge, math.huge, -math.huge, -math.huge
      for _, contour in ipairs contours
         point_count += #contour
         for _, point in ipairs contour
            gxmin = point[1] if point[1] < gxmin
            gxmax = point[1] if point[1] > gxmax
            gymin = point[2] if point[2] < gymin
            gymax = point[2] if point[2] > gymax
      max_points = point_count if point_count > max_points
      max_contours = count if count > max_contours
      if count > 0
         xmin = gxmin if gxmin < xmin
         ymin = gymin if gymin < ymin
         xmax = gxmax if gxmax > xmax
         ymax = gymax if gymax > ymax
      -- Left side bearing 0: libtexpdf re-origins each glyph at -lsb, and
      -- the outline already carries its own position around the origin.
      hmtx[#hmtx + 1] = u16(0) .. i16(0)
   {
      glyf: glyf
      hmtx: hmtx
      max_points: max_points
      max_contours: max_contours
      bounds: { xmin: xmin, ymin: ymin, xmax: xmax, ymax: ymax }
   }

-- Long glyph offsets into glyf ("loca" table).
loca_table = (glyf) ->
   loca, offset = {}, 0
   for _, glyph in ipairs glyf
      loca[#loca + 1] = u32 offset
      offset += #glyph
   loca[#loca + 1] = u32 offset
   table.concat loca

head_table = (upem, bounds) ->
   table.concat {
      u32(0x00010000), u32(0x00010000), u32(0), u32(0x5F0F3CF5)
      u16(0x000B), u16(upem)
      u32(0), u32(0), u32(0), u32(0)
      i16(bounds.xmin), i16(bounds.ymin), i16(bounds.xmax), i16(bounds.ymax)
      u16(0), u16(8), i16(2), i16(1), i16(0)
   }

hhea_table = (ascent, descent, xmax, num_glyphs) ->
   table.concat {
      u32(0x00010000), i16(ascent), i16(-descent), i16(0)
      u16(0), i16(0), i16(0), i16(xmax)
      i16(1), i16(0), i16(0), i16(0), i16(0), i16(0), i16(0), i16(0)
      i16(0), u16(num_glyphs)
   }

maxp_table = (num_glyphs, max_points, max_contours) ->
   table.concat {
      u32(0x00010000), u16(num_glyphs), u16(max_points), u16(max_contours)
      u16(0), u16(0), u16(2), u16(0), u16(0), u16(0), u16(0), u16(0), u16(0),
      u16(0), u16(0)
   }

post_table = ->
   u32(0x00030000) .. u32(0) .. i16(-100) .. i16(50) .. u32(0) ..
      u32(0) .. u32(0) .. u32(0) .. u32(0)

os2_table = (ascent, descent, glyph_count) ->
   table.concat {
      u16(1), i16(0), u16(400), u16(5), u16(0)
      i16(650), i16(700), i16(0), i16(140), i16(650), i16(0), i16(480), i16(0)
      i16(0), i16(0)
      i16(0), string.rep("\0", 10)
      u32(0), u32(0), u32(0), u32(0)
      "GABC", u16(0x40)
      u16(0xE000), u16(0xE000 + glyph_count)
      i16(ascent), i16(-descent), i16(0), u16(ascent), u16(descent)
      u32(0), u32(0)
   }

-- The sfnt table directory: sorted table records, padded data and the offset
-- of head (its checkSumAdjustment is patched once the whole font is known).
font_directory = (tables) ->
   table.sort tables, (a, b) -> a[1] < b[1]
   count = #tables
   power, selector = 1, 0
   while power * 2 <= count
      power *= 2
      selector += 1
   search_range = 16 * power
   range_shift = 16 * count - search_range
   directory = {
      u32(0x00010000), u16(count), u16(search_range), u16(selector), u16(range_shift)
   }
   offset = 12 + 16 * count
   records, data = {}, {}
   head_offset = nil
   for _, entry in ipairs tables
      tag, content = entry[1], entry[2]
      padded = pad4 content
      records[#records + 1] = tag .. u32(checksum content) .. u32(offset) .. u32(#content)
      data[#data + 1] = padded
      head_offset = offset if tag == "head"
      offset += #padded
   {
      header: table.concat directory
      records: table.concat records
      data: table.concat data
      head_offset: head_offset
   }

-- Build a TrueType font whose glyph i + 1 is glyphs[i] (a list of contours),
-- codepoints[i] mapping to it. Glyph 0 is .notdef.
M.build_ttf = (glyphs, codepoints, options) ->
   options = options or {}
   upem = options.unitsPerEm or M.UPEM
   family = options.family or "Gabc Music"
   ascent, descent = options.ascent or 800, options.descent or 200
   num_glyphs = #glyphs + 1
   glyphs_data = glyph_tables glyphs
   tables = {
      { "cmap", cmap_table codepoints }
      { "glyf", table.concat glyphs_data.glyf }
      { "head", head_table upem, glyphs_data.bounds }
      { "hhea", hhea_table ascent, descent, glyphs_data.bounds.xmax, num_glyphs }
      { "hmtx", table.concat glyphs_data.hmtx }
      { "loca", loca_table glyphs_data.glyf }
      { "maxp", maxp_table num_glyphs, glyphs_data.max_points, glyphs_data.max_contours }
      { "name", name_table family }
      { "OS/2", os2_table ascent, descent, #glyphs }
      { "post", post_table! }
   }
   directory = font_directory tables
   font = directory.header .. directory.records .. directory.data
   adjustment = (0xB1B0AFBA - checksum font) % 4294967296
   -- checkSumAdjustment is the field after version and fontRevision.
   font\sub(1, directory.head_offset + 8) .. u32(adjustment) ..
      font\sub(directory.head_offset + 13)

-- Left edge of a glyph's contours, in font units (nil for an empty glyph).
contours_xmin = (contours) ->
   xmin = nil
   for _, contour in ipairs contours
      for _, point in ipairs contour
         xmin = point[1] if not xmin or point[1] < xmin
   xmin

-- Translate a glyph horizontally so its left edge sits on the origin: PDF
-- renderers draw TrueType glyphs with the ink at the pen whatever the glyf
-- bearing, so the draw position must be the ink's left edge (see Store).
translate_contours = (contours, dx) ->
   return contours if dx == 0
   translated = {}
   for _, contour in ipairs contours
      shifted = {}
      for _, point in ipairs contour
         shifted[#shifted + 1] = { point[1] + dx, point[2], point[3] }
      translated[#translated + 1] = shifted
   translated

-- ---------------------------------------------------------------------------
-- Font batches
-- ---------------------------------------------------------------------------

-- A store keys glyph definitions by their content and hands each one a
-- (font file, glyph code, x offset). Definitions registered together share a
-- font; the file is written when the batch closes, before any drawing uses
-- it. Glyph outlines are stored with their left edge at 0 and the offset is
-- returned with the code, in SVG user units: the caller draws at
-- position + offset.
-- `write` is the file writer (path, data), `exists` checks a path.
M.Store = {}
M.Store.__index = M.Store

M.Store.new = (options) ->
   setmetatable {
      directory: options.directory
      write: options.write
      exists: options.exists
      family: options.family or "Gabc Music"
      fonts: {}       -- { path, count }
      assigned: {}    -- glyph key -> { path, code, x_offset }
      batch: nil      -- glyphs of the batch being filled
   }, M.Store

-- Register a glyph definition under `key`. New definitions join the open
-- batch; close_batch writes it. Returns the font path, code and x offset of
-- an already assigned key, else nil.
M.Store.register = (self, key, contours) ->
   return if @assigned[key]
   @batch = {} unless @batch
   @batch[#@batch + 1] = { key: key, contours: contours }

-- Write the open batch as one font file and assign its glyph codes.
M.Store.close_batch = (self) ->
   return unless @batch and #@batch > 0
   glyphs, codepoints, entries = {}, {}, {}
   for entry in *@batch
      xmin = contours_xmin entry.contours
      offset = xmin and xmin / M.UNITS_PER_PX or 0
      glyphs[#glyphs + 1] = translate_contours entry.contours, -(xmin or 0)
      codepoints[#codepoints + 1] = 0xE000 + #glyphs - 1
      entries[#entries + 1] = { key: entry.key, x_offset: offset }
   data = M.build_ttf glyphs, codepoints, { family: @family }
   digest = sha1 data
   path = @directory .. "/music-" .. digest .. ".ttf"
   self.write path, data unless self.exists path
   for index, entry in ipairs entries
      @assigned[entry.key] = {
         path: path
         code: index
         x_offset: entry.x_offset
      }
   @fonts[#@fonts + 1] = { path: path, count: #glyphs }
   @batch = nil

-- Font path, glyph code and x offset of a registered key.
M.Store.lookup = (self, key) ->
   known = @assigned[key]
   return nil unless known
   known.path, known.code, known.x_offset

M
