# OneShoot

Une app gratuite pour capturer l'écran de votre Mac et annoter l'image, dans l'esprit de Snagit. Native, légère, sans compte, et vos captures ne quittent pas votre Mac.

**[Télécharger OneShoot](https://github.com/shadowfid/OneShoot/releases/latest/download/OneShoot.dmg)** · **[Guide d'installation illustré](https://shadowfid.github.io/OneShoot/)**

Il faut macOS 14 ou plus récent, sur Mac Apple Silicon ou Intel. L'interface est en français ou en anglais.

![L'éditeur de OneShoot, avec des bulles et des flèches posées sur une capture](docs/images/editeur.png)

*OneShoot is a free, native screenshot and annotation app for macOS 14+. The interface is in English or French (Options > Général > Language). MIT licence.*

## Fonctions

- **Page longue** : ⌃⇧6, choisir la zone, puis faire défiler doucement. OneShoot assemble l'image au fur et à mesure.
- **Capture** : une zone (glisser), une fenêtre détectée sous le curseur (cliquer) ou l'écran entier (Espace). Une loupe montre le pixel exact sous le pointeur. On peut reprendre la dernière zone. Avec le minuteur (bouton Options), un décompte s'affiche à côté de la zone choisie avant la prise : le temps d'ouvrir un menu.
- **Panneau de capture** : un clic sur l'icône de la barre de menus, ou sur « Widget » dans la fenêtre de OneShoot. « Image » ou « Vidéo » : la vidéo a ses propres réglages (zone, fenêtre ou écran, sons, piste). Pour une image, on y choisit quoi capturer, ce qui est copié (l'image ou le texte lu dedans), le fond, le pointeur et le minuteur. Un préréglage garde ces choix sous un nom, avec son propre raccourci. Tiré par sa barre du haut, il devient un widget : il reste ouvert, garde sa place et revient après chaque capture. Un clic droit sur l'icône ouvre le menu.
- **OneShoot elle-même** : elle s'efface des captures. Pour la montrer, allumer « Inclure OneShoot dans les captures » dans Options, ou « Inclure OneShoot » dans le menu de l'icône.
- **Vidéo** : ⌃⇧7, ou « Enregistrer », pour filmer une zone, une fenêtre ou l'écran, à 30 ou 60 images par seconde. Le son du Mac et le micro sont au choix. Une petite barre, absente de la vidéo, sert à mettre en pause et à terminer. Si le Mac s'arrête pendant ce temps, ce qui était filmé est repris à l'ouverture suivante. Export en MP4, MP4 léger ou GIF. On peut aussi importer un MP4 ou un MOV.
- **Capturer OneShoot elle-même** : dans le widget, « Capturer », puis « L'app OneShoot ». Sa fenêtre vient devant et reste à l'écran ; un clic la capture entière, un cadre en prend une partie. Un raccourci peut lui être donné dans Options > Raccourcis.
- **Studio de montage** : ouvrir une vidéo pour la couper, la raccourcir, changer l'ordre des passages ou en ajouter une autre à la suite. Vitesse et son se règlent par passage. Texte, bulles, flèches, formes, surligneur, numéros et floutages se posent sur l'image. Chacun a sa barre dans la frise, pour choisir quand il se voit. Il reste attaché aux mêmes images, même après une coupe. La vidéo d'origine ne change jamais.
- **Pistes** : le son de la vidéo a sa piste, avec son onde. « Ajouter » crée d'autres pistes : voix, son du Mac, musique (MP3, M4A, WAV, AIFF) ou vidéo par-dessus, en vignette ou sur toute l'image. Le rond rouge d'une piste la choisit pour le prochain enregistrement, qui commence à la tête de lecture. Avec une piste de voix seule, le montage défile pendant qu'on parle. Sans piste choisie, l'enregistrement fait une nouvelle vidéo. « Détacher le son » sépare le son d'un passage de son image. Quand on coupe la vidéo principale, les autres pistes suivent ; le bouton en forme de maillon les laisse en place.
- **Zoom, images et fondus** : l'outil « Zoom » agrandit la zone tracée sur l'image, avec une approche et un recul doux. « Ajouter » pose une image fixe, prise dans la bibliothèque ou sur le Mac, dans la vidéo ou par-dessus. Chaque passage et chaque morceau peut apparaître et disparaître en fondu, image et son.
- **Sous-titres et transitions** : « Ajouter », puis « Un sous-titre ici », écrit le texte dans l'image. « Suivant » enchaîne sur le prochain. Le texte s'exporte aussi à part, en SRT. Sur macOS 26 ou plus récent, « Sous-titres d'après la voix » les écrit pour vous, sur le Mac, sans envoyer votre voix. La première fois, macOS demande votre autorisation. Un passage remplace le précédent avec une des neuf transitions, sans changer la durée du montage.
- **Modèles d'effets** : dans le studio, sans rien choisir, « Sobre », « Vif », « Vitrine » ou « Récit » règlent d'un clic les transitions, les animations, les couleurs et le cadre. Chaque réglage se change ensuite à part.
- **Diapositives** : « Ajouter », puis « Une diapositive », pose un titre, un chapitre, une liste, deux colonnes, une citation ou une fin, avec votre fond et votre logo. Son texte se modifie à tout moment. Une présentation PowerPoint ou Keynote enregistrée en PDF s'ajoute page par page.
- **Modèles de démarrage** : dans « Vidéos », « Partir d'un modèle » prépare un tutoriel, une démonstration, une formation ou une réponse. Des repères montrent ce qu'il reste à filmer.
- **Silences et images** : le bouton en forme d'onde montre en rouge, dans la frise, les moments où l'on n'entend rien. Un clic les retire tous, image comprise, ou les passe deux, quatre ou huit fois plus vite, sans le son. ⌘Z les remet. On choisit la durée minimale et le bruit de fond toléré. Les autres pistes sont coupées aux mêmes endroits ; maillon ouvert, elles restent en place et ne comptent pas. Une musique avec « Baisser quand on parle » s'adoucit pendant les paroles, ne compte pas comme un son et n'est jamais coupée au milieu. L'appareil photo range l'image montrée dans la bibliothèque, prête à annoter.
- **Vertical ou carré** : « Exporter » écrit aussi la vidéo en 1080 × 1920 ou en 1080 × 1080. L'image reste entière, posée sur un fond flou, et les sous-titres prennent la largeur du téléphone.
- **Plage choisie** : glissez dans le vide d'une piste, ou avec Maj n'importe où. ⌘B l'étiquette, Espace la lit, et le panneau de droite la retire de la vidéo ou ne garde qu'elle.
- **Noms dans la frise** : un clic sur une étiquette ouvre son nom et choisit sa plage. Tab passe à la suivante, Entrée valide. Effacer un nom vide supprime l'étiquette. Les étiquettes s'importent et s'exportent en fichier texte, au format d'Audacity.
- **Ordre des pistes** : glissez le nom d'une piste vers le haut ou le bas. La piste vidéo du haut passe devant les autres sur l'image.
- **Régions** : tirez un chevron « < > » d'un repère pour l'étendre sur toute une plage. Une région se règle par ses deux poignées, et se déplace par son milieu. Deux régions qui se touchent partagent leur frontière. Deux qui se chevauchent se rangent l'une sous l'autre.
- **Repères** : la touche M pose un repère avec son étiquette (« Début de la narration », par exemple), même pendant la lecture. Il va sur une piste de repères, en haut de la frise, et son trait traverse toutes les autres pistes. On peut faire plusieurs pistes, choisir la couleur de chaque repère, n'en voir qu'une dans la liste, le glisser, et passer de l'un à l'autre avec ↑ et ↓. Un repère suit les coupes, et ne se voit pas dans la vidéo exportée. I pose un début et O une fin : le début a une étiquette pleine à droite de son trait (▶), la fin une étiquette blanche à gauche d'un trait pointillé (■). Une bande de couleur relie les deux, et « Exporter ce passage » écrit seulement cette partie.
- **Assistants (MCP)** : OneShoot peut être relié à Claude Code, Claude Desktop, Cursor ou un autre assistant qui parle le protocole MCP. Il cherche et regarde vos captures et vos vidéos, annote, écrit des guides PDF, prépare un montage avec diapositives, étiquettes et sous-titres, puis l'exporte. Tout s'allume dans Options > MCP, avec la commande à copier ; c'est éteint au départ. Seules les apps de ce Mac peuvent s'y relier. Une capture demandée se fait aussitôt ; une option permet d'être consulté avant chacune. Une alerte avec la liste s'affiche avant de mettre quoi que ce soit à la corbeille, et sans réponse, c'est non ; elle peut s'éteindre dans les options. **Attention** : les images et les textes que l'assistant consulte partent chez son fournisseur. Ce que OneShoot a flouté ou recadré ne part pas ; un mot de passe resté visible, si.
- **Langue** : français ou anglais, dans Options > Général ou dans le menu Présentation. Le changement est immédiat.
- **Mises à jour** : le bouton en haut de la fenêtre cherche la nouvelle version, la télécharge, la vérifie, puis ferme et rouvre OneShoot. Dans Options > Général, trois choix : seulement quand on clique, être prévenu (réglage de départ, une recherche par jour sur GitHub), ou laisser la nouvelle version s'installer quand on quitte l'app. Seule une version portant la signature de OneShoot est acceptée.
- **Bibliothèque** : toutes les captures, classées par jour, avec recherche par titre ou application. Pour en supprimer plusieurs : cliquer dans un espace vide et glisser pour tracer un cadre autour, ⌘ clic sur chacune, ⇧ clic pour une suite, ou « Sélectionner » puis « Tout choisir », et « Supprimer ». Elles vont dans la corbeille du Mac. Le même choix se copie (⌘C) ou s'exporte dans un dossier (⌘E), en une fois.
- **Éditeur** : styles rapides à choisir d'un clic (seize pour les formes, huit pour les flèches, huit pour les textes), quatre types de bulles (pleine, contour, trait, pensée) avec une pointe à orienter et un cadre à agrandir à la souris, pastilles numérotées (double-clic pour changer le numéro, les suivantes continuent après), surligneur, floutage (pavés, flou ou cache, dans la zone, autour ou au pinceau), recadrage, feuille à agrandir autour de l'image, avec annulation sur 200 étapes.
- **Texte complet** : cliquer pour écrire, ou tracer la zone d'écriture. Toutes les polices du Mac, gras, italique, souligné, barré, alignement et taille, même pendant la saisie.
- **Opacité** : réglable pour les textes, formes, flèches, bulles, tampons et surligneur, un par un ou ensemble.
- **Dossiers** : ranger les captures par client ou par projet, et n'afficher qu'un dossier.
- **Crayon** : dessiner à main levée, en trait plein ou pointillé. ⇧ enfoncée, le trait reste droit.
- **Loupe** : agrandir un détail de l'image, relié à l'endroit d'où il vient. Un détail flouté, couvert ou recadré le reste dans la loupe.
- **Remplir** : colorer d'un clic une surface de même couleur, avec une tolérance réglable, ou cette couleur dans toute l'image. Une zone floutée ne se remplit pas.
- **Nettoyage automatique**, en option : les captures de plus de 30 jours, 90 jours ou un an vont à la corbeille. Les favoris et les dossiers restent.
- **Copier le style** d'un élément et le coller sur un ou plusieurs autres.
- **Pointeur de la souris**, en option : il est posé sur la capture là où il était. On peut le déplacer ou l'enlever.
- **Plan de travail** : réunir de 2 à 12 captures sur une page. Chacune se déplace, s'agrandit, s'annote et se floute. Leur titre s'écrit dessous ; il se change ou se retire. Un clic droit pose aussi une capture sur l'image ouverte, et une image du Finder s'y glisse.
- **Pipette** : relever une couleur dans l'image, avec une loupe, et copier son code (`#1F7AF2`).
- **QR codes** : lire ceux de la capture, copier leur contenu ou ouvrir le site. La lecture se fait sur le Mac.
- **Tampons et logo** : poser son logo, des mots (« Validé », « Confidentiel » ou les siens) ou un symbole parmi 60, sur sept fonds (rond, carré, sceau, panneau…) ou sans fond. Une recherche les retrouve en français ou en anglais. Un tampon garde ses proportions, se range dans un coin et peut être transparent.
- **Vos propres icônes** : importer des images ou un dossier entier (PNG, SVG, WebP, JPG…). Le nom du dossier devient la catégorie. Elles restent sur le Mac ; vérifiez que leur licence permet votre usage.
- **Flèches à courber** : tirer le milieu d'une flèche pour la courber, puis ajouter jusqu'à huit points pour lui donner sa forme. Double-clic sur un point pour le retirer.
- **Surligneur qui suit le texte** : il se cale sur les lignes trouvées dans l'image. ⌘ enfoncée, il redevient un simple rectangle.
- **Capture trop longue** : retirer une bande au milieu, depuis l'outil Recadrer. Le résultat est une nouvelle capture, celle de départ reste entière.
- **Plusieurs éléments à la fois** : les déplacer, aligner, répartir, colorer, dupliquer ou supprimer ensemble. Pendant un déplacement, des repères rouges aident à s'aligner sur les autres.
- **Texte des images** : la recherche trouve les mots écrits dans les captures, et ⇧⌘C copie leur texte, ou celui de la zone tracée. « En tableau » le copie en lignes et colonnes, pour Numbers ou Excel. « Flouter les données » cache les e-mails, téléphones, IBAN et numéros de carte. Tout est lu sur le Mac ; l'image reste à relire avant l'envoi.
- **Mire** : quatre modèles, trois tailles et cinq couleurs, avec ou sans loupe, dans Options > Mire. Pendant la capture, M change de mire et les flèches la déplacent d'un point (dix avec Maj).
- **Présenter** : « Ombre » assombrit tout sauf la zone à montrer, et un fond de couleur ajoute une marge, une ombre et des coins arrondis. Dans la bibliothèque, « Sélectionner » puis « Réunir » met deux captures en « Avant / après », ou plusieurs dans un guide pas à pas en PDF.
- **Sortie** : chaque capture va dans le presse-papiers (réglable dans Options), ⌘C copie la version annotée ; vignette flottante au choix pour copier, annoter, épingler ou jeter sans ouvrir l'éditeur, exporter en PNG, JPEG ou PDF, en taille réduite pour un e-mail, glisser une vignette vers une autre app, ou épingler l'image au-dessus des autres fenêtres.

Les raccourcis des captures, des outils et de l'éditeur se changent dans Options > Raccourcis.

Pour chaque outil, le bouton « + » de « Mes styles » garde les réglages actuels ; un clic droit retire un style.

Les annotations restent modifiables : l'image d'origine n'est jamais changée.

| Raccourci | Action |
|---|---|
| ⌃⇧4 | Capturer une zone ou une fenêtre |
| ⌃⇧3 | Capturer l'écran entier |
| ⌃⇧5 | Capturer de nouveau la dernière zone |
| ⌃⇧6 | Capturer une page longue en la faisant défiler |
| ⌃⇧7 | Commencer ou terminer une vidéo |
| ⌘C / ⌘E | Copier / exporter la capture ouverte |
| ⌘V | Coller l'image copiée dans la capture ouverte (clic droit : la coller sous le pointeur) |
| ⌥⌘E / ⌘X | Copier / couper l'élément choisi, à coller avec ⌘V dans une autre capture |
| ⌘Z / ⇧⌘Z | Annuler / rétablir |
| ⌘1 à ⌘9 | Choisir un outil, dans l'ordre de la barre |
| ⌥⌘T | Choisir l'outil Tampon |
| ⌥⌘R | Choisir l'outil Crayon |
| ⌥⌘L | Choisir l'outil Loupe |
| ⌥⌘F | Choisir l'outil Remplir |
| ⌥⌘C | Relever une couleur |
| ⌥⌘K | Lire un QR code |
| ⌥⌘S / ⌥⌘V | Copier / coller le style d'un élément |
| ⌘B / ⌘I / ⌘U | Gras / italique / souligné, pour un texte ou une bulle |
| Espace + glisser | Se déplacer dans l'image zoomée (bouton du milieu aussi) |
| ⌥⌘P | Épingler la capture à l'écran |
| ⌃ + molette | Zoomer sous le pointeur (⌘ + molette aussi) |
| ⌘0 / ⌥⌘0 | Ajuster à la fenêtre / taille réelle |
| ⌘D | Dupliquer ce qui est choisi |
| Cadre tracé, puis ⌘C | Copier cette zone de l'image (outil Sélection) |
| Glisser la zone, ou une poignée | La déplacer, ou changer sa taille |
| Maj + clic, ou cadre tracé | Choisir plusieurs éléments (outil Sélection) |
| ⌘A | Choisir tous les éléments |
| ⌘ pendant un déplacement | Déplacer sans aimant |
| ⌥⌘↑ / ⌥⌘↓ | Mettre l'élément devant / derrière |
| 1 à 8 | Studio vidéo : poser un repère de cette couleur |
| ⌘B | Studio vidéo : étiqueter la plage choisie |
| M, puis ↑ / ↓ | Studio vidéo : poser un repère, puis aller au précédent / au suivant |
| Maj pendant le tracé | Carré ou cercle, flèche à 45° |

## Installer

Le plus simple est de suivre le **[guide illustré](https://shadowfid.github.io/OneShoot/)**. Il montre chaque étape, y compris les autorisations que macOS demande. Aucune connaissance technique n'est nécessaire.

En bref : ouvrir `OneShoot.dmg`, glisser l'app dans Applications, l'ouvrir une fois, puis aller dans Réglages Système > Confidentialité et sécurité > « Ouvrir quand même ». OneShoot n'a pas d'abonnement développeur Apple, d'où ce passage par les Réglages.

### Depuis le code

Il faut les Command Line Tools (`xcode-select --install`). Xcode n'est pas nécessaire.

```bash
git clone https://github.com/shadowfid/OneShoot.git && cd OneShoot && scripts/install.sh
```

Cette commande crée un certificat local si besoin, compile, copie OneShoot dans Applications et l'ouvre. Pour mettre à jour, dans le même dossier : `git pull && scripts/install.sh`. Les commandes à copier sont aussi dans [METTRE-A-JOUR.html](METTRE-A-JOUR.html).

À la première signature, macOS demande le mot de passe de session : choisir « Toujours autoriser ». Ce certificat donne à l'app une signature fixe, pour que macOS garde l'autorisation de capture d'une version à l'autre.

Utiliser l'app depuis Applications, pas depuis `dist/` : une app remplacée pendant qu'elle est ouverte perd l'autorisation. Si la capture reste bloquée alors que OneShoot est activée dans les Réglages :

```bash
tccutil reset ScreenCapture local.oneshoot.app
```

## Développer

```bash
scripts/test.sh
```

`scripts/make-dmg.sh` prépare le fichier à télécharger, pour Apple Silicon et Intel. Il demande un certificat « Developer ID Application » et un accès à la validation d'Apple (`xcrun notarytool store-credentials OneShoot`). Pour un essai sans certificat : `ONESHOOT_ADHOC=1 scripts/make-dmg.sh`.

| Dossier | Contenu |
|---|---|
| `Sources/OneShootCore` | Annotations, rendu, stockage. Sans interface, testé. |
| `Sources/OneShoot` | Capture, sélection, éditeur, bibliothèque. |
| `design` | Lo-fi et logos. |
| `docs` | Guide d'installation et feuille de route. |

Les captures sont dans `~/Library/Application Support/OneShoot/Captures`, un dossier par capture : `original.png` et `capture.json`. Les captures posées sur une autre sont dans son dossier `images`. La variable `ONESHOOT_LIBRARY` permet d'utiliser une autre bibliothèque pour les essais.

**À savoir :** le floutage s'applique à l'image copiée ou exportée. L'original non flouté reste dans la bibliothèque, sauf si vous choisissez « Effacer l'original… » dans l'outil Flouter. Ce qui est flouté ou recadré disparaît alors pour de bon de la capture. Les copies déjà exportées et vos sauvegardes ne changent pas.

## Licence

[MIT](LICENSE) : chacun peut utiliser, modifier et redistribuer OneShoot. Le nom et le logo d'Olorun Technologies ne font pas partie de cette licence.
