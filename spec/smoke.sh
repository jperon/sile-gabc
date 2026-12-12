#!/bin/sh
# Single SILE smoke test: engrave one short \gabc and check the PDF exists.
# Slower than the busted specs (SILE startup), so it is kept out of them.
set -eu

cd "$(dirname "$0")/.."

dir=tmp/spec-smoke
rm -rf "$dir"
mkdir -p "$dir"

cat > "$dir/smoke.sil" <<'EOF'
\begin{document}
\use[module=packages.gabc]
\font[family=FreeSerif]
\gabcsetup[cache=tmp/spec-smoke]
\gabc{(c4) A(f) (::)}
\end{document}
EOF

timeout 30 prlimit --as=4000000000 sile -o "$dir/smoke.pdf" "$dir/smoke.sil"

test -s "$dir/smoke.pdf"
echo "smoke OK: $dir/smoke.pdf"
