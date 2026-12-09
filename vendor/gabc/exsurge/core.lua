local oop = require("exsurge.oop")
local js = require("exsurge.js")
local Units = {
  DeviceIndepenedent = 0,
  Centimeters = 1,
  Millimeters = 2,
  Inches = 3,
  DIU_PER_INCH = 96,
  DIU_PER_CENTIMETER = 96 / 2.54
}
Units.ToDeviceIndependent = function(n, inputUnits)
  local _exp_0 = inputUnits
  if Units.Centimeters == _exp_0 then
    return n * Units.DIU_PER_CENTIMETER
  elseif Units.Millimeters == _exp_0 then
    return n * Units.DIU_PER_CENTIMETER / 10
  elseif Units.Inches == _exp_0 then
    return n * Units.DIU_PER_INCH
  else
    return n
  end
end
Units.FromDeviceIndependent = function(n, outputUnits)
  local _exp_0 = outputUnits
  if Units.Centimeters == _exp_0 then
    return n / Units.DIU_PER_CENTIMETER
  elseif Units.Millimeters == _exp_0 then
    return n / Units.DIU_PER_CENTIMETER * 10
  elseif Units.Inches == _exp_0 then
    return n / Units.DIU_PER_INCH
  else
    return n
  end
end
Units.StringToUnitsType = function(s)
  local _exp_0 = js.lower(s)
  if "in" == _exp_0 or "inches" == _exp_0 then
    return Units.Inches
  elseif "cm" == _exp_0 or "centimeters" == _exp_0 then
    return Units.Centimeters
  elseif "mm" == _exp_0 or "millimeters" == _exp_0 then
    return Units.Millimeters
  elseif "di" == _exp_0 or "device-independent" == _exp_0 then
    return Units.DeviceIndepenedent
  else
    return Units.DeviceIndepenedent
  end
end
Units.UnitsTypeToString = function(units)
  local _exp_0 = units
  if Units.Inches == _exp_0 then
    return "in"
  elseif Units.Centimeters == _exp_0 then
    return "cm"
  elseif Units.Millimeters == _exp_0 then
    return "mm"
  elseif Units.DeviceIndepenedent == _exp_0 then
    return "device-independent"
  else
    return "device-independent"
  end
end
local DeviceIndependent
DeviceIndependent = function(n)
  return n
end
local Centimeters
Centimeters = function(n)
  return Units.ToDeviceIndependent(n, Units.Centimeters)
end
local Millimeters
Millimeters = function(n)
  return Units.ToDeviceIndependent(n, Units.Millimeters)
end
local Inches
Inches = function(n)
  return Units.ToDeviceIndependent(n, Units.Inches)
end
local ToCentimeters
ToCentimeters = function(n)
  return Units.FromDeviceIndependent(n, Units.Centimeters)
end
local ToMillimeters
ToMillimeters = function(n)
  return Units.FromDeviceIndependent(n, Units.Millimeters)
end
local ToInches
ToInches = function(n)
  return Units.FromDeviceIndependent(n, Units.Inches)
end
local Point = oop.extend(nil, {
  init = function(self, x, y)
    if x ~= nil then
      self.x = x
    else
      self.x = 0
    end
    if y ~= nil then
      self.y = y
    else
      self.y = 0
    end
  end,
  clone = function(self)
    return getmetatable(self).new(self.x, self.y)
  end,
  equals = function(self, point)
    return self.x == point.x and self.y == point.y
  end
})
local Rect = oop.extend(nil, {
  x = nil,
  y = nil,
  width = nil,
  height = nil,
  init = function(self, x, y, width, height)
    if x ~= nil then
      self.x = x
    else
      self.x = math.huge
    end
    if y ~= nil then
      self.y = y
    else
      self.y = math.huge
    end
    if width ~= nil then
      self.width = width
    else
      self.width = -math.huge
    end
    if height ~= nil then
      self.height = height
    else
      self.height = -math.huge
    end
  end,
  clone = function(self)
    return getmetatable(self).new(self.x, self.y, self.width, self.height)
  end,
  isEmpty = function(self)
    return self.x == math.huge and self.y == math.huge and self.width == -math.huge and self.height == -math.huge
  end,
  right = function(self)
    return self.x + self.width
  end,
  bottom = function(self)
    return self.y + self.height
  end,
  equals = function(self, rect)
    return self.x == rect.x and self.y == rect.y and self.width == rect.width and self.height == rect.height
  end,
  contains = function(self, other)
    if js.isa(other, Point) then
      return other.x >= self.x and other.x <= self.x + self.width and other.y >= self.y and other.y <= self.y + self.height
    else
      return self.x <= other.x and self.x + self.width >= other.x + other.width and self.y <= other.y and self.y + self.height >= other.y + other.height
    end
  end,
  union = function(self, rect)
    return self:unionWith(rect.x, rect.y, rect.width, rect.height)
  end,
  unionWith = function(self, x, y, width, height)
    local right = math.max(self.x + self.width, x + width)
    local bottom = math.max(self.y + self.height, y + height)
    self.x = math.min(self.x, x)
    self.y = math.min(self.y, y)
    self.width = right - self.x
    self.height = bottom - self.y
  end
})
local Margins = oop.extend(nil, {
  init = function(self, left, top, right, bottom)
    if left ~= nil then
      self.left = left
    else
      self.left = 0
    end
    if top ~= nil then
      self.top = top
    else
      self.top = 0
    end
    if right ~= nil then
      self.right = right
    else
      self.right = 0
    end
    if bottom ~= nil then
      self.bottom = bottom
    else
      self.bottom = 0
    end
  end,
  clone = function(self)
    return getmetatable(self).new(self.left, self.top, self.right, self.bottom)
  end,
  equals = function(self, margins)
    return self.left == margins.left and self.top == margins.top and self.right == margins.right and self.bottom == margins.bottom
  end
})
local Size = oop.extend(nil, {
  init = function(self, width, height)
    if width ~= nil then
      self.width = width
    else
      self.width = 0
    end
    if height ~= nil then
      self.height = height
    else
      self.height = 0
    end
  end,
  clone = function(self)
    return getmetatable(self).new(self.width, self.height)
  end,
  equals = function(self, size)
    return self.width == size.width and self.height == size.height
  end
})
local Step = {
  Do = 0,
  Du = 1,
  Re = 2,
  Me = 3,
  Mi = 4,
  Fa = 5,
  Fu = 6,
  So = 7,
  La = 9,
  Te = 10,
  Ti = 11
}
local __StepToStaffPosition = {
  0,
  0,
  1,
  1,
  2,
  3,
  3,
  4,
  4,
  5,
  6,
  6
}
local __StaffOffsetToStep = {
  Step.Do,
  Step.Re,
  Step.Mi,
  Step.Fa,
  Step.So,
  Step.La,
  Step.Ti
}
local Pitch = oop.extend(nil, {
  init = function(self, step, octave)
    if octave == nil then
      octave = math.floor(step / 12)
      step = js.jsmod(step, 12)
    end
    self.step = step
    self.octave = octave
  end,
  toInt = function(self)
    return self.octave * 12 + self.step
  end,
  transpose = function(self, step)
    return getmetatable(self).new(self:toInt() + step)
  end,
  isHigherThan = function(self, pitch)
    return self:toInt() > pitch:toInt()
  end,
  isLowerThan = function(self, pitch)
    return self:toInt() < pitch:toInt()
  end,
  equals = function(self, pitch)
    return self:toInt() == pitch:toInt()
  end
})
Pitch.stepToStaffOffset = function(step)
  return __StepToStaffPosition[step + 1]
end
Pitch.staffOffsetToStep = function(offset)
  local n = #__StaffOffsetToStep
  while offset < 0 do
    offset = n + offset
  end
  return __StaffOffsetToStep[js.jsmod(offset, n) + 1]
end
local generateRandomGuid
generateRandomGuid = function()
  local s4
  s4 = function()
    local floor = math.floor((1 + math.random()) * 0x10000)
    local s = string.format("%x", floor)
    return s:sub(2)
  end
  return s4() .. s4()
end
local getCssForProperties
getCssForProperties = function(properties)
  local out = { }
  local entries = properties
  if properties.entries then
    entries = properties.entries
  end
  for _index_0 = 1, #entries do
    local entry = entries[_index_0]
    local key = entry[1]
    local val = entry[2]
    if key and js.truthy(val) and key ~= "class" then
      out[#out + 1] = tostring(key) .. ": " .. tostring(js.jsstring(val)) .. ";"
    end
  end
  return table.concat(out)
end
return {
  Units = Units,
  DeviceIndependent = DeviceIndependent,
  Centimeters = Centimeters,
  Millimeters = Millimeters,
  Inches = Inches,
  ToCentimeters = ToCentimeters,
  ToMillimeters = ToMillimeters,
  ToInches = ToInches,
  Point = Point,
  Rect = Rect,
  Margins = Margins,
  Size = Size,
  Step = Step,
  Pitch = Pitch,
  generateRandomGuid = generateRandomGuid,
  getCssForProperties = getCssForProperties
}
