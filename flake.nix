{
  description = "sile-gabc: Gregorian chant from GABC for SILE";

  # A flake only sees a submodule's content when it asks for it (Nix >= 2.27).
  # vendor/gabc is the gabc-engine submodule, so the build needs it.
  inputs.self.submodules = true;

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs = { self, nixpkgs }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" "x86_64-darwin" "aarch64-darwin" ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f system nixpkgs.legacyPackages.${system});
    in
    {
      packages = forAllSystems (system: pkgs:
        let
          sile-gabc = pkgs.stdenv.mkDerivation {
            pname = "sile-gabc";
            version = "0.1.0";
            src = ./.;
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
                --prefix PATH : ${pkgs.lib.makeBinPath [ pkgs.librsvg pkgs.ghostscript ]}
            '';
          };
        in
        {
          default = sile-gabc;
          sile-gabc = sile-gabc;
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
          ];
        };
      });

      checks = forAllSystems (system: pkgs: {
        default = pkgs.stdenv.mkDerivation {
          pname = "sile-gabc-check";
          version = "0.1.0";
          src = ./.;
          nativeBuildInputs = [ self.packages.${system}.default ];
          FONTCONFIG_FILE = pkgs.makeFontsConf {
            fontDirectories = [ pkgs.freefont_ttf ];
          };
          dontConfigure = true;
          buildPhase = ''
            export HOME=$TMPDIR
            export XDG_CACHE_HOME=$TMPDIR/cache
            mkdir -p $XDG_CACHE_HOME
            cp -r examples $TMPDIR/examples
            cd $TMPDIR
            sile examples/demo.sil
            test -s examples/demo.pdf
          '';
          installPhase = ''
            mkdir -p $out
            cp examples/demo.pdf $out/demo.pdf
          '';
        };
      });
    };
}
