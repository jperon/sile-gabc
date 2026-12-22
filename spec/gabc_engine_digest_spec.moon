-- gabc_engine_digest: SHA1 of the engine and package Lua sources, for the
-- system cache key. Runs under bare LuaJIT (no SILE): lfs is not installed
-- there, so it is faked over a tree created under tmp/spec-digest.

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
-- and into the fake lfs tables.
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

-- trees maps a path from the root ("vendor/gabc", "packages/gabc") to its
-- subtree. The fake lfs only knows what populate saw, so an absent tree is
-- absent for the digest too.
setup_root = (name, trees) ->
   root = "tmp/spec-digest/" .. name
   os.execute "rm -rf '" .. root .. "'"
   for sub, tree in pairs trees
      populate root .. "/" .. sub, tree
   root

engine_tree = {
   ["a.lua"]: "A"
   ["z.lua"]: "Z"
   ["sub"]: { ["b.lua"]: "B" }
   ["test"]: { ["t.lua"]: "T" }
   ["tools"]: { ["x.lua"]: "X" }
   ["notes.txt"]: "N"
}

package_tree = {
   ["init.lua"]: "I"
   ["util.lua"]: "U"
}

-- sha1 of "packages/gabc/init.lua\0I\0packages/gabc/util.lua\0U\0
-- vendor/gabc/a.lua\0A\0vendor/gabc/sub/b.lua\0B\0vendor/gabc/z.lua\0Z":
-- sorted relative paths and contents, the test/ and tools/ trees and the
-- non-Lua file excluded.
both_digest = "1ee7ce4a475442e41eb72fbee54b3feb73ddd0a4"

describe "gabc_engine_digest.digest", ->
   after_each ->
      os.execute "rm -rf tmp/spec-digest"

   it "hashes the sorted engine and package sources, skipping test/, tools/ and non-Lua files", ->
      root = setup_root "sources",
         { ["vendor/gabc"]: engine_tree, ["packages/gabc"]: package_tree }
      assert.are.equal both_digest, digest root

   it "gives the same digest when only the excluded trees differ", ->
      root = setup_root "excluded", {
         ["vendor/gabc"]: {
            ["a.lua"]: "A"
            ["z.lua"]: "Z"
            ["sub"]: { ["b.lua"]: "B" }
            ["test"]: { ["other.lua"]: "other" }
            ["README.md"]: "doc"
         }
         ["packages/gabc"]: package_tree
      }
      assert.are.equal both_digest, digest root

   it "does not depend on the root path", ->
      first = setup_root "path-a",
         { ["vendor/gabc"]: engine_tree, ["packages/gabc"]: package_tree }
      second = setup_root "path-b",
         { ["vendor/gabc"]: engine_tree, ["packages/gabc"]: package_tree }
      assert.are.equal digest(first), digest second

   it "changes with the content of an engine module", ->
      root = setup_root "engine-changed",
         { ["vendor/gabc"]: { ["a.lua"]: "A2" }, ["packages/gabc"]: package_tree }
      assert.are.equal "e8a83a4f499f191e7f99f3d78e73deb059c0a869", digest root

   it "changes with the content of a package module", ->
      root = setup_root "package-changed",
         { ["vendor/gabc"]: engine_tree, ["packages/gabc"]: { ["init.lua"]: "I2" } }
      assert.are.equal "ac954f0669fe6ee7fd7205e2ef03cf2c51404bd4", digest root

   it "ignores the drawing modules of packages/gabc", ->
      root = setup_root "drawing",
         { ["vendor/gabc"]: engine_tree,
           ["packages/gabc"]: {
              ["init.lua"]: "I"
              ["util.lua"]: "U"
              ["gabc_direct.lua"]: "D"
              ["gabc_svg.lua"]: "S"
              ["gabc_musicfont.lua"]: "F"
           } }
      assert.are.equal both_digest, digest root

   it "only ignores them inside packages/gabc", ->
      root = setup_root "vendor-drawing",
         { ["vendor/gabc"]: { ["gabc_svg.lua"]: "S" }, ["packages/gabc"]: package_tree }
      assert.are.equal "0acadce1a168feec03a06ae7b5cec82b193a5c8e", digest root

   it "is the SHA1 of the empty string when both trees are missing", ->
      assert.are.equal "da39a3ee5e6b4b0d3255bfef95601890afd80709",
         digest "tmp/spec-digest/absent"

   it "memoizes the digest per root", ->
      root = setup_root "memo",
         { ["vendor/gabc"]: { ["a.lua"]: "A" }, ["packages/gabc"]: package_tree }
      first = digest root
      write root .. "/vendor/gabc/a.lua", "changed"
      assert.are.equal first, digest root
