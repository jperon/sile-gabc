SILE ?= sile
LUAJIT ?= luajit

# The engine is the vendor/gabc submodule; fetch it on first use.
vendor/gabc/gabc_engine.lua:
	git submodule update --init vendor/gabc

demo: vendor/gabc/gabc_engine.lua
	$(SILE) examples/demo.sil

check: vendor/gabc/gabc_engine.lua
	timeout 120 prlimit --as=4000000000 $(LUAJIT) tools/check-vendor.lua

# Recompile the MoonScript sources of this repository to their .lua output.
lua:
	tools/refresh-lua.sh

clean:
	rm -rf tmp-gabc examples/demo.pdf

.PHONY: demo check lua clean
