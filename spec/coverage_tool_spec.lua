package.path = "./tools/?.lua;" .. package.path
local coverage = require("coverage")
local base = "tmp/spec-coverage"
local write
write = function(path, content)
  local handle = assert(io.open(path, "wb"))
  handle:write(content)
  return handle:close()
end
local mini_module = [[local a = 1
local b = 2
-- no bytecode on this line
return a + b
]]
local mini_codes = {
  "local a = 1",
  "local b = 2",
  "-- no bytecode on this line",
  "return a + b"
}
local mini_report
mini_report = function(missed)
  local lines = { }
  for i = 1, #mini_codes do
    if i == missed then
      lines[i] = "*0 " .. mini_codes[i]
    else
      lines[i] = " 1 " .. mini_codes[i]
    end
  end
  return table.concat({
    string.rep("=", 78),
    base .. "/mini.lua",
    string.rep("=", 78),
    table.concat(lines, "\n") .. "\n"
  }, "\n")
end
return describe("coverage", function()
  before_each(function()
    os.execute("mkdir -p " .. base)
    return write(base .. "/mini.lua", mini_module)
  end)
  after_each(function()
    return os.execute("rm -rf " .. base)
  end)
  it("ignores a missed line without bytecode", function()
    local path = base .. "/no-bytecode.out"
    write(path, mini_report(3))
    local entries = coverage.parse_report(path)
    assert.are.equal(1, #entries)
    assert.are.equal(base .. "/mini.lua", entries[1].file)
    local analysis = coverage.analyze(entries[1].file, entries[1].lines)
    assert.are.same({ }, analysis.gaps)
    assert.are.same({
      3
    }, analysis.ignored)
    assert.are.equal(3, analysis.executable)
    assert.are.equal(3, analysis.covered)
    assert.are.equal(100, analysis.rate)
    return assert.are.equal(0, coverage.exit_code({
      analysis
    }))
  end)
  it("reports a missed line carrying bytecode", function()
    local path = base .. "/bytecode.out"
    write(path, mini_report(2))
    local entries = coverage.parse_report(path)
    local analysis = coverage.analyze(entries[1].file, entries[1].lines)
    assert.are.same({
      2
    }, analysis.gaps)
    assert.are.same({ }, analysis.ignored)
    assert.are.equal(3, analysis.executable)
    assert.are.equal(2, analysis.covered)
    return assert.are.equal(1, coverage.exit_code({
      analysis
    }))
  end)
  return it("flags a module missing from the report", function()
    write(base .. "/absent.lua", mini_module)
    local path = base .. "/missing.out"
    write(path, mini_report(3))
    local results, has_gap = coverage.check(path, {
      base .. "/absent.lua"
    })
    assert.is_true(has_gap)
    assert.are.equal(1, #results)
    assert.is_true(results[1].missing)
    assert.is_true(results[1].forced)
    assert.are.same({
      1,
      2,
      4
    }, results[1].gaps)
    assert.are.equal(0, results[1].covered)
    return assert.are.equal(1, coverage.exit_code(results))
  end)
end)
