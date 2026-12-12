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

gabc_sha1 = require "gabc_sha1"
lfs = require "lfs"

digests = {}

-- Runtime modules of the engine: the top-level ones and the exsurge/ tree,
-- as installed by flake.nix. test/ and tools/ are development material.
collect = (directory, prefix, files) ->
   ok, iterator, state = pcall lfs.dir, directory
   return unless ok
   for entry in iterator, state
      if entry != "." and entry != ".."
         path = directory .. "/" .. entry
         relative = (prefix and (prefix .. "/" .. entry)) or entry
         mode = lfs.attributes path, "mode"
         if mode == "directory"
            if entry != "test" and entry != "tools"
               collect path, relative, files
         elseif mode == "file" and entry\match "%.lua$"
            files[#files + 1] = { :path, :relative }

-- SHA1 of the engine Lua sources under <root>/vendor/gabc. Sorted paths and
-- contents, so the digest only depends on the engine code.
digest = (root) ->
   root = root or "."
   return digests[root] if digests[root]
   files = {}
   collect root .. "/vendor/gabc", nil, files
   table.sort files, (a, b) -> a.relative < b.relative
   parts = {}
   for _, file in ipairs files
      handle = io.open file.path, "rb"
      if handle
         parts[#parts + 1] = file.relative .. "\0" .. handle\read "*a"
         handle\close!
   value = gabc_sha1 table.concat parts, "\0"
   digests[root] = value
   value

{ :digest }
