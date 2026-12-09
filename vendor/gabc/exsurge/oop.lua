local extend
extend = function(base, methods)
  local cls = { }
  for k, v in pairs(methods or { }) do
    cls[k] = v
  end
  cls.__index = cls
  cls.new = function(...)
    local instance = setmetatable({ }, cls)
    if instance.init then
      instance:init(...)
    end
    return instance
  end
  if base then
    setmetatable(cls, {
      __index = base
    })
  end
  return cls
end
return {
  extend = extend
}
