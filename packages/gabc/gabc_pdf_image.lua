local gabc_util = require("gabc_util")
local M = { }
local SIGNATURE = "%PDF-"
local read_objects
read_objects = function(data)
  if not (data:sub(1, #SIGNATURE) == SIGNATURE) then
    return nil, "not a PDF"
  end
  local objects = { }
  local position = 1
  while true do
    local first, last, number, generation = data:find("(%d+)%s+(%d+)%s+obj%s*", position)
    if not (first) then
      break
    end
    local content = last + 1
    local stream_at, stream_last = data:find("stream", content, true)
    local end_at = data:find("endobj", content, true)
    if not (end_at) then
      return nil, "unterminated PDF object"
    end
    if stream_at and stream_at < end_at then
      local dictionary = data:sub(content, stream_at - 1)
      local length = tonumber(dictionary:match("/Length%s+(%d+)"))
      if not (length and length > 0) then
        return nil, "unsupported PDF stream length"
      end
      local stream_start = stream_last + 1
      local eol = data:sub(stream_start, stream_start)
      if eol == "\r" then
        stream_start = stream_start + (function()
          if data:sub(stream_start + 1, stream_start + 1) == "\n" then
            return 2
          else
            return 1
          end
        end)()
      elseif eol == "\n" then
        stream_start = stream_start + 1
      else
        return nil, "PDF stream without an end-of-line"
      end
      local stream_end = stream_start + length - 1
      if stream_end > #data then
        return nil, "truncated PDF stream"
      end
      local endstream_at = data:find("endstream", stream_end + 1, true)
      if not (endstream_at) then
        return nil, "truncated PDF stream"
      end
      end_at = data:find("endobj", endstream_at + 9, true)
      if not (end_at) then
        return nil, "unterminated PDF stream object"
      end
      local stream = data:sub(stream_start, stream_end)
      objects[number .. " " .. generation] = {
        number = tonumber(number),
        generation = tonumber(generation),
        dictionary = dictionary,
        stream = stream
      }
      position = end_at + 6
    else
      objects[number .. " " .. generation] = {
        number = tonumber(number),
        generation = tonumber(generation),
        dictionary = data:sub(content, end_at - 1)
      }
      position = end_at + 6
    end
  end
  if next(objects) == nil then
    return nil, "no PDF indirect objects"
  end
  return objects
end
local unsupported
unsupported = function(message)
  return nil, "unsupported drop-cap PDF: " .. message
end
local ref_key
ref_key = function(dictionary, name)
  local number, generation = dictionary:match(name .. "%s+(%d+)%s+(%d+)%s+R")
  if number then
    return number .. " " .. generation
  else
    return nil
  end
end
local inspect_pdf
inspect_pdf = function(data)
  local objects, err = read_objects(data)
  if not (objects) then
    return nil, err
  end
  local images = { }
  local pages = { }
  local page_trees = { }
  for key, object in pairs(objects) do
    local dictionary = object.dictionary or ""
    if dictionary:match("/Subtype%s*/Image") and dictionary:match("/Filter%s*/JPXDecode") and dictionary:match("/SMask") then
      images[#images + 1] = {
        key = key,
        object = object
      }
    end
    if dictionary:match("/Type%s*/Page[^%w]") then
      pages[#pages + 1] = object
    elseif dictionary:match("/Type%s*/Pages[^%w]") and dictionary:match("/Count%s+1") then
      page_trees[#page_trees + 1] = object
    end
  end
  if not (#images == 1) then
    return unsupported("expected one JPX image with an SMask")
  end
  if not (#pages == 1 and #page_trees == 1) then
    return unsupported("expected one page and one page tree with Count 1")
  end
  local image = images[1]
  local dictionary = image.object.dictionary
  local width = tonumber(dictionary:match("/Width%s+(%d+)"))
  local height = tonumber(dictionary:match("/Height%s+(%d+)"))
  if not (width and height and width > 0 and height > 0) then
    return unsupported("invalid JPX image dimensions")
  end
  if not (dictionary:match("/ColorSpace%s*/DeviceRGB") and dictionary:match("/BitsPerComponent%s+8")) then
    return unsupported("the JPX image must be DeviceRGB 8 bits")
  end
  local mask_key = ref_key(dictionary, "/SMask")
  local mask = mask_key and objects[mask_key]
  if not (mask) then
    return unsupported("the SMask indirect object is missing")
  end
  local mask_dictionary = mask.dictionary or ""
  if not (mask_dictionary:match("/Subtype%s*/Image") and mask_dictionary:match("/ColorSpace%s*/DeviceGray") and mask_dictionary:match("/BitsPerComponent%s+8") and mask_dictionary:match("/Filter%s*/FlateDecode")) then
    return unsupported("the SMask must be a gray 8-bit FlateDecode image")
  end
  local mask_width = tonumber(mask_dictionary:match("/Width%s+(%d+)"))
  local mask_height = tonumber(mask_dictionary:match("/Height%s+(%d+)"))
  if not (mask_width == width and mask_height == height) then
    return unsupported("the SMask dimensions differ from the JPX image")
  end
  if not (mask_dictionary:match("/DecodeParms%s*<<") and mask_dictionary:match("/Predictor%s+15") and mask_dictionary:match("/Colors%s+1") and mask_dictionary:match("/BitsPerComponent%s+8") and mask_dictionary:match("/Columns%s+" .. width)) then
    return unsupported("the SMask must use PNG predictor 15, one color and 8 bits")
  end
  if not (mask.stream) then
    return unsupported("the SMask stream is missing")
  end
  local page = pages[1]
  local page_dictionary = page.dictionary or ""
  local media_width, media_height = page_dictionary:match("/MediaBox%s*%[%s*0%s+0%s+([%d%.]+)%s+([%d%.]+)%s*%]")
  if not (tonumber(media_width) == width and tonumber(media_height) == height) then
    return unsupported("the page MediaBox must start at 0 0 and match the image")
  end
  local xobject_name, xobject_number, xobject_generation = page_dictionary:match("/XObject%s*<<%s*/([^%s/]+)%s+(%d+)%s+(%d+)%s+R")
  if not (xobject_name) then
    return unsupported("the page must directly reference its XObject image")
  end
  if not (xobject_number .. " " .. xobject_generation == image.key) then
    return unsupported("the page XObject is not the JPX image")
  end
  local contents_key = ref_key(page_dictionary, "/Contents")
  local contents = contents_key and objects[contents_key]
  if not (contents and contents.stream) then
    return unsupported("the page content must be a direct stream reference")
  end
  local a, b, c, d, e, f, name = contents.stream:match("^%s*q%s+(%S+)%s+(%S+)%s+(%S+)%s+(%S+)%s+(%S+)%s+(%S+)%s+cm%s+/([^%s]+)%s+Do%s+Q%s*$")
  if not (a) then
    return unsupported("the page content must draw the image over the whole MediaBox")
  end
  if not (tonumber(a) == width and tonumber(d) == height and tonumber(b) == 0 and tonumber(c) == 0 and tonumber(e) == 0 and tonumber(f) == 0 and name == xobject_name) then
    return unsupported("the page image transform is not the identity/full-page transform")
  end
  return {
    width = width,
    height = height,
    image = image.object,
    mask = mask
  }
end
local size
size = function(data)
  local info, err = inspect_pdf(data)
  if not (info) then
    return nil, err
  end
  return {
    width = info.width,
    height = info.height
  }
end
local decode
decode = function(data, mask_options)
  local info, err = inspect_pdf(data)
  if not (info) then
    return nil, err
  end
  local ok, zlib = pcall(require, "zlib")
  if not (ok) then
    return nil, "zlib unavailable: " .. tostring(zlib)
  end
  local inflate = zlib.inflate()
  local raw, inflated = inflate(info.mask.stream, "finish")
  if not (inflated and raw) then
    return nil, "corrupt PDF SMask data"
  end
  local threshold = mask_options and mask_options.threshold or 128
  local opening = mask_options and mask_options.opening or 0
  if not (opening and opening > 0) then
    local rows_mask = { }
    local rightmosts = { }
    local rows_err
    ok, rows_err = gabc_util.each_unfiltered_line(raw, info.height, info.width, 1, function(line, y)
      local sparse = { }
      local rightmost = 0
      for x = info.width, 1, -1 do
        if line[x] >= threshold then
          sparse[x] = true
          rightmost = x
          break
        end
      end
      rows_mask[y] = sparse
      rightmosts[y] = rightmost
    end)
    if not (ok) then
      return nil, rows_err
    end
    return {
      width = info.width,
      height = info.height,
      rows = rows_mask,
      rightmosts = rightmosts
    }
  end
  local rows, rows_err = gabc_util.unfilter_png(raw, info.height, info.width, 1)
  if not (rows) then
    return nil, rows_err
  end
  local coverage = { }
  for y = 1, info.height do
    local line = { }
    for x = 1, info.width do
      line[x] = rows[y][x] or 0
    end
    coverage[y] = line
  end
  local mask = require("gabc_dropcap").mask_from_coverage(coverage, info.width, info.height, threshold)
  local rows_mask = mask.rows
  if opening and opening > 0 then
    rows_mask = gabc_util.open_mask(rows_mask, info.width, info.height, opening * info.height)
  end
  return {
    width = info.width,
    height = info.height,
    rows = rows_mask
  }
end
M.SIGNATURE = SIGNATURE
M.inspect = inspect_pdf
M.size = size
M.decode = decode
return M
