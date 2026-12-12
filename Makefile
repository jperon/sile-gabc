SILE ?= sile
LUAJIT ?= luajit
# Directory or single spec file: make test SPEC=spec/gabc_bars_spec.lua
SPEC ?= spec

# The engine is the vendor/gabc submodule; fetch it on first use.
vendor/gabc/gabc_engine.lua:
	git submodule update --init vendor/gabc

demo: vendor/gabc/gabc_engine.lua
	$(SILE) examples/demo.sil

check: vendor/gabc/gabc_engine.lua
	timeout 120 prlimit --as=4000000000 $(LUAJIT) tools/check-vendor.lua

# Fast unit specs under bare LuaJIT (no SILE). One file: make test-unit SPEC=...
# Exclude .moon: busted would otherwise run foo_spec.lua and foo_spec.moon.
test-unit:
	busted --exclude-pattern='%.moon' $(SPEC)

# The unit specs, then the single SILE smoke test (only for the whole suite:
# a single spec via SPEC= stays fast).
test: test-unit
	@if [ "$(SPEC)" = "spec" ]; then spec/smoke.sh; fi

# One SILE smoke test: engraves a single short \gabc and checks the PDF.
test-smoke:
	spec/smoke.sh

# Line coverage of packages/gabc with luacov (.luacov): the raw report is
# filtered by tools/coverage.lua (a missed line without bytecode, e.g. the
# last constant field of a table constructor, is not a gap), then cleaned up
# even on failure.
coverage:
	@trap 'rm -f luacov.stats.out luacov.report.out' EXIT; \
	rm -f luacov.stats.out luacov.report.out; \
	busted -c --exclude-pattern='%.moon' spec && \
	luacov && \
	$(LUAJIT) tools/coverage.lua

# Recompile the MoonScript sources of this repository to their .lua output.
lua:
	tools/refresh-lua.sh

clean:
	rm -rf tmp-gabc tmp examples/demo.pdf

.PHONY: demo check test test-unit test-smoke coverage lua clean
