local accentedVowels = {
  ["Æ"] = "Ǽ",
  ["Œ"] = "Œ́",
  ["A"] = "Á",
  ["E"] = "É",
  ["I"] = "Í",
  ["O"] = "Ó",
  ["U"] = "Ú",
  ["Y"] = "Ý",
  ["æ"] = "ǽ",
  ["œ"] = "œ́",
  ["a"] = "á",
  ["e"] = "é",
  ["i"] = "í",
  ["o"] = "ó",
  ["u"] = "ú",
  ["y"] = "ý"
}
local addAccent
addAccent = function(vowel)
  return accentedVowels[vowel] or vowel
end
return {
  addAccent = addAccent
}
