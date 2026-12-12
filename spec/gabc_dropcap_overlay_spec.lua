local overlay = require("gabc_dropcap_overlay")
local private = overlay._private
describe("gabc_dropcap_overlay", function()
  it("starts with no drawn image and no overflow", function()
    overlay.reset()
    assert.is_nil(overlay.image_geometry())
    return assert.are.equal(0, overlay.left_overflow())
  end)
  it("accepts a full or partial configuration", function()
    overlay.configure({
      scale = 2,
      x = {
        value = 1,
        unit = "staff"
      },
      y = {
        value = -2,
        unit = "svg"
      }
    })
    assert.is_nil(overlay.image_geometry())
    assert.are.equal(0, overlay.left_overflow())
    overlay.configure({
      scale = 3
    })
    assert.is_nil(overlay.image_geometry())
    assert.are.equal(0, overlay.left_overflow())
    overlay.configure(nil)
    assert.is_nil(overlay.image_geometry())
    return assert.are.equal(0, overlay.left_overflow())
  end)
  return it("resets the configuration", function()
    overlay.configure({
      scale = 2,
      x = {
        value = 5,
        unit = "fraction"
      }
    })
    overlay.reset()
    assert.is_nil(overlay.image_geometry())
    return assert.are.equal(0, overlay.left_overflow())
  end)
end)
describe("gabc_dropcap_overlay._private.is_ink", function()
  return it("treats positive numbers, non-blank strings and truthy values as ink", function()
    assert.is_true(private.is_ink(1))
    assert.is_false(private.is_ink(0))
    assert.is_false(private.is_ink(-1))
    assert.is_true(private.is_ink("#"))
    assert.is_false(private.is_ink(""))
    assert.is_false(private.is_ink("."))
    assert.is_false(private.is_ink(" "))
    assert.is_true(private.is_ink(true))
    assert.is_false(private.is_ink(false))
    assert.is_false(private.is_ink(nil))
    return assert.is_true(private.is_ink({ }))
  end)
end)
describe("gabc_dropcap_overlay._private.row_rightmost", function()
  it("returns 0 for a missing or empty row", function()
    assert.are.equal(0, private.row_rightmost(nil, 3))
    assert.are.equal(0, private.row_rightmost({ }, 3))
    return assert.are.equal(0, private.row_rightmost({
      false,
      false
    }, 2))
  end)
  return it("finds the rightmost ink within the width", function()
    assert.are.equal(3, private.row_rightmost({
      false,
      true,
      true
    }, 3))
    assert.are.equal(1, private.row_rightmost({
      true,
      false,
      true
    }, 2))
    assert.are.equal(2, private.row_rightmost({
      0,
      2,
      0
    }, 3))
    return assert.are.equal(2, private.row_rightmost({
      " ",
      "#"
    }, 2))
  end)
end)
describe("gabc_dropcap_overlay._private.resolve", function()
  it("is 0 without a spec", function()
    return assert.are.equal(0, private.resolve(nil, 10, 4))
  end)
  return it("multiplies staff intervals, fractions and SVG units", function()
    assert.are.equal(6, private.resolve({
      value = 2,
      unit = "staff"
    }, 10, 3))
    assert.are.equal(20, private.resolve({
      value = 2,
      unit = "fraction"
    }, 10, 3))
    assert.are.equal(2, private.resolve({
      value = 2,
      unit = "svg"
    }, 10, 3))
    assert.are.equal(6, private.resolve({
      value = 2
    }, 10, 3))
    assert.are.equal(0, private.resolve({
      value = 2,
      unit = "staff"
    }, 10, nil))
    return assert.are.equal(0, private.resolve({
      value = 2,
      unit = "fraction"
    }, nil, 3))
  end)
end)
return describe("gabc_dropcap_overlay._private.draw_geometry", function()
  it("scales the bounds and resolves the offsets", function()
    local geometry = private.draw_geometry({
      sileScale = 2,
      bounds = {
        width = 10,
        height = 5
      },
      origin = {
        y = 3
      },
      padding = 1,
      sileX = {
        value = 1,
        unit = "staff"
      },
      sileY = {
        value = 0.5,
        unit = "fraction"
      },
      sileStaffInterval = 4
    })
    return assert.are.same({
      scale = 2,
      width = 20,
      height = 10,
      origin = 6,
      left = 5,
      yoffset = 5
    }, geometry)
  end)
  it("uses the defaults for an unconfigured self", function()
    local geometry = private.draw_geometry({
      bounds = {
        width = 10,
        height = 4
      },
      origin = {
        y = 0
      },
      padding = 0
    })
    return assert.are.same({
      scale = 1,
      width = 10,
      height = 4,
      origin = 0,
      left = 0,
      yoffset = 0
    }, geometry)
  end)
  return it("adds an SVG offset to the padding", function()
    local geometry = private.draw_geometry({
      bounds = {
        width = 10,
        height = 4
      },
      origin = {
        y = 0
      },
      padding = 2,
      sileX = {
        value = 7,
        unit = "svg"
      }
    })
    assert.are.equal(9, geometry.left)
    return assert.are.equal(0, geometry.yoffset)
  end)
end)
