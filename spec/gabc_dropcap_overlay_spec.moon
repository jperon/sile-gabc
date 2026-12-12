-- gabc_dropcap_overlay: exported state API and the pure helpers behind it.
-- The DropCapImage methods need a full engine context; the helpers in
-- _private (is_ink, row_rightmost, resolve, draw_geometry) run under bare
-- LuaJIT with plain tables.

overlay = require "gabc_dropcap_overlay"
private = overlay._private

describe "gabc_dropcap_overlay", ->
   it "starts with no drawn image and no overflow", ->
      overlay.reset!
      assert.is_nil overlay.image_geometry!
      assert.are.equal 0, overlay.left_overflow!

   it "accepts a full or partial configuration", ->
      overlay.configure {
         scale: 2
         x: { value: 1, unit: "staff" }
         y: { value: -2, unit: "svg" }
      }
      assert.is_nil overlay.image_geometry!
      assert.are.equal 0, overlay.left_overflow!
      -- Missing x/y fall back to zero staff intervals.
      overlay.configure { scale: 3 }
      assert.is_nil overlay.image_geometry!
      assert.are.equal 0, overlay.left_overflow!
      -- configure(nil) is the default configuration.
      overlay.configure nil
      assert.is_nil overlay.image_geometry!
      assert.are.equal 0, overlay.left_overflow!

   it "resets the configuration", ->
      overlay.configure { scale: 2, x: { value: 5, unit: "fraction" } }
      overlay.reset!
      assert.is_nil overlay.image_geometry!
      assert.are.equal 0, overlay.left_overflow!

describe "gabc_dropcap_overlay._private.is_ink", ->
   it "treats positive numbers, non-blank strings and truthy values as ink", ->
      assert.is_true private.is_ink 1
      assert.is_false private.is_ink 0
      assert.is_false private.is_ink -1
      assert.is_true private.is_ink "#"
      assert.is_false private.is_ink ""
      assert.is_false private.is_ink "."
      assert.is_false private.is_ink " "
      assert.is_true private.is_ink true
      assert.is_false private.is_ink false
      assert.is_false private.is_ink nil
      assert.is_true private.is_ink {}

describe "gabc_dropcap_overlay._private.row_rightmost", ->
   it "returns 0 for a missing or empty row", ->
      assert.are.equal 0, private.row_rightmost nil, 3
      assert.are.equal 0, private.row_rightmost {}, 3
      assert.are.equal 0, private.row_rightmost { false, false }, 2

   it "finds the rightmost ink within the width", ->
      assert.are.equal 3, private.row_rightmost { false, true, true }, 3
      assert.are.equal 1, private.row_rightmost { true, false, true }, 2
      assert.are.equal 2, private.row_rightmost { 0, 2, 0 }, 3
      assert.are.equal 2, private.row_rightmost { " ", "#" }, 2

describe "gabc_dropcap_overlay._private.resolve", ->
   it "is 0 without a spec", ->
      assert.are.equal 0, private.resolve nil, 10, 4

   it "multiplies staff intervals, fractions and SVG units", ->
      assert.are.equal 6, private.resolve { value: 2, unit: "staff" }, 10, 3
      assert.are.equal 20, private.resolve { value: 2, unit: "fraction" }, 10, 3
      assert.are.equal 2, private.resolve { value: 2, unit: "svg" }, 10, 3
      -- No unit means staff intervals; a missing base counts as 0.
      assert.are.equal 6, private.resolve { value: 2 }, 10, 3
      assert.are.equal 0, private.resolve { value: 2, unit: "staff" }, 10, nil
      assert.are.equal 0, private.resolve { value: 2, unit: "fraction" }, nil, 3

describe "gabc_dropcap_overlay._private.draw_geometry", ->
   it "scales the bounds and resolves the offsets", ->
      geometry = private.draw_geometry {
         sileScale: 2
         bounds: { width: 10, height: 5 }
         origin: { y: 3 }
         padding: 1
         sileX: { value: 1, unit: "staff" }
         sileY: { value: 0.5, unit: "fraction" }
         sileStaffInterval: 4
      }
      assert.are.same {
         scale: 2
         width: 20
         height: 10
         origin: 6
         left: 5
         yoffset: 5
      }, geometry

   it "uses the defaults for an unconfigured self", ->
      geometry = private.draw_geometry {
         bounds: { width: 10, height: 4 }
         origin: { y: 0 }
         padding: 0
      }
      assert.are.same {
         scale: 1
         width: 10
         height: 4
         origin: 0
         left: 0
         yoffset: 0
      }, geometry

   it "adds an SVG offset to the padding", ->
      geometry = private.draw_geometry {
         bounds: { width: 10, height: 4 }
         origin: { y: 0 }
         padding: 2
         sileX: { value: 7, unit: "svg" }
      }
      assert.are.equal 9, geometry.left
      assert.are.equal 0, geometry.yoffset
