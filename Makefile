SILE ?= sile
LUAJIT ?= luajit

demo:
	nix-shell -p librsvg --run '$(SILE) examples/demo.sil'

check:
	timeout 120 prlimit --as=4000000000 $(LUAJIT) tools/check-vendor.lua

clean:
	rm -rf tmp-gabc examples/demo.pdf

.PHONY: demo check clean
