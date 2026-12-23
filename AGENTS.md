# AGENTS.md

Paquet SILE pour graver le chant grégorien écrit en GABC, sans dépendance
TeX. Ce dépôt ne contient que l'intégration SILE ; le graveur est le sous-module
`vendor/gabc` ([gabc-engine](https://github.com/jperon/gabc-engine)).

## Structure

- `packages/gabc/` : l'intégration SILE, écrite en MoonScript.
  - `init.moon` : commandes `\gabc`, environnement `gabc`, `\gabcfile`,
    gestionnaire `raw`, options, cache, rendu SVG → PDF.
  - `gabc_util.moon` : helpers purs (en-tête GABC, options, décodage PNG,
    découpe SVG), sans dépendance SILE.
  - `gabc_bars.moon`, `gabc_engine_digest.moon` : barres des systèmes,
    empreinte du moteur.
  - `gabc_pdf.moon` : condensation PDF des paroles (`lyricwidthscale`) :
    marquage des tspan lyriques dans le SVG, mise à l'échelle des matrices de
    texte dans le PDF de Ghostscript, à longueur de flux constante.
  - `gabc_direct.moon` : rendu direct d'une tranche SVG par l'outputter de
    SILE (`renderer=direct`) : sélection de la fenêtre, police musicale
    générée depuis les `<defs>`, dessin des paroles, des notes, des traits et
    des images PNG (décodées dans le cache sous un nom tiré de leur contenu),
    cache d'une pièce. `init.moon` n'en garde que l'appel et le repli.
  - `gabc_options.moon` : helpers d'options SILE (settings, nombres,
    échelles, décalages, dimensions du moteur), SILE/SU lus à l'appel.
  - `gabc_async.moon` : file de tâches du pool de gravure asynchrone (prise
    atomique par rename, marqueurs de fin), pure ; `async-worker.sil` est le
    document qu'exécute chaque worker.
  - Chaque module a son `.lua` compilé et un sidecar `.lua.sha256`
    (empreinte du `.moon`, vérifiée par le chargeur).
- `spec/` : specs busted (`*_spec.moon`) et le spec SILE de `init.moon`
  (`spec/sile/` : `suite.sil`, `suite.moon`, et `coverage.moon` pour la
  mesure) ; leurs `.lua` compilés sont versionnés aussi.
- `examples/` : `demo.sil`, `kyrie-iii.gabc`, `laetare-jerusalem.gabc`,
  `puer-natus.gabc`, `lettrine-puer-natus.png`, `P.webp`.
- `tools/check-vendor.lua` : charge le moteur sous LuaJIT nu et grave un SVG.
- `tools/linecov.lua` : hook de ligne minimal mesurant `init.lua` seul.
- `vendor/gabc/` : sous-module gabc-engine (sources `.moon`, `.lua`, tests).
- `Makefile`, `flake.nix` : build et environnement.
- `README.md` : usage, options, choix de rendu, cache, licences.

## Commandes

Depuis la racine du dépôt :

- `make lua` : recompile tous les `.moon` (paquet, tools, spec) en `.lua` et
  régénère les `.lua.sha256` (`tools/refresh-lua.sh`).
- `make test` : `make test-unit` puis le spec SILE (`make test-sile`) ;
  total mesuré ≤ 3 s.
- `make test-unit` : specs busted rapides (< 5 s) sous LuaJIT nu, sans SILE.
- `make test-unit SPEC=spec/gabc_bars_spec.lua` : un seul spec.
- `make test-sile` : le spec SILE d'`init.moon` en un seul processus SILE
  (`spec/sile/suite.sil`, assertions en Lua dans `spec/sile/suite.moon`),
  ~2,3 s.
- `make coverage-sile` : le même spec sous le hook de ligne de
  `tools/linecov.lua` (init.lua seul), puis `luacov` et `tools/coverage.lua` ;
  ~10 s, contre ~137 s pour luacov sur un seul scénario.
- `make coverage` : les specs busted sous luacov, puis le spec SILE sous
  linecov (init.lua), puis `tools/coverage.lua` sur le rapport fusionné
  (`.luacov` : `packages/gabc/*.lua`). Une ligne manquée sans bytecode
  (dernier champ constant d'une table) n'est pas une lacune ; code de sortie
  1 s'il reste une vraie lacune. Efface ensuite `luacov.*.out`, même en cas
  d'échec ; ~15 s.
- `make demo` : grave `examples/demo.pdf` avec le `sile` du `PATH`.
- `make check` : charge tous les modules du moteur sous LuaJIT nu et grave un
  SVG (`tools/check-vendor.lua`), avec limite mémoire et `timeout 120`.
- `make clean` : supprime `tmp/`, `tmp-gabc/` et `examples/demo.pdf`.

Avec Nix :

- `nix develop` : sile, librsvg, ghostscript, poppler-utils, et sous LuaJIT
  busted, moonscript (`moonc`) et luacov.
- `nix build` puis `./result/bin/sile examples/demo.sil` ; ou `nix run . -- examples/demo.sil`.
- `nix flake check` : lance tous les checks ci-dessous.
- `checks.default` : construit le paquet et grave `examples/demo.sil`.
- `checks.vendor` : `make check` (modules du moteur sous LuaJIT nu).
- `checks.tests` : `make test-unit` (specs busted sous LuaJIT, sans SILE).
- `checks.tests-sile` : `make test-sile` (spec SILE avec le paquet construit).
- `checks.lua-sync` : chaque `.lua` versionné (packages/, tools/, spec/) doit
  être `moonc -p` de son `.moon`, et chaque sidecar `.lua.sha256` le sha256 de
  son `.moon` : échoue sur un `.lua` édité à la main ou un `make lua` oublié.

Le sous-module doit être initialisé avant tout : `git submodule update --init`.

## Tests

N'en lancer que des ciblés et courts (`make test`, `make check` ; le `check`
Nix grave une seule démo). Jamais de suite complète, d'arène ni de benchmark
sans consigne explicite.

## Interdictions

- Ne jamais éditer un `.lua` compilé à la main : on édite le `.moon`, puis
  `make lua`.
- `vendor/gabc` est le sous-module gabc-engine : **ne jamais le modifier
  ici**. Un correctif du moteur se fait dans
  https://github.com/jperon/gabc-engine, puis on met à jour le sous-module.
- Ne pas changer le paquet en moteur : la gravure appartient au moteur, le
  paquet ne fait que l'intégration SILE.
- `tmp-gabc/` (cache du rendu) et `tmp/` (specs, smoke) sont générés et
  ignorés par git : ne pas les committer.
- Le pool asynchrone ne doit jamais graver autrement : `async-worker.sil` et
  la commande interne `gabcworker` passent par le même `render_gabc`
  synchrone, avec la largeur, les dimensions, les options et les polices
  transmises dans la tâche. Toute évolution de `render_gabc` doit rester
  appelable ainsi.
