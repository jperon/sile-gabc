local js = require("exsurge.js")
local R = require("exsurge.regex")
local escapeMark = "\u{FDD1}"
local literalEscapeMark = "\u{FDD2}"
local escapedCharSource = [[(?:[\uD800-\uDBFF][\uDC00-\uDFFF]|[\s\S])]]
local escapedSource = "[" .. tostring(escapeMark) .. tostring(literalEscapeMark) .. "]" .. tostring(escapedCharSource)
local escapedRegex = R.compile(escapedSource, "g")
local escapeChar
escapeChar = function(char)
  local units = js.to_u16(char)
  if #units == 1 and units[1] < 0x80 then
    return escapeMark .. js.from_u16({
      0xE000 + units[1]
    })
  else
    return literalEscapeMark .. char
  end
end
local unescapeChar
unescapeChar = function(escaped)
  local units = js.to_u16(escaped)
  if units[1] == 0xFDD1 then
    return js.from_u16({
      units[2] - 0xE000
    })
  else
    local rest = { }
    for i = 2, #units do
      rest[#rest + 1] = units[i]
    end
    return js.from_u16(rest)
  end
end
local unescapeText
unescapeText = function(text)
  return R.replace(escapedRegex, text, function(m)
    return unescapeChar(m.text)
  end)
end
local restoreEscapes
restoreEscapes = function(text)
  return R.replace(escapedRegex, text, function(m)
    return "$" .. unescapeChar(m.text)
  end)
end
return {
  escapeMark = escapeMark,
  literalEscapeMark = literalEscapeMark,
  escapedCharSource = escapedCharSource,
  escapedSource = escapedSource,
  escapedRegex = escapedRegex,
  escapeChar = escapeChar,
  unescapeChar = unescapeChar,
  unescapeText = unescapeText,
  restoreEscapes = restoreEscapes
}
