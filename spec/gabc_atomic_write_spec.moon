-- gabc_util.atomic_write: the cache directory (gabc.cache) is shared by
-- several profiles engraved at the same time, so a cache entry or its
-- manifest must never be visible half-written. Bare LuaJIT, no SILE: the
-- files live under tmp/spec-atomic, the concurrent writers are two luajit
-- processes started by the spec itself.

u = require "gabc_util"
lfs = require "lfs"

directory = "tmp/spec-atomic"
path = directory .. "/entry.manifest"

-- No temporary file may survive, whether the write succeeded or failed.
leftovers = ->
   list = {}
   for entry in lfs.dir directory
      if entry != "." and entry != ".." and entry\match "%.tmp%-"
         list[#list + 1] = entry
   list

read = (file) ->
   handle = io.open file, "rb"
   return nil unless handle
   data = handle\read "*a"
   handle\close!
   data

write = (file, data) ->
   handle = assert io.open file, "wb"
   handle\write data
   handle\close!

writer_script = [[
package.path = "./packages/gabc/?.lua;" .. package.path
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

reset = ->
   os.execute "rm -rf " .. directory
   lfs.mkdir "tmp"
   lfs.mkdir directory

describe "gabc_util.atomic_write", ->
   before_each reset
   after_each ->
      os.execute "rm -rf " .. directory

   it "replaces a file and leaves no temporary behind", ->
      assert.is_true u.atomic_write path, "first"
      assert.is_true u.atomic_write path, "second, longer"
      assert.are.equal "second, longer", read path
      assert.are.same {}, leftovers!

   it "gives every call a distinct temporary name", ->
      first = u.temporary_path path
      second = u.temporary_path path
      assert.are_not.equal first, second
      assert.is_truthy first\match "%.tmp%-%d+%-%d+$"
      assert.are.equal path, first\match "^(.+)%.tmp%-%d+%-%d+$"

   it "removes the temporary when the rename cannot be done", ->
      target = directory .. "/a-directory"
      assert lfs.mkdir target
      ok, err = u.atomic_write target, "data"
      assert.is_nil ok
      assert.is_string err
      assert.are.same {}, leftovers!

   it "never exposes a partial file to a concurrent reader", ->
      -- Two writers, two different lengths: a reader that sees anything but
      -- one of the two complete contents is reading a half-written file.
      content_a = string.rep "a", 100000
      content_b = "b" .. string.rep("b", 137777) .. "\n"
      write path, content_a
      write directory .. "/a.data", content_a
      write directory .. "/b.data", content_b
      write directory .. "/writer.lua", writer_script
      marker_a = directory .. "/a.done"
      marker_b = directory .. "/b.done"
      start = "cd . && luajit " .. directory .. "/writer.lua " .. path .. " "
      os.execute start .. directory .. "/a.data 400 " .. marker_a .. " &"
      os.execute start .. directory .. "/b.data 400 " .. marker_b .. " &"
      deadline = os.time! + 60
      reads = 0
      while os.time! < deadline
         data = read path
         reads += 1
         assert.is_true (data == content_a or data == content_b),
            "partial content after " .. reads .. " reads (" .. #tostring(data) .. " bytes)"
         break if read(marker_a) != nil and read(marker_b) != nil
      assert.is_true read(marker_a) != nil, "writer a did not finish"
      assert.is_true read(marker_b) != nil, "writer b did not finish"
      assert.is_true reads > 1
      data = read path
      assert.is_true (data == content_a or data == content_b)
      assert.are.same {}, leftovers!
