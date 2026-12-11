-- Fingerprint of the vendored GABC engine, for the system cache key.
--
-- The engraved systems are cached under a key built from VERSION, the GABC
-- source and the options (see render_gabc in init.lua). VERSION only covers
-- this package: after a vendor/gabc update, or a local edit of the engine,
-- the old renders were reused until the cache was cleared. Hash the engine
-- sources instead: content, not a git id, so an installed package without
-- .git behaves like the checkout, and local edits invalidate the cache just
-- like a new commit.
--
-- The digest is computed once per process (and per root) and memoized.

local gabc_sha1 = require("gabc_sha1")
local lfs = require("lfs")

local digests = {}

-- Runtime modules of the engine: the top-level ones and the exsurge/ tree,
-- as installed by flake.nix. test/ and tools/ are development material.
local function collect(directory, prefix, files)
   local ok, iterator, state = pcall(lfs.dir, directory)
   if not ok then
      return
   end
   for entry in iterator, state do
      if entry ~= "." and entry ~= ".." then
         local path = directory .. "/" .. entry
         local relative = prefix and (prefix .. "/" .. entry) or entry
         local mode = lfs.attributes(path, "mode")
         if mode == "directory" then
            if entry ~= "test" and entry ~= "tools" then
               collect(path, relative, files)
            end
         elseif mode == "file" and entry:match("%.lua$") then
            files[#files + 1] = { path = path, relative = relative }
         end
      end
   end
end

-- SHA1 of the engine Lua sources under <root>/vendor/gabc. Sorted paths and
-- contents, so the digest only depends on the engine code.
local function digest(root)
   root = root or "."
   if digests[root] then
      return digests[root]
   end
   local files = {}
   collect(root .. "/vendor/gabc", nil, files)
   table.sort(files, function (a, b)
      return a.relative < b.relative
   end)
   local parts = {}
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

return { digest = digest }
