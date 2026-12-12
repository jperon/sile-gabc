local overlay = require("gabc_dropcap_overlay")
local drawing = require("exsurge.drawing")
local engine = require("gabc_engine")
local deps = require("gabc_pure")
local DropCapImage = drawing.DropCapImage
local Annotations = drawing.Annotations
local last_dropcap = nil
local last_ctxt = nil
local original_dropcap_init = DropCapImage.init
DropCapImage.init = function(self, ctxt, text, source_index)
  original_dropcap_init(self, ctxt, text, source_index)
  last_dropcap = self
  last_ctxt = ctxt
end
local last_annotations = nil
local original_annotations_init = Annotations.init
Annotations.init = function(self, ctxt, ...)
  original_annotations_init(self, ctxt, ...)
  last_annotations = self
end
local ink_rows = {
  {
    true,
    true,
    false,
    false
  },
  {
    true,
    true,
    false,
    false
  },
  {
    false,
    false,
    false,
    false
  },
  {
    false,
    false,
    false,
    false
  },
  {
    false,
    false,
    false,
    false
  },
  {
    false,
    false,
    false,
    false
  }
}
local make_image
make_image = function(kind)
  local rows
  if kind == "zero" or kind == "norows" then
    rows = { }
  else
    rows = ink_rows
  end
  local height
  if kind == "zero" then
    height = 0
  else
    height = 6
  end
  return {
    width = 4,
    height = height,
    rows = rows,
    href = "data:image/png;base64,QUJD"
  }
end
deps.load_image = function(source)
  return make_image(source)
end
require("gabc_env").set(deps)
local source = "name: Test;\n%%\n(c4) Ký(f)ri(g)e(gh) (::)\n"
local render
render = function(gabc, overlay_options, render_options)
  last_dropcap = nil
  last_ctxt = nil
  last_annotations = nil
  overlay.configure(overlay_options)
  local svg, systems, err = engine.render(gabc or source, 500, render_options or { })
  local result = {
    svg = svg,
    systems = systems,
    err = err,
    geometry = overlay.image_geometry(),
    left = overlay.left_overflow(),
    dropcap = last_dropcap,
    ctxt = last_ctxt,
    annotations = last_annotations
  }
  overlay.reset()
  assert.is_nil(err)
  return result
end
local close
close = function(actual, expected)
  return assert.is_true(math.abs(actual - expected) < 1e-9, "expected " .. tostring(actual) .. " to be " .. tostring(expected))
end
return describe("gabc_dropcap_overlay on the real engine", function()
  it("draws the image at its scaled and shifted geometry", function()
    local result = render(source, {
      scale = 2,
      x = {
        value = 1,
        unit = "staff"
      },
      y = {
        value = 0.5,
        unit = "fraction"
      }
    }, {
      dropCapImage = "ink",
      dropCapLines = 2,
      mode = "1"
    })
    local dropcap = result.dropcap
    local geometry = result.geometry
    assert.is_not_nil(dropcap)
    assert.is_not_nil(geometry)
    assert.are.equal(2, dropcap.sileScale)
    assert.are.equal(dropcap.bounds.width * 2, geometry.width)
    assert.are.equal(dropcap.bounds.height * 2, geometry.height)
    assert.are.equal(dropcap.padding + result.ctxt.staffInterval, geometry.x)
    assert.are.equal(dropcap.bounds.y - dropcap.origin.y * 2 + dropcap.bounds.height, geometry.y)
    local x, y, width, height, href = result.svg:match('<image x="([^"]+)" y="([^"]+)" width="([^"]+)" height="([^"]+)" xlink:href="([^"]*)"')
    assert.is_not_nil(x)
    close(tonumber(x), geometry.x)
    close(tonumber(y), geometry.y)
    close(tonumber(width), geometry.width)
    close(tonumber(height), geometry.height)
    assert.are.equal("data:image/png;base64,QUJD", href)
    assert.is_not_nil(result.svg:find('class="dropCapImage"', 1, true))
    local annotation_x = tonumber(result.svg:match('<text x="([^"]+)" y="[^"]+" class="annotation"'))
    assert.is_not_nil(annotation_x)
    return close(annotation_x, geometry.x + geometry.width / 2)
  end)
  it("indents each line band from the ink contour", function()
    local result = render(source, {
      scale = 2
    }, {
      dropCapImage = "ink",
      dropCapLines = 2
    })
    local dropcap = result.dropcap
    local geometry = result.geometry
    local image_scale = geometry.height / 6
    assert.are.equal(2, #dropcap.lineIndents)
    close(dropcap.lineIndents[1], geometry.x + 2 * image_scale + dropcap.margin)
    return assert.are.equal(0, dropcap.lineIndents[2])
  end)
  it("records the left overflow and clamps the indents at the frame", function()
    local result = render(source, {
      x = {
        value = -10,
        unit = "staff"
      }
    }, {
      dropCapImage = "ink",
      dropCapLines = 2
    })
    assert.is_true(result.left > 0)
    assert.is_true(result.geometry.x < 0)
    return assert.are.equal(0, result.dropcap.lineIndents[1])
  end)
  it("centres a group of annotation lines over the image", function()
    local gabc = "name: Test;\nannotation: Intr.;\nannotation: 5;\n%%\n(c4) Ký(f)ri(g)e(gh) (::)\n"
    local result = render(gabc, {
      scale = 1
    }, {
      dropCapImage = "ink",
      dropCapLines = 2
    })
    local group = result.annotations
    assert.is_not_nil(group)
    assert.are.equal(2, #group.annotations)
    local _list_0 = group.annotations
    for _index_0 = 1, #_list_0 do
      local annotation = _list_0[_index_0]
      assert.are.equal(group, annotation.sileAnnotations)
    end
    local xs, ys = { }, { }
    for x, y in result.svg:gmatch('<text x="([^"]+)" y="([^"]+)" class="annotation"') do
      xs[#xs + 1] = tonumber(x)
      ys[#ys + 1] = tonumber(y)
    end
    assert.are.equal(2, #xs)
    local centre = result.geometry.x + result.geometry.width / 2
    close(xs[1], centre)
    close(xs[2], centre)
    assert.is_true(ys[2] > ys[1])
    return close(ys[2] - ys[1], group.annotations[2].bounds.y - group.annotations[1].bounds.y)
  end)
  it("leaves a lone mode annotation alone without an image", function()
    local result = render(source, {
      scale = 2
    }, {
      mode = "1"
    })
    assert.is_nil(result.geometry)
    assert.is_nil(result.annotations)
    local annotation_x = tonumber(result.svg:match('<text x="([^"]+)" y="[^"]+" class="annotation"'))
    assert.is_not_nil(annotation_x)
    return assert.is_true(result.left >= 0)
  end)
  it("keeps the geometry of an image without rows", function()
    local result = render(source, { }, {
      dropCapImage = "norows",
      dropCapLines = 2
    })
    assert.is_not_nil(result.geometry)
    return assert.are.same({
      0,
      0
    }, result.dropcap.lineIndents)
  end)
  it("draws no indents for a zero-height image", function()
    local result = render(source, { }, {
      dropCapImage = "zero",
      dropCapLines = 2
    })
    assert.is_not_nil(result.geometry)
    return assert.are.same({ }, result.dropcap.lineIndents)
  end)
  return it("keeps its guards for an incomplete image", function()
    local result = render(source, { }, {
      dropCapImage = "ink",
      dropCapLines = 2
    })
    local dropcap = result.dropcap
    dropcap.indentsKey = nil
    dropcap:updateIndents()
    local key = dropcap.indentsKey
    local indents = dropcap.lineIndents
    dropcap:updateIndents()
    assert.are.equal(key, dropcap.indentsKey)
    assert.are.equal(indents, dropcap.lineIndents)
    local href = dropcap.image.href
    dropcap.image.href = nil
    assert.are.equal("", dropcap:createSvgFragment(result.ctxt))
    dropcap.image.href = href
    dropcap.image.width = nil
    dropcap.indentsKey = nil
    dropcap:updateIndents()
    assert.are.equal(4, #dropcap.image.rows[1])
    assert.is_not_nil(dropcap.lineIndents[1])
    dropcap.image = nil
    dropcap.indentsKey = nil
    dropcap:updateIndents()
    return assert.are.same({ }, dropcap.lineIndents)
  end)
end)
