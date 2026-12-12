-- linecov: minimal line coverage of one Lua file, for the SILE spec.
--
-- The luacov hook traces every line of every file (SILE, the vendored engine,
-- the specs) and was measured at ~140 s for the SILE smoke test alone. This
-- hook only counts the lines of one target chunk: it compares the source of
-- the running function with the target source (interned strings, so the
-- comparison is cheap) and increments a table. The result is merged into a
-- luacov stats file, so `luacov` still writes the report that
-- tools/coverage.lua filters.
--
-- Usage (from a SILE run, see spec/sile/coverage.moon and suite.moon):
--   local cov = require "tools.linecov"
--   cov.start(debug.getinfo(some_function_of_the_module, "S").source)
--   ...
--   cov.stop()
--   cov.write("luacov.stats.out")

local M = {}

local target = nil -- source string, e.g. "@packages/gabc/init.lua"
local hits = {}
local active = false

local function hook ()
   local info = debug.getinfo(2, "Sl")
   if info.source == target then
      local line = info.currentline
      hits[line] = (hits[line] or 0) + 1
   end
end

-- Start counting the lines of `source` (a value of debug.getinfo's `source`
-- field, "@path/to/file.lua"). Any previous counts are discarded.
function M.start (source)
   if source:sub(1, 1) ~= "@" then
      source = "@" .. source
   end
   target = source
   hits = {}
   debug.sethook(hook, "l")
   active = true
end

function M.stop ()
   if active then
      debug.sethook()
      active = false
   end
end

-- Filename used by luacov for a source string: no "@", no leading "./".
local function filename (source)
   return (source:gsub("^@", ""):gsub("^%.[/\\]", ""))
end

-- Read a luacov stats file: "max:filename" then max hit counts.
local function load_stats (path)
   local data = {}
   local fd = io.open(path, "r")
   if not fd then
      return data
   end
   while true do
      local max = fd:read("*n")
      if not max then break end
      if fd:read(1) ~= ":" then break end
      local name = fd:read("*l")
      if not name then break end
      local entry = { max = max }
      data[name] = entry
      for i = 1, max do
         local count = fd:read("*n")
         if not count then break end
         if fd:read(1) ~= " " then break end
         if count > 0 then entry[i] = count end
      end
   end
   fd:close()
   return data
end

local function save_stats (path, data)
   local names = {}
   for name in pairs(data) do names[#names + 1] = name end
   table.sort(names)
   local fd = assert(io.open(path, "w"))
   for _, name in ipairs(names) do
      local entry = data[name]
      fd:write(entry.max, ":", name, "\n")
      for i = 1, entry.max do
         fd:write(tostring(entry[i] or 0), " ")
      end
      fd:write("\n")
   end
   fd:close()
end

-- Merge the counted lines into `statsfile` (default luacov.stats.out), in the
-- luacov stats format. The target file's max line is the number of lines of
-- its source, so lines never executed are still in the report as misses.
function M.write (statsfile)
   statsfile = statsfile or "luacov.stats.out"
   local name = filename(target)
   local data = load_stats(statsfile)
   local entry = data[name] or { max = 0 }
   data[name] = entry
   local n = 0
   for _ in io.lines(name) do n = n + 1 end
   if n > entry.max then entry.max = n end
   for line, count in pairs(hits) do
      entry[line] = (entry[line] or 0) + count
      if line > entry.max then entry.max = line end
   end
   save_stats(statsfile, data)
end

return M
