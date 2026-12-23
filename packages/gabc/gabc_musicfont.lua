local sha1 = require("gabc_sha1")
local gabc_svg = require("gabc_svg")
local M = { }
M.UPEM = 1000
M.UNITS_PER_PX = 45
M.SIZE_PT = 0.75 * M.UPEM / M.UNITS_PER_PX
local u8
u8 = function(value)
  return string.char(value % 256)
end
local u16
u16 = function(value)
  value = value % 65536
  return string.char(math.floor(value / 256), value % 256)
end
local i16
i16 = function(value)
  if value < 0 then
    value = value + 65536
  end
  return u16(value)
end
local u32
u32 = function(value)
  value = value % 4294967296
  return string.char(math.floor(value / 16777216) % 256, math.floor(value / 65536) % 256, math.floor(value / 256) % 256, value % 256)
end
local pad4
pad4 = function(data)
  return data .. string.rep("\0", (4 - #data % 4) % 4)
end
local checksum
checksum = function(data)
  local padded = pad4(data)
  local sum = 0
  for index = 1, #padded, 4 do
    local a, b, c, d = padded:byte(index, index + 3)
    sum = (sum + a * 16777216 + b * 65536 + c * 256 + d) % 4294967296
  end
  return sum
end
M.distance = function(p, q)
  local dx, dy = p[1] - q[1], p[2] - q[2]
  return math.sqrt(dx * dx + dy * dy)
end
local split_cubic
split_cubic = function(p0, p1, p2, p3)
  local mid
  mid = function(a, b)
    return {
      (a[1] + b[1]) / 2,
      (a[2] + b[2]) / 2
    }
  end
  local p01, p12, p23 = mid(p0, p1), mid(p1, p2), mid(p2, p3)
  local p012, p123 = mid(p01, p12), mid(p12, p23)
  local centre = mid(p012, p123)
  return {
    {
      p0,
      p01,
      p012,
      centre
    },
    {
      centre,
      p123,
      p23,
      p3
    }
  }
end
local cubic_error
cubic_error = function(p0, p1, p2, p3, control)
  local worst = 0
  for step = 1, 3 do
    local t = step / 4
    local u = 1 - t
    local exact = {
      u * u * u * p0[1] + 3 * u * u * t * p1[1] + 3 * u * t * t * p2[1] + t * t * t * p3[1],
      u * u * u * p0[2] + 3 * u * u * t * p1[2] + 3 * u * t * t * p2[2] + t * t * t * p3[2]
    }
    local approximate = {
      u * u * p0[1] + 2 * u * t * control[1] + t * t * p3[1],
      u * u * p0[2] + 2 * u * t * control[2] + t * t * p3[2]
    }
    worst = math.max(worst, M.distance(exact, approximate))
  end
  return worst
end
M.cubic_to_quadratics = function(p0, p1, p2, p3, epsilon, out, depth)
  out = out or { }
  depth = depth or 0
  local control = {
    (3 * (p1[1] + p2[1]) - p0[1] - p3[1]) / 4,
    (3 * (p1[2] + p2[2]) - p0[2] - p3[2]) / 4
  }
  if cubic_error(p0, p1, p2, p3, control) <= epsilon or depth >= 12 then
    out[#out + 1] = {
      control,
      p3
    }
  else
    for _, half in ipairs(split_cubic(p0, p1, p2, p3)) do
      M.cubic_to_quadratics(half[1], half[2], half[3], half[4], epsilon, out, depth + 1)
    end
  end
  return out
end
M.normalize_contour = function(points)
  local explicit = { }
  local count = #points
  for index = 1, count do
    local point = points[index]
    explicit[#explicit + 1] = point
    local following = points[index % count + 1]
    if not point[3] and not following[3] then
      explicit[#explicit + 1] = {
        (point[1] + following[1]) / 2,
        (point[2] + following[2]) / 2,
        true
      }
    end
  end
  local first_on = nil
  for index, point in ipairs(explicit) do
    if point[3] then
      first_on = index
      break
    end
  end
  if not (first_on) then
    return nil
  end
  local rotated = { }
  for offset = 0, #explicit - 1 do
    rotated[#rotated + 1] = explicit[(first_on - 1 + offset) % #explicit + 1]
  end
  return rotated
end
M.subpath_contours = function(subpath, scale, epsilon, matrix)
  local contours = { }
  local points = { }
  local current = {
    0,
    0
  }
  matrix = matrix or {
    a = 1,
    b = 0,
    c = 0,
    d = 1,
    e = 0,
    f = 0
  }
  local flush
  flush = function()
    if #points >= 3 then
      local normalized = M.normalize_contour(points)
      if normalized then
        contours[#contours + 1] = normalized
      end
    end
    points = { }
  end
  local to_font
  to_font = function(x, y)
    local tx = matrix.a * x + matrix.c * y + matrix.e
    local ty = matrix.b * x + matrix.d * y + matrix.f
    return {
      math.floor(tx * scale + 0.5),
      math.floor(-ty * scale + 0.5)
    }
  end
  for _index_0 = 1, #subpath do
    local segment = subpath[_index_0]
    local _exp_0 = segment.cmd
    if "M" == _exp_0 then
      flush()
      current = {
        segment.x,
        segment.y
      }
      points[1] = to_font(segment.x, segment.y)
      points[1][3] = true
    elseif "L" == _exp_0 then
      current = {
        segment.x,
        segment.y
      }
      points[#points + 1] = to_font(segment.x, segment.y)
      points[#points][3] = true
    elseif "Q" == _exp_0 then
      points[#points + 1] = to_font(segment.x1, segment.y1)
      points[#points + 1] = to_font(segment.x, segment.y)
      points[#points][3] = true
      current = {
        segment.x,
        segment.y
      }
    elseif "C" == _exp_0 then
      local _list_0 = M.cubic_to_quadratics(current, {
        segment.x1,
        segment.y1
      }, {
        segment.x2,
        segment.y2
      }, {
        segment.x,
        segment.y
      }, epsilon)
      for _index_1 = 1, #_list_0 do
        local quadratic = _list_0[_index_1]
        local control, endpoint = quadratic[1], quadratic[2]
        points[#points + 1] = to_font(control[1], control[2])
        points[#points + 1] = to_font(endpoint[1], endpoint[2])
        points[#points][3] = true
      end
      current = {
        segment.x,
        segment.y
      }
    elseif "Z" == _exp_0 then
      flush()
    end
  end
  flush()
  return contours
end
M.reverse_contour = function(points)
  local reversed = { }
  for index = #points, 1, -1 do
    reversed[#reversed + 1] = points[index]
  end
  return M.normalize_contour(reversed)
end
M.is_white = function(fill)
  fill = (fill or ""):lower()
  return fill == "#fff" or fill == "#ffffff" or fill == "white" or fill == "rgb(255,255,255)"
end
M.glyph_contours = function(paths, matrix, options)
  options = options or { }
  local scale = options.scale or M.UNITS_PER_PX
  local epsilon = options.epsilon or 0.05
  local contours = { }
  for _index_0 = 1, #paths do
    local path = paths[_index_0]
    local subpaths, err = gabc_svg.parse_path(path.d or "")
    if not (subpaths) then
      return nil, err
    end
    for _index_1 = 1, #subpaths do
      local subpath = subpaths[_index_1]
      for _, contour in ipairs(M.subpath_contours(subpath, scale, epsilon, matrix)) do
        if M.is_white(path.fill) then
          contour = M.reverse_contour(contour)
        end
        if contour then
          contours[#contours + 1] = contour
        end
      end
    end
  end
  return contours
end
local encode_glyph
encode_glyph = function(contours)
  if #contours == 0 then
    return ""
  end
  local points = { }
  local ends = { }
  local xmin, ymin, xmax, ymax = math.huge, math.huge, -math.huge, -math.huge
  for _, contour in ipairs(contours) do
    for _, point in ipairs(contour) do
      points[#points + 1] = point
      if point[1] < xmin then
        xmin = point[1]
      end
      if point[1] > xmax then
        xmax = point[1]
      end
      if point[2] < ymin then
        ymin = point[2]
      end
      if point[2] > ymax then
        ymax = point[2]
      end
    end
    ends[#ends + 1] = #points - 1
  end
  local body = {
    i16(#contours),
    i16(xmin),
    i16(ymin),
    i16(xmax),
    i16(ymax)
  }
  for _, ending in ipairs(ends) do
    body[#body + 1] = u16(ending)
  end
  body[#body + 1] = u16(0)
  local flags, xs, ys = { }, { }, { }
  local previous_x, previous_y = 0, 0
  for _, point in ipairs(points) do
    local x, y, on = point[1], point[2], point[3]
    local dx, dy = x - previous_x, y - previous_y
    previous_x, previous_y = x, y
    local flag = on and 1 or 0
    if dx == 0 then
      flag = flag + 0x10
    elseif dx >= -255 and dx <= 255 then
      flag = flag + 0x02
      if dx > 0 then
        flag = flag + 0x10
      end
      xs[#xs + 1] = u8(math.abs(dx))
    else
      xs[#xs + 1] = i16(dx)
    end
    if dy == 0 then
      flag = flag + 0x20
    elseif dy >= -255 and dy <= 255 then
      flag = flag + 0x04
      if dy > 0 then
        flag = flag + 0x20
      end
      ys[#ys + 1] = u8(math.abs(dy))
    else
      ys[#ys + 1] = i16(dy)
    end
    flags[#flags + 1] = flag
  end
  local encoded_flags = { }
  local index = 1
  while index <= #flags do
    local value = flags[index]
    local last = index
    while last < #flags and flags[last + 1] == value and last - index < 255 do
      last = last + 1
    end
    if last > index then
      encoded_flags[#encoded_flags + 1] = u8(value + 0x08)
      encoded_flags[#encoded_flags + 1] = u8(last - index)
    else
      encoded_flags[#encoded_flags + 1] = u8(value)
    end
    index = last + 1
  end
  body[#body + 1] = table.concat(encoded_flags)
  body[#body + 1] = table.concat(xs)
  body[#body + 1] = table.concat(ys)
  return pad4(table.concat(body))
end
local name_table
name_table = function(family)
  local names = {
    {
      1,
      family
    },
    {
      2,
      "Regular"
    },
    {
      3,
      family .. ";1.0"
    },
    {
      4,
      family
    },
    {
      6,
      family:gsub("%s+", "")
    }
  }
  local strings, records, offset = { }, { }, 0
  for _index_0 = 1, #names do
    local entry = names[_index_0]
    local utf16 = { }
    for byte in entry[2]:gmatch(".") do
      utf16[#utf16 + 1] = u16(byte:byte())
    end
    local encoded = table.concat(utf16)
    records[#records + 1] = u16(3) .. u16(1) .. u16(0x409) .. u16(entry[1]) .. u16(#encoded) .. u16(offset)
    strings[#strings + 1] = encoded
    offset = offset + #encoded
  end
  return u16(0) .. u16(#records) .. u16(6 + 12 * #records) .. table.concat(records) .. table.concat(strings)
end
local cmap_table
cmap_table = function(codepoints)
  local segments = { }
  for index, code in ipairs(codepoints) do
    segments[#segments + 1] = {
      code,
      index
    }
  end
  local count = #segments + 1
  local end_codes, start_codes, deltas, range_offsets = { }, { }, { }, { }
  for _index_0 = 1, #segments do
    local segment = segments[_index_0]
    end_codes[#end_codes + 1] = u16(segment[1])
    start_codes[#start_codes + 1] = u16(segment[1])
    deltas[#deltas + 1] = u16((segment[2] - segment[1]) % 65536)
    range_offsets[#range_offsets + 1] = u16(0)
  end
  end_codes[#end_codes + 1] = u16(0xFFFF)
  start_codes[#start_codes + 1] = u16(0xFFFF)
  deltas[#deltas + 1] = u16(1)
  range_offsets[#range_offsets + 1] = u16(0)
  local power, selector = 1, 0
  while power * 2 <= count do
    power = power * 2
    selector = selector + 1
  end
  local search_range = 2 * power
  local range_shift = 2 * count - search_range
  local subtable = u16(4) .. u16(0) .. u16(0) .. u16(2 * count) .. u16(search_range) .. u16(selector) .. u16(range_shift) .. table.concat(end_codes) .. u16(0) .. table.concat(start_codes) .. table.concat(deltas) .. table.concat(range_offsets)
  subtable = u16(4) .. u16(#subtable) .. subtable:sub(5)
  return u16(0) .. u16(1) .. u16(3) .. u16(1) .. u32(12) .. subtable
end
local glyph_tables
glyph_tables = function(glyphs)
  local glyf = {
    encode_glyph({ })
  }
  local hmtx = {
    u16(0) .. i16(0)
  }
  local max_points, max_contours = 0, 0
  local xmin, ymin, xmax, ymax = 0, 0, 0, 0
  for _, contours in ipairs(glyphs) do
    glyf[#glyf + 1] = encode_glyph(contours)
    local count, point_count = #contours, 0
    local gxmin, gymin, gxmax, gymax = math.huge, math.huge, -math.huge, -math.huge
    for _, contour in ipairs(contours) do
      point_count = point_count + #contour
      for _, point in ipairs(contour) do
        if point[1] < gxmin then
          gxmin = point[1]
        end
        if point[1] > gxmax then
          gxmax = point[1]
        end
        if point[2] < gymin then
          gymin = point[2]
        end
        if point[2] > gymax then
          gymax = point[2]
        end
      end
    end
    if point_count > max_points then
      max_points = point_count
    end
    if count > max_contours then
      max_contours = count
    end
    if count > 0 then
      if gxmin < xmin then
        xmin = gxmin
      end
      if gymin < ymin then
        ymin = gymin
      end
      if gxmax > xmax then
        xmax = gxmax
      end
      if gymax > ymax then
        ymax = gymax
      end
    end
    hmtx[#hmtx + 1] = u16(0) .. i16(0)
  end
  return {
    glyf = glyf,
    hmtx = hmtx,
    max_points = max_points,
    max_contours = max_contours,
    bounds = {
      xmin = xmin,
      ymin = ymin,
      xmax = xmax,
      ymax = ymax
    }
  }
end
local loca_table
loca_table = function(glyf)
  local loca, offset = { }, 0
  for _, glyph in ipairs(glyf) do
    loca[#loca + 1] = u32(offset)
    offset = offset + #glyph
  end
  loca[#loca + 1] = u32(offset)
  return table.concat(loca)
end
local head_table
head_table = function(upem, bounds)
  return table.concat({
    u32(0x00010000),
    u32(0x00010000),
    u32(0),
    u32(0x5F0F3CF5),
    u16(0x000B),
    u16(upem),
    u32(0),
    u32(0),
    u32(0),
    u32(0),
    i16(bounds.xmin),
    i16(bounds.ymin),
    i16(bounds.xmax),
    i16(bounds.ymax),
    u16(0),
    u16(8),
    i16(2),
    i16(1),
    i16(0)
  })
end
local hhea_table
hhea_table = function(ascent, descent, xmax, num_glyphs)
  return table.concat({
    u32(0x00010000),
    i16(ascent),
    i16(-descent),
    i16(0),
    u16(0),
    i16(0),
    i16(0),
    i16(xmax),
    i16(1),
    i16(0),
    i16(0),
    i16(0),
    i16(0),
    i16(0),
    i16(0),
    i16(0),
    i16(0),
    u16(num_glyphs)
  })
end
local maxp_table
maxp_table = function(num_glyphs, max_points, max_contours)
  return table.concat({
    u32(0x00010000),
    u16(num_glyphs),
    u16(max_points),
    u16(max_contours),
    u16(0),
    u16(0),
    u16(2),
    u16(0),
    u16(0),
    u16(0),
    u16(0),
    u16(0),
    u16(0),
    u16(0),
    u16(0)
  })
end
local post_table
post_table = function()
  return u32(0x00030000) .. u32(0) .. i16(-100) .. i16(50) .. u32(0) .. u32(0) .. u32(0) .. u32(0) .. u32(0)
end
local os2_table
os2_table = function(ascent, descent, glyph_count)
  return table.concat({
    u16(1),
    i16(0),
    u16(400),
    u16(5),
    u16(0),
    i16(650),
    i16(700),
    i16(0),
    i16(140),
    i16(650),
    i16(0),
    i16(480),
    i16(0),
    i16(0),
    i16(0),
    i16(0),
    string.rep("\0", 10),
    u32(0),
    u32(0),
    u32(0),
    u32(0),
    "GABC",
    u16(0x40),
    u16(0xE000),
    u16(0xE000 + glyph_count),
    i16(ascent),
    i16(-descent),
    i16(0),
    u16(ascent),
    u16(descent),
    u32(0),
    u32(0)
  })
end
local font_directory
font_directory = function(tables)
  table.sort(tables, function(a, b)
    return a[1] < b[1]
  end)
  local count = #tables
  local power, selector = 1, 0
  while power * 2 <= count do
    power = power * 2
    selector = selector + 1
  end
  local search_range = 16 * power
  local range_shift = 16 * count - search_range
  local directory = {
    u32(0x00010000),
    u16(count),
    u16(search_range),
    u16(selector),
    u16(range_shift)
  }
  local offset = 12 + 16 * count
  local records, data = { }, { }
  local head_offset = nil
  for _, entry in ipairs(tables) do
    local tag, content = entry[1], entry[2]
    local padded = pad4(content)
    records[#records + 1] = tag .. u32(checksum(content)) .. u32(offset) .. u32(#content)
    data[#data + 1] = padded
    if tag == "head" then
      head_offset = offset
    end
    offset = offset + #padded
  end
  return {
    header = table.concat(directory),
    records = table.concat(records),
    data = table.concat(data),
    head_offset = head_offset
  }
end
M.build_ttf = function(glyphs, codepoints, options)
  options = options or { }
  local upem = options.unitsPerEm or M.UPEM
  local family = options.family or "Gabc Music"
  local ascent, descent = options.ascent or 800, options.descent or 200
  local num_glyphs = #glyphs + 1
  local glyphs_data = glyph_tables(glyphs)
  local tables = {
    {
      "cmap",
      cmap_table(codepoints)
    },
    {
      "glyf",
      table.concat(glyphs_data.glyf)
    },
    {
      "head",
      head_table(upem, glyphs_data.bounds)
    },
    {
      "hhea",
      hhea_table(ascent, descent, glyphs_data.bounds.xmax, num_glyphs)
    },
    {
      "hmtx",
      table.concat(glyphs_data.hmtx)
    },
    {
      "loca",
      loca_table(glyphs_data.glyf)
    },
    {
      "maxp",
      maxp_table(num_glyphs, glyphs_data.max_points, glyphs_data.max_contours)
    },
    {
      "name",
      name_table(family)
    },
    {
      "OS/2",
      os2_table(ascent, descent, #glyphs)
    },
    {
      "post",
      post_table()
    }
  }
  local directory = font_directory(tables)
  local font = directory.header .. directory.records .. directory.data
  local adjustment = (0xB1B0AFBA - checksum(font)) % 4294967296
  return font:sub(1, directory.head_offset + 8) .. u32(adjustment) .. font:sub(directory.head_offset + 13)
end
local contours_xmin
contours_xmin = function(contours)
  local xmin = nil
  for _, contour in ipairs(contours) do
    for _, point in ipairs(contour) do
      if not xmin or point[1] < xmin then
        xmin = point[1]
      end
    end
  end
  return xmin
end
local translate_contours
translate_contours = function(contours, dx)
  if dx == 0 then
    return contours
  end
  local translated = { }
  for _, contour in ipairs(contours) do
    local shifted = { }
    for _, point in ipairs(contour) do
      shifted[#shifted + 1] = {
        point[1] + dx,
        point[2],
        point[3]
      }
    end
    translated[#translated + 1] = shifted
  end
  return translated
end
M.Store = { }
M.Store.__index = M.Store
M.Store.new = function(options)
  return setmetatable({
    directory = options.directory,
    write = options.write,
    exists = options.exists,
    family = options.family or "Gabc Music",
    fonts = { },
    assigned = { },
    batch = nil
  }, M.Store)
end
M.Store.register = function(self, key, contours)
  if self.assigned[key] then
    return 
  end
  if not (self.batch) then
    self.batch = { }
  end
  self.batch[#self.batch + 1] = {
    key = key,
    contours = contours
  }
end
M.Store.close_batch = function(self)
  if not (self.batch and #self.batch > 0) then
    return 
  end
  local glyphs, codepoints, entries = { }, { }, { }
  local _list_0 = self.batch
  for _index_0 = 1, #_list_0 do
    local entry = _list_0[_index_0]
    local xmin = contours_xmin(entry.contours)
    local offset = xmin and xmin / M.UNITS_PER_PX or 0
    glyphs[#glyphs + 1] = translate_contours(entry.contours, -(xmin or 0))
    codepoints[#codepoints + 1] = 0xE000 + #glyphs - 1
    entries[#entries + 1] = {
      key = entry.key,
      x_offset = offset
    }
  end
  local data = M.build_ttf(glyphs, codepoints, {
    family = self.family
  })
  local digest = sha1(data)
  local path = self.directory .. "/music-" .. digest .. ".ttf"
  if not (self.exists(path)) then
    self.write(path, data)
  end
  for index, entry in ipairs(entries) do
    self.assigned[entry.key] = {
      path = path,
      code = index,
      x_offset = entry.x_offset
    }
  end
  self.fonts[#self.fonts + 1] = {
    path = path,
    count = #glyphs
  }
  self.batch = nil
end
M.Store.lookup = function(self, key)
  local known = self.assigned[key]
  if not (known) then
    return nil
  end
  return known.path, known.code, known.x_offset
end
return M
