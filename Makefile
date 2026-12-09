SILE ?= sile
LUAJIT ?= luajit

demo:
	nix-shell -p librsvg --run '$(SILE) examples/demo.sil'

clean:
	rm -rf tmp-gabc examples/demo.pdf

.PHONY: demo clean
