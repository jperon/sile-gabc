local u = require("gabc_util")
local lfs = require("lfs")
local directory = "tmp/spec-atomic"
local path = directory .. "/entry.manifest"
local leftovers
leftovers = function()
  local list = { }
  for entry in lfs.dir(directory) do
    if entry ~= "." and entry ~= ".." and entry:match("%.tmp%-") then
      list[#list + 1] = entry
    end
  end
  return list
end
local read
read = function(file)
  local handle = io.open(file, "rb")
  if not (handle) then
    return nil
  end
  local data = handle:read("*a")
  handle:close()
  return data
end
local write
write = function(file, data)
  local handle = assert(io.open(file, "wb"))
  handle:write(data)
  return handle:close()
end
local writer_script = [[package.path = "./packages/gabc/?.lua;" .. package.path
local u = require "gabc_util"
local path, content_path, rounds, marker = arg[1], arg[2], tonumber(arg[3]), arg[4]
local handle = assert(io.open(content_path, "rb"))
local content = handle:read("*a")
handle:close()
for _ = 1, rounds do
   assert(u.atomic_write(path, content))
end
assert(u.atomic_write(marker, ""))
]]
local reset
reset = function()
  os.execute("rm -rf " .. directory)
  lfs.mkdir("tmp")
  return lfs.mkdir(directory)
end
return describe("gabc_util.atomic_write", function()
  before_each(reset)
  after_each(function()
    return os.execute("rm -rf " .. directory)
  end)
  it("replaces a file and leaves no temporary behind", function()
    assert.is_true(u.atomic_write(path, "first"))
    assert.is_true(u.atomic_write(path, "second, longer"))
    assert.are.equal("second, longer", read(path))
    return assert.are.same({ }, leftovers())
  end)
  it("gives every call a distinct temporary name", function()
    local first = u.temporary_path(path)
    local second = u.temporary_path(path)
    assert.are_not.equal(first, second)
    assert.is_truthy(first:match("%.tmp%-%d+%-%d+$"))
    return assert.are.equal(path, first:match("^(.+)%.tmp%-%d+%-%d+$"))
  end)
  it("removes the temporary when the rename cannot be done", function()
    local target = directory .. "/a-directory"
    assert(lfs.mkdir(target))
    local ok, err = u.atomic_write(target, "data")
    assert.is_nil(ok)
    assert.is_string(err)
    return assert.are.same({ }, leftovers())
  end)
  return it("never exposes a partial file to a concurrent reader", function()
    local content_a = string.rep("a", 100000)
    local content_b = "b" .. string.rep("b", 137777) .. "\n"
    write(path, content_a)
    write(directory .. "/a.data", content_a)
    write(directory .. "/b.data", content_b)
    write(directory .. "/writer.lua", writer_script)
    local marker_a = directory .. "/a.done"
    local marker_b = directory .. "/b.done"
    local start = "cd . && luajit " .. directory .. "/writer.lua " .. path .. " "
    os.execute(start .. directory .. "/a.data 400 " .. marker_a .. " &")
    os.execute(start .. directory .. "/b.data 400 " .. marker_b .. " &")
    local deadline = os.time() + 60
    local reads = 0
    while os.time() < deadline do
      local data = read(path)
      reads = reads + 1
      assert.is_true((data == content_a or data == content_b), "partial content after " .. reads .. " reads (" .. #tostring(data) .. " bytes)")
      if read(marker_a) ~= nil and read(marker_b) ~= nil then
        break
      end
    end
    assert.is_true(read(marker_a) ~= nil, "writer a did not finish")
    assert.is_true(read(marker_b) ~= nil, "writer b did not finish")
    assert.is_true(reads > 1)
    local data = read(path)
    assert.is_true((data == content_a or data == content_b))
    return assert.are.same({ }, leftovers())
  end)
end)
