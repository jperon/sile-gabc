# AGENTS.md

Paquet SILE pour graver le chant grégorien écrit en GABC, sans dépendance
TeX. Ce dépôt ne contient que l'intégration SILE ; le graveur est le sous-module
`vendor/gabc` ([gabc-engine](https://github.com/jperon/gabc-engine)).

## Structure

- `packages/gabc/init.lua` : l'intégration SILE (commandes `\gabc`,
  environnement `gabc`, `\gabcfile`, gestionnaire `raw`, options, cache,
  rendu SVG → PDF).
- `examples/` : `demo.sil` (démonstration) et `kyrie.gabc`.
- `tools/check-vendor.lua` : charge le moteur sous LuaJIT nu et grave un SVG.
- `vendor/gabc/` : sous-module gabc-engine (sources `.moon`, `.lua`, tests).
- `Makefile`, `flake.nix` : build et environnement.
- `README.md` : usage, options, choix de rendu, cache, licences.

## Commandes

Depuis la racine du dépôt :

- `make demo` : grave `examples/demo.pdf` avec le `sile` du `PATH`.
- `make check` : charge tous les modules du moteur sous LuaJIT nu et grave un
  SVG (`tools/check-vendor.lua`), avec limite mémoire et `timeout 120`.
- `make clean` : supprime `tmp-gabc/` et `examples/demo.pdf`.

Avec Nix :

- `nix develop` : sile, librsvg, ghostscript, poppler-utils.
- `nix build` puis `./result/bin/sile examples/demo.sil` ; ou `nix run . -- examples/demo.sil`.
- `nix flake check` : construit et grave la démo (sortie `checks.default`).

Le sous-module doit être initialisé avant tout : `git submodule update --init`.

## Tests

N'en lancer que des ciblés et courts (`make check`, quelques secondes ; le
`check` Nix grave une seule démo). Jamais de suite complète, d'arène ni de
benchmark sans consigne explicite.

## Interdictions

- `vendor/gabc` est le sous-module gabc-engine : **ne jamais le modifier
  ici**. Un correctif du moteur se fait dans
  https://github.com/jperon/gabc-engine, puis on met à jour le sous-module.
- Ne pas changer le paquet en moteur : la gravure appartient au moteur, le
  paquet ne fait que l'intégration SILE.
- `tmp-gabc/` est un cache généré, ignoré par git : ne pas le committer.
