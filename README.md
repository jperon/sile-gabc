# sile-gabc

Grave du chant grégorien écrit en **GABC** dans [SILE](https://sile-typesetter.org/),
comme gregoriotex le fait pour LuaLaTeX — mais **sans aucune dépendance à
TeX/LaTeX/TeX Live**. Le graveur est le portage Lua du moteur
[exsurge](https://github.com/bbloomf/exsurge) extrait de `gabc.koplugin`,
développé dans son propre dépôt [gabc-engine](https://github.com/jperon/gabc-engine)
et intégré ici comme sous-module Git à `vendor/gabc`.

Testé avec SILE 0.15.13 (LuaJIT).

## Installation

Le moteur est un sous-module : après un clone, l'initialiser une fois.

```sh
git clone --recursive <url-du-dépôt>
# ou, dans un clone existant :
git submodule update --init
```

Avec Nix (flake fourni : nixpkgs `nixos-unstable`, Linux et macOS) :

```sh
# exécution ponctuelle du binaire enveloppé
nix run . -- examples/demo.sil

# installation dans le profil
nix profile install .

# environnement de développement (sile, librsvg, ghostscript, poppler-utils, luajit)
nix develop
```

Avec direnv : `direnv allow` puis `make demo` (le `.envrc` fait `use flake`).

Le paquet s'installe sous `$out/share/sile/packages/gabc` et
`$out/share/sile/vendor/gabc` ; le wrapper `bin/sile` positionne `SILE_PATH`
vers `$out/share/sile`, met `rsvg-convert` (librsvg) et `gs` (Ghostscript)
dans le `PATH`, et fixe `FONTCONFIG_FILE` vers une configuration épinglée
contenant FreeSerif (jamais la fontconfig de l'hôte). `nix build` puis
`./result/bin/sile examples/demo.sil` suffit donc, hors devShell.

Le paquet `sile-gabc-direct` est produit par la même fonction, mais son
wrapper n'ajoute ni librsvg ni Ghostscript : il suffit au rendu `direct`
(`renderer=direct`), qui dessine notes, paroles et lettrines PNG ou PDF lui-même.
Hors de ce sous-ensemble, la gravure s'arrête avec « rsvg-convert not
found ».

Sans Nix, le paquet se trouve par la variable d'environnement `SILE_PATH`,
qui doit désigner la racine de ce dépôt (le dossier contenant `packages/`) :

```sh
export SILE_PATH=/chemin/vers/sile-gabc
sile examples/demo.sil
```

SILE cherche alors `packages/gabc/init.lua`. Si `SILE_PATH` n'est pas défini,
lancer SILE depuis la racine du dépôt suffit (SILE ajoute le répertoire
courant à ses chemins).

Dépendances à l'exécution :

- SILE 0.15.13 ou compatible (LuaJIT) ;
- `rsvg-convert` (librsvg) et Ghostscript (`gs`) pour la gravure : voir
  « Rendu » plus bas ;
- une police installée que SILE et fontconfig voient tous les deux (par
  défaut celle du document, par exemple `\font[family=FreeSerif]`).

`make demo` construit `examples/demo.pdf` avec le `sile` du `PATH` (dans le
devShell : `nix develop --command make demo`).

## Utilisation

```sil
\begin{document}
\use[module=packages.gabc]
\font[family=FreeSerif]

% Code GABC en ligne (en-tête facultatif)
\gabc{(c4) Al(f)le(g)lú(h)ia.(g) (::)}

% Environnement : le code GABC est du contenu SILE, donc échapper
% % { } comme dans tout argument SILE (\% \% pour la ligne de séparation)
\begin[width=80%fw]{gabc}
name: Sanctus;
mode: 3;
\%\%
(c3) San(f)ctus,(gh) * (.) San(g)ctus,(h) (::)
\end{gabc}

% Fichier GABC (lu tel quel, en-têtes et %% compris)
\gabcfile[width=100%fw]{examples/kyrie-iii.gabc}
\end{document}
```

Pour du GABC réellement brut (sans échappement), le paquet enregistre aussi
un gestionnaire `raw` :

```sil
\begin[type=gabc]{raw}
name: Kyrie III;
%%
(c4) Ký(h)ri(h)e,(hggf) e(g)lé(g)i(h)son.(h) <i>ij.</i>(::)
\end{raw}
```

### Options (par commande)

| option | défaut | rôle |
| --- | --- | --- |
| `width` | largeur du cadre | largeur de gravure ; mesure SILE (`300pt`, `8cm`) ou pourcentage (`60%`, `60%fw`) |
| `notescale` | `1` | échelle des neumes (facteur du moteur) |
| `textscale` | `1` | échelle du texte lyrique (facteur du moteur) |
| `lyricwidthscale` | `1` | mise à l'échelle horizontale des glyphes des paroles, bornée à `0.9`–`1.1` : `< 1` condense, `> 1` dilate ; la largeur change, pas le corps ni la ligne de base (voir « Rendu ») |
| `lyricletterspacing` | `0` | interlettrage des paroles, en fraction de leur corps, borné à ±`0.02` (`0.01` ajoute 1 % du corps après chaque caractère) |
| `annotationscale` | `1` | facteur de taille de l'annotation au-dessus de la lettrine (les deux lignes), centrage inchangé |
| `targetlines` | | nombre de systèmes visé par le moteur, qui n'agit que sur les paroles : `N`, liste `N1,N2` (préférée d'abord) ou `-1` (un système de moins que le rendu naturel) ; vide = inactif |
| `targetlinesminscale` | `0.9` | borne basse de l'échelle des paroles pour `targetlines` et `survey` (condensation) |
| `targetlinesmaxscale` | `1.1` | borne haute de l'échelle des paroles pour `targetlines` et `survey` (dilatation) |
| `targetlinesscale` | | échelle de départ de la recherche `targetlines` pour sa première cible (un nombre déjà connu de la sonde) ; vide = recherche normale |
| `survey` | `false` | sonde au lieu de graver : relève tous les nombres de systèmes atteignables dans les bornes et, pour chacun, l'échelle la plus proche de 1 ; la série est dans `SILE.scratch.gabc.series`, rien n'est inséré dans le document |
| `surveymaxpasses` | `24` | nombre maximal de mises en page du raffinement d'une sonde (1–64) |
| `surveybarvariants` | `0` | sonde : nombre maximal d'entrées supplémentaires par nombre de systèmes, choisies pour leurs barres en fin de ligne (`0` = une seule entrée par compte, comportement historique) |
| `surveysamples` | `11` | sonde : nombre d'échelles régulièrement espacées entre les bornes, évaluées en plus du raffinement quand `surveybarvariants > 0` |
| `fontsize` | `document` | taille de la partition : `document` suit `font.size` du document, `engine` garde les tailles du moteur (12/18), ou une longueur SILE explicite (`12pt`) ; les facteurs `textscale`, `notescale`, `staffsize` s'appliquent ensuite |
| `stafflinecolor` | `#000000` | couleur des lignes de portée (et des accents qui les suivent) ; le noir par défaut n'est pas transmis au moteur, qui garde ses accents de rubrique |
| `annotationcolor` | | couleur de l'annotation seule (numéro de mode, « Intr. ») ; vide = couleur du moteur (noir, ou celle de `stafflinecolor` si elle est transmise) |
| `initial` | `auto` | lettrine : `auto` (en-tête `initial-style`), `none`/`0`, ou `N` lignes (tout `N >= 1` ; Gregorio ne définit que 0–2) |
| `initialimage` | | lettrine en image : chemin d'un PNG ou d'un PDF/JP2 avec masque graduale (ou données brutes), à la place de la lettre ; PDF pour `direct` et `sile` seulement |
| `initialprint` | | fichier dessiné à la place de `initialimage` (par exemple PDF JPEG 2000 avec masque), qui ne sert alors qu'au contour et aux dimensions ; rendus `direct` et `sile` seulement |
| `initialmargin` | padding de la lettrine | écart après l'encre de l'image, en interlignes de portée |
| `initialheight` | `initial` | hauteur de l'image en lignes de chant ; les lignes suivantes reprennent la pleine largeur |
| `initialthreshold` | `128` | seuil d'encre (0–255) du masque de la lettrine image : niveau alpha, ou `255 - luminance` pour une image sans alpha |
| `initialopening` | `0` | rayon d'ouverture morphologique du masque, en fraction de la hauteur de l'image : retire les traits plus fins que ce rayon |
| `initialscale` | `1` | échelle de la lettrine image, indépendante du nombre de lignes couvertes (facteur, ou pourcentage : `0.8`, `80%`) |
| `initialxoffset` | `0` | décalage horizontal de la lettrine image : nombre nu en interlignes de portée, longueur SILE (`-1cm`) ou pourcentage de sa largeur ; négatif = vers la gauche, en débord dans la marge |
| `initialyoffset` | `0` | décalage vertical de la lettrine image, mêmes unités ; positif = vers le bas |
| `cache` | `tmp-gabc` | répertoire de cache ; `none` pour graver à chaque fois |
| `async` | `false` | grave les pièces absentes du cache dans un pool de workers SILE en tâche de fond (voir « Cache asynchrone ») ; `GABC_ASYNC=1` l'active aussi depuis l'environnement |
| `jobs` | nombre de cœurs | nombre de workers du pool asynchrone |
| `asyncvariants` | vide | jeux de bornes `min:max[:passes]` (séparés par des espaces) dont le pool sonde aussi la série et grave chaque compte atteignable (voir « Cache asynchrone ») |
| `textfont` | police du document | famille de police des paroles |
| `renderer` | `auto` | `auto`/`rsvg` (conversion externe), `sile` (paquet `svg` de SILE) ou `direct` (dessin par SILE : paroles en texte, notes en glyphes d'une police musicale générée ; voir « Rendu direct ») |
| `orthography` | `1962` | orthographe latine du texte lyrique : `1962` (`cœli` → `cæli`, `numquam` → `nunquam`…) ou `original` (celle du GABC) |
| `barbreakpreference` | `1` | préférence de coupure de ligne après une barre : `0` = coupures historiques du moteur, `1` = graduée par importance de la barre (minor 2, maior 3, finalis 4 ; virgula et minima sans bonus), au-delà = préférence renforcée |
| `pagebreakpreference` | `1` | préférence de saut de page après la barre qui termine un système : `0` = aucune pénalité ajoutée, `1` = `-50 × (poids − 1)`, au-delà = renforcée ; la pénalité ne force jamais le saut |
| `staffsize` | `1` | facteur de la portée (interligne) ; distinct de `width`, la largeur du système |
| `stafflinethickness` | `1` | facteur de l'épaisseur des lignes de portée et de neume |
| `interglyphspace` | `0.5` | espace entre glyphes d'un neume |
| `intersyllablespacenotes` | `1.25` | espace entre syllabes d'un même mot |
| `interwordspacenotes` | `0.5` | espace entre mots |
| `alterationspace` | `1` | espace après une altération (bémol, bécarre) |
| `spaceabovelines` | `2` | espace minimal au-dessus de la portée |
| `spacelinestext` | `1` | espace entre la portée et les paroles |
| `spacebetweensystems` | `1.5` | espace ajouté entre deux systèmes |
| `maxextraspace` | `0.5` | extension maximale d'une ligne justifiée |
| `afterinitialshift` | `1` | espace autour de la lettrine |
| `annotationpadding` | `1` | marge de l'annotation |
| `annotationseparation` | `0.25` | espace entre deux lignes d'annotation |
| `ledgerlineoverhang` | `1.0157` | débord des lignes supplémentaires |
| `custosledgerlineoverhang` | `0.6347` | débord des lignes supplémentaires du custos |
| `condensingtolerance` | `0.3` | part compressible d'un espace de justification |

Les dimensions gardent les noms du moteur (tableau complet et correspondance
GregorioTeX : `vendor/gabc/docs/agents/dimensions.md`) et acceptent :

- un nombre nu, dans l'unité canonique de la dimension : interligne de portée
  pour une longueur, multiplicateur pour un facteur ;
- un pourcentage (`120%`) : du défaut, ou du multiplicateur pour un facteur ;
- une longueur avec unité : `staff`, `si` et `em` désignent un interligne de
  portée ; toute unité connue de SILE (`pt`, `mm`, `in`, `%fw`, …) est résolue
  par SILE puis transmise au moteur en points PostScript (`bp`), car le `pt` de
  SILE est le point PostScript (1/72 po), pas le point TeX du moteur
  (1/72,27 po) ; les autres unités TeX (`bp`, `dd`, `cc`, `sp`) et les formes
  étendues (`10 true pt`) sont passées telles quelles au moteur.

Les dimensions de facteur (`staffsize`, `stafflinethickness`,
`condensingtolerance`) n'acceptent qu'un nombre ou un pourcentage.

Réglages globaux, avant ou entre les blocs :

```sil
\gabcsetup[width=90%fw, notescale=0.95, textscale=1.05, staffsize=0.95,
           stafflinecolor=#000000, cache=tmp-gabc, orthography=1962]
```

Exemple d'orthographe :

```sil
% orthographe des livres de 1962 (défaut) : « cœli » est gravé « cæli »
\gabc{(c4) cœ(f)li.(g) (::)}

% orthographe d'origine de la partition
\gabc[orthography=original]{(c4) cœ(f)li.(g) (::)}
```

### Sonde de systèmes (survey)

`\gabc[survey=true]{...}` ne grave rien : il mesure la pièce à plusieurs
échelles de largeur des paroles, dans `targetlinesminscale`–`targetlinesmaxscale`,
et publie dans `SILE.scratch.gabc.series` la liste triée des nombres de
systèmes atteignables, chacun avec l'échelle la plus proche de 1 qui l'atteint
et la taille du SVG :

```lua
SILE.scratch.gabc.series = {
  { lines = 8, scale = 0.952, width = 240, height = 812.5 },
  { lines = 9, scale = 1,     width = 240, height = 918.2 },
  { lines = 10, scale = 1.047, width = 240, height = 1023.8 },
}
SILE.scratch.gabc.series_bounds = { 0.95, 1.05 }
SILE.scratch.gabc.series_passes = 16
```

La recherche est bornée par `surveymaxpasses` (un rendu par passe) et
déterministe ; `width`/`height` sont ceux du SVG entier, en unités SVG. La
série est mise en cache par clé (source, largeur, options, bornes, budget)
dans `<clé>.series` à côté des systèmes gravés : un second appel identique ne
recompose pas. La sonde ignore le pool asynchrone et ne produit aucun système.
L'option existe aussi en réglage global (`\gabcsetup[survey=true]`). Détail du
moteur : `vendor/gabc/docs/agents/targetlines.md`.

À nombre de systèmes égal, plusieurs échelles donnent des fins de ligne
différentes : avec `surveybarvariants=N`, la sonde garde en plus, pour chaque
compte, jusqu'à N échelles supplémentaires choisies pour leurs barres en fin
de ligne (une barre assez importante pour tourner la page, à une fin de mot).
Chaque entrée porte alors `breaks` (son nombre de bonnes coupures) et les
entrées supplémentaires `extra = true` ; la première entrée de chaque compte
reste l'échelle la plus proche de 1, inchangée. `surveysamples` (défaut 11)
règle la grille d'échelles régulièrement espacées entre les bornes, évaluée en
plus du raffinement : elle a son propre budget, `surveymaxpasses` ne bornant
que le raffinement. À `surveybarvariants=0`, la série, le fichier `.series` et
la clé de cache sont ceux d'avant l'option.

### Lettrines

La lettrine (l'initiale ornée) est réglée par `initial` : `auto` lit l'en-tête
`initial-style` du GABC, `none`/`0` la supprime, `N` la fait haute de `N`
lignes de portée. La valeur peut aussi venir de l'en-tête GABC
(`initial-style: 3;`) ; les options l'emportent sur l'en-tête.

`initialimage` remplace la lettre par une image : le chemin d'un PNG, des
données PNG brutes, ou le PDF de lettrine produit par `graduale` (JPEG 2000
RGB avec un SMask gris FlateDecode à prédicteur PNG 15). Le PDF complet est
dessiné par libtexpdf, sans conversion en PNG temporaire ; son masque fournit
les dimensions et l'habillage. Seuls les PDF à une page, avec une image JPX
RGB 8 bits dessinée sur toute la MediaBox et ce SMask sont acceptés : les
autres structures sont rejetées avec une erreur explicite. Le rendu PDF de
`initialimage` est réservé à `renderer=direct` et `renderer=sile`.
L'image est décodée par le paquet (aucune dépendance externe : le zlib
fourni avec SILE décompresse les données, le reste est en Lua pur) :

- si l'image a un canal alpha (RGBA, gris+alpha, palette avec `tRNS`), le
  masque d'encre suit l'alpha ;
- sinon, l'encre est `255 - luminance` : le blanc est vide, le noir plein.

L'habillage suit le contour : chaque ligne de portée est mise en retrait de
la largeur d'encre de sa bande, plus `initialmargin` (en interlignes), au lieu
de la largeur de la boîte entière. `initialheight` fixe la hauteur de l'image
en lignes (par défaut celle de `initial`).

Le masque se règle par deux options, sans toucher à l'image affichée :

- `initialthreshold` (0–255, défaut `128`) : niveau d'encre retenu, sur
  l'alpha si l'image en a un, sinon sur `255 - luminance` ;
- `initialopening` (défaut `0`) : rayon d'une ouverture morphologique du
  masque, en fraction de la hauteur de l'image. L'ouverture (érosion puis
  dilatation) retire les traits plus fins que ce rayon et garde les parties
  épaisses de la lettre : un rinceau qui déborde à droite ne repousse plus le
  texte d'un système entier.

La taille et la position de l'image se règlent sans changer le nombre de
lignes couvertes (`initialheight` les fixe toujours) :

- `initialscale` : facteur appliqué à la lettrine dessinée (`0.8`, `80%`) ;
- `initialxoffset` et `initialyoffset` : décalages horizontal et vertical.
  Un nombre nu est en interlignes de portée (comme les dimensions du
  moteur), une longueur SILE (`-1cm`, `12pt`) est convertie, et un
  pourcentage est une fraction de la largeur (x) ou de la hauteur (y)
  dessinée de l'image. En x, une valeur négative pousse la lettrine vers la
  gauche, en débord dans la marge, sans déplacer les systèmes : le rendu par
  défaut élargit la tranche SVG à gauche puis la pose décalée, et
  `renderer=sile` dessine l'image à part (voir plus bas). En y, une valeur
  positive descend la lettrine.

`initialprint` nomme un fichier dessiné à la place de `initialimage`, qui ne
sert plus alors qu'au contour (masque d'habillage) et aux dimensions : le
fichier est dessiné dans exactement le même rectangle, avec les mêmes
proportions tirées de `initialimage`. Le chemin se résout comme celui de
`initialimage` (à côté du GABC, puis `SILE.resolveFile`, puis le dossier
courant) ; un fichier introuvable émet un avertissement et laisse
`initialimage` dessinée comme auparavant. La substitution se fait au dessin :
elle n'entre ni dans la clé du cache, ni dans le SVG gravé, et les rendus
`direct` et `sile` l'honorent y compris sur un cache chaud ou préchauffé en
asynchrone. Le rendu par défaut (`auto`/`rsvg`, conversion externe par
librsvg et Ghostscript) et le repli du rendu direct vers ce même moteur
externe dessinent l'image du SVG et **ne peuvent pas honorer**
`initialprint`.

`initialheight` règle le nombre de lignes couvertes et `afterinitialshift`
(dimension du moteur) l'espace autour de la lettrine ; `initialscale` et les
décalages ne les remplacent pas : ils transforment l'image dessinée.

L'habillage suit la géométrie réellement dessinée : position et échelle de
l'image. L'annotation de mode est centrée sur cette même géométrie (et non
sur la boîte de mise en page d'origine du moteur) ; une lettrine texte garde
le placement du moteur. Si la lettrine descend sous les lignes qu'elle
couvre, augmenter `initialheight`.

Les systèmes réellement occupés par la lettrine dessinée (géométrie de
l'image, `initialscale` et décalages compris) sont fusionnés en une seule
tranche insécable : un saut de page ne peut pas couper la lettrine, et le
nombre de systèmes fusionnés suit l'image, non la valeur déclarée de
`initial`/`initialheight` (une image qui déborde sur un système de plus est
fusionnée avec lui). Le nombre de systèmes couverts et celui fusionné dans la
première tranche sont exposés à l'hôte
(`SILE.scratch.gabc.lettrine_systemes`, `SILE.scratch.gabc.lettrine_fusion`)
et gardés au manifeste du cache ; une lettrine texte sans image reste réglée
par `initial`. Pour que le masque couvre toute l'encre
visible, baisser `initialthreshold` (la démo utilise `1`) et laisser
`initialopening` à `0`.

Le rendu `renderer=sile` s'appuie sur le paquet `svg` de SILE : chaque
système est inséré à la largeur du cadre, avec un moteur minimal qui ne
dessine que traits, courbes et remplissages (les `<text>` et les `<use>` du
SVG du moteur restent hors de sa portée). La lettrine image, elle, est
dessinée : le paquet retire l'élément `<image>` du SVG (que le paquet `svg`
ignore) et la dessine avec le moteur d'image de SILE
(`SILE.outputter:drawImage`), dans une boîte de largeur nulle placée après le
système, aux coordonnées calculées par le moteur. Elle tombe donc à la même
place que dans le rendu par défaut, y compris son débord dans la marge gauche
(`initialxoffset` négatif). Pour le reste du système, utiliser le rendu par
défaut (rsvg/Ghostscript).

Avec une lettrine de trois lignes, le P enluminé est décalé dans la marge
gauche et chaque système commence après l'encre de sa bande ; l'ouverture du
masque reste nulle pour ne retirer aucun rinceau visible.

```sil
% lettrine de trois lignes, puis lettrine en image
\gabc[initial=3]{(c4) Ký(f)ri(g)e(gh) e(f)lé(hg)i(g)son.(f) (::)}
\gabc[initial=3, initialopening=0, initialthreshold=1, initialxoffset=-5,
      initialimage=examples/lettrine-puer-natus.png]{
  (c4) Ký(f)ri(g)e(gh) e(f)lé(hg)i(g)son.(f) (::)
}
```

L'image est lue en **PNG** uniquement : le décodeur du paquet est en Lua pur
(le zlib fourni avec SILE décompresse les données). Pour une autre source
(WebP, JPEG…), la convertir une fois à l'avance, par exemple avec ImageMagick
de nixpkgs, puis lui donner le chemin du PNG :

```sh
magick source.webp -trim -colors 64 -strip \
  -define png:compression-level=9 lettrine.png
```

La lettrine de la démo, `examples/lettrine-puer-natus.png` (864 × 1151,
191 Ko), vient de `P.webp` par cette commande.

Les noms d'options du moteur sont acceptés comme alias : `initial-style`
(pour `initial`), `initial-image`, `initial-print`, `initial-margin`,
`initial-height`, `initial-threshold`, `initial-opening`, `initial-scale`,
`initial-x-offset` et `initial-y-offset`.

### Erreurs

Une erreur de GABC devient une erreur SILE portant le message lisible du
moteur (`readable_error`), par exemple :

```
! GABC invalide : aucune note dans le GABC
```

## Exemples réels (GregoBase)

La démo grave trois transcriptions issues de GregoBase, avec l'orthographe
de 1962 appliquée par défaut (`orthography=original` garde celle de la
partition ; un exemple figure plus haut dans la démo) :

- [Puer natus est — Solesmes 1961, signes rythmiques (GregoBase 72)](https://gregobase.selapa.net/chant.php?id=72),
  édition Solesmes 1961 (Graduale Romanum p. 33 / Liber Usualis p. 408),
  transcription d'Andrew Hinkley, relecture de Benjamin George, CC0
  (`examples/puer-natus.gabc`) ; la démo l'orne d'une lettrine image de
  trois lignes (`examples/lettrine-puer-natus.png`) ; la [version Vatican
  1908 sans signes rythmiques (GregoBase 1403)](https://gregobase.selapa.net/chant.php?id=1403)
  n'est plus celle utilisée dans la démo ;
- [Kyrie III (GregoBase 8198)](https://gregobase.selapa.net/chant.php?id=8198),
  transcription de Mateusz Ciesiółka (`examples/kyrie-iii.gabc`) ;
- [Laetare Jerusalem (GregoBase 18406)](https://gregobase.selapa.net/chant.php?id=18406),
  Graduale Romanum, Solesmes, 1974, p. 108, transcription de Christopher Jasper,
  CC0 (`examples/laetare-jerusalem.gabc`) ; le NABC est celui de la version
  « Triplex/Improved » de GregoBase (écriture d'Einsiedeln / restaurations),
  et non une édition Solesmes officielle.

Transcriptions sous [CC0 1.0](https://gregobase.selapa.net/?page_id=2).

La lettrine du Puer natus, `examples/lettrine-puer-natus.png`, est convertie
du fichier `P.webp` fourni hors dépôt (non suivi par git). Ses métadonnées
EXIF n'indiquent que : 864 × 1152 px, alpha, orientation 1, logiciel
« Picasa », identifiant d'image `b66abec8daa03ca40000000000000000` ; aucun
auteur ni aucune licence. Provenance à préciser.

## Rendu : le choix, et sa raison mesurée

Le moteur produit un SVG contenant des chemins (`<path>`), des lignes de
portée (`<line>`), des glyphes référencés par `<use xlink:href="#...">`, des
transformations de groupe et du texte (`<text>` pour les paroles, la lettrine
et l'annotation).

Trois voies ont été essayées, dans cet ordre :

1. **Le paquet `svg` de SILE** (`\svg[src=...]`). Sa documentation dit qu'il ne
   gère que « lines, curves, strokes and fills » (`share/sile/packages/svg/init.lua`,
   ligne 105). Mesuré sur un SVG du moteur :
   - `<text>` n'est pas rendu (les paroles, la lettrine et l'annotation
     disparaissent) ;
   - les `<use>` et les transformations de groupe non plus : même sans texte,
     le SVG du moteur sort **blanc** (portées comprises).
   Il ne suffit donc pas pour le GABC.
2. **La vectorisation des paroles par le moteur** (`font.outline`, appelée par
   `gabc_engine.moon` dans `render`). Le seul adaptateur de police qui
   l'implémente est `gabc_font`, qui dépend de `ffi/freetype`, `fontlist` et
   d'un `FONTDIR` de KOReader : ces modules ne sont pas disponibles dans le
   SILE du projet, et les réécrire n'était pas requis pour la v1.
3. **Conversion externe de chaque système** : `rsvg-convert` lit le SVG
   complet (texte, `<use>`, transformations, couleurs) et produit un PDF ;
   Ghostscript le réécrit en PDF 1.4, forme que `libtexpdf` accepte pour
   `\img` (`share/sile/outputters/libtexpdf.lua`, ligne 214 : un PDF cairo 1.7
   ou un EPS sont rejetés « Invalid image file », un PDF 1.4 passe). Le niveau
   1.4 garde la transparence : une image de lettrine avec alpha reste une
   petite image + masque au lieu de faire aplatir toute la page en une seule
   image par Ghostscript (mesuré avec `pdfimages -list`). Chaque système est
   ensuite inséré par `\img`.

La v1 utilise donc la voie 3, à la largeur du cadre : le moteur grave en
unités SVG (1 pt = 96/72 unité, soit 4/3), et l'image est insérée à la largeur
en points du cadre. Chaque système est une boîte verticale séparée, précédée
d'une colle extensible et d'une pénalité nulle, pour que les sauts de page
tombent entre deux systèmes sans jamais couper une portée.

`renderer=sile` force la voie 1 (utile pour un SVG qui n'aurait ni texte, ni
`<use>`, ni transformation) ; `renderer=rsvg` force la voie 3. Dans la voie 1,
la lettrine image est dessinée séparément par SILE (voir « Lettrines »).

### Rendu direct (`renderer=direct`)

La voie 3 écrit chaque système comme un petit PDF : chaque système y apporte
ses propres sous-ensembles de police et redessine ses notes par leurs
contours. `renderer=direct` dessine la même tranche SVG avec l'outputter de
SILE, sans conversion externe :

- les paroles, la lettrine texte et l'annotation passent par le shaper de
  SILE, donc chaque police du document n'est écrite qu'une fois dans le PDF ;
  la condensation des paroles (`lyricwidthscale`) est une vraie échelle
  horizontale du texte (`Tz` par une matrice), pas un redessin ;
- chaque neume devient un glyphe d'une police musicale TrueType générée à
  partir des `<defs>` de la tranche : chaque dessin de glyphe est écrit une
  fois dans le programme de police, et chaque note n'est plus qu'un court
  dessin de texte. Les définitions sont regroupées par tranche ; un glyphe
  inconnu ouvre une nouvelle police (nommée par le contenu, donc réutilisée
  d'une exécution à l'autre), jamais réécrite une fois chargée ;
- les lignes de portée, hampes et barres sont des traits ;
- chaque tranche ne dessine que ce qui touche sa fenêtre (`viewBox`) : le
  moteur répète toute la pièce dans chaque tranche, et un élément dont la
  boîte englobante n'atteint pas la fenêtre (marge comprise) est écarté ;
- les notes sont encadrées d'un `/Span <</ActualText ()>> BDC … EMC`, si bien
  que la couche texte ne rend que les paroles.

La clé de cache est celle du rendu par défaut : une tranche SVG déjà gravée
est réutilisée telle quelle (aucune regravure par le moteur) ; `direct` tient
son propre manifeste `<clé>.direct.manifest` et ne touche pas au manifeste
du rendu par défaut. Une tranche qui sort du sous-ensemble SVG connu (élément
inconnu, texte sous une transformation d'échelle, glyphes NABC) est rendue
par la voie externe avec un avertissement, système par système. Une tranche
qui contient une image (lettrine) est dessinée elle aussi : le PNG ou le PDF
est décodé une fois dans le cache, sous un nom tiré de son contenu, puis
embarqué par libtexpdf sans perte avec son masque de transparence (la voie
externe, elle, recomprime le PNG en JPEG avec perte).

Limites : NABC est laissé à la voie externe ; le rendu direct demande un SVG
bien formé du moteur (c'est sa sortie) et la même police de texte que librsvg
pour les paroles.

La mise à l'échelle des paroles (`lyricwidthscale`) demande une étape de
plus : librsvg ignore `textLength`/`lengthAdjust`, que le moteur pose sur les
tspan lyriques. Le paquet marque donc toutes les paroles (classes `lyric`,
`directive lyric` comprise) d'une couleur-repère dans le SVG, puis, dans le
PDF que Ghostscript vient d'écrire avec des flux non compressés, applique
l'opérateur PDF `Tz` (échelle horizontale du texte) à chaque portée `q/Q`
marquée : les glyphes et leurs avances sont mis à l'échelle, dans les deux
sens (`< 1` condensation, `> 1` dilatation), sans toucher à leur hauteur ni à
leur ligne de base ; la couleur redevient noire et un second passage de
Ghostscript compresse le résultat. Un passage sans portée `q/Q` retombe sur
la mise à l'échelle de la matrice de texte. Les notes gardent leurs
positions, et le cache (clé et SVG) est propre à chaque valeur.
`lyricletterspacing` n'a pas besoin de cette étape : librsvg honore
`letter-spacing`.

### Cache

La clé est un SHA1 du source GABC, de la largeur, des échelles, des
dimensions, de la couleur, de la lettrine, de l'orthographe, des préférences
de coupure, de la police et du rendu. Elle inclut aussi une empreinte SHA1 du
contenu des modules Lua du moteur (`vendor/gabc`, hors `test/` et `tools/`) et
du paquet (`packages/gabc`), calculée une fois par processus : une mise à jour
du sous-module ou du paquet invalide le cache d'elle-même. Les modules qui ne
font que dessiner les tranches en cache (`gabc_direct`, `gabc_svg`,
`gabc_musicfont`) en sont exclus. Les systèmes
gravés sont conservés dans `tmp-gabc/<clé>-<n>.pdf` avec un manifeste
`<clé>.manifest` : une seconde compilation identique ne regrave rien et ne
rappelle ni `rsvg-convert` ni Ghostscript. `tmp-gabc/` est ignoré par git.

### Cache asynchrone

Avec `async=true` (ou `GABC_ASYNC=1` dans l'environnement), une pièce absente
du cache n'est pas gravée dans le fil du document : elle est déposée dans une
file de tâches et une boîte provisoire est composée à sa place. Le pool est
lancé au premier envoi : `jobs` processus SILE (défaut : nombre de cœurs) qui
exécutent `packages/gabc/async-worker.sil`, prennent les tâches par rename
atomique et les gravent avec le même `render_gabc` synchrone, en héritant de la
largeur, des dimensions, des options résolues et des polices du document. À la
fin de la passe, le paquet attend que la file soit vide, arrête les workers et
journalise le nombre de pièces et la durée d'attente. La passe 1 remplit donc
le cache en parallèle ; la passe 2 (async ou non) produit le PDF définitif,
identique à une gravure synchrone. La boîte provisoire estime grossièrement :
nombre de systèmes ≈ caractères de paroles ÷ (largeur ÷ (taille de texte ×
`textscale` / 2)), hauteur ≈ systèmes × 6 × taille de texte × `textscale` ; les
paroles se comptent hors en-tête et hors groupes de neumes du source GABC, et
le facteur de hauteur est calibré sur les exemples (ratio moyen estimé/réel
~1). Seule la passe 2 est exacte. `async` demande un répertoire de cache
(ignoré avec `cache=none`).

Un échec de worker fait échouer le processus principal avec son message ; les
workers s'arrêtent à la disparition du processus principal, y compris sur
erreur.

`asyncvariants` préchauffe davantage que le rendu nominal : chaque jeu de
bornes (`min:max[:passes]`, ou une table Lua `{ min, max, passes }`) est sondé
comme le ferait `survey=true` avec ces bornes et ce budget, puis chaque compte
de systèmes atteignable est gravé avec `targetlines=<compte>` et les mêmes
bornes. Le compte nominal est sauté (déjà gravé) et un compte déjà atteint par
un jeu précédent n'est pas regravé. Les clés de cache sont exactement celles
d'un appel synchrone aux mêmes options : la passe synchrone suivante ne fait
plus que des lectures. Sans jeu de bornes, le pool ne grave que le nominal.

## Développement

```sh
make demo   # examples/demo.pdf
make check  # charge les modules du sous-module vendor/gabc sous LuaJIT nu et grave un SVG
make clean  # supprime tmp-gabc/ et examples/demo.pdf
```

Le cœur vendorisé se charge sous LuaJIT nu :

```sh
luajit -e 'package.path="vendor/gabc/?.lua;vendor/gabc/?/init.lua;"..package.path;
  require("gabc_env").set(require "gabc_pure");
  local e=require "gabc_engine";
  local svg=assert(e.render("(c4) Ký(f)ri(g)e(gh) (::)", 500, {}));
  print(#svg)'
```

## Provenance du moteur

`vendor/gabc/` est le sous-module [gabc-engine](https://github.com/jperon/gabc-engine)
(voir `.gitmodules`), le cœur de rendu extrait de `gabc.koplugin` : exsurge,
le registre `gabc_env`, l'adaptateur pur `gabc_pure` et ses dépendances
(`gabc_ortho`, `gabc_norm`, `gabc_latin`, `gabc_tones`, …). Les modules
KOReader (`gabc_main`, `gabc_viewer`, `gabc_settings`, `gabc_koreader`) ne
sont pas inclus. Le sous-module contient ses sources `.moon`, ses `.lua`
compilés, ses tests et son outillage ; SILE ne charge que les `.lua`.
Provenance et licences du moteur : `vendor/gabc/README.md`,
`vendor/gabc/LICENSE` (MIT) et `vendor/gabc/LICENSE-OFL.txt` (données NABC).

## Licence

Le paquet sile-gabc est sous MIT, voir `LICENSE`. Le moteur gabc-engine
(`vendor/gabc`) est sous MIT, sauf les glyphes NABC, sous OFL 1.1 : voir
`vendor/gabc/LICENSE` et `vendor/gabc/LICENSE-OFL.txt`.
