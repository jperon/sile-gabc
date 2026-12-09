local js = require("exsurge.js")
local R = require("exsurge.regex")
local texLengthRegex = R.compile([[^\s*([+-]?(?:\d+(?:[.,]\d*)?|[.,]\d+))\s*(?:true\s*)?([a-z]{2})(?:\s*(?:plus|minus).*)?\s*$]], "i")
local texUnits = {
  sp = 1,
  pt = 65536,
  bp = (65536 * 72.27) / 72,
  pc = 65536 * 12,
  ["in"] = 65536 * 72.27,
  cm = (65536 * 72.27) / 2.54,
  mm = (65536 * 72.27) / 25.4,
  dd = (65536 * 1238) / 1157,
  cc = (65536 * 12 * 1238) / 1157,
  em = 65536 * 10,
  ex = 65536 * 4.30554
}
local gregorioStaffIntervalInSp = ((30000 + 1500) * 17) / 2
local texLengthToStaffIntervals
texLengthToStaffIntervals = function(length)
  local results = R.exec_at(texLengthRegex, length, 0)
  local unit = results and js.lower(results[2])
  if not unit or texUnits[unit] == nil then
    return nil
  end
  local n = tonumber(js.replace_literal(results[1], ",", ".", false))
  return (n * texUnits[unit]) / gregorioStaffIntervalInSp
end
return {
  texLengthToStaffIntervals = texLengthToStaffIntervals,
  texUnits = texUnits,
  gregorioStaffIntervalInSp = gregorioStaffIntervalInSp
}
