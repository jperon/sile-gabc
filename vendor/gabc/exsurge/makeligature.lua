local ligatures = {
  AE = "Æ",
  Ae = "Æ",
  ae = "æ",
  OE = "Œ",
  Oe = "Œ",
  oe = "œ"
}
local makeLigature
makeLigature = function(vowels)
  return ligatures[vowels] or vowels
end
return {
  makeLigature = makeLigature
}
