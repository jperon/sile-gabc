local sha1 = require("gabc_sha1")
local sqlite = require("gabc_sqlite_cli")
local fake = require("gabc_fake")
local M = {
  sha1 = sha1,
  open_db = function(path)
    return sqlite.open(path)
  end,
  fs = {
    attributes = function(path, name)
      if not (path and name) then
        return nil
      end
      local f = io.open(path, "rb")
      if not (f) then
        return nil
      end
      f:close()
      return "file"
    end,
    mkdir = function(path)
      local ok, err, code = os.execute("mkdir -p '" .. (tostring(path)):gsub("'", "'\\''") .. "'")
      return ok or err == 0 or code == 0
    end
  },
  data_dir = function()
    return "tmp/api-cache"
  end,
  read_setting = function()
    return nil
  end,
  load_font = function(text_font)
    return fake.load()
  end,
  font_sizes = function()
    return 12, 18
  end,
  scale = function(n)
    return n
  end,
  load_mupdf = function()
    return nil, "MuPDF absent hors KOReader"
  end,
  can_rasterize = function()
    return false, "rastérisation PNG non injectée"
  end,
  rasterize = function()
    return nil, "rastérisation PNG non injectée"
  end,
  tr = function(text)
    return text
  end,
  log = {
    warn = function(msg)
      return io.stderr:write(tostring(msg) .. "\n")
    end,
    info = function(msg)
      return print(msg)
    end
  }
}
return M
