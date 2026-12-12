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

# The unit specs, then the one-process SILE spec (only for the whole suite:
# a single spec via SPEC= stays fast).
test: test-unit
	@if [ "$(SPEC)" = "spec" ]; then $(MAKE) --no-print-directory test-sile; fi

# The SILE spec: one SILE process runs every command, option and branch of
# packages/gabc/init.moon (spec/sile/suite.sil, assertions in Lua).
test-sile:
	rm -rf tmp/spec-sile
	mkdir -p tmp/spec-sile
	timeout 300 prlimit --as=4000000000 $(SILE) -o tmp/spec-sile/out.pdf spec/sile/suite.sil

# The SILE spec under the minimal line hook of tools/linecov (init.lua only),
# merging its hits into luacov.stats.out.
coverage-sile-run:
	rm -rf tmp/spec-sile tmp-gabc
	mkdir -p tmp/spec-sile
	GABC_LINECOV=1 timeout 300 prlimit --as=4000000000 $(SILE) \
		-e 'require("spec.sile.coverage").start()' \
		-o tmp/spec-sile/out.pdf spec/sile/suite.sil

# Line coverage of init.lua alone, from the SILE spec.
coverage-sile:
	@trap 'rm -f luacov.stats.out luacov.report.out' EXIT; \
	rm -f luacov.stats.out luacov.report.out; \
	$(MAKE) --no-print-directory coverage-sile-run && \
	luacov && \
	$(LUAJIT) tools/coverage.lua luacov.report.out packages/gabc/init.lua

# Line coverage of packages/gabc with luacov (.luacov) for the unit specs and
# the SILE spec (init.lua): the raw report is filtered by tools/coverage.lua
# (a missed line without bytecode, e.g. the last constant field of a table
# constructor, is not a gap), then cleaned up even on failure.
coverage:
	@trap 'rm -f luacov.stats.out luacov.report.out' EXIT; \
	rm -f luacov.stats.out luacov.report.out; \
	busted -c --exclude-pattern='%.moon' spec && \
	$(MAKE) --no-print-directory coverage-sile-run && \
	luacov && \
	$(LUAJIT) tools/coverage.lua

# Recompile the MoonScript sources of this repository to their .lua output.
lua:
	tools/refresh-lua.sh

clean:
	rm -rf tmp-gabc tmp examples/demo.pdf

.PHONY: demo check test test-unit test-sile coverage coverage-sile coverage-sile-run lua clean
