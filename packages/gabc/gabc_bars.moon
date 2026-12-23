-- Bars of the engraved systems: which bar ends each system, its importance,
-- and the page break penalty that follows from it. Plain Lua, shared by the
-- SILE package (init.lua) and the vendored-engine check (tools/check-vendor.lua).

gabc_util = require "gabc_util"

M = {}

-- Importance of a bar, on the engine's exsurge/barbreak.moon scale, except
-- that only the bars worth a break get a bonus: virgula and minima weigh 1.
M.weights = {
   ["bar@minor"]: 2
   ["bar@dominican"]: 2
   ["bar@maior"]: 3
   ["bar@finalis"]: 4
}

-- SVG class of an engine bar -> its space name (exsurge/signs.moon).
classes = {
   ["Virgula"]: "bar@virgula"
   ["DivisioMinimis"]: "bar@minimis"
   ["QuarterBar"]: "bar@minima"
   ["HalfBar"]: "bar@minor"
   ["DominicanBar"]: "bar@dominican"
   ["FullBar"]: "bar@maior"
   ["DoubleBar"]: "bar@finalis"
}

-- spaceName of the bar ending each system ("" when it ends otherwise). The
-- engine returns only the vertical extents of its ChantLines, so the bar is
-- read from the SVG: each system is a chantLine group, and its notations are
-- emitted in order. Only a terminal bar counts: the last notation, or the one
-- followed by the sole Custos. Any other notation after a bar forgets it.
M.ending_bars = (svg) ->
   bars = {}
   gabc_util.for_each_system svg, (group, index) ->
      ending = ""
      for bar_class in group\gmatch 'class="ChantNotationElement ([%a]+)"'
         name = classes[bar_class]
         if name
            ending = name
         elseif bar_class != "Custos"
            -- Notation after the bar: it does not end the system.
            ending = ""
      bars[index] = ending
   bars

-- Vertical penalty preferring a page break after `bar`; nil adds nothing.
-- `preference` is the number of steps (0 = historical, 1 = one step per bar
-- weight). It never forces a break: SILE's inf_bad is 10000.
M.page_penalty = (bar, preference) ->
   preference = tonumber(preference) or 1
   return nil if preference <= 0
   weight = M.weights[bar or ""] or 1
   return nil if weight <= 1
   math.max(-9999, -50 * preference * (weight - 1))

-- System indices after which a page break is good: the ending bar is worth a
-- break (weight >= 2, so virgula and minima are out) and the last syllable
-- ends a word. The last system is excluded: nothing follows its bar. `words`
-- is indexed like the systems (see gabc_util.ending_words); a missing entry
-- counts as a mid-word cut.
M.good_breaks = (bars, words) ->
   good = {}
   for index = 1, math.max(0, #(bars or {}) - 1)
      weight = M.weights[(bars and bars[index]) or ""] or 0
      if weight >= 2 and words and words[index]
         good[#good + 1] = index
   good

M
