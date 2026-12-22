local fake = {
  tree = { },
  children = { }
}
package.loaded["lfs"] = nil
package.preload["lfs"] = function()
  return {
    dir = function(path)
      local entries = fake.children[path]
      if not (entries) then
        error("no such directory: " .. path)
      end
      local i = 0
      return function()
        i = i + 1
        return entries[i]
      end
    end,
    attributes = function(path, field)
      local mode = fake.tree[path]
      if not (mode) then
        return nil
      end
      if field == "mode" then
        return mode
      end
      return {
        mode = mode
      }
    end
  }
end
local digest = require("gabc_engine_digest").digest
local sha1 = require("gabc_sha1")
local write
write = function(path, content)
  local handle = assert(io.open(path, "wb"))
  handle:write(content)
  return handle:close()
end
local populate
populate = function(base, node)
  os.execute("mkdir -p '" .. base .. "'")
  fake.tree[base] = "directory"
  fake.children[base] = { }
  for name, value in pairs(node) do
    fake.children[base][#fake.children[base] + 1] = name
    local path = base .. "/" .. name
    if type(value) == "table" then
      populate(path, value)
    else
      fake.tree[path] = "file"
      write(path, value)
    end
  end
end
local setup_root
setup_root = function(name, trees)
  local root = "tmp/spec-digest/" .. name
  os.execute("rm -rf '" .. root .. "'")
  for sub, tree in pairs(trees) do
    populate(root .. "/" .. sub, tree)
  end
  return root
end
local engine_tree = {
  ["a.lua"] = "A",
  ["z.lua"] = "Z",
  ["sub"] = {
    ["b.lua"] = "B"
  },
  ["test"] = {
    ["t.lua"] = "T"
  },
  ["tools"] = {
    ["x.lua"] = "X"
  },
  ["notes.txt"] = "N"
}
local package_tree = {
  ["init.lua"] = "I",
  ["util.lua"] = "U"
}
local both_digest = "1ee7ce4a475442e41eb72fbee54b3feb73ddd0a4"
return describe("gabc_engine_digest.digest", function()
  after_each(function()
    return os.execute("rm -rf tmp/spec-digest")
  end)
  it("hashes the sorted engine and package sources, skipping test/, tools/ and non-Lua files", function()
    local root = setup_root("sources", {
      ["vendor/gabc"] = engine_tree,
      ["packages/gabc"] = package_tree
    })
    return assert.are.equal(both_digest, digest(root))
  end)
  it("gives the same digest when only the excluded trees differ", function()
    local root = setup_root("excluded", {
      ["vendor/gabc"] = {
        ["a.lua"] = "A",
        ["z.lua"] = "Z",
        ["sub"] = {
          ["b.lua"] = "B"
        },
        ["test"] = {
          ["other.lua"] = "other"
        },
        ["README.md"] = "doc"
      },
      ["packages/gabc"] = package_tree
    })
    return assert.are.equal(both_digest, digest(root))
  end)
  it("does not depend on the root path", function()
    local first = setup_root("path-a", {
      ["vendor/gabc"] = engine_tree,
      ["packages/gabc"] = package_tree
    })
    local second = setup_root("path-b", {
      ["vendor/gabc"] = engine_tree,
      ["packages/gabc"] = package_tree
    })
    return assert.are.equal(digest(first), digest(second))
  end)
  it("changes with the content of an engine module", function()
    local root = setup_root("engine-changed", {
      ["vendor/gabc"] = {
        ["a.lua"] = "A2"
      },
      ["packages/gabc"] = package_tree
    })
    return assert.are.equal("e8a83a4f499f191e7f99f3d78e73deb059c0a869", digest(root))
  end)
  it("changes with the content of a package module", function()
    local root = setup_root("package-changed", {
      ["vendor/gabc"] = engine_tree,
      ["packages/gabc"] = {
        ["init.lua"] = "I2"
      }
    })
    return assert.are.equal("ac954f0669fe6ee7fd7205e2ef03cf2c51404bd4", digest(root))
  end)
  it("ignores the drawing modules of packages/gabc", function()
    local root = setup_root("drawing", {
      ["vendor/gabc"] = engine_tree,
      ["packages/gabc"] = {
        ["init.lua"] = "I",
        ["util.lua"] = "U",
        ["gabc_direct.lua"] = "D",
        ["gabc_svg.lua"] = "S",
        ["gabc_musicfont.lua"] = "F"
      }
    })
    return assert.are.equal(both_digest, digest(root))
  end)
  it("only ignores them inside packages/gabc", function()
    local root = setup_root("vendor-drawing", {
      ["vendor/gabc"] = {
        ["gabc_svg.lua"] = "S"
      },
      ["packages/gabc"] = package_tree
    })
    return assert.are.equal("0acadce1a168feec03a06ae7b5cec82b193a5c8e", digest(root))
  end)
  it("is the SHA1 of the empty string when both trees are missing", function()
    return assert.are.equal("da39a3ee5e6b4b0d3255bfef95601890afd80709", digest("tmp/spec-digest/absent"))
  end)
  return it("memoizes the digest per root", function()
    local root = setup_root("memo", {
      ["vendor/gabc"] = {
        ["a.lua"] = "A"
      },
      ["packages/gabc"] = package_tree
    })
    local first = digest(root)
    write(root .. "/vendor/gabc/a.lua", "changed")
    return assert.are.equal(first, digest(root))
  end)
end)
