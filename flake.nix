{
  description = "sile-gabc: Gregorian chant from GABC for SILE";

  # A flake only sees a submodule's content when it asks for it (Nix >= 2.27).
  # vendor/gabc is the gabc-engine submodule, so the build needs it.
  inputs.self.submodules = true;

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs = { self, nixpkgs }:
    let
      lib = nixpkgs.lib;
      systems = [ "x86_64-linux" "aarch64-linux" "x86_64-darwin" "aarch64-darwin" ];
      forAllSystems = f: lib.genAttrs systems (system: f system nixpkgs.legacyPackages.${system});

      # The package version lives in packages/gabc/init.lua (VERSION). Read it
      # from there so the flake and the Lua package cannot diverge.
      sileGabcVersion =
        let
          lines = lib.splitString "\n" (builtins.readFile ./packages/gabc/init.lua);
          found = lib.findFirst (m: m != null) null
            (map (line: builtins.match ".*sile-gabc/([0-9]+\\.[0-9]+\\.[0-9]+).*" line) lines);
        in
        if found == null then
          throw "sile-gabc: VERSION not found in packages/gabc/init.lua"
        else
          lib.head found;

      # Shared between the package wrapper (which exports it) and the checks:
      # demo.sil needs FreeSerif, and the SVG renderer must see the same
      # fontconfig faces as SILE. Never the host fontconfig.
      fontconfig = pkgs:
        pkgs.makeFontsConf { fontDirectories = [ pkgs.freefont_ttf ]; };

      # Hermetic, reproducible build/check environment.
      reproEnv = {
        SOURCE_DATE_EPOCH = "315532800"; # 1980-01-01, the classic floor
        TZ = "UTC";
        LC_ALL = "C.UTF-8";
      };

      # Only what the package, the demo and the checks actually read. The
      # flake source already has the submodule (inputs.self.submodules);
      # .git, tmp-gabc/ (render cache) and generated PDFs stay out.
      filteredSrc = src:
        let
          root = toString src;
          allowedTop =
            [ "flake.nix" "flake.lock" "README.md" "LICENSE" "Makefile"
              ".busted" ".luacov" ];
          vendorAllowed = rel: base:
            let dir = builtins.dirOf rel; in
            (dir == "vendor/gabc" || lib.hasPrefix "vendor/gabc/exsurge" dir)
            && (lib.hasSuffix ".lua" base
                || builtins.elem base [ "LICENSE" "LICENSE-OFL.txt" "README.md" ]);
        in
        lib.cleanSourceWith {
          inherit src;
          filter = path: type:
            let
              rel = lib.removePrefix (root + "/") (toString path);
              base = builtins.baseNameOf path;
              top = lib.head (lib.splitString "/" rel);
            in
            if type == "directory" then
              !(builtins.elem base [ ".git" "tmp-gabc" ])
            else if rel == toString src then
              true
            else
              builtins.elem rel allowedTop
              || top == "packages"
              || top == "tools"
              || top == "spec"
              || (top == "examples" && !(lib.hasSuffix ".pdf" base))
              || (lib.hasPrefix "vendor/gabc/" rel && vendorAllowed rel base);
        };
    in
    {
      packages = forAllSystems (system: pkgs:
        let
          # One derivation, two wrappers. The default rendering converts each
          # SVG system with rsvg-convert (librsvg) and rewrites it with
          # Ghostscript; the `direct` rendering draws it with SILE's outputter
          # and needs neither. `svgTools` only decides what the `sile`
          # wrapper adds to PATH.
          mkSileGabc = { svgTools }: pkgs.stdenv.mkDerivation {
            pname = "sile-gabc";
            version = sileGabcVersion;
            src = filteredSrc ./.;
            nativeBuildInputs = [ pkgs.makeWrapper ];
            buildInputs = [ pkgs.sile ];
            dontConfigure = true;
            dontBuild = true;
            installPhase = ''
              mkdir -p $out/share/sile/packages/gabc $out/share/sile/vendor/gabc $out/bin
              cp -r packages/gabc/. $out/share/sile/packages/gabc/
              # Runtime modules of the engine submodule only (root and
              # exsurge/): .moon sources, their .lua.sha256 sidecars, test/
              # and tools/ are development material, never loaded by SILE.
              # The licences and the engine README stay with the modules
              # they document.
              (cd vendor/gabc && find . -maxdepth 1 -name '*.lua' -exec install -D -m644 {} $out/share/sile/vendor/gabc/{} \;)
              (cd vendor/gabc && find ./exsurge -name '*.lua' -exec install -D -m644 {} $out/share/sile/vendor/gabc/{} \;)
              install -m644 vendor/gabc/LICENSE vendor/gabc/LICENSE-OFL.txt \
                vendor/gabc/README.md $out/share/sile/vendor/gabc/
              makeWrapper ${pkgs.sile}/bin/sile $out/bin/sile \
                --set SILE_PATH $out/share/sile \
                --set FONTCONFIG_FILE ${fontconfig pkgs}${
                  lib.optionalString svgTools
                    " --prefix PATH : ${lib.makeBinPath [ pkgs.librsvg pkgs.ghostscript ]}"}
            '';
            meta = {
              description = "Gregorian chant from GABC for SILE, without TeX";
              homepage = "https://github.com/jperon/sile-gabc";
              license = lib.licenses.mit;
              mainProgram = "sile";
              platforms = lib.platforms.unix;
              sourceProvenance = [ lib.sourceTypes.fromSource ];
            };
          };
          sile-gabc = mkSileGabc { svgTools = true; };
        in
        {
          default = sile-gabc;
          sile-gabc = sile-gabc;
          sile-gabc-direct = mkSileGabc { svgTools = false; };
        });

      apps = forAllSystems (system: _pkgs: {
        default = {
          type = "app";
          program = "${self.packages.${system}.default}/bin/sile";
        };
      });

      devShells = forAllSystems (_system: pkgs: {
        default = pkgs.mkShell {
          packages = [
            pkgs.sile
            pkgs.librsvg
            pkgs.ghostscript
            pkgs.poppler-utils
            pkgs.luajit
            # LuaJIT test tooling: busted specs, moonc for `make lua`,
            # luacov for `make coverage`.
            pkgs.luajitPackages.busted
            pkgs.luajitPackages.moonscript
            pkgs.luajitPackages.luacov
            # `make check` uses timeout and prlimit.
            pkgs.coreutils
            pkgs.util-linux
          ];
          # Make the demo render the same way inside and outside the shell.
          FONTCONFIG_FILE = fontconfig pkgs;
        };
      });

      checks = forAllSystems (system: pkgs: {
        # The engraving of examples/demo.sil, exactly as `nix run .` does it.
        # The build itself is hermetic; the resulting PDF is not bit-identical
        # between runs because libtexpdf stamps the wall clock (CreationDate)
        # and a random font subset tag, neither of which follows
        # SOURCE_DATE_EPOCH. The engraving is otherwise identical.
        default = pkgs.stdenv.mkDerivation {
          pname = "sile-gabc-check";
          version = sileGabcVersion;
          src = filteredSrc ./.;
          buildInputs = [ self.packages.${system}.default ];
          FONTCONFIG_FILE = fontconfig pkgs;
          dontConfigure = true;
          buildPhase = ''
            runHook preBuild
            export HOME=$TMPDIR
            export XDG_CACHE_HOME=$TMPDIR/cache
            mkdir -p $XDG_CACHE_HOME $TMPDIR/run
            cp -r examples $TMPDIR/run/examples
            cd $TMPDIR/run
            sile examples/demo.sil
            test -s examples/demo.pdf
            runHook postBuild
          '';
          installPhase = ''
            runHook preInstall
            mkdir -p $out
            cp examples/demo.pdf $out/demo.pdf
            runHook postInstall
          '';
          inherit (reproEnv) SOURCE_DATE_EPOCH TZ LC_ALL;
        };

        # `make check`: every engine module loads under a bare LuaJIT and a
        # tiny SVG is engraved. No SILE involved.
        vendor = pkgs.stdenv.mkDerivation {
          pname = "sile-gabc-vendor-check";
          version = sileGabcVersion;
          src = filteredSrc ./.;
          nativeBuildInputs = [ pkgs.luajit pkgs.util-linux ];
          dontConfigure = true;
          buildPhase = ''
            runHook preBuild
            export HOME=$TMPDIR
            export XDG_CACHE_HOME=$TMPDIR/cache
            mkdir -p $XDG_CACHE_HOME
            timeout 120 prlimit --as=4000000000 luajit tools/check-vendor.lua
            runHook postBuild
          '';
          installPhase = ''
            runHook preInstall
            mkdir -p $out
            touch $out/vendor-check-ok
            runHook postInstall
          '';
          inherit (reproEnv) SOURCE_DATE_EPOCH TZ LC_ALL;
        };

        # `make test-unit`: the busted specs under bare LuaJIT, without SILE.
        tests = pkgs.stdenv.mkDerivation {
          pname = "sile-gabc-tests";
          version = sileGabcVersion;
          src = filteredSrc ./.;
          nativeBuildInputs = [
            pkgs.gnumake
            pkgs.luajit
            pkgs.luajitPackages.busted
          ];
          dontConfigure = true;
          buildPhase = ''
            runHook preBuild
            export HOME=$TMPDIR
            export XDG_CACHE_HOME=$TMPDIR/cache
            mkdir -p $XDG_CACHE_HOME
            make test-unit
            runHook postBuild
          '';
          installPhase = ''
            runHook preInstall
            mkdir -p $out
            touch $out/tests-ok
            runHook postInstall
          '';
          inherit (reproEnv) SOURCE_DATE_EPOCH TZ LC_ALL;
        };

        # `make test-sile` (spec/sile/): one SILE process runs every command,
        # option and branch of packages/gabc/init.moon with the built package
        # on SILE_PATH, the assertions being written in Lua.
        tests-sile = pkgs.stdenv.mkDerivation {
          pname = "sile-gabc-tests-sile";
          version = sileGabcVersion;
          src = filteredSrc ./.;
          nativeBuildInputs = [ pkgs.gnumake pkgs.coreutils pkgs.util-linux ];
          buildInputs = [ self.packages.${system}.default ];
          FONTCONFIG_FILE = fontconfig pkgs;
          dontConfigure = true;
          buildPhase = ''
            runHook preBuild
            export HOME=$TMPDIR
            export XDG_CACHE_HOME=$TMPDIR/cache
            mkdir -p $XDG_CACHE_HOME
            make test-sile
            runHook postBuild
          '';
          installPhase = ''
            runHook preInstall
            mkdir -p $out
            touch $out/tests-sile-ok
            runHook postInstall
          '';
          inherit (reproEnv) SOURCE_DATE_EPOCH TZ LC_ALL;
        };

        # Every versioned .lua of packages/, tools/ and spec/ must be exactly
        # `moonc -p` of its .moon, and each package sidecar the sha256 of its
        # .moon: fails on a hand-edited .lua or a forgotten `make lua`.
        lua-sync = pkgs.stdenv.mkDerivation {
          pname = "sile-gabc-lua-sync-check";
          version = sileGabcVersion;
          src = filteredSrc ./.;
          nativeBuildInputs = [ pkgs.luajitPackages.moonscript pkgs.diffutils ];
          dontConfigure = true;
          buildPhase = ''
            runHook preBuild
            export HOME=$TMPDIR
            status=0
            for moon in $(find packages tools spec -type f -name '*.moon' | LC_ALL=C sort); do
              lua=''${moon%.moon}.lua
              if ! moonc -p "$moon" | cmp -s - "$lua"; then
                echo "lua-sync: $lua is not moonc -p $moon (run make lua)" >&2
                status=1
              fi
              case "$moon" in
                packages/gabc/*)
                  sidecar="$lua.sha256"
                  expected=$(sha256sum "$moon" | cut -d ' ' -f 1)
                  if [ "$(cat "$sidecar")" != "$expected" ]; then
                    echo "lua-sync: $sidecar is stale (run make lua)" >&2
                    status=1
                  fi
                  ;;
              esac
            done
            test "$status" -eq 0
            runHook postBuild
          '';
          installPhase = ''
            runHook preInstall
            mkdir -p $out
            touch $out/lua-sync-ok
            runHook postInstall
          '';
          inherit (reproEnv) SOURCE_DATE_EPOCH TZ LC_ALL;
        };
      });
    };
}
