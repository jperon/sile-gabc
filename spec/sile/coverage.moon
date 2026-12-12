-- Coverage bootstrap for the SILE spec, loaded before the document with
--   sile -e 'require("spec.sile.coverage").start()' ...
-- so that the top-level lines of packages/gabc/init.moon (requires, settings,
-- command registration) are measured too. The spec's \runinitspec stops the
-- hook and writes the stats (see spec/sile/init_spec.moon).
M = {}

M.start = ->
   linecov = require "tools.linecov"
   source = debug.getinfo(1, "S").source
   root = source\match("^@(.-)/spec/sile/coverage%.lua$") or "."
   package.path = root .. "/vendor/gabc/?.lua;" .. root .. "/vendor/gabc/?/init.lua;" ..
      root .. "/packages/gabc/?.lua;" .. package.path
   -- The engine digest hashes the whole vendored engine once per run: warm it
   -- before the hook, or that one-time cost dominates the measurement.
   require("gabc_engine_digest").digest root
   linecov.start root .. "/packages/gabc/init.lua"
   _G.GABC_LINECOV_HANDLE = linecov

M
