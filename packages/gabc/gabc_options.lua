local SVG_PER_PT = 96 / 72
local dimension_defs = require("exsurge.dimensions").defs
local option
option = function(options, name)
  local value = options[name]
  if value ~= nil then
    return value
  end
  return SILE.settings:get("gabc." .. name)
end
local number_option
number_option = function(options, name, default)
  local value = option(options, name)
  if value == nil or value == "" then
    return default
  end
  return tonumber(value) or default
end
local scale_option
scale_option = function(options)
  local value = option(options, "initialscale")
  if value == nil or value == "" then
    return 1
  end
  local scale = nil
  if type(value) == "number" then
    scale = value
  else
    local text = tostring(value):match("^%s*(.-)%s*$")
    local number, unit = text:match("^([+-]?[%d.,]+)%s*(%%?)$")
    if not number then
      SU.error("gabc: invalid initialscale value '" .. text .. "' (number or percentage)")
    end
    scale = tonumber((number:gsub(",", ".")))
    if unit == "%" then
      scale = scale / 100
    end
  end
  if not scale or scale <= 0 then
    SU.error("gabc: initialscale must be positive")
  end
  return scale
end
local offset_option
offset_option = function(options, name)
  local value = option(options, name)
  if value == nil or value == "" then
    return {
      value = 0,
      unit = "staff"
    }
  end
  if type(value) == "number" then
    return {
      value = value,
      unit = "staff"
    }
  end
  local text = tostring(value):match("^%s*(.-)%s*$")
  local number, unit = text:match("^([+-]?[%d.,]+)%s*([%a%%]*)$")
  if number then
    number = tonumber((number:gsub(",", ".")))
    if unit == "%" then
      return {
        value = number / 100,
        unit = "fraction"
      }
    elseif unit == "" or unit == "staff" or unit == "si" then
      return {
        value = number,
        unit = "staff"
      }
    elseif SILE.types.unit[unit] then
      local ok, measurement = pcall(SU.cast, "measurement", text)
      if ok and measurement then
        return {
          value = measurement:tonumber() * SVG_PER_PT,
          unit = "svg"
        }
      end
    end
  end
  return SU.error("gabc: invalid " .. name .. " value '" .. text .. "' (staff intervals, SILE length or percentage)")
end
local dimension_value
dimension_value = function(name, value, def)
  if type(value) == "number" then
    return value
  end
  local text = tostring(value):match("^%s*(.-)%s*$")
  if text == "" then
    return nil
  end
  local number, unit = text:match("^([+-]?[%d.,]+)%s*([%a%%]*)$")
  local is_percentage = number ~= nil and unit == "%"
  local is_bare = number ~= nil and (unit == "" or is_percentage)
  if def.kind == "ratio" then
    if is_bare then
      return text
    end
    SU.error("gabc: dimension " .. name .. " is a factor (number or percentage), not a length: '" .. text .. "'")
  end
  if is_bare or (number and (unit == "staff" or unit == "si" or unit == "em")) then
    return text
  end
  if number and SILE.types.unit[unit] then
    local ok, measurement = pcall(SU.cast, "measurement", text)
    if ok and measurement then
      return string.format("%.10gbp", measurement:tonumber())
    end
  end
  return text
end
local dimension_options
dimension_options = function(options)
  local values = { }
  for name, def in pairs(dimension_defs) do
    local value = option(options, name)
    if value ~= nil then
      local converted = dimension_value(name, value, def)
      if converted ~= nil then
        values[name] = converted
      end
    end
  end
  if next(values) == nil then
    return nil
  end
  return values
end
return {
  SVG_PER_PT = SVG_PER_PT,
  option = option,
  number_option = number_option,
  scale_option = scale_option,
  offset_option = offset_option,
  dimension_value = dimension_value,
  dimension_options = dimension_options
}
