-- Loads every engine module of the vendor/gabc submodule under a bare LuaJIT
-- and engraves a tiny SVG. Reproducible check that the engine is
-- self-contained (no KOReader module).
--
--   luajit tools/check-vendor.lua
--
-- Run from the repository root.

package.path = "vendor/gabc/?.lua;vendor/gabc/?/init.lua;" .. package.path
-- Pure helpers of the SILE integration (no SILE dependency) are tested too.
package.path = "packages/gabc/?.lua;" .. package.path

-- Only the runtime modules: the top-level ones and the exsurge/ tree. The
-- submodule also carries test/ and tools/, which are development material
-- (the specs need their own harness and fixtures, not this package.path).
names = {}
pipe = assert(io.popen(
   "cd vendor/gabc && (find . -maxdepth 1 -name '*.lua'; find ./exsurge -name '*.lua') | sort"))
for path in pipe\lines!
   name = path\gsub("^%./", "")\gsub("%.lua$", "")\gsub("/", ".")
   names[#names + 1] = name
pipe\close!

failures = 0
for _, name in ipairs names
   ok, err = pcall(require, name)
   if not ok
      failures = failures + 1
      io.stderr\write "FAIL " .. name .. ": " .. tostring(err) .. "\n"
print string.format("%d engine modules, %d failure(s)", #names, failures)

require("gabc_env").set(require("gabc_pure"))
engine = require "gabc_engine"
svg, lines, err = engine.render("name: Test;\n%%\n(c4) Ký(f)ri(g)e(gh) (::)\n", 500, {})
assert(svg, err)
print string.format("engine render OK: %d bytes, %d system(s)", #svg, #lines)

-- Page break preference: the bar ending each system, its weight and penalty.
bars = require "gabc_bars"
minimal_svg = table.concat {
   '<svg>',
   '<g class="chantLine" transform="translate(0,10)">',
   '<g class="ChantNotationElement HalfBar" transform="translate(10,0)"></g>',
   '<g class="ChantNotationElement DoubleBar" transform="translate(20,0)"></g>',
   '</g>',
   '<g class="chantLine" transform="translate(0,40)">',
   '<g class="ChantNotationElement Virgula" transform="translate(10,0)"></g>',
   '</g>',
   '</svg>',
}
endings = bars.ending_bars(minimal_svg)
assert(endings[1] == "bar@finalis",
   "first system should end on its last bar, got " .. tostring(endings[1]))
assert(endings[2] == "bar@virgula",
   "second system should end on its virgula, got " .. tostring(endings[2]))
assert(bars.page_penalty("bar@finalis", 1) == -150, "finalis penalty at preference 1")
assert(bars.page_penalty("bar@minor", 1) == -50, "minor penalty at preference 1")
assert(bars.page_penalty("bar@virgula", 3) == nil, "virgula gets no penalty")
assert(bars.page_penalty("bar@finalis", 0) == nil, "preference 0 adds no penalty")
assert(bars.page_penalty("bar@finalis", 1000) == -9999, "penalty is clamped, never forcing")
print "bar helpers OK: ending bars, weights and page penalties"

-- Line break preference: a maior near the end of a line attracts the break
-- with a strong preference, unlike the historical behaviour.
bar_source = "name: Test;\n%%\n(c4) a(f) b(g) c(h) d(f) e(g) f(h) " ..
   "g(f) h(g) i(h) (:) j(f) k(g) l(h) m(f) n(g) o(h) p(f) q(g) r(h) (::)\n"
systems = (preference) ->
   out, count, message = engine.render(bar_source, 400,
      { bar_break_preference: preference })
   assert(out, message)
   #count, out
historical, historical_svg = systems(0)
preferred, preferred_svg = systems(3)
-- À largeur 400 les deux préférences donnent le même nombre de systèmes :
-- c'est la coupure choisie qui change, la préférée tombant après la maior.
assert(preferred == historical, string.format(
   "barbreakpreference should not change the system count at width 400 (0: %d, 3: %d)",
   historical, preferred))
assert(bars.ending_bars(preferred_svg)[1] == "bar@maior",
   "the preferred break should fall after the maior, got " ..
      tostring(bars.ending_bars(preferred_svg)[1]))
print string.format("bar break preference OK: %d system(s) at 0 and 3, first break %q -> %q",
   historical, bars.ending_bars(historical_svg)[1], bars.ending_bars(preferred_svg)[1])

os.exit(failures == 0 and 0 or 1)
