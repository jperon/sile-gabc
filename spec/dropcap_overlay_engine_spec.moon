-- gabc_dropcap_overlay on the real engine: the DropCapImage, Annotation and
-- Annotations methods it patches run inside tiny engravings of the vendored
-- engine. The engine loads under bare LuaJIT (tools/check-vendor.moon does the
-- same); the host image decoder is a fake, since gabc_env.load_image is an
-- injected dependency and the overlay only needs { width, height, rows, href }.

overlay = require "gabc_dropcap_overlay"
drawing = require "exsurge.drawing"
engine = require "gabc_engine"
deps = require "gabc_pure"

DropCapImage = drawing.DropCapImage
Annotations = drawing.Annotations

-- The last DropCapImage (and its context) built by the engine, so the spec
-- can check the geometry the patched methods computed.
last_dropcap = nil
last_ctxt = nil
original_dropcap_init = DropCapImage.init
DropCapImage.init = (self, ctxt, text, source_index) ->
   original_dropcap_init self, ctxt, text, source_index
   last_dropcap = self
   last_ctxt = ctxt

last_annotations = nil
original_annotations_init = Annotations.init
Annotations.init = (self, ctxt, ...) ->
   original_annotations_init self, ctxt, ...
   last_annotations = self

-- 4x6 ink mask: two inked columns in the top two rows only, so the first line
-- band (rows 1-4) sees ink at x = 2 and the second band (rows 3-6) sees none.
ink_rows = {
   { true, true, false, false }
   { true, true, false, false }
   { false, false, false, false }
   { false, false, false, false }
   { false, false, false, false }
   { false, false, false, false }
}

make_image = (kind) ->
   rows = if kind == "zero" or kind == "norows" then {} else ink_rows
   height = if kind == "zero" then 0 else 6
   { width: 4, height: height, rows: rows, href: "data:image/png;base64,QUJD" }

deps.load_image = (source) -> make_image source
require("gabc_env").set deps

source = "name: Test;\n%%\n(c4) Ký(f)ri(g)e(gh) (::)\n"

-- Engrave one tiny score with the overlay configured, then restore the
-- overlay state and report what the patched methods recorded.
render = (gabc, overlay_options, render_options) ->
   last_dropcap = nil
   last_ctxt = nil
   last_annotations = nil
   overlay.configure overlay_options
   svg, systems, err = engine.render gabc or source, 500, render_options or {}
   result = {
      svg: svg
      systems: systems
      err: err
      geometry: overlay.image_geometry!
      left: overlay.left_overflow!
      dropcap: last_dropcap
      ctxt: last_ctxt
      annotations: last_annotations
   }
   overlay.reset!
   assert.is_nil err
   result

close = (actual, expected) ->
   assert.is_true math.abs(actual - expected) < 1e-9,
      "expected #{actual} to be #{expected}"

describe "gabc_dropcap_overlay on the real engine", ->
   it "draws the image at its scaled and shifted geometry", ->
      result = render source,
         { scale: 2, x: { value: 1, unit: "staff" }, y: { value: 0.5, unit: "fraction" } },
         { dropCapImage: "ink", dropCapLines: 2, mode: "1" }
      dropcap = result.dropcap
      geometry = result.geometry
      assert.is_not_nil dropcap
      assert.is_not_nil geometry
      assert.are.equal 2, dropcap.sileScale
      assert.are.equal dropcap.bounds.width * 2, geometry.width
      assert.are.equal dropcap.bounds.height * 2, geometry.height
      assert.are.equal dropcap.padding + result.ctxt.staffInterval, geometry.x
      assert.are.equal dropcap.bounds.y - dropcap.origin.y * 2 + dropcap.bounds.height,
         geometry.y
      -- The SVG image carries the drawn geometry, not the layout box.
      x, y, width, height, href = result.svg\match(
         '<image x="([^"]+)" y="([^"]+)" width="([^"]+)" height="([^"]+)" xlink:href="([^"]*)"')
      assert.is_not_nil x
      close tonumber(x), geometry.x
      close tonumber(y), geometry.y
      close tonumber(width), geometry.width
      close tonumber(height), geometry.height
      assert.are.equal "data:image/png;base64,QUJD", href
      assert.is_not_nil result.svg\find 'class="dropCapImage"', 1, true
      -- The mode annotation is centred over the drawn image.
      annotation_x = tonumber result.svg\match '<text x="([^"]+)" y="[^"]+" class="annotation"'
      assert.is_not_nil annotation_x
      close annotation_x, geometry.x + geometry.width / 2

   it "indents each line band from the ink contour", ->
      result = render source, { scale: 2 }, { dropCapImage: "ink", dropCapLines: 2 }
      dropcap = result.dropcap
      geometry = result.geometry
      image_scale = geometry.height / 6
      assert.are.equal 2, #dropcap.lineIndents
      close dropcap.lineIndents[1], geometry.x + 2 * image_scale + dropcap.margin
      -- No ink in the second band: the line is not indented.
      assert.are.equal 0, dropcap.lineIndents[2]

   it "records the left overflow and clamps the indents at the frame", ->
      result = render source, { x: { value: -10, unit: "staff" } },
         { dropCapImage: "ink", dropCapLines: 2 }
      assert.is_true result.left > 0
      assert.is_true result.geometry.x < 0
      -- The ink would indent left of the frame: clamped at 0.
      assert.are.equal 0, result.dropcap.lineIndents[1]

   it "centres a group of annotation lines over the image", ->
      gabc = "name: Test;\nannotation: Intr.;\nannotation: 5;\n%%\n(c4) Ký(f)ri(g)e(gh) (::)\n"
      result = render gabc, { scale: 1 }, { dropCapImage: "ink", dropCapLines: 2 }
      group = result.annotations
      assert.is_not_nil group
      assert.are.equal 2, #group.annotations
      for annotation in *group.annotations
         assert.are.equal group, annotation.sileAnnotations
      xs, ys = {}, {}
      for x, y in result.svg\gmatch '<text x="([^"]+)" y="([^"]+)" class="annotation"'
         xs[#xs + 1] = tonumber x
         ys[#ys + 1] = tonumber y
      assert.are.equal 2, #xs
      centre = result.geometry.x + result.geometry.width / 2
      close xs[1], centre
      close xs[2], centre
      -- The stacked line offsets of the group survive the centring.
      assert.is_true ys[2] > ys[1]
      close ys[2] - ys[1], group.annotations[2].bounds.y - group.annotations[1].bounds.y

   it "leaves a lone mode annotation alone without an image", ->
      result = render source, { scale: 2 }, { mode: "1" }
      assert.is_nil result.geometry
      assert.is_nil result.annotations
      annotation_x = tonumber result.svg\match '<text x="([^"]+)" y="[^"]+" class="annotation"'
      assert.is_not_nil annotation_x
      assert.is_true result.left >= 0

   it "keeps the geometry of an image without rows", ->
      result = render source, {}, { dropCapImage: "norows", dropCapLines: 2 }
      assert.is_not_nil result.geometry
      assert.are.same { 0, 0 }, result.dropcap.lineIndents

   it "draws no indents for a zero-height image", ->
      result = render source, {}, { dropCapImage: "zero", dropCapLines: 2 }
      assert.is_not_nil result.geometry
      assert.are.same {}, result.dropcap.lineIndents

   it "keeps its guards for an incomplete image", ->
      result = render source, {}, { dropCapImage: "ink", dropCapLines: 2 }
      dropcap = result.dropcap
      -- A second call with the same geometry returns immediately.
      dropcap.indentsKey = nil
      dropcap\updateIndents!
      key = dropcap.indentsKey
      indents = dropcap.lineIndents
      dropcap\updateIndents!
      assert.are.equal key, dropcap.indentsKey
      assert.are.equal indents, dropcap.lineIndents
      -- A missing href draws no fragment.
      href = dropcap.image.href
      dropcap.image.href = nil
      assert.are.equal "", dropcap\createSvgFragment result.ctxt
      dropcap.image.href = href
      -- A missing width falls back to the first row's length.
      dropcap.image.width = nil
      dropcap.indentsKey = nil
      dropcap\updateIndents!
      assert.are.equal 4, #dropcap.image.rows[1]
      assert.is_not_nil dropcap.lineIndents[1]
      -- No image at all clears the indents.
      dropcap.image = nil
      dropcap.indentsKey = nil
      dropcap\updateIndents!
      assert.are.same {}, dropcap.lineIndents
