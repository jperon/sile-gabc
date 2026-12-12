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

Drawing = require "exsurge.drawing"
DropCapImage = Drawing.DropCapImage
Annotation = Drawing.Annotation
Annotations = Drawing.Annotations
QuickSvg = Drawing.QuickSvg

state = {
   scale: 1
   x: { value: 0, unit: "staff" }
   y: { value: 0, unit: "staff" }
   left: 0 -- left overflow of the drawn image, in SVG units
   center: nil -- horizontal centre of the drawn image, in SVG units
   image: nil -- drawn image geometry in its SVG group, in SVG units
}

is_ink = (value) ->
   if type(value) == "number"
      return value > 0
   elseif type(value) == "string"
      return value != "" and value != "." and value != " "
   return value and true or false

row_rightmost = (row, width) ->
   return 0 unless row
   for x = width, 1, -1
      return x if is_ink row[x]
   return 0

resolve = (spec, base, staff_interval) ->
   return 0 unless spec
   value = spec.value or 0
   if spec.unit == "fraction"
      return value * (base or 0)
   elseif spec.unit == "svg"
      return value
   return value * (staff_interval or 0)

draw_geometry = (self) ->
   scale = self.sileScale or 1
   {
      scale: scale
      width: self.bounds.width * scale
      height: self.bounds.height * scale
      origin: self.origin.y * scale
      left: self.padding +
         resolve(self.sileX, self.bounds.width * scale, self.sileStaffInterval)
      yoffset: resolve(self.sileY, self.bounds.height * scale, self.sileStaffInterval)
   }

original_init = DropCapImage.init
DropCapImage.init = (self, ctxt, text, source_index) ->
   original_init self, ctxt, text, source_index
   self.sileScale = state.scale or 1
   self.sileX = state.x
   self.sileY = state.y
   self.sileStaffInterval = ctxt.staffInterval or 0

-- The drawn image is shifted, never the layout box: bounds and origin keep
-- the values the engine fitted to the lines, so the line breaking and the
-- number of systems covered do not change.
DropCapImage.updateIndents = (self) ->
   geometry = draw_geometry self
   key = table.concat {
      geometry.height, self.linesBeside, self.margin,
      geometry.scale, geometry.left, geometry.yoffset,
   }, "|"
   return if self.indentsKey == key
   self.indentsKey = key
   self.lineIndents = {}
   return unless self.image and self.image.rows and geometry.height > 0
   image_height = self.image.height or #self.image.rows
   return if image_height <= 0
   image_width = self.image.width or (self.image.rows[1] and #self.image.rows[1]) or 0
   image_scale = geometry.height / image_height
   lines = self.linesBeside or 1
   band = image_height / lines
   -- A positive y offset moves the image down: the line bands then sit
   -- higher in the image.
   shift = geometry.yoffset / image_scale
   -- The systems are not guaranteed to be evenly spaced inside the image:
   -- widen each band a little so a line whose extent crosses a boundary
   -- still clears the ink of the neighbouring band.
   overlap = band * 0.1
   state.left = math.max(state.left, -geometry.left)
   for band_index = 1, lines
      lower = (band_index - 1) * band - shift - overlap
      upper = band_index * band - shift + overlap
      y0 = math.max(1, math.floor(lower) + 1)
      y1 = math.min(image_height, math.ceil(upper))
      -- Below the last covered line no band exists: keep every remaining
      -- row so the last line clears the bottom of the image.
      if band_index == lines
         y1 = image_height
      rightmost = 0
      for y = y0, y1
         x = row_rightmost self.image.rows[y], image_width
         if x > rightmost
            rightmost = x
      if rightmost > 0
         -- Indent from the system's left edge: image left, ink width,
         -- margin. Clamped at 0: text never starts left of the frame.
         self.lineIndents[band_index] = math.max(0, geometry.left + rightmost * image_scale + self.margin)
      else
         self.lineIndents[band_index] = 0

DropCapImage.createSvgFragment = (self, _ctxt) ->
   return "" unless self.image and self.image.href and self.bounds.width > 0
   geometry = draw_geometry self
   state.left = math.max(state.left, -geometry.left)
   state.center = geometry.left + geometry.width / 2
   state.image = {
      x: geometry.left
      y: self.bounds.y - geometry.origin + geometry.yoffset
      width: geometry.width
      height: geometry.height
   }
   attributes = {
      { "x", geometry.left }
      { "y", self.bounds.y - geometry.origin + geometry.yoffset }
      { "width", geometry.width }
      { "height", geometry.height }
      { "xlink:href", self.image.href }
      { "class", "dropCapImage" }
   }
   QuickSvg.createFragment "image", attributes, ""

-- The engine groups several annotation lines (e.g. "Intr" and "5") in an
-- Annotations element whose bounds are the placement of the whole group.
-- The first system draws each annotation on its own instead of calling
-- Annotations.createSvgFragment, so that placement is never applied and the
-- lines end up at the SVG origin, stacked from there. Link each annotation
-- to its group so the offset can be applied at drawing time, as
-- Annotations.updateBounds does.
original_annotations_init = Annotations.init
Annotations.init = (self, ctxt, ...) ->
   original_annotations_init self, ctxt, ...
   for i = 1, #self.annotations
      self.annotations[i].sileAnnotations = self

-- Centre the mode annotation over the initial as drawn, above it:
-- - for a group, first apply the group offset the engine computed (centred
--   over the initial box), keeping the stacked line offsets;
-- - for an image drop cap, centre over the image as drawn instead of its
--   layout box, which ignores initialscale and initialxoffset.
-- The annotation is drawn after the drop cap in the first system, so the
-- geometry above is known here.
original_annotation_fragment = Annotation.createSvgFragment
Annotation.createSvgFragment = (self, ctxt) ->
   x, y = self.bounds.x, self.bounds.y
   group = self.sileAnnotations
   if group
      self.bounds.x = x + group.bounds.x
      self.bounds.y = y + group.bounds.y
   if state.center != nil
      self.bounds.x = state.center
   -- The annotation may reach further left than the initial.
   state.left = math.max(state.left, self.bounds.width / 2 - self.bounds.x)
   fragment = original_annotation_fragment self, ctxt
   self.bounds.x = x
   self.bounds.y = y
   fragment

{
   configure: (options) ->
      state.scale = options and options.scale or 1
      state.x = (options and options.x) or { value: 0, unit: "staff" }
      state.y = (options and options.y) or { value: 0, unit: "staff" }
      state.left = 0
      state.center = nil
      state.image = nil
   image_geometry: ->
      state.image
   left_overflow: ->
      state.left
   reset: ->
      state.scale = 1
      state.x = { value: 0, unit: "staff" }
      state.y = { value: 0, unit: "staff" }
      state.left = 0
      state.center = nil
      state.image = nil
   _private: { :is_ink, :row_rightmost, :resolve, :draw_geometry }
}
