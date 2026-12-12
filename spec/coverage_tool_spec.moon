-- coverage: filters a luacov report for lines that actually carry bytecode.
-- Runs under bare LuaJIT: a mini Lua module and mini luacov reports are
-- written under tmp/spec-coverage, removed after each test.

package.path = "./tools/?.lua;" .. package.path
coverage = require "coverage"

base = "tmp/spec-coverage"

write = (path, content) ->
   handle = assert io.open path, "wb"
   handle\write content
   handle\close!

-- Lines 1, 2 and 4 compile to bytecode; line 3 is a comment.
mini_module = [[
local a = 1
local b = 2
-- no bytecode on this line
return a + b
]]

mini_codes = {
   "local a = 1"
   "local b = 2"
   "-- no bytecode on this line"
   "return a + b"
}

-- A luacov report for mini_module with width 2 (max hits is 1): ` 1` for a
-- hit line, `*0` for the missed line `missed`.
mini_report = (missed) ->
   lines = {}
   for i = 1, #mini_codes
      lines[i] = if i == missed then "*0 " .. mini_codes[i] else " 1 " .. mini_codes[i]
   table.concat {
      string.rep "=", 78
      base .. "/mini.lua"
      string.rep "=", 78
      table.concat(lines, "\n") .. "\n"
   }, "\n"

describe "coverage", ->
   before_each ->
      os.execute "mkdir -p " .. base
      write base .. "/mini.lua", mini_module

   after_each ->
      os.execute "rm -rf " .. base

   it "ignores a missed line without bytecode", ->
      path = base .. "/no-bytecode.out"
      write path, mini_report 3
      entries = coverage.parse_report path
      assert.are.equal 1, #entries
      assert.are.equal base .. "/mini.lua", entries[1].file
      analysis = coverage.analyze entries[1].file, entries[1].lines
      assert.are.same {}, analysis.gaps
      assert.are.same { 3 }, analysis.ignored
      assert.are.equal 3, analysis.executable
      assert.are.equal 3, analysis.covered
      assert.are.equal 100, analysis.rate
      assert.are.equal 0, coverage.exit_code { analysis }

   it "reports a missed line carrying bytecode", ->
      path = base .. "/bytecode.out"
      write path, mini_report 2
      entries = coverage.parse_report path
      analysis = coverage.analyze entries[1].file, entries[1].lines
      assert.are.same { 2 }, analysis.gaps
      assert.are.same {}, analysis.ignored
      assert.are.equal 3, analysis.executable
      assert.are.equal 2, analysis.covered
      assert.are.equal 1, coverage.exit_code { analysis }

   it "flags a module missing from the report", ->
      write base .. "/absent.lua", mini_module
      path = base .. "/missing.out"
      write path, mini_report 3
      results, has_gap = coverage.check path, { base .. "/absent.lua" }
      assert.is_true has_gap
      assert.are.equal 1, #results
      assert.is_true results[1].missing
      assert.is_true results[1].forced
      assert.are.same { 1, 2, 4 }, results[1].gaps
      assert.are.equal 0, results[1].covered
      assert.are.equal 1, coverage.exit_code results
