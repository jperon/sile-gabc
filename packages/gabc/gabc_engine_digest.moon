-- Fingerprint of the vendored GABC engine and of this package, for the
-- system cache key.
--
-- The engraved systems are cached under a key built from VERSION, the GABC
-- source and the options (see render_gabc in init.lua). VERSION only covers
-- this package and must be bumped by hand: after a vendor/gabc update, or a
-- local edit of the engine or of a package module, the old renders were
-- reused until the cache was cleared. Hash the executed Lua sources instead:
-- content, not a git id, so an installed package without .git behaves like
-- the checkout, and local edits invalidate the cache just like a new commit.
--
-- The .lua.sha256 sidecars are not used: they hash the .moon sources, four
-- runtime engine modules (glyphs.lua and the nabc font tables) have none,
-- and the installed package ships no engine sidecar. Reading the .lua files
-- covers the executed code everywhere.
--
-- The digest is computed once per process (and per root) and memoized.

gabc_sha1 = require "gabc_sha1"
lfs = require "lfs"

-- Package modules that only draw slices already in the cache: the SVG
-- reader, the direct renderer and its music font. They never produce what is
-- stored there (.svg, .pdf, .manifest, .series), so a change to them must not
-- invalidate the cache. gabc_pdf stays hashed: it writes the cached PDFs.
-- Add a module here only when nothing but drawing depends on it; a new
-- module is hashed by default. The list applies to packages/gabc alone.
drawing_modules = {
   ["gabc_direct.lua"]: true
   ["gabc_svg.lua"]: true
   ["gabc_musicfont.lua"]: true
}

digests = {}

-- Lua sources under `directory`, as { path, relative }, `relative` being the
-- path from the repository root (prefixed by `prefix`) so the engine and the
-- package trees cannot collide. `skip` names directories (and Lua files) to
-- leave out.
collect = (directory, prefix, files, skip) ->
   ok, iterator, state = pcall lfs.dir, directory
   return unless ok
   for entry in iterator, state
      if entry != "." and entry != ".."
         path = directory .. "/" .. entry
         relative = prefix .. "/" .. entry
         mode = lfs.attributes path, "mode"
         if mode == "directory"
            collect path, relative, files, skip unless skip and skip[entry]
         elseif mode == "file" and (entry\match "%.lua$") and not (skip and skip[entry])
            files[#files + 1] = { :path, :relative }

-- SHA1 of the Lua sources under <root>/vendor/gabc (runtime modules only)
-- and <root>/packages/gabc. Sorted paths and contents, so the digest only
-- depends on the code.
digest = (root) ->
   root = root or "."
   return digests[root] if digests[root]
   files = {}
   collect root .. "/vendor/gabc", "vendor/gabc", files, { test: true, tools: true }
   collect root .. "/packages/gabc", "packages/gabc", files, drawing_modules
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
