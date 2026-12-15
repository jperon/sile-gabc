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
  svg = svg or ""
  local bars = { }
  local index = 0
  local position = 1
  while true do
    local group_start, group_stop = svg:find('<g class="chantLine"', position, true)
    local bar_start, bar_stop, bar_class = svg:find('class="ChantNotationElement ([%a]+)"', position)
    if not (group_start or bar_start) then
      break
    end
    if group_start and (not bar_start or group_start < bar_start) then
      index = index + 1
      bars[index] = bars[index] or ""
      position = group_stop + 1
    else
      local name = classes[bar_class]
      if name and index > 0 then
        bars[index] = name
      elseif bar_class ~= "Custos" and index > 0 then
        bars[index] = ""
      end
      position = bar_stop + 1
    end
  end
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
