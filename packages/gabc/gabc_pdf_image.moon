-- Lettrines PDF produites par graduale/src/lettrines.moon.
--
-- Un PDF de lettrine est une page unique dont le contenu dessine une image
-- JPX RGB sur toute la MediaBox. L'image a un SMask gris 8 bits, FlateDecode
-- avec le prédicteur PNG 15. Ce module lit uniquement cette structure : il
-- ne prétend pas analyser un PDF arbitraire. Le dessin reste confié à
-- libtexpdf, qui reçoit le PDF complet ; ici on ne décode que son masque et
-- ses dimensions pour le moteur et le cache.

gabc_util = require "gabc_util"

M = {}

SIGNATURE = "%PDF-"

-- Read the indirect objects with direct /Length streams. Binary streams are
-- skipped by their declared length, so byte sequences such as "endobj" in a
-- JP2 payload cannot confuse the scanner. Incremental PDFs, object streams,
-- indirect lengths and other PDF constructions are deliberately rejected.
read_objects = (data) ->
   return nil, "not a PDF" unless data\sub(1, #SIGNATURE) == SIGNATURE
   objects = {}
   position = 1
   while true
      first, last, number, generation = data\find "(%d+)%s+(%d+)%s+obj%s*", position
      break unless first
      content = last + 1
      stream_at, stream_last = data\find "stream", content, true
      end_at = data\find "endobj", content, true
      return nil, "unterminated PDF object" unless end_at
      if stream_at and stream_at < end_at
         dictionary = data\sub content, stream_at - 1
         length = tonumber(dictionary\match "/Length%s+(%d+)")
         return nil, "unsupported PDF stream length" unless length and length > 0
         stream_start = stream_last + 1
         eol = data\sub stream_start, stream_start
         if eol == "\r"
            stream_start += if data\sub(stream_start + 1, stream_start + 1) == "\n" then 2 else 1
         elseif eol == "\n"
            stream_start += 1
         else
            return nil, "PDF stream without an end-of-line"
         stream_end = stream_start + length - 1
         return nil, "truncated PDF stream" if stream_end > #data
         endstream_at = data\find "endstream", stream_end + 1, true
         return nil, "truncated PDF stream" unless endstream_at
         end_at = data\find "endobj", endstream_at + 9, true
         return nil, "unterminated PDF stream object" unless end_at
         stream = data\sub stream_start, stream_end
         objects[number .. " " .. generation] = {
            number: tonumber number
            generation: tonumber generation
            dictionary: dictionary
            stream: stream
         }
         position = end_at + 6
      else
         objects[number .. " " .. generation] = {
            number: tonumber number
            generation: tonumber generation
            dictionary: data\sub content, end_at - 1
         }
         position = end_at + 6
   return nil, "no PDF indirect objects" if next(objects) == nil
   objects

unsupported = (message) ->
   nil, "unsupported drop-cap PDF: " .. message

ref_key = (dictionary, name) ->
   number, generation = dictionary\match name .. "%s+(%d+)%s+(%d+)%s+R"
   if number then number .. " " .. generation else nil

-- Inspect the small, deterministic PDF shape emitted by graduale. The returned
-- table keeps the image and mask objects for the mask decoder; `size` uses the
-- same inspection without inflating the mask.
inspect_pdf = (data) ->
   objects, err = read_objects data
   return nil, err unless objects
   images = {}
   pages = {}
   page_trees = {}
   for key, object in pairs objects
      dictionary = object.dictionary or ""
      if dictionary\match("/Subtype%s*/Image") and dictionary\match("/Filter%s*/JPXDecode") and dictionary\match("/SMask")
         images[#images + 1] = { key: key, object: object }
      if dictionary\match "/Type%s*/Page[^%w]"
         pages[#pages + 1] = object
      elseif dictionary\match("/Type%s*/Pages[^%w]") and dictionary\match("/Count%s+1")
         page_trees[#page_trees + 1] = object
   return unsupported "expected one JPX image with an SMask" unless #images == 1
   return unsupported "expected one page and one page tree with Count 1" unless #pages == 1 and #page_trees == 1

   image = images[1]
   dictionary = image.object.dictionary
   width = tonumber(dictionary\match "/Width%s+(%d+)")
   height = tonumber(dictionary\match "/Height%s+(%d+)")
   return unsupported "invalid JPX image dimensions" unless width and height and width > 0 and height > 0
   return unsupported "the JPX image must be DeviceRGB 8 bits" unless dictionary\match("/ColorSpace%s*/DeviceRGB") and dictionary\match("/BitsPerComponent%s+8")
   mask_key = ref_key dictionary, "/SMask"
   mask = mask_key and objects[mask_key]
   return unsupported "the SMask indirect object is missing" unless mask
   mask_dictionary = mask.dictionary or ""
   return unsupported "the SMask must be a gray 8-bit FlateDecode image" unless mask_dictionary\match("/Subtype%s*/Image") and mask_dictionary\match("/ColorSpace%s*/DeviceGray") and mask_dictionary\match("/BitsPerComponent%s+8") and mask_dictionary\match("/Filter%s*/FlateDecode")
   mask_width = tonumber(mask_dictionary\match "/Width%s+(%d+)")
   mask_height = tonumber(mask_dictionary\match "/Height%s+(%d+)")
   return unsupported "the SMask dimensions differ from the JPX image" unless mask_width == width and mask_height == height
   return unsupported "the SMask must use PNG predictor 15, one color and 8 bits" unless mask_dictionary\match("/DecodeParms%s*<<") and mask_dictionary\match("/Predictor%s+15") and mask_dictionary\match("/Colors%s+1") and mask_dictionary\match("/BitsPerComponent%s+8") and mask_dictionary\match("/Columns%s+" .. width)
   return unsupported "the SMask stream is missing" unless mask.stream

   page = pages[1]
   page_dictionary = page.dictionary or ""
   media_width, media_height = page_dictionary\match(
      "/MediaBox%s*%[%s*0%s+0%s+([%d%.]+)%s+([%d%.]+)%s*%]")
   return unsupported "the page MediaBox must start at 0 0 and match the image" unless tonumber(media_width) == width and tonumber(media_height) == height
   xobject_name, xobject_number, xobject_generation = page_dictionary\match(
      "/XObject%s*<<%s*/([^%s/]+)%s+(%d+)%s+(%d+)%s+R")
   return unsupported "the page must directly reference its XObject image" unless xobject_name
   return unsupported "the page XObject is not the JPX image" unless xobject_number .. " " .. xobject_generation == image.key
   contents_key = ref_key page_dictionary, "/Contents"
   contents = contents_key and objects[contents_key]
   return unsupported "the page content must be a direct stream reference" unless contents and contents.stream
   a, b, c, d, e, f, name = contents.stream\match(
      "^%s*q%s+(%S+)%s+(%S+)%s+(%S+)%s+(%S+)%s+(%S+)%s+(%S+)%s+cm%s+/([^%s]+)%s+Do%s+Q%s*$")
   return unsupported "the page content must draw the image over the whole MediaBox" unless a
   return unsupported "the page image transform is not the identity/full-page transform" unless tonumber(a) == width and tonumber(d) == height and tonumber(b) == 0 and tonumber(c) == 0 and tonumber(e) == 0 and tonumber(f) == 0 and name == xobject_name

   {
      width: width
      height: height
      image: image.object
      mask: mask
   }

size = (data) ->
   info, err = inspect_pdf data
   return nil, err unless info
   { width: info.width, height: info.height }

-- Decode the SMask scanlines. The stream already contains PNG predictor
-- bytes; zlib ships with SILE and unfilter_png is shared with PNG lettrines.
decode = (data, mask_options) ->
   info, err = inspect_pdf data
   return nil, err unless info
   ok, zlib = pcall require, "zlib"
   return nil, "zlib unavailable: " .. tostring(zlib) unless ok
   inflate = zlib.inflate!
   raw, inflated = inflate info.mask.stream, "finish"
   return nil, "corrupt PDF SMask data" unless inflated and raw
   threshold = mask_options and mask_options.threshold or 128
   opening = mask_options and mask_options.opening or 0
   -- Sans ouverture, le moteur ne lit du masque que le point d'encre le plus
   -- à droite de chaque ligne (band_rightmosts) : parcours au fil de l'eau
   -- et rangée creuse {[x] = true}, sans recopier les lignes pleines.
   unless opening and opening > 0
      rows_mask = {}
      rightmosts = {}
      ok, rows_err = gabc_util.each_unfiltered_line raw, info.height, info.width, 1, (line, y) ->
         sparse = {}
         rightmost = 0
         for x = info.width, 1, -1
            if line[x] >= threshold
               sparse[x] = true
               rightmost = x
               break
         rows_mask[y] = sparse
         rightmosts[y] = rightmost
      return nil, rows_err unless ok
      return {
         width: info.width
         height: info.height
         rows: rows_mask
         rightmosts: rightmosts
      }
   rows, rows_err = gabc_util.unfilter_png raw, info.height, info.width, 1
   return nil, rows_err unless rows
   coverage = {}
   for y = 1, info.height
      line = {}
      for x = 1, info.width
         line[x] = rows[y][x] or 0
      coverage[y] = line
   mask = require("gabc_dropcap").mask_from_coverage coverage, info.width, info.height, threshold
   rows_mask = mask.rows
   if opening and opening > 0
      rows_mask = gabc_util.open_mask rows_mask, info.width, info.height, opening * info.height
   {
      width: info.width
      height: info.height
      rows: rows_mask
   }

M.SIGNATURE = SIGNATURE
M.inspect = inspect_pdf
M.size = size
M.decode = decode
M
