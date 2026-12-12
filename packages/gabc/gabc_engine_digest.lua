local gabc_sha1 = require("gabc_sha1")
local lfs = require("lfs")
local digests = { }
local collect
collect = function(directory, prefix, files)
  local ok, iterator, state = pcall(lfs.dir, directory)
  if not (ok) then
    return 
  end
  for entry in iterator,state do
    if entry ~= "." and entry ~= ".." then
      local path = directory .. "/" .. entry
      local relative = (prefix and (prefix .. "/" .. entry)) or entry
      local mode = lfs.attributes(path, "mode")
      if mode == "directory" then
        if entry ~= "test" and entry ~= "tools" then
          collect(path, relative, files)
        end
      elseif mode == "file" and entry:match("%.lua$") then
        files[#files + 1] = {
          path = path,
          relative = relative
        }
      end
    end
  end
end
local digest
digest = function(root)
  root = root or "."
  if digests[root] then
    return digests[root]
  end
  local files = { }
  collect(root .. "/vendor/gabc", nil, files)
  table.sort(files, function(a, b)
    return a.relative < b.relative
  end)
  local parts = { }
  for _, file in ipairs(files) do
    local handle = io.open(file.path, "rb")
    if handle then
      parts[#parts + 1] = file.relative .. "\0" .. handle:read("*a")
      handle:close()
    end
  end
  local value = gabc_sha1(table.concat(parts, "\0"))
  digests[root] = value
  return value
end
return {
  digest = digest
}
