-- coverage: filter a luacov report for lines that actually carry bytecode.
--
-- luacov counts a source line as executable unless its line scanner excludes
-- it, even when LuaJIT emits no instruction for that line: the constant
-- fields of a table constructor are folded into the TDUP template, so e.g.
-- the last `["bar@finalis"] = 4` of a table has no bytecode at all. Such a
-- "missed" line is not a coverage gap. This tool reads luacov.report.out,
-- loads each packages/gabc module, walks every prototype with jit.util, and
-- reports the real gaps. Exit code 1 when at least one missed line carries
-- an instruction, 0 otherwise.
--
-- Run as `luajit tools/coverage.lua [report]`; also require-able for the
-- specs (tmp/spec-coverage).

local M = {}

local ju = require "jit.util"

-- Set of line numbers with at least one bytecode instruction in the chunk,
-- nested prototypes included.
function M.instruction_lines(path)
   local lines = {}
   local function walk(fn)
      local pc = 1
      while true do
         local ins = ju.funcbc(fn, pc)
         if not ins then break end
         local info = ju.funcinfo(fn, pc)
         if info.currentline then lines[info.currentline] = true end
         pc = pc + 1
      end
      local i = -1
      while true do
         local k = ju.funck(fn, i)
         if k == nil then break end
         if type(k) == "proto" then walk(k) end
         i = i - 1
      end
   end
   walk(assert(loadfile(path)))
   return lines
end

-- Width of the hit counter column in a luacov report: max hits has
-- #tostring(max_hits) digits, and the counter is printed on that width + 1
-- (`% Nd`, `*...0` for a miss, spaces for a non-executable line). A miss line
-- gives it directly; otherwise the shortest numeric prefix is the counter
-- (a non-executable line has the whole counter as spaces before its code).
local function counter_width(lines)
   for _, line in ipairs(lines) do
      local stars = line:match("^(%*+)0 ")
      if stars then return #stars + 1 end
   end
   local width
   for _, line in ipairs(lines) do
      local counter = line:match("^(%s*%d+) ")
      if counter and counter:match("%d") then
         if not width or #counter < width then width = #counter end
      end
   end
   return width or 0
end

local function classify(line, width)
   if width == 0 or #line < width + 1 then return nil end
   if line:sub(width + 1, width + 1) ~= " " then return nil end
   local field = line:sub(1, width)
   if field:match("^%*+0$") then return "miss" end
   if field:match("%d") and field:match("^[%d%s]+$") then return "hit" end
   return nil
end

-- Parse luacov.report.out into { { file = path, lines = { [n] = "hit"|"miss" } } }.
-- Only the per-file sections are read; the summary at the end is ignored.
function M.parse_report(path)
   local lines = {}
   for line in io.lines(path) do lines[#lines + 1] = line end
   local width = counter_width(lines)
   local files = {}
   local i = 1
   while i <= #lines do
      local header = lines[i]:match("^=+$") and lines[i + 2]
         and lines[i + 2]:match("^=+$")
      if header then
         local name = lines[i + 1]
         if name == "Summary" then break end
         local entry = { file = name, lines = {} }
         files[#files + 1] = entry
         i = i + 3
         local first = i
         while i <= #lines and not (lines[i]:match("^=+$")
            and lines[i + 1] and lines[i + 2]
            and lines[i + 2]:match("^=+$")) do
            local kind = classify(lines[i], width)
            if kind then entry.lines[i - first + 1] = kind end
            i = i + 1
         end
      else
         i = i + 1
      end
   end
   return files
end

-- Cross one file's luacov lines with its bytecode lines. `executable` counts
-- lines that luacov counted AND that carry an instruction; `covered` counts
-- the hit ones; `gaps` are missed lines with bytecode, `ignored` missed
-- lines without any.
function M.analyze(path, luacov_lines)
   local code = M.instruction_lines(path)
   local result = {
      file = path, covered = 0, executable = 0,
      gaps = {}, ignored = {},
   }
   local numbers = {}
   for n in pairs(luacov_lines) do numbers[#numbers + 1] = n end
   table.sort(numbers)
   for _, n in ipairs(numbers) do
      local status = luacov_lines[n]
      if code[n] then
         result.executable = result.executable + 1
         if status == "hit" then
            result.covered = result.covered + 1
         elseif status == "miss" then
            result.gaps[#result.gaps + 1] = n
         end
      elseif status == "miss" then
         result.ignored[#result.ignored + 1] = n
      end
   end
   result.rate = result.executable == 0 and 100
      or result.covered / result.executable * 100
   return result
end

-- Analyze every report entry whose path matches `matcher` (the package
-- modules by default). Returns the analyses and whether a real gap exists.
function M.check(report_path, matcher)
   matcher = matcher or "^packages/gabc/"
   local results, has_gap = {}, false
   for _, entry in ipairs(M.parse_report(report_path)) do
      if entry.file:match(matcher) then
         local analysis = M.analyze(entry.file, entry.lines)
         results[#results + 1] = analysis
         if #analysis.gaps > 0 then has_gap = true end
      end
   end
   return results, has_gap
end

function M.exit_code(results)
   for _, analysis in ipairs(results) do
      if #analysis.gaps > 0 then return 1 end
   end
   return 0
end

function M.main(report_path)
   report_path = report_path or "luacov.report.out"
   local results, has_gap = M.check(report_path)
   local covered, executable = 0, 0
   for _, a in ipairs(results) do
      covered = covered + a.covered
      executable = executable + a.executable
      print(string.format("%s : %d/%d couvertes, %.2f%%",
         a.file, a.covered, a.executable, a.rate))
      if #a.ignored > 0 then
         print(string.format("  %d ligne(s) sans bytecode ignorée(s) : %s",
            #a.ignored, table.concat(a.ignored, ", ")))
      end
      for _, n in ipairs(a.gaps) do
         print(string.format("  ligne %d manquée (vraie lacune)", n))
      end
   end
   local rate = executable == 0 and 100 or covered / executable * 100
   print(string.format("Total : %d/%d couvertes, %.2f%%", covered, executable, rate))
   return has_gap and 1 or 0
end

if arg and arg[0] and arg[0]:match("coverage%.lua$") then
   os.exit(M.main(arg[1]))
end

return M
