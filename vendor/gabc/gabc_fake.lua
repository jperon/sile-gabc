local Exsurge = require("exsurge.init")
local M = {
  load = function()
    local _scrap_0 = {
      family = "Fake"
    }
    return {
      dictionary = {
        Regular = Exsurge.fakeFont,
        Italic = Exsurge.fakeFont,
        Bold = Exsurge.fakeFont,
        BoldItalic = Exsurge.fakeFont
      }
    }
  end
}
return M
