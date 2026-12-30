-- Pure helpers of the SILE integration: GABC header parsing, option
-- normalization, PNG mask decoding and SVG slicing. No SILE dependency, so
-- they are unit-tested under bare LuaJIT with busted (spec/gabc_util_spec).
--
-- Extracted from init.moon without changing the code of the functions. The
-- helpers that need SILE (option, number_option, scale_option,
-- offset_option, dimension_value, dimension_options) live in
-- gabc_options.moon; force_initial takes its error reporter as an argument.

M = {}

-- ---------------------------------------------------------------------------
-- Header and options
-- ---------------------------------------------------------------------------

split_header = (source) ->
   header, body = source, source
   position = 1
   while position <= #source
      newline = source\find "\n", position, true
      stop = newline or (#source + 1)
      line = source\sub position, stop - 1
      if line\match "^[ \t]*%%+[ \t\r]*$"
         header = source\sub 1, position - 1
         body = source\sub stop
         break
      if not newline
         break
      position = newline + 1
   header, body

-- The engine names its drop cap options initial-style / initial-image in the
-- GABC header and dropCapLines / dropCapImage / dropCapImageHeight /
-- dropCapMargin in render options. The package keeps its flat names
-- (initial, initialimage, ...) and accepts the dashed engine names as
-- aliases.
OPTION_ALIASES = {
   ["initial-style"]: "initial"
   ["initial-image"]: "initialimage"
   ["initial-print"]: "initialprint"
   ["initial-margin"]: "initialmargin"
   ["initial-height"]: "initialheight"
   ["initial-threshold"]: "initialthreshold"
   ["initial-opening"]: "initialopening"
   ["initial-scale"]: "initialscale"
   ["initial-x-offset"]: "initialxoffset"
   ["initial-y-offset"]: "initialyoffset"
}

normalize_options = (options) ->
   normalized = options
   for alias, name in pairs OPTION_ALIASES
      if options[alias] != nil
         if normalized == options
            normalized = {}
            for key, value in pairs options
               if OPTION_ALIASES[key] == nil
                  normalized[key] = value
         if normalized[name] == nil
            normalized[name] = options[alias]
   normalized

-- Force the drop cap style: 0 = none, N = N lines. The engine reads the
-- first `initial-style` header field (gabc_engine.moon, initial_style), so
-- prepending one wins over the file's own value. `fail` is the error
-- reporter (SU.error in init.moon), injected so this stays SILE-free.
force_initial = (source, initial, fail) ->
   if not initial or initial == "" or initial == "auto"
      return source
   number = nil
   if initial == "none" or initial == "false" or initial == "0" or initial == 0
      number = 0
   else
      number = tonumber initial
   if not number or number < 0
      fail "gabc: invalid initial value '" .. tostring(initial) .. "' (auto, none or N lines)"
   number = math.floor number
   header, body = split_header source
   if header != source
      return "initial-style: " .. number .. ";\n" .. header .. "%%\n" .. body
   "initial-style: " .. number .. ";\n%%\n" .. source

-- Stable cache-key fragment for a dimensions table.
dimensions_key = (values) ->
   if not values
      return ""
   names = {}
   for name in pairs values
      names[#names + 1] = name
   table.sort names
   parts = {}
   for _, name in ipairs names
      parts[#parts + 1] = name .. "=" .. tostring(values[name])
   table.concat parts, ","

shell_quote = (text) ->
   "'" .. tostring(text)\gsub("'", "'\\''") .. "'"

-- ---------------------------------------------------------------------------
-- Atomic file writes
-- ---------------------------------------------------------------------------
-- The cache directory (gabc.cache, tmp-gabc by default) is shared by every
-- profile engraved at the same time, and the per-profile lock does not cover
-- it: a cache entry or its manifest must never be visible half-written. The
-- bytes go to a unique temporary file in the same directory, then os.rename
-- puts it in place. rename is atomic on POSIX and within one filesystem, so a
-- concurrent reader sees either the previous file or the complete new one.

atomic_sequence = 0

-- The pid keeps two processes writing the same path apart; /proc/self/stat
-- starts with it, which needs no extra module.
process_id = ->
   handle = io.open "/proc/self/stat", "r"
   if handle
      line = handle\read "*l"
      handle\close!
      value = line and tonumber line\match "^%d+"
      return value if value
   nil

-- Unique temporary name next to `path` (same directory, so rename stays on
-- one filesystem). Exposed for writers that need the name before the bytes
-- (rsvg-convert, Ghostscript).
temporary_path = (path) ->
   atomic_sequence += 1
   path .. ".tmp-" .. tostring(process_id! or 0) .. "-" .. tostring atomic_sequence

-- Write `data` to `path` atomically. Returns true, or nil plus an error
-- message; the temporary file is removed in every failure case.
atomic_write = (path, data) ->
   temporary = temporary_path path
   handle, open_err = io.open temporary, "wb"
   unless handle
      return nil, open_err or ("cannot write " .. temporary)
   written, write_err = handle\write data
   handle\close!
   unless written
      os.remove temporary
      return nil, write_err or ("cannot write " .. temporary)
   unless os.rename temporary, path
      os.remove temporary
      return nil, "cannot rename " .. temporary .. " to " .. path
   true

-- Existence checks and directory creation shared by the package and the
-- async pool (pure: lfs and io only).
file_exists = (path) ->
   handle = io.open path, "rb"
   if handle
      handle\close!
      return true
   false

-- Creates `path` when missing; true, or false and the lfs error.
ensure_directory = (path) ->
   lfs = require "lfs"
   attributes = lfs.attributes path
   return true if attributes and attributes.mode == "directory"
   ok, err = lfs.mkdir path
   return true if ok
   attributes = lfs.attributes path
   if attributes and attributes.mode == "directory"
      return true
   false, err

-- ---------------------------------------------------------------------------
-- Drop cap images
-- ---------------------------------------------------------------------------
-- gabc_env.load_image(source) -> { width, height, rows, href }: rows is the
-- binary ink mask (gabc_dropcap.mask_from_coverage) and href the SVG data
-- URI. PNG is decoded here without a heavy dependency: zlib ships with SILE,
-- the chunk and scanline handling is plain Lua.

PNG_SIGNATURE = "\137PNG\r\n\26\n"

u32 = (data, position) ->
   a, b, c, d = data\byte position, position + 3
   if not d
      return nil
   a * 16777216 + b * 65536 + c * 256 + d

png_chunks = (data) ->
   if data\sub(1, #PNG_SIGNATURE) != PNG_SIGNATURE
      return nil, "not a PNG"
   position = #PNG_SIGNATURE + 1
   chunks = {}
   while position + 11 <= #data
      length = u32 data, position
      if not length
         break
      kind = data\sub position + 4, position + 7
      payload = data\sub position + 8, position + 7 + length
      chunks[kind] = chunks[kind] or {}
      chunks[kind][#chunks[kind] + 1] = payload
      position = position + 12 + length
      if kind == "IEND"
         break
   chunks

paeth = (a, b, c) ->
   p = a + b - c
   pa, pb, pc = math.abs(p - a), math.abs(p - b), math.abs(p - c)
   if pa <= pb and pa <= pc
      return a
   elseif pb <= pc
      return b
   c

-- Undo the filter of one scanline of `raw` starting at `position` (on its
-- filter byte) into `row`, against the already unfiltered `previous` line.
-- Returns the position after the line, or nil and an error message. Bytes
-- are read in blocks of at most 256, with one loop per filter type.
unfilter_line = (raw, position, stride, bpp, previous, row) ->
   filter = raw\byte position
   unless filter
      return nil, "truncated PNG data"
   position += 1
   if filter == 0
      for start = 1, stride, 256
         stop = math.min stride, start + 255
         bytes = { raw\byte(position + start - 1, position + stop - 1) }
         if #bytes < stop - start + 1
            return nil, "truncated PNG data"
         for i = start, stop
            row[i] = bytes[i - start + 1]
   elseif filter == 1
      for start = 1, stride, 256
         stop = math.min stride, start + 255
         bytes = { raw\byte(position + start - 1, position + stop - 1) }
         if #bytes < stop - start + 1
            return nil, "truncated PNG data"
         for i = start, stop
            left = i > bpp and row[i - bpp] or 0
            row[i] = (bytes[i - start + 1] + left) % 256
   elseif filter == 2
      for start = 1, stride, 256
         stop = math.min stride, start + 255
         bytes = { raw\byte(position + start - 1, position + stop - 1) }
         if #bytes < stop - start + 1
            return nil, "truncated PNG data"
         for i = start, stop
            row[i] = (bytes[i - start + 1] + (previous[i] or 0)) % 256
   elseif filter == 3
      for start = 1, stride, 256
         stop = math.min stride, start + 255
         bytes = { raw\byte(position + start - 1, position + stop - 1) }
         if #bytes < stop - start + 1
            return nil, "truncated PNG data"
         for i = start, stop
            left = i > bpp and row[i - bpp] or 0
            row[i] = (bytes[i - start + 1] + math.floor((left + (previous[i] or 0)) / 2)) % 256
   elseif filter == 4
      for start = 1, stride, 256
         stop = math.min stride, start + 255
         bytes = { raw\byte(position + start - 1, position + stop - 1) }
         if #bytes < stop - start + 1
            return nil, "truncated PNG data"
         for i = start, stop
            left = i > bpp and row[i - bpp] or 0
            up = previous[i] or 0
            upleft = i > bpp and previous[i - bpp] or 0
            p = left + up - upleft
            pa, pb, pc = math.abs(p - left), math.abs(p - up), math.abs(p - upleft)
            predictor = if pa <= pb and pa <= pc then left elseif pb <= pc then up else upleft
            row[i] = (bytes[i - start + 1] + predictor) % 256
   elseif stride > 0
      if not raw\byte position
         return nil, "truncated PNG data"
      return nil, "unknown PNG filter " .. filter
   position + stride

-- Call fn(row, y) for every unfiltered scanline of `raw`, keeping only the
-- previous and current lines (two reused tables; fn must not retain row).
-- Returns true, or nil and an error message.
each_unfiltered_line = (raw, height, stride, bpp, fn) ->
   position = 1
   previous = {}
   row = {}
   for y = 1, height
      position, err = unfilter_line raw, position, stride, bpp, previous, row
      unless position
         return nil, err
      fn row, y
      previous, row = row, previous
   true

-- Undo the per-scanline filters; rows[y] is an array of bytes.
unfilter_png = (raw, height, stride, bpp) ->
   rows = {}
   position = 1
   previous = {}
   for y = 1, height
      row = {}
      position, err = unfilter_line raw, position, stride, bpp, previous, row
      return nil, err unless position
      rows[y] = row
      previous = row
   rows

-- Sample `index` (0-based) of a scanline: 8-bit values as-is, 16-bit high
-- byte, sub-byte values unpacked from their bit position.
png_sample = (row, index, depth) ->
   if depth == 8
      return row[index + 1] or 0
   elseif depth == 16
      return row[index * 2 + 1] or 0
   bit = index * depth
   byte = row[math.floor(bit / 8) + 1] or 0
   shift = 8 - depth - (bit % 8)
   math.floor(byte / 2 ^ shift) % 2 ^ depth

scaled_sample = (row, index, depth) ->
   value = png_sample row, index, depth
   if depth == 8 or depth == 16
      return value
   math.floor(value * 255 / (2 ^ depth - 1) + 0.5)

luminance = (r, g, b) ->
   math.floor((r * 299 + g * 587 + b * 114) / 1000 + 0.5)

-- Separable sliding-window minimum (erosion) or maximum (dilation) on a
-- binary mask of booleans, with a square element of the given radius.
-- Pixels outside the image count as empty, like a zero border.
sliding_filter = (rows, width, height, radius, is_max) ->
   horizontal = {}
   for y = 1, height
      row = rows[y]
      line = {}
      positions, values = {}, {}
      head, tail = 1, 0
      for x = 1, width + radius
         value = 0
         if x <= width and row and row[x]
            value = 1
         while tail >= head and
            ((is_max and values[tail] <= value) or (not is_max and values[tail] >= value))
            tail = tail - 1
         tail = tail + 1
         positions[tail] = x
         values[tail] = value
         if positions[head] < x - 2 * radius
            head = head + 1
         column = x - radius
         if column >= 1 and column <= width
            line[column] = values[head] == 1
      horizontal[y] = line
   vertical = {}
   for y = 1, height
      vertical[y] = {}
   for x = 1, width
      positions, values = {}, {}
      head, tail = 1, 0
      for y = 1, height + radius
         value = 0
         if y <= height and horizontal[y][x]
            value = 1
         while tail >= head and
            ((is_max and values[tail] <= value) or (not is_max and values[tail] >= value))
            tail = tail - 1
         tail = tail + 1
         positions[tail] = y
         values[tail] = value
         if positions[head] < y - 2 * radius
            head = head + 1
         row = y - radius
         if row >= 1 and row <= height
            vertical[row][x] = values[head] == 1
   vertical

-- Binary morphological opening: erosion then dilation with a square
-- element. It removes ink details thinner than 2 * radius + 1 pixels while
-- keeping the thick parts of the letter, so the wrap indents follow the
-- letter body and not its thin flourishes.
open_mask = (rows, width, height, radius) ->
   radius = math.floor radius + 0.5
   if radius <= 0
      return rows
   eroded = sliding_filter rows, width, height, radius, false
   sliding_filter eroded, width, height, radius, true

-- Channel count per PNG colour type (0 grey, 2 RGB, 3 palette, 4 grey+alpha,
-- 6 RGBA).
PNG_CHANNELS = { [0]: 1, [2]: 3, [3]: 1, [4]: 2, [6]: 4 }

-- Intrinsic size of a PNG, read from its IHDR without touching the pixels:
-- { width, height }, or nil and an error message.
png_size = (data) ->
   chunks, err = png_chunks data
   return nil, err unless chunks
   header = chunks.IHDR and chunks.IHDR[1]
   if not header or #header < 13
      return nil, "missing PNG header"
   width, height = u32(header, 1), u32(header, 5)
   if not width or width == 0 or not height or height == 0
      return nil, "empty PNG"
   { width: width, height: height }

-- Header fields of a PNG: { width, height, depth, color }, or nil and an
-- error message.
png_mask_header = (chunks) ->
   header = chunks.IHDR and chunks.IHDR[1]
   if not header or #header < 13
      return nil, "missing PNG header"
   width, height = u32(header, 1), u32(header, 5)
   depth, color = header\byte(9), header\byte(10)
   compression, filter, interlace = header\byte(11), header\byte(12), header\byte(13)
   if not width or width == 0 or not height or height == 0
      return nil, "empty PNG"
   if compression != 0 or filter != 0
      return nil, "unsupported PNG compression"
   if interlace != 0
      return nil, "interlaced PNG unsupported"
   { width: width, height: height, depth: depth, color: color }

-- Inflated (still filtered) scanlines of the PNG image data, or nil and an
-- error message.
png_inflated = (chunks) ->
   compressed = table.concat chunks.IDAT or {}
   if #compressed == 0
      return nil, "missing PNG image data"
   ok, zlib = pcall require, "zlib"
   if not ok
      return nil, "zlib unavailable: " .. tostring(zlib)
   inflate = zlib.inflate!
   raw, inflated = inflate compressed, "finish"
   if not inflated or not raw
      return nil, "corrupt PNG image data"
   raw

-- Inflated and unfiltered scanlines of the PNG image data, or nil and an
-- error message.
png_mask_rows = (chunks, width, height, channels, depth) ->
   raw, inflate_err = png_inflated chunks
   return nil, inflate_err unless raw
   bits = channels * depth
   stride = math.floor((width * bits + 7) / 8)
   bpp = math.max(1, math.floor((bits + 7) / 8))
   rows, unfilter_err = unfilter_png raw, height, stride, bpp
   return nil, unfilter_err unless rows
   rows

-- Palette colours and their optional transparency.
png_palette = (chunks) ->
   palette = {}
   plte = chunks.PLTE and chunks.PLTE[1]
   if plte
      for i = 1, #plte, 3
         palette[#palette + 1] = { plte\byte(i, i + 2) }
   transparency = chunks.tRNS and chunks.tRNS[1] or ""
   palette, transparency

-- Ink coverage (0-255) of one pixel: alpha when the image has one, else
-- 255 - luminance (white = no ink).
png_pixel_value = (row, x, color, depth, palette, transparency) ->
   if color == 6 -- RGBA
      return png_sample row, (x - 1) * 4 + 3, depth
   if color == 4 -- grey + alpha
      return png_sample row, (x - 1) * 2 + 1, depth
   if color == 3 -- palette
      index = png_sample(row, x - 1, depth) + 1
      if #transparency > 0
         -- tRNS lists alpha per palette entry; entries past its end are
         -- fully opaque (PNG spec), not luminance-inked.
         return transparency\byte(index) or 255
      rgb = palette[index] or { 255, 255, 255 }
      return 255 - luminance(rgb[1], rgb[2], rgb[3])
   if color == 2 -- RGB
      r = scaled_sample row, (x - 1) * 3, depth
      g = scaled_sample row, (x - 1) * 3 + 1, depth
      b = scaled_sample row, (x - 1) * 3 + 2, depth
      return 255 - luminance(r, g, b)
   -- grey
   255 - scaled_sample(row, x - 1, depth)

-- Ink coverage of every pixel of the image.
png_coverage = (rows, width, height, color, depth, palette, transparency) ->
   coverage = {}
   for y = 1, height
      row = rows[y]
      line = {}
      for x = 1, width
         line[x] = png_pixel_value row, x, color, depth, palette, transparency
      coverage[y] = line
   coverage

-- Decode a PNG into a binary ink mask: alpha when the image has one, else
-- 255 - luminance (white = no ink). mask_options tune the mask: `threshold`
-- (0-255, default 128) is the coverage level of ink, and `opening` (a
-- fraction of the image height) removes details thinner than that.
decode_png_mask = (data, mask_options) ->
   chunks, err = png_chunks data
   return nil, err unless chunks
   header, header_err = png_mask_header chunks
   return nil, header_err unless header
   width, height = header.width, header.height
   depth, color = header.depth, header.color
   channels = PNG_CHANNELS[color]
   if not channels
      return nil, "unsupported PNG colour type " .. tostring(color)
   if depth != 8 and depth != 16 and not (color == 0 or color == 3)
      return nil, "unsupported PNG bit depth " .. tostring(depth)
   threshold = mask_options and mask_options.threshold or 128
   opening = mask_options and mask_options.opening or 0
   -- 8-bit alpha without opening: stream the lines and keep, per line, only
   -- the rightmost ink point (all the engine reads, via band_rightmosts).
   if depth == 8 and (color == 4 or color == 6) and not (opening and opening > 0)
      raw, raw_err = png_inflated chunks
      return nil, raw_err unless raw
      bits = channels * depth
      stride = math.floor((width * bits + 7) / 8)
      bpp = math.max(1, math.floor((bits + 7) / 8))
      rows_mask = {}
      rightmosts = {}
      ok, stream_err = each_unfiltered_line raw, height, stride, bpp, (row, y) ->
         sparse = {}
         rightmost = 0
         for x = width, 1, -1
            if row[(x - 1) * channels + channels] >= threshold
               sparse[x] = true
               rightmost = x
               break
         rows_mask[y] = sparse
         rightmosts[y] = rightmost
      return nil, stream_err unless ok
      return { width: width, height: height, rows: rows_mask, rightmosts: rightmosts }
   rows, rows_err = png_mask_rows chunks, width, height, channels, depth
   return nil, rows_err unless rows
   palette, transparency = png_palette chunks
   coverage = png_coverage rows, width, height, color, depth, palette, transparency
   mask = require("gabc_dropcap").mask_from_coverage(coverage, width, height, threshold)
   rows_mask = mask.rows
   if opening and opening > 0
      rows_mask = open_mask rows_mask, width, height, opening * height
   { width: width, height: height, rows: rows_mask }

BASE64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

base64 = (data) ->
   out = {}
   for i = 1, #data, 3
      a, b, c = data\byte i, i + 2
      n = a * 65536 + (b or 0) * 256 + (c or 0)
      c1 = math.floor(n / 262144) % 64
      c2 = math.floor(n / 4096) % 64
      c3 = math.floor(n / 64) % 64
      c4 = n % 64
      out[#out + 1] = BASE64\sub(c1 + 1, c1 + 1) .. BASE64\sub(c2 + 1, c2 + 1)
      out[#out + 1] = (b and BASE64\sub(c3 + 1, c3 + 1) or "=") ..
         (c and BASE64\sub(c4 + 1, c4 + 1) or "=")
   table.concat out

-- Decode a base64 string (whitespace ignored, padding optional) into its
-- bytes. Pure arithmetic, so it runs under LuaJIT and Lua 5.4 alike. Four
-- characters at a time, in blocks, so a large payload builds few strings.
-- Returns nil and an error message on a bad character, a truncated group or
-- non-zero padding bits, exactly as the former per-character decoder.
BASE64_BYTE_VALUES = {}
for index = 1, #BASE64
   BASE64_BYTE_VALUES[BASE64\byte index] = index - 1

base64_decode = (text) ->
   data = tostring(text or "")\gsub "%s", ""
   data = data\gsub "=+$", ""
   out = {}
   block = {}
   length = #data
   full = length - length % 4
   position = 1
   while position <= full
      block_last = math.min(full - 3, position + 4092)
      for i = position, block_last, 4
         a, b, c, d = data\byte i, i + 3
         va, vb = BASE64_BYTE_VALUES[a], BASE64_BYTE_VALUES[b]
         vc, vd = BASE64_BYTE_VALUES[c], BASE64_BYTE_VALUES[d]
         unless va and vb and vc and vd
            return nil, "invalid base64 character"
         n = va * 262144 + vb * 4096 + vc * 64 + vd
         block[#block + 1] = string.char(
            math.floor(n / 65536) % 256,
            math.floor(n / 256) % 256,
            n % 256)
      out[#out + 1] = table.concat block
      block = {}
      position = block_last + 4
   remaining = length - full
   if remaining > 0
      a, b, c = data\byte full + 1, length
      va = BASE64_BYTE_VALUES[a]
      unless va
         return nil, "invalid base64 character"
      if remaining == 1
         return nil, "truncated base64"
      vb = BASE64_BYTE_VALUES[b]
      unless vb
         return nil, "invalid base64 character"
      if remaining == 2
         if vb % 16 != 0
            return nil, "non-zero base64 padding"
         out[#out + 1] = string.char(va * 4 + math.floor(vb / 16))
      else
         vc = BASE64_BYTE_VALUES[c]
         unless vc
            return nil, "invalid base64 character"
         if vc % 4 != 0
            return nil, "non-zero base64 padding"
         out[#out + 1] = string.char(
            va * 4 + math.floor(vb / 16),
            (vb % 16) * 16 + math.floor(vc / 4))
   table.concat out

-- ---------------------------------------------------------------------------
-- SVG slicing
-- ---------------------------------------------------------------------------

-- Widen a slice's viewBox (and width attribute) by `margin`, on the right
-- (side 1) or on the left (side -1, for an image drawn at a negative x). The
-- content keeps its coordinates: svg x = 0 stays at its place when the slice
-- is drawn with the matching left offset (see insert_system).
pad_svg = (svg, margin, side) ->
   if not margin or margin <= 0
      return svg
   head = svg\match "<svg[^>]*>"
   if not head
      return svg
   width = tonumber(head\match 'width="([%d%.]+)"')
   viewbox = head\match 'viewBox="([^"]+)"'
   minx, miny, viewwidth, viewheight = nil, nil, nil, nil
   if viewbox
      minx, miny, viewwidth, viewheight = viewbox\match(
         "([%-%d%.]+)%s+([%-%d%.]+)%s+([%-%d%.]+)%s+([%-%d%.]+)")
   if not (width and minx)
      return svg
   new_minx = if side < 0 then tonumber(minx) - margin else minx
   new_head = head\gsub 'width="[^"]*"', 'width="' .. (width + margin) .. '"', 1
   new_head = new_head\gsub 'viewBox="[^"]*"',
      'viewBox="' .. new_minx .. " " .. miny .. " " ..
      (tonumber(viewwidth) + margin) .. " " .. viewheight .. '"', 1
   start, stop = svg\find head, 1, true
   svg\sub(1, start - 1) .. new_head .. svg\sub(stop + 1)

-- Widen a slice's viewBox (and width attribute) on the right, so elements
-- placed at the engraved width are not flush against the clipping edge.
pad_svg_right = (svg, margin) -> pad_svg svg, margin, 1

-- Widen a slice's viewBox (and width attribute) on the left, so an image
-- drawn at a negative x (over the margin) is not clipped.
pad_svg_left = (svg, margin) -> pad_svg svg, margin, -1

-- Calls `fn(segment, index)` for each chantLine group, where segment is what
-- belongs to that system: everything after its opening tag up to the next
-- group (its content, closing tag and any notation emitted after it).
for_each_system = (svg, fn) ->
   svg = svg or ""
   index = 0
   position = 1
   while true
      start, stop = svg\find '<g class="chantLine"', position, true
      break unless start
      next_start = svg\find '<g class="chantLine"', stop + 1, true
      index += 1
      fn svg\sub(stop + 1, (next_start or #svg + 1) - 1), index
      position = stop + 1

-- Translate of the first chantLine group (its content's origin), 0, 0 when
-- absent.
first_line_translate = (svg) ->
   x, y = (svg or "")\match(
      '<g class="chantLine"[^>]*transform="translate%(([^,]+),([^)]+)%)"')
   tonumber(x) or 0, tonumber(y) or 0

-- The svg package's minimal renderer ignores <image>. Remove the drop cap
-- image from a slice and return where it goes in slice coordinates: the
-- geometry reported by the engine, shifted by the translate of the
-- chant line group that contains it. Returns the cleaned slice and the
-- geometry, or the slice unchanged when it has no drop cap image.
extract_dropcap_image = (svg, geometry) ->
   if not geometry
      return svg, nil
   start, stop = svg\find '<image[^>]*class="dropCapImage"[^>]*>'
   if not start
      return svg, nil
   close_start, close_stop = svg\find "</image>", stop + 1, true
   image_stop = close_stop or stop
   line_x, line_y = first_line_translate svg
   return svg\sub(1, start - 1) .. svg\sub(image_stop + 1), {
      x: line_x + geometry.x
      y: line_y + geometry.y
      width: geometry.width
      height: geometry.height
   }

-- Vertical extent of the drawn drop cap in the SVG coordinate system: the
-- overlay geometry is local to the first chant line group, so shift it by that
-- group's translate (same parsing as extract_dropcap_image). nil without a
-- drawn drop cap. Both systems and this extent then share one frame.
dropcap_extent = (svg, geometry) ->
   if not geometry or not geometry.height or geometry.height <= 0
      return nil
   _, line_y = first_line_translate svg
   top = line_y + (geometry.y or 0)
   { top: top, bottom: top + geometry.height }

-- Number of systems the drop cap occupies, from its real extent: the first
-- system bound whose bottom reaches the drop cap's bottom, since a system is
-- a slice ending at its bound. Without an extent (no drawn image), falls back
-- to the declared line count. Always at least one and at most #bounds.
dropcap_systemes = (bounds, extent, declared) ->
   return 1 if not bounds or #bounds == 0
   if not extent
      return math.max 1, math.min math.ceil(declared or 1), #bounds
   for index, bound in ipairs bounds
      return index if extent.bottom <= bound[2] + 0.001
   #bounds

-- exsurge draws the versicle and response signs (℣/℟) as "V"/"R" in its own
-- ExsurgeChar.otf, which this package does not ship: without it they print as
-- an ordinary V/R. Recompose the Unicode signs in `family` (the text font,
-- chosen by init.moon among the fonts that have them), keeping the rubric
-- colour and the period that follows.
SPECIAL_CHARS = { V: "℣", v: "℣", R: "℟", r: "℟" }

rewrite_special_chars = (svg, family) ->
   if not family or family == ""
      return svg
   svg\gsub "(<tspan[^>]-)font%-family: 'Exsurge Characters'([^>]*>)(.-)(</tspan>)",
      (open, rest, text, close) ->
         mapped = text\gsub "[vVrR]", (char) -> SPECIAL_CHARS[char]
         if mapped == text
            return open .. "font-family: 'Exsurge Characters'" .. rest .. text .. close
         open .. "font-family: '" .. family .. "'" .. rest .. mapped .. close

-- Whether the last syllable of each system ends its word. The engine draws the
-- hyphen between the syllables of a word on the syllable it follows, so a
-- trailing hyphen means the next system continues the same word. Only text
-- elements of class "lyric" count (rubric directives such as "*" are drawn as
-- "directive lyric" and are not syllables); a system without lyric text has no
-- word to continue and counts as ended.
ending_words = (svg) ->
   words = {}
   for_each_system svg, (group, index) ->
      last = nil
      for classe, contenu in group\gmatch '<text[^>]-class="([^"]*)"[^>]*>(.-)</text>'
         if classe == "lyric"
            texte = contenu\gsub "<[^>]->", ""
            texte = texte\match "^%s*(.-)%s*$"
            last = texte if texte != ""
      words[index] = not (last and last\sub(-1) == "-")
   words

-- Choose a family able to draw the ℣/℟ signs: `family` when the face
-- fontconfig resolves for it contains them, else the first candidate whose
-- face does. A family name is not enough: a family can carry the signs in one
-- face only (Linux Libertine O: Semibold Italic) while the lyrics use the
-- regular one. `faces` is the set of font files containing the signs and
-- `face_of` resolves a family to the file of its regular face.
choose_special_family = (family, candidates, faces, face_of) ->
   has_signs = (name) ->
      file = face_of name
      file and faces[file]
   return family if has_signs family
   for candidate in *candidates
      return candidate if has_signs candidate
   family

M.split_header = split_header
M.normalize_options = normalize_options
M.force_initial = force_initial
M.dimensions_key = dimensions_key
M.shell_quote = shell_quote
M.atomic_write = atomic_write
M.temporary_path = temporary_path
M.process_id = process_id
M.PNG_SIGNATURE = PNG_SIGNATURE
M.u32 = u32
M.png_chunks = png_chunks
M.paeth = paeth
M.unfilter_png = unfilter_png
M.unfilter_line = unfilter_line
M.each_unfiltered_line = each_unfiltered_line
M.png_sample = png_sample
M.png_size = png_size
M.scaled_sample = scaled_sample
M.luminance = luminance
M.sliding_filter = sliding_filter
M.open_mask = open_mask
M.decode_png_mask = decode_png_mask
M.base64 = base64
M.base64_decode = base64_decode
M.pad_svg_right = pad_svg_right
M.pad_svg_left = pad_svg_left
M.for_each_system = for_each_system
M.first_line_translate = first_line_translate
M.file_exists = file_exists
M.ensure_directory = ensure_directory
M.extract_dropcap_image = extract_dropcap_image
M.dropcap_extent = dropcap_extent
M.dropcap_systemes = dropcap_systemes
M.SPECIAL_CHARS = SPECIAL_CHARS
M.rewrite_special_chars = rewrite_special_chars
M.choose_special_family = choose_special_family
M.ending_words = ending_words

M
