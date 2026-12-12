-- SILE option helpers: settings lookup, numbers, scales, offsets and engine
-- dimensions. SILE and SU are global at call time (never captured at load),
-- so this module loads under bare LuaJIT in the specs; init.moon provides
-- the SILE globals at runtime.

-- SVG user units are CSS pixels (1 px = 1/96 in); SILE works in points
-- (1 pt = 1/72 in), hence the 96/72 factor.
SVG_PER_PT = 96 / 72 -- 1 pt = 4/3 SVG user unit

-- Named layout dimensions of the engine (exsurge/dimensions.moon).
dimension_defs = require("exsurge.dimensions").defs

option = (options, name) ->
   value = options[name]
   return value if value != nil
   SILE.settings\get("gabc." .. name)

number_option = (options, name, default) ->
   value = option options, name
   if value == nil or value == ""
      return default
   tonumber(value) or default

-- initialscale: a plain multiplier, also accepted as a percentage.
scale_option = (options) ->
   value = option options, "initialscale"
   if value == nil or value == ""
      return 1
   scale = nil
   if type(value) == "number"
      scale = value
   else
      text = tostring(value)\match "^%s*(.-)%s*$"
      number, unit = text\match "^([+-]?[%d.,]+)%s*(%%?)$"
      if not number
         SU.error "gabc: invalid initialscale value '" .. text .. "' (number or percentage)"
      scale = tonumber((number\gsub ",", "."))
      if unit == "%"
         scale = scale / 100
   if not scale or scale <= 0
      SU.error "gabc: initialscale must be positive"
   scale

-- initialxoffset / initialyoffset: a bare number is in staff intervals (like
-- the engine dimensions), a percentage is a fraction of the drawn image
-- width/height, and a SILE length (pt, mm, ...) is resolved by SILE and
-- converted to SVG user units (1 pt = 96/72 unit).
offset_option = (options, name) ->
   value = option options, name
   if value == nil or value == ""
      return { value: 0, unit: "staff" }
   if type(value) == "number"
      return { value: value, unit: "staff" }
   text = tostring(value)\match "^%s*(.-)%s*$"
   number, unit = text\match "^([+-]?[%d.,]+)%s*([%a%%]*)$"
   if number
      number = tonumber((number\gsub ",", "."))
      if unit == "%"
         return { value: number / 100, unit: "fraction" }
      elseif unit == "" or unit == "staff" or unit == "si"
         return { value: number, unit: "staff" }
      elseif SILE.types.unit[unit]
         ok, measurement = pcall SU.cast, "measurement", text
         if ok and measurement
            return { value: measurement\tonumber! * SVG_PER_PT, unit: "svg" }
   SU.error "gabc: invalid " .. name .. " value '" .. text ..
      "' (staff intervals, SILE length or percentage)"

-- Engine dimensions take their own units: staff intervals (bare number,
-- staff/si/em), TeX units (pt, mm, ...) or a percentage of the default.
-- SILE lengths are accepted too: for a length dimension, a value carrying a
-- SILE unit (pt, mm, in, %fw, ...) is resolved by SILE and handed to the
-- engine as PostScript points ("bp"), because SILE's pt is 1/72 in (a TeX
-- bp) while the engine's pt is a TeX point (1/72.27 in). Ratio dimensions
-- (staffsize, stafflinethickness, condensingtolerance) are multipliers: only
-- numbers and percentages make sense there.
dimension_value = (name, value, def) ->
   if type(value) == "number"
      return value
   text = tostring(value)\match "^%s*(.-)%s*$"
   if text == ""
      return nil
   number, unit = text\match "^([+-]?[%d.,]+)%s*([%a%%]*)$"
   is_percentage = number != nil and unit == "%"
   is_bare = number != nil and (unit == "" or is_percentage)
   if def.kind == "ratio"
      if is_bare
         return text
      SU.error "gabc: dimension " .. name .. " is a factor (number or percentage), not a length: '" .. text .. "'"
   if is_bare or (number and (unit == "staff" or unit == "si" or unit == "em"))
      return text
   -- Only hand simple SILE measurements to SILE: an unparsable string would
   -- print its own error before the engine gets to give the readable one, and
   -- TeX extended forms ("10 true pt") are the engine's business.
   if number and SILE.types.unit[unit]
      ok, measurement = pcall SU.cast, "measurement", text
      if ok and measurement
         return string.format "%.10gbp", measurement\tonumber!
   -- Not a SILE measurement: leave it to the engine for its readable error.
   text

-- The dimensions explicitly set for this block (nil when none is).
dimension_options = (options) ->
   values = {}
   for name, def in pairs dimension_defs
      value = option options, name
      if value != nil
         converted = dimension_value name, value, def
         if converted != nil
            values[name] = converted
   if next(values) == nil
      return nil
   values

{
   :SVG_PER_PT
   :option
   :number_option
   :scale_option
   :offset_option
   :dimension_value
   :dimension_options
}
