-- gabc_engine_digest: SHA1 of the engine Lua sources, for the system cache
-- key. Runs under bare LuaJIT (no SILE): lfs is not installed there, so it is
-- faked over a tree created under tmp/spec-digest.

fake = { tree: {}, children: {} }
package.loaded["lfs"] = nil
package.preload["lfs"] = ->
   {
      dir: (path) ->
         entries = fake.children[path]
         error "no such directory: " .. path unless entries
         i = 0
         ->
            i = i + 1
            entries[i]
      attributes: (path, field) ->
         mode = fake.tree[path]
         return nil unless mode
         if field == "mode"
            return mode
         { mode: mode }
   }

digest = require("gabc_engine_digest").digest
sha1 = require "gabc_sha1"

write = (path, content) ->
   handle = assert io.open path, "wb"
   handle\write content
   handle\close!

-- Mirror a nested { name: content | subtree } table into the real filesystem
-- (under <root>/vendor/gabc) and into the fake lfs tables.
populate = (base, node) ->
   os.execute "mkdir -p '" .. base .. "'"
   fake.tree[base] = "directory"
   fake.children[base] = {}
   for name, value in pairs node
      fake.children[base][#fake.children[base] + 1] = name
      path = base .. "/" .. name
      if type(value) == "table"
         populate path, value
      else
         fake.tree[path] = "file"
         write path, value

setup_root = (name, tree) ->
   root = "tmp/spec-digest/" .. name
   os.execute "rm -rf '" .. root .. "'"
   populate root .. "/vendor/gabc", tree
   root

engine_tree = {
   ["a.lua"]: "A"
   ["z.lua"]: "Z"
   ["sub"]: { ["b.lua"]: "B" }
   ["test"]: { ["t.lua"]: "T" }
   ["tools"]: { ["x.lua"]: "X" }
   ["notes.txt"]: "N"
}

-- sha1 of "a.lua\0A\0sub/b.lua\0B\0z.lua\0Z": sorted relative paths and
-- contents, the test/ and tools/ trees and the non-Lua file excluded.
engine_digest = "118c4ad3abed15355eda021aee5b5b7aa8a7a245"

describe "gabc_engine_digest.digest", ->
   after_each ->
      os.execute "rm -rf tmp/spec-digest"

   it "hashes the sorted engine sources, skipping test/, tools/ and non-Lua files", ->
      root = setup_root "sources", engine_tree
      assert.are.equal engine_digest, digest root

   it "gives the same digest when only the excluded trees differ", ->
      root = setup_root "excluded", {
         ["a.lua"]: "A"
         ["z.lua"]: "Z"
         ["sub"]: { ["b.lua"]: "B" }
         ["test"]: { ["other.lua"]: "other" }
         ["README.md"]: "doc"
      }
      assert.are.equal engine_digest, digest root

   it "changes with the content of a runtime module", ->
      root = setup_root "changed", { ["a.lua"]: "A2" }
      assert.are.equal "04f1337996afc9917e0101675e7bf0fae9de36fb", digest root

   it "is the SHA1 of the empty string when vendor/gabc is missing", ->
      assert.are.equal "da39a3ee5e6b4b0d3255bfef95601890afd80709",
         digest "tmp/spec-digest/absent"

   it "memoizes the digest per root", ->
      root = setup_root "memo", { ["a.lua"]: "A" }
      first = digest root
      write root .. "/vendor/gabc/a.lua", "changed"
      assert.are.equal first, digest root
