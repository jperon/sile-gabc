local bars = require("gabc_bars")
describe("gabc_bars.ending_bars", function()
  it("returns no bar for an empty or nil SVG", function()
    assert.are.same({ }, bars.ending_bars(nil))
    return assert.are.same({ }, bars.ending_bars(""))
  end)
  it("reads the last known bar of each chantLine group", function()
    local svg = '<g class="chantLine"><g class="ChantNotationElement Virgula"></g>' .. '<g class="ChantNotationElement FullBar"></g></g>' .. '<g class="chantLine"><g class="ChantNotationElement QuarterBar"></g></g>'
    return assert.are.same({
      "bar@maior",
      "bar@minima"
    }, bars.ending_bars(svg))
  end)
  it("ignores an inner bar followed by other notation", function()
    local svg = '<g class="chantLine">' .. '<g class="ChantNotationElement HalfBar"></g>' .. '<g class="ChantNotationElement Punctum"></g>' .. '<g class="ChantNotationElement Clivis"></g>' .. '<g class="ChantNotationElement Custos"></g></g>'
    return assert.are.same({
      ""
    }, bars.ending_bars(svg))
  end)
  it("keeps a bar followed only by the Custos", function()
    local svg = '<g class="chantLine">' .. '<g class="ChantNotationElement HalfBar"></g>' .. '<g class="ChantNotationElement Custos"></g></g>'
    return assert.are.same({
      "bar@minor"
    }, bars.ending_bars(svg))
  end)
  it("keeps a bar that ends the system", function()
    local svg = '<g class="chantLine">' .. '<g class="ChantNotationElement Punctum"></g>' .. '<g class="ChantNotationElement DoubleBar"></g></g>'
    return assert.are.same({
      "bar@finalis"
    }, bars.ending_bars(svg))
  end)
  it("keeps an empty entry for a group without a bar", function()
    return assert.are.same({
      ""
    }, bars.ending_bars('<g class="chantLine"></g>'))
  end)
  it("ignores bars before the first group and unknown classes", function()
    local svg = '<g class="ChantNotationElement FullBar"></g>' .. '<g class="chantLine"></g>' .. '<g class="ChantNotationElement Foo"></g>' .. '<g class="ChantNotationElement DoubleBar"></g>'
    return assert.are.same({
      "bar@finalis"
    }, bars.ending_bars(svg))
  end)
  return it("returns nothing when there is no group", function()
    return assert.are.same({ }, bars.ending_bars('<g class="ChantNotationElement FullBar"></g>'))
  end)
end)
describe("gabc_bars.weights", function()
  return it("agrees with the engine on the bars both know", function()
    local engine = require("exsurge.barbreak")
    for name, weight in pairs(bars.weights) do
      assert.are.equal(weight, engine.weights[name], name)
    end
  end)
end)
describe("gabc_bars.page_penalty", function()
  it("grades the penalty by bar weight", function()
    assert.are.equal(-50, bars.page_penalty("bar@minor", 1))
    assert.are.equal(-100, bars.page_penalty("bar@maior", 1))
    assert.are.equal(-150, bars.page_penalty("bar@finalis", 1))
    return assert.are.equal(-50, bars.page_penalty("bar@dominican", 1))
  end)
  it("adds nothing for a light or unknown bar", function()
    assert.is_nil(bars.page_penalty("bar@virgula", 1))
    assert.is_nil(bars.page_penalty(nil, 1))
    return assert.is_nil(bars.page_penalty("nope", 1))
  end)
  it("defaults the preference to 1 and scales with it", function()
    assert.are.equal(-100, bars.page_penalty("bar@maior", nil))
    assert.are.equal(-100, bars.page_penalty("bar@maior", "x"))
    assert.are.equal(-200, bars.page_penalty("bar@maior", 2))
    return assert.are.equal(-200, bars.page_penalty("bar@maior", "2"))
  end)
  it("is disabled by a non-positive preference", function()
    assert.is_nil(bars.page_penalty("bar@maior", 0))
    assert.is_nil(bars.page_penalty("bar@maior", "0"))
    return assert.is_nil(bars.page_penalty("bar@maior", -1))
  end)
  return it("never forces a break: clamped at -9999", function()
    return assert.are.equal(-9999, bars.page_penalty("bar@finalis", 1000))
  end)
end)
return describe("gabc_bars.good_breaks", function()
  it("keeps a system ending on an important bar at a word end", function()
    local bars_ = {
      "bar@minor",
      "bar@virgula",
      "bar@maior",
      "bar@finalis"
    }
    local words = {
      true,
      true,
      false,
      true
    }
    return assert.are.same({
      1
    }, bars.good_breaks(bars_, words))
  end)
  it("keeps every good system, in increasing order", function()
    local bars_ = {
      "bar@maior",
      "bar@minor",
      "bar@dominican",
      "bar@finalis",
      "bar@finalis"
    }
    local words = {
      true,
      true,
      true,
      true,
      true
    }
    return assert.are.same({
      1,
      2,
      3,
      4
    }, bars.good_breaks(bars_, words))
  end)
  it("excludes the last system even after an important bar", function()
    return assert.are.same({ }, bars.good_breaks({
      "bar@finalis"
    }, {
      true
    }))
  end)
  it("requires a word end", function()
    assert.are.same({ }, bars.good_breaks({
      "bar@maior",
      "bar@maior"
    }, {
      false,
      true
    }))
    return assert.are.same({ }, bars.good_breaks({
      "bar@maior",
      "bar@maior"
    }, nil))
  end)
  return it("accepts empty or missing bars", function()
    assert.are.same({ }, bars.good_breaks({ }, {
      true
    }))
    return assert.are.same({ }, bars.good_breaks(nil, {
      true
    }))
  end)
end)
