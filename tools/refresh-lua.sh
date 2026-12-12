#!/bin/sh
# Recompile every MoonScript module of this repository and refresh the
# fingerprint sidecars. Run this after editing any .moon under
# packages/gabc/, tools/ or spec/: moonc produces the .lua, and for the
# package modules the sidecar stores the sha256 of the .moon without a
# trailing newline, as the loader expects. tools/ and spec/ have no sidecar.
# vendor/gabc is the engine submodule: it has its own tools/refresh-lua.sh.
set -eu

cd "$(dirname "$0")/.."

find packages/gabc -type f -name '*.moon' | LC_ALL=C sort | while IFS= read -r moon; do
    lua=${moon%.moon}.lua
    hash=$lua.sha256
    # `moonc -p` is the same compiler output as `moonc <file>`, on stdout.
    moonc -p "$moon" > "$lua"
    printf '%s' "$(sha256sum "$moon" | cut -d ' ' -f 1)" > "$hash"
    echo "refreshed $lua + $hash"
done

find tools -type f -name '*.moon' | LC_ALL=C sort | while IFS= read -r moon; do
    lua=${moon%.moon}.lua
    moonc -p "$moon" > "$lua"
    echo "refreshed $lua"
done

if [ -d spec ]; then
    find spec -type f -name '*.moon' | LC_ALL=C sort | while IFS= read -r moon; do
        lua=${moon%.moon}.lua
        moonc -p "$moon" > "$lua"
        echo "refreshed $lua"
    done
fi
