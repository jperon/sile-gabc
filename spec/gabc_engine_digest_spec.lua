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
setup_root = function(name, tree)
  local root = "tmp/spec-digest/" .. name
  os.execute("rm -rf '" .. root .. "'")
  populate(root .. "/vendor/gabc", tree)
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
local engine_digest = "118c4ad3abed15355eda021aee5b5b7aa8a7a245"
return describe("gabc_engine_digest.digest", function()
  after_each(function()
    return os.execute("rm -rf tmp/spec-digest")
  end)
  it("hashes the sorted engine sources, skipping test/, tools/ and non-Lua files", function()
    local root = setup_root("sources", engine_tree)
    return assert.are.equal(engine_digest, digest(root))
  end)
  it("gives the same digest when only the excluded trees differ", function()
    local root = setup_root("excluded", {
      ["a.lua"] = "A",
      ["z.lua"] = "Z",
      ["sub"] = {
        ["b.lua"] = "B"
      },
      ["test"] = {
        ["other.lua"] = "other"
      },
      ["README.md"] = "doc"
    })
    return assert.are.equal(engine_digest, digest(root))
  end)
  it("changes with the content of a runtime module", function()
    local root = setup_root("changed", {
      ["a.lua"] = "A2"
    })
    return assert.are.equal("04f1337996afc9917e0101675e7bf0fae9de36fb", digest(root))
  end)
  it("is the SHA1 of the empty string when vendor/gabc is missing", function()
    return assert.are.equal("da39a3ee5e6b4b0d3255bfef95601890afd80709", digest("tmp/spec-digest/absent"))
  end)
  return it("memoizes the digest per root", function()
    local root = setup_root("memo", {
      ["a.lua"] = "A"
    })
    local first = digest(root)
    write(root .. "/vendor/gabc/a.lua", "changed")
    return assert.are.equal(first, digest(root))
  end)
end)
