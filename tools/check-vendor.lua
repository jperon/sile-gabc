-- Loads every engine module of the vendor/gabc submodule under a bare LuaJIT
-- and engraves a tiny SVG. Reproducible check that the engine is
-- self-contained (no KOReader module).
--
--   luajit tools/check-vendor.lua
--
-- Run from the repository root.

package.path = "vendor/gabc/?.lua;vendor/gabc/?/init.lua;" .. package.path

-- Only the runtime modules: the top-level ones and the exsurge/ tree. The
-- submodule also carries test/ and tools/, which are development material
-- (the specs need their own harness and fixtures, not this package.path).
local names = {}
local pipe = assert(io.popen(
   "cd vendor/gabc && (find . -maxdepth 1 -name '*.lua'; find ./exsurge -name '*.lua') | sort"))
for path in pipe:lines() do
   local name = path:gsub("^%./", ""):gsub("%.lua$", ""):gsub("/", ".")
   names[#names + 1] = name
end
pipe:close()

local failures = 0
for _, name in ipairs(names) do
   local ok, err = pcall(require, name)
   if not ok then
      failures = failures + 1
      io.stderr:write("FAIL " .. name .. ": " .. tostring(err) .. "\n")
   end
end
print(string.format("%d engine modules, %d failure(s)", #names, failures))

require("gabc_env").set(require "gabc_pure")
local engine = require "gabc_engine"
local svg, lines, err = engine.render("name: Test;\n%%\n(c4) Ký(f)ri(g)e(gh) (::)\n", 500, {})
assert(svg, err)
print(string.format("engine render OK: %d bytes, %d system(s)", #svg, #lines))

os.exit(failures == 0 and 0 or 1)
