local M = { }
M.start = function()
  local linecov = require("tools.linecov")
  local source = debug.getinfo(1, "S").source
  local root = source:match("^@(.-)/spec/sile/coverage%.lua$") or "."
  package.path = root .. "/vendor/gabc/?.lua;" .. root .. "/vendor/gabc/?/init.lua;" .. root .. "/packages/gabc/?.lua;" .. package.path
  require("gabc_engine_digest").digest(root)
  linecov.start(root .. "/packages/gabc/init.lua")
  _G.GABC_LINECOV_HANDLE = linecov
end
return M
