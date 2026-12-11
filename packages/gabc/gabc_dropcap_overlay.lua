-- sile-gabc: position and size options for the image drop cap, and the
-- placement of the annotation above it.
--
-- The engraver (vendor/gabc, submodule gabc-engine) lays the image out as a
-- box whose height is fitted to the lines it spans. It has no option for an
-- independent scale or for horizontal/vertical offsets. Rather than editing
-- the submodule, this module adjusts the vendored exsurge DropCapImage at
-- runtime (the Lua tables are plain tables): the layout box the engine fits
-- stays untouched, while the drawn image and the wrap indents use the scaled
-- and shifted geometry. The mask therefore follows the image that is really
-- drawn.
--
-- The annotation (mode, or the GABC "annotation" header lines) is adjusted
-- the same way: a group of annotation lines gets the offset the engine
-- computed but never applied when drawing them one by one, and an image drop
-- cap centres it over the drawn image.
--
-- Options are resolved by the package and handed over with configure():
--   scale: number (1 = engine size)
--   x, y:  { value = number, unit = "staff" | "svg" | "fraction" }
--          "staff"    = staff intervals (multiplied by ctxt.staffInterval)
--          "svg"      = SVG user units (1/96 in)
--          "fraction" = fraction of the drawn image width (x) / height (y)

local Drawing = require("exsurge.drawing")
local DropCapImage = Drawing.DropCapImage
local Annotation = Drawing.Annotation
local Annotations = Drawing.Annotations
local QuickSvg = Drawing.QuickSvg

local state = {
   scale = 1,
   x = { value = 0, unit = "staff" },
   y = { value = 0, unit = "staff" },
   left = 0, -- left overflow of the drawn image, in SVG units
   center = nil, -- horizontal centre of the drawn image, in SVG units
   image = nil, -- drawn image geometry in its SVG group, in SVG units
}

local function is_ink(value)
   if type(value) == "number" then
      return value > 0
   elseif type(value) == "string" then
      return value ~= "" and value ~= "." and value ~= " "
   end
   return value and true or false
end

local function row_rightmost(row, width)
   if not row then
      return 0
   end
   for x = width, 1, -1 do
      if is_ink(row[x]) then
         return x
      end
   end
   return 0
end

local function resolve(spec, base, staff_interval)
   if not spec then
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

local function draw_geometry(self)
   local scale = self.sileScale or 1
   return {
      scale = scale,
      width = self.bounds.width * scale,
      height = self.bounds.height * scale,
      origin = self.origin.y * scale,
      left = self.padding +
         resolve(self.sileX, self.bounds.width * scale, self.sileStaffInterval),
      yoffset = resolve(self.sileY, self.bounds.height * scale, self.sileStaffInterval),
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

-- The drawn image is shifted, never the layout box: bounds and origin keep
-- the values the engine fitted to the lines, so the line breaking and the
-- number of systems covered do not change.
DropCapImage.updateIndents = function(self)
   local geometry = draw_geometry(self)
   local key = table.concat({
      geometry.height, self.linesBeside, self.margin,
      geometry.scale, geometry.left, geometry.yoffset,
   }, "|")
   if self.indentsKey == key then
      return
   end
   self.indentsKey = key
   self.lineIndents = {}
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
   -- A positive y offset moves the image down: the line bands then sit
   -- higher in the image.
   local shift = geometry.yoffset / image_scale
   -- The systems are not guaranteed to be evenly spaced inside the image:
   -- widen each band a little so a line whose extent crosses a boundary
   -- still clears the ink of the neighbouring band.
   local overlap = band * 0.1
   state.left = math.max(state.left, -geometry.left)
   for band_index = 1, lines do
      local lower = (band_index - 1) * band - shift - overlap
      local upper = band_index * band - shift + overlap
      local y0 = math.max(1, math.floor(lower) + 1)
      local y1 = math.min(image_height, math.ceil(upper))
      -- Below the last covered line no band exists: keep every remaining
      -- row so the last line clears the bottom of the image.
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
         -- Indent from the system's left edge: image left, ink width,
         -- margin. Clamped at 0: text never starts left of the frame.
         self.lineIndents[band_index] =
            math.max(0, geometry.left + rightmost * image_scale + self.margin)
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
      height = geometry.height,
   }
   local attributes = {
      { "x", geometry.left },
      { "y", self.bounds.y - geometry.origin + geometry.yoffset },
      { "width", geometry.width },
      { "height", geometry.height },
      { "xlink:href", self.image.href },
      { "class", "dropCapImage" },
   }
   return QuickSvg.createFragment("image", attributes, "")
end

-- The engine groups several annotation lines (e.g. "Intr" and "5") in an
-- Annotations element whose bounds are the placement of the whole group.
-- The first system draws each annotation on its own instead of calling
-- Annotations.createSvgFragment, so that placement is never applied and the
-- lines end up at the SVG origin, stacked from there. Link each annotation
-- to its group so the offset can be applied at drawing time, as
-- Annotations.updateBounds does.
local original_annotations_init = Annotations.init
Annotations.init = function(self, ctxt, ...)
   original_annotations_init(self, ctxt, ...)
   for i = 1, #self.annotations do
      self.annotations[i].sileAnnotations = self
   end
end

-- Centre the mode annotation over the initial as drawn, above it:
-- - for a group, first apply the group offset the engine computed (centred
--   over the initial box), keeping the stacked line offsets;
-- - for an image drop cap, centre over the image as drawn instead of its
--   layout box, which ignores initialscale and initialxoffset.
-- The annotation is drawn after the drop cap in the first system, so the
-- geometry above is known here.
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
   -- The annotation may reach further left than the initial.
   state.left = math.max(state.left, self.bounds.width / 2 - self.bounds.x)
   local fragment = original_annotation_fragment(self, ctxt)
   self.bounds.x = x
   self.bounds.y = y
   return fragment
end

return {
   configure = function(options)
      state.scale = options and options.scale or 1
      state.x = (options and options.x) or { value = 0, unit = "staff" }
      state.y = (options and options.y) or { value = 0, unit = "staff" }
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
      state.x = { value = 0, unit = "staff" }
      state.y = { value = 0, unit = "staff" }
      state.left = 0
      state.center = nil
      state.image = nil
   end,
}
