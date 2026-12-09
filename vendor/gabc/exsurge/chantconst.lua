local LiquescentType = {
  None = 0,
  Large = 1,
  Small = 2,
  Ascending = 4,
  Descending = 8,
  InitioDebilis = 16,
  LargeAscending = 5,
  LargeDescending = 9,
  SmallAscending = 6,
  SmallDescending = 10
}
local NoteShape = {
  Default = 0,
  Virga = 1,
  Inclinatum = 2,
  Quilisma = 3,
  Stropha = 4,
  Oriscus = 5
}
local NoteShapeModifiers = {
  None = 0,
  Ascending = 1,
  Descending = 2,
  Cavum = 4,
  Stemmed = 8,
  Linea = 16,
  Reverse = 32
}
return {
  LiquescentType = LiquescentType,
  NoteShape = NoteShape,
  NoteShapeModifiers = NoteShapeModifiers
}
