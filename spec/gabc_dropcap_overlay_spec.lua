local overlay = require("gabc_dropcap_overlay")
return describe("gabc_dropcap_overlay", function()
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
