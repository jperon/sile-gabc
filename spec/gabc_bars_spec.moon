-- gabc_bars: bars ending each engraved system and their page-break weight.
-- Pure Lua, runs under bare LuaJIT (no SILE).

bars = require "gabc_bars"

describe "gabc_bars.ending_bars", ->
   it "returns no bar for an empty or nil SVG", ->
      assert.are.same {}, bars.ending_bars nil
      assert.are.same {}, bars.ending_bars ""

   it "reads the last known bar of each chantLine group", ->
      svg = '<g class="chantLine"><g class="ChantNotationElement Virgula"></g>' ..
         '<g class="ChantNotationElement FullBar"></g></g>' ..
         '<g class="chantLine"><g class="ChantNotationElement QuarterBar"></g></g>'
      assert.are.same { "bar@maior", "bar@minima" }, bars.ending_bars svg

   it "ignores an inner bar followed by other notation", ->
      svg = '<g class="chantLine">' ..
         '<g class="ChantNotationElement HalfBar"></g>' ..
         '<g class="ChantNotationElement Punctum"></g>' ..
         '<g class="ChantNotationElement Clivis"></g>' ..
         '<g class="ChantNotationElement Custos"></g></g>'
      assert.are.same { "" }, bars.ending_bars svg

   it "keeps a bar followed only by the Custos", ->
      svg = '<g class="chantLine">' ..
         '<g class="ChantNotationElement HalfBar"></g>' ..
         '<g class="ChantNotationElement Custos"></g></g>'
      assert.are.same { "bar@minor" }, bars.ending_bars svg

   it "keeps a bar that ends the system", ->
      svg = '<g class="chantLine">' ..
         '<g class="ChantNotationElement Punctum"></g>' ..
         '<g class="ChantNotationElement DoubleBar"></g></g>'
      assert.are.same { "bar@finalis" }, bars.ending_bars svg

   it "keeps an empty entry for a group without a bar", ->
      assert.are.same { "" }, bars.ending_bars '<g class="chantLine"></g>'

   it "ignores bars before the first group and unknown classes", ->
      svg = '<g class="ChantNotationElement FullBar"></g>' ..
         '<g class="chantLine"></g>' ..
         '<g class="ChantNotationElement Foo"></g>' ..
         '<g class="ChantNotationElement DoubleBar"></g>'
      assert.are.same { "bar@finalis" }, bars.ending_bars svg

   it "returns nothing when there is no group", ->
      assert.are.same {}, bars.ending_bars '<g class="ChantNotationElement FullBar"></g>'

describe "gabc_bars.weights", ->
   it "agrees with the engine on the bars both know", ->
      engine = require "exsurge.barbreak"
      for name, weight in pairs bars.weights
         assert.are.equal weight, engine.weights[name], name
      -- The engine also weighs virgula, minimis and minima; the package
      -- deliberately keeps only the bars worth a page break (see gabc_bars).

describe "gabc_bars.page_penalty", ->
   it "grades the penalty by bar weight", ->
      -- weights: minor/dominican 2, maior 3, finalis 4; penalty = -50*(w-1)
      assert.are.equal -50, bars.page_penalty "bar@minor", 1
      assert.are.equal -100, bars.page_penalty "bar@maior", 1
      assert.are.equal -150, bars.page_penalty "bar@finalis", 1
      assert.are.equal -50, bars.page_penalty "bar@dominican", 1

   it "adds nothing for a light or unknown bar", ->
      assert.is_nil bars.page_penalty "bar@virgula", 1
      assert.is_nil bars.page_penalty nil, 1
      assert.is_nil bars.page_penalty "nope", 1

   it "defaults the preference to 1 and scales with it", ->
      assert.are.equal -100, bars.page_penalty "bar@maior", nil
      assert.are.equal -100, bars.page_penalty "bar@maior", "x" -- tonumber(nil) or 1
      assert.are.equal -200, bars.page_penalty "bar@maior", 2
      assert.are.equal -200, bars.page_penalty "bar@maior", "2"

   it "is disabled by a non-positive preference", ->
      assert.is_nil bars.page_penalty "bar@maior", 0
      assert.is_nil bars.page_penalty "bar@maior", "0"
      assert.is_nil bars.page_penalty "bar@maior", -1

   it "never forces a break: clamped at -9999", ->
      assert.are.equal -9999, bars.page_penalty "bar@finalis", 1000

describe "gabc_bars.good_breaks", ->
   it "keeps a system ending on an important bar at a word end", ->
      -- minor (2) and finalis (4) are worth a break, virgula is not; system 3
      -- ends mid-word, system 4 is the last one (nothing follows its bar).
      bars_ = { "bar@minor", "bar@virgula", "bar@maior", "bar@finalis" }
      words = { true, true, false, true }
      assert.are.same { 1 }, bars.good_breaks bars_, words

   it "keeps every good system, in increasing order", ->
      bars_ = { "bar@maior", "bar@minor", "bar@dominican", "bar@finalis", "bar@finalis" }
      words = { true, true, true, true, true }
      assert.are.same { 1, 2, 3, 4 }, bars.good_breaks bars_, words

   it "excludes the last system even after an important bar", ->
      assert.are.same {}, bars.good_breaks { "bar@finalis" }, { true }

   it "requires a word end", ->
      assert.are.same {}, bars.good_breaks { "bar@maior", "bar@maior" }, { false, true }
      assert.are.same {}, bars.good_breaks { "bar@maior", "bar@maior" }, nil

   it "accepts empty or missing bars", ->
      assert.are.same {}, bars.good_breaks {}, { true }
      assert.are.same {}, bars.good_breaks nil, { true }
