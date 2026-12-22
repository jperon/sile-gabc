local gabc_util = require("gabc_util")
local M = { }
M.weights = {
  ["bar@minor"] = 2,
  ["bar@dominican"] = 2,
  ["bar@maior"] = 3,
  ["bar@finalis"] = 4
}
local classes = {
  ["Virgula"] = "bar@virgula",
  ["DivisioMinimis"] = "bar@minimis",
  ["QuarterBar"] = "bar@minima",
  ["HalfBar"] = "bar@minor",
  ["DominicanBar"] = "bar@dominican",
  ["FullBar"] = "bar@maior",
  ["DoubleBar"] = "bar@finalis"
}
M.ending_bars = function(svg)
  local bars = { }
  gabc_util.for_each_system(svg, function(group, index)
    local ending = ""
    for bar_class in group:gmatch('class="ChantNotationElement ([%a]+)"') do
      local name = classes[bar_class]
      if name then
        ending = name
      elseif bar_class ~= "Custos" then
        ending = ""
      end
    end
    bars[index] = ending
  end)
  return bars
end
M.page_penalty = function(bar, preference)
  preference = tonumber(preference) or 1
  if preference <= 0 then
    return nil
  end
  local weight = M.weights[bar or ""] or 1
  if weight <= 1 then
    return nil
  end
  return math.max(-9999, -50 * preference * (weight - 1))
end
return M
