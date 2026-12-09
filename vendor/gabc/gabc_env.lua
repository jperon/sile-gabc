local provider = nil
local M = {
  set = function(deps)
    provider = deps
    return true
  end,
  reset = function()
    provider = nil
    return true
  end,
  get = function()
    if not (provider) then
      local ok, adapter = pcall(require, "gabc_koreader")
      if not (ok) then
        error("gabc: adaptateur KOReader indisponible (" .. tostring(adapter) .. ") ; injectez un adaptateur avec gabc_env.set")
      end
      provider = adapter
    end
    return provider
  end
}
return M
