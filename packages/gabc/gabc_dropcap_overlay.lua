local Drawing = require("exsurge.drawing")
local DropCapImage = Drawing.DropCapImage
local Annotation = Drawing.Annotation
local Annotations = Drawing.Annotations
local QuickSvg = Drawing.QuickSvg
local state = {
  scale = 1,
  x = {
    value = 0,
    unit = "staff"
  },
  y = {
    value = 0,
    unit = "staff"
  },
  left = 0,
  center = nil,
  image = nil
}
local is_ink
is_ink = function(value)
  if type(value) == "number" then
    return value > 0
  elseif type(value) == "string" then
    return value ~= "" and value ~= "." and value ~= " "
  end
  return value and true or false
end
local row_rightmost
row_rightmost = function(row, width)
  if not (row) then
    return 0
  end
  for x = width, 1, -1 do
    if is_ink(row[x]) then
      return x
    end
  end
  return 0
end
local resolve
resolve = function(spec, base, staff_interval)
  if not (spec) then
    return 0
  end
  local value = spec.value or 0
  if spec.unit == "fraction" then
    return value * (base or 0)
  elseif spec.unit == "svg" then
    return value
  end
  return value * (staff_interval or 0)
end
local draw_geometry
draw_geometry = function(self)
  local scale = self.sileScale or 1
  return {
    scale = scale,
    width = self.bounds.width * scale,
    height = self.bounds.height * scale,
    origin = self.origin.y * scale,
    left = self.padding + resolve(self.sileX, self.bounds.width * scale, self.sileStaffInterval),
    yoffset = resolve(self.sileY, self.bounds.height * scale, self.sileStaffInterval)
  }
end
local original_init = DropCapImage.init
DropCapImage.init = function(self, ctxt, text, source_index)
  original_init(self, ctxt, text, source_index)
  self.sileScale = state.scale or 1
  self.sileX = state.x
  self.sileY = state.y
  self.sileStaffInterval = ctxt.staffInterval or 0
end
DropCapImage.updateIndents = function(self)
  local geometry = draw_geometry(self)
  local key = table.concat({
    geometry.height,
    self.linesBeside,
    self.margin,
    geometry.scale,
    geometry.left,
    geometry.yoffset
  }, "|")
  if self.indentsKey == key then
    return 
  end
  self.indentsKey = key
  self.lineIndents = { }
  if not (self.image and self.image.rows and geometry.height > 0) then
    return 
  end
  local image_height = self.image.height or #self.image.rows
  if image_height <= 0 then
    return 
  end
  local image_width = self.image.width or (self.image.rows[1] and #self.image.rows[1]) or 0
  local image_scale = geometry.height / image_height
  local lines = self.linesBeside or 1
  local band = image_height / lines
  local shift = geometry.yoffset / image_scale
  local overlap = band * 0.1
  state.left = math.max(state.left, -geometry.left)
  for band_index = 1, lines do
    local lower = (band_index - 1) * band - shift - overlap
    local upper = band_index * band - shift + overlap
    local y0 = math.max(1, math.floor(lower) + 1)
    local y1 = math.min(image_height, math.ceil(upper))
    if band_index == lines then
      y1 = image_height
    end
    local rightmost = 0
    for y = y0, y1 do
      local x = row_rightmost(self.image.rows[y], image_width)
      if x > rightmost then
        rightmost = x
      end
    end
    if rightmost > 0 then
      self.lineIndents[band_index] = math.max(0, geometry.left + rightmost * image_scale + self.margin)
    else
      self.lineIndents[band_index] = 0
    end
  end
end
DropCapImage.createSvgFragment = function(self, _ctxt)
  if not (self.image and self.image.href and self.bounds.width > 0) then
    return ""
  end
  local geometry = draw_geometry(self)
  state.left = math.max(state.left, -geometry.left)
  state.center = geometry.left + geometry.width / 2
  state.image = {
    x = geometry.left,
    y = self.bounds.y - geometry.origin + geometry.yoffset,
    width = geometry.width,
    height = geometry.height
  }
  local attributes = {
    {
      "x",
      geometry.left
    },
    {
      "y",
      self.bounds.y - geometry.origin + geometry.yoffset
    },
    {
      "width",
      geometry.width
    },
    {
      "height",
      geometry.height
    },
    {
      "xlink:href",
      self.image.href
    },
    {
      "class",
      "dropCapImage"
    }
  }
  return QuickSvg.createFragment("image", attributes, "")
end
local original_annotations_init = Annotations.init
Annotations.init = function(self, ctxt, ...)
  original_annotations_init(self, ctxt, ...)
  for i = 1, #self.annotations do
    self.annotations[i].sileAnnotations = self
  end
end
local original_annotation_fragment = Annotation.createSvgFragment
Annotation.createSvgFragment = function(self, ctxt)
  local x, y = self.bounds.x, self.bounds.y
  local group = self.sileAnnotations
  if group then
    self.bounds.x = x + group.bounds.x
    self.bounds.y = y + group.bounds.y
  end
  if state.center ~= nil then
    self.bounds.x = state.center
  end
  state.left = math.max(state.left, self.bounds.width / 2 - self.bounds.x)
  local fragment = original_annotation_fragment(self, ctxt)
  self.bounds.x = x
  self.bounds.y = y
  return fragment
end
return {
  configure = function(options)
    state.scale = options and options.scale or 1
    state.x = (options and options.x) or {
      value = 0,
      unit = "staff"
    }
    state.y = (options and options.y) or {
      value = 0,
      unit = "staff"
    }
    state.left = 0
    state.center = nil
    state.image = nil
  end,
  image_geometry = function()
    return state.image
  end,
  left_overflow = function()
    return state.left
  end,
  reset = function()
    state.scale = 1
    state.x = {
      value = 0,
      unit = "staff"
    }
    state.y = {
      value = 0,
      unit = "staff"
    }
    state.left = 0
    state.center = nil
    state.image = nil
  end,
  _private = {
    is_ink = is_ink,
    row_rightmost = row_rightmost,
    resolve = resolve,
    draw_geometry = draw_geometry
  }
}
