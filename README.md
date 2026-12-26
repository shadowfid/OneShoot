# OneShoot

Capture d'écran et annotation pour macOS, dans l'esprit de Snagit. App native Swift, sans dépendance externe.

## Fonctions

- **Capture** : une zone (glisser), une fenêtre détectée sous le curseur (cliquer) ou l'écran entier (Espace). Une loupe montre le pixel exact sous le pointeur. On peut reprendre la dernière zone. Avec le minuteur (bouton Options), un décompte s'affiche à côté de la zone choisie avant la prise : le temps d'ouvrir un menu.
- **Bibliothèque** : toutes les captures, classées par jour, avec recherche par titre ou application. La corbeille au survol, ou « Sélectionner » pour plusieurs images, les met à la corbeille du Mac.
- **Éditeur** : formes en contour ou pleines (rectangle, ellipse, triangle), flèche, texte, quatre types de bulles (pleine, contour, trait, pensée) avec une pointe à orienter, pastilles numérotées, surligneur, floutage (pavés, flou ou cache, dans la zone ou autour), recadrage, avec annulation sur 200 étapes.
- **Sortie** : copier, exporter en PNG, ou glisser une vignette vers une autre app.

Les annotations restent modifiables : l'image d'origine n'est jamais changée.

| Raccourci | Action |
|---|---|
| ⌃⇧4 | Capturer une zone ou une fenêtre |
| ⌃⇧3 | Capturer l'écran entier |
| ⌃⇧5 | Capturer de nouveau la dernière zone |
| ⌘C / ⌘E | Copier / exporter la capture ouverte |
| ⌘Z / ⇧⌘Z | Annuler / rétablir |
| Maj pendant le tracé | Carré ou cercle, flèche à 45° |

## Installer

Il faut macOS 14 ou plus récent et les Command Line Tools (`xcode-select --install`). Xcode n'est pas nécessaire.

```bash
scripts/build-app.sh
```

L'app est créée dans `dist/OneShoot.app` ; la glisser dans Applications. À la première capture, macOS demande d'autoriser l'enregistrement de l'écran, puis de relancer l'app.

Pour que macOS garde cette autorisation d'une version à l'autre, créer une fois sur chaque Mac un certificat local, avant de compiler :

```bash
scripts/make-certificate.sh
```

À la première signature, macOS demande le mot de passe de session : choisir « Toujours autoriser ». Sans ce certificat, l'app est signée « ad hoc » et macOS redemande l'autorisation après chaque recompilation. Si la capture reste bloquée alors que OneShoot est activée dans les Réglages, effacer l'ancienne autorisation puis relancer l'app :

```bash
tccutil reset ScreenCapture local.oneshoot.app
```

## Développer

```bash
scripts/test.sh
```

| Dossier | Contenu |
|---|---|
| `Sources/OneShootCore` | Annotations, rendu, stockage. Sans interface, testé. |
| `Sources/OneShoot` | Capture, sélection, éditeur, bibliothèque. |
| `design` | Lo-fi et logos. |
| `docs` | Feuille de route. |

Les captures sont dans `~/Library/Application Support/OneShoot/Captures`, un dossier par capture : `original.png` et `capture.json`. La variable `ONESHOOT_LIBRARY` permet d'utiliser une autre bibliothèque pour les essais.

**À savoir :** le floutage s'applique à l'image copiée ou exportée. L'original non flouté reste dans la bibliothèque.
