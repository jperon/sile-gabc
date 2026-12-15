-- Bars of the engraved systems: which bar ends each system, its importance,
-- and the page break penalty that follows from it. Plain Lua, shared by the
-- SILE package (init.lua) and the vendored-engine check (tools/check-vendor.lua).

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
   svg = svg or ""
   bars = {}
   index = 0
   position = 1
   while true
      group_start, group_stop = svg\find '<g class="chantLine"', position, true
      bar_start, bar_stop, bar_class = svg\find 'class="ChantNotationElement ([%a]+)"', position
      break unless group_start or bar_start
      if group_start and (not bar_start or group_start < bar_start)
         index = index + 1
         bars[index] = bars[index] or ""
         position = group_stop + 1
      else
         name = classes[bar_class]
         if name and index > 0
            bars[index] = name
         elseif bar_class != "Custos" and index > 0
            -- Notation after the bar: it does not end the system.
            bars[index] = ""
         position = bar_stop + 1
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

M
