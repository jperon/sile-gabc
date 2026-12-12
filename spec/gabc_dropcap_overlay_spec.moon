-- gabc_dropcap_overlay: exported state API. The pure helpers (is_ink,
-- row_rightmost, resolve) are local to the module and are exercised through
-- the DropCapImage methods, which need a full engine context; here we only
-- test the exported configure/read/reset surface under bare LuaJIT.

overlay = require "gabc_dropcap_overlay"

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
