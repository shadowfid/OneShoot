import Foundation

/// Textes anglais, un par ligne : la phrase française, ⇥, sa traduction.
/// `{1}`, `{2}` sont les valeurs glissées dans la phrase française, dans l'ordre. `\n` est un retour à la ligne.
/// Un seul long texte, et non un dictionnaire écrit en Swift : celui-ci prendrait plus d'une minute à compiler.
public enum English {
    public static let words: [String: String] = {
        var out: [String: String] = [:]
        for line in table.split(separator: "\n") {
            let p = line.split(separator: "⇥", maxSplits: 1, omittingEmptySubsequences: false).map { $0.replacingOccurrences(of: "\\n", with: "\n") }
            if p.count == 2 { out[p[0]] = p[1] }
        }
        return out
    }()
    private static let table = #"""
La bibliothèque n’a pas pu être ouverte.⇥The library could not be opened.
Modifier⇥Edit
Clic : panneau de capture. Clic droit : menu.⇥Click: capture panel. Right-click: menu.
Ouvrir OneShoot⇥Open OneShoot
Quitter OneShoot⇥Quit OneShoot
Widget de capture⇥Capture Widget
Minuteur⇥Timer
Inclure OneShoot⇥Include OneShoot
Raccourci déjà pris par une autre app : {1}. Vous pouvez en choisir un autre dans Options > Raccourcis.⇥Shortcut already used by another app: {1}. You can choose another one in Options > Shortcuts.
Glissez autour de la partie qui défile, ou cliquez sur une fenêtre   ·   Échap : annuler⇥Drag around the part that scrolls, or click a window   ·   Esc: cancel
La capture a échoué. {1}⇥The capture failed. {1}
Glisser : zone à filmer   ·   Cliquer : fenêtre   ·   Espace : tout l’écran   ·   Échap : annuler⇥Drag: area to film   ·   Click: window   ·   Space: whole screen   ·   Esc: cancel
L’enregistrement n’a pas pu commencer. {1}⇥The recording could not start. {1}
Terminer la vidéo⇥Finish Video
Clic : terminer la vidéo⇥Click: finish the video
L’enregistrement s’est arrêté. Ce qui était filmé est gardé. {1}⇥The recording stopped. What was filmed is kept. {1}
La vidéo n’a pas pu être terminée. {1}⇥The video could not be finished. {1}
Cette zone est trop petite pour une page longue. Choisissez toute la partie qui défile.⇥This area is too small for a long page. Choose the whole part that scrolls.
Page longue⇥Long page
L’app OneShoot⇥The OneShoot app
Cliquez sur la fenêtre de OneShoot, ou glissez pour choisir une zone   ·   Échap : annuler⇥Click the OneShoot window, or drag to select an area   ·   Esc: cancel
La page est très longue : la capture s’est arrêtée à la hauteur maximale.⇥The page is very long: the capture stopped at the maximum height.
Plein écran⇥Full screen
Zone⇥Area
À propos de OneShoot⇥About OneShoot
Rechercher une mise à jour…⇥Check for Updates…
Masquer OneShoot⇥Hide OneShoot
Capture⇥Capture
Mettre la capture à la corbeille⇥Move Capture to Trash
Fermer la fenêtre⇥Close Window
Édition⇥Edit
Annuler⇥Cancel
Rétablir⇥Redo
Couper⇥Cut
Copier⇥Copy
Coller⇥Paste
Tout sélectionner⇥Select All
Outils⇥Tools
Présentation⇥View
Agrandir⇥Zoom In
Réduire⇥Zoom Out
Fenêtre⇥Window
Placer dans le Dock⇥Minimize
Logiciel gratuit et libre, sous licence MIT.\n⇥Free and open-source software, under the MIT license.\n
Texte de la licence⇥License text
Code de l’app⇥App source code
Minuteur ({1} s)⇥Timer ({1} s)
Sélection⇥Select
Formes⇥Shapes
Flèche⇥Arrow
Texte⇥Text
Bulle⇥Callout
Numéro⇥Number
Surligneur⇥Highlight
Flouter⇥Blur
Recadrer⇥Crop
Tampon⇥Stamp
Crayon⇥Pencil
Loupe⇥Magnifier
Remplir⇥Fill
Validé⇥Approved
Répartir⇥Distribute
Aligner⇥Align
Changer la couleur⇥Change Color
La capture n’a pas pu être enregistrée. {1}⇥The capture could not be saved. {1}
L’image de cette capture est introuvable ou illisible.⇥The image of this capture is missing or unreadable.
La capture n’a pas pu être mise à la corbeille. {1}⇥The capture could not be moved to the Trash. {1}
OneShoot lit encore l’image. Réessayez dans un instant.⇥OneShoot is still reading the image. Try again in a moment.
L’original n’a pas pu être effacé. Rien n’a changé. {1}⇥The original could not be erased. Nothing has changed. {1}
Ce qui était caché est effacé de cette capture. Les copies déjà exportées et vos sauvegardes ne changent pas.⇥What was hidden has been erased from this capture. Copies already exported and your backups do not change.
Le texte de cette capture n’a pas pu être lu.⇥The text of this capture could not be read.
Aucun texte n’a été trouvé dans cette capture.⇥No text was found in this capture.
1 ligne de texte copiée.⇥1 line of text copied.
{1} lignes de texte copiées.⇥{1} lines of text copied.
Aucun e-mail, téléphone, IBAN ou numéro de carte n’a été trouvé. Regardez tout de même l’image avant de l’envoyer.⇥No email, phone number, IBAN or card number was found. Still, look at the image before sending it.
Les données trouvées sont déjà floutées.⇥The data found is already blurred.
Flouter les données⇥Blur Data
1 donnée floutée.⇥1 item blurred.
{1} données floutées.⇥{1} items blurred.
 Vérifiez l’image avant de l’envoyer : la lecture peut en manquer.⇥ Check the image before sending it: reading can miss some.
Les modifications n’ont pas pu être enregistrées. {1}⇥The changes could not be saved. {1}
Flouter la zone⇥Blur Area
Encadrer la zone⇥Frame Area
Cette capture n’a pas pu être lue.⇥This capture could not be read.
Aucun QR code ni code-barres n’a été trouvé dans cette capture.⇥No QR code or barcode was found in this capture.
Il ne resterait presque rien de l’image. Choisissez une bande moins haute.⇥Almost nothing would be left of the image. Choose a shorter strip.
{1} – raccourcie⇥{1} – shortened
Bande retirée dans une nouvelle capture. Celle de départ reste entière dans la bibliothèque.⇥Strip removed in a new capture. The first one stays whole in the library.
Agrandir la feuille⇥Enlarge Sheet
Changer le fond⇥Change Background
Supprimer⇥Delete
Dupliquer⇥Duplicate
Mettre devant⇥Bring to Front
Mettre derrière⇥Send to Back
Changer la forme⇥Change Shape
Une zone floutée ne se remplit pas : ce qu’elle cache pourrait se deviner.⇥A blurred area cannot be filled: what it hides could be guessed.
Modifier le style⇥Change Style
Cette surface n’a pas pu être remplie.⇥This surface could not be filled.
Choisissez votre logo. Une image à fond transparent rend mieux.⇥Choose your logo. An image with a transparent background looks better.
Ajouter⇥Add
Cette image n’a pas pu être ouverte.⇥This image could not be opened.
Le logo n’a pas pu être enregistré. {1}⇥The logo could not be saved. {1}
Choisissez des images, ou un dossier entier : son nom devient la catégorie.⇥Choose images, or a whole folder: its name becomes the category.
Importer⇥Import
Les tampons n’ont pas tous été importés. {1}⇥Not all stamps could be imported. {1}
Aucune image n’a été trouvée. Si vos icônes sont dans un fichier .zip, ouvrez-le d’abord, puis importez le dossier.⇥No image was found. If your icons are in a .zip file, open it first, then import the folder.
Aucun nouveau tampon.⇥No new stamp.
1 tampon importé.⇥1 stamp imported.
{1} tampons importés.⇥{1} stamps imported.
1 était déjà là.⇥1 was already there.
{1} étaient déjà là.⇥{1} were already there.
1 fichier est illisible.⇥1 file is unreadable.
{1} fichiers sont illisibles.⇥{1} files are unreadable.
{1} restent à importer : relancez avec moins de dossiers à la fois.⇥{1} left to import: try again with fewer folders at a time.
Ce tampon est introuvable ou illisible.⇥This stamp is missing or unreadable.
Le tampon n’a pas pu être mis à la corbeille. {1}⇥The stamp could not be moved to the Trash. {1}
La catégorie n’a pas pu être mise à la corbeille. {1}⇥The category could not be moved to the Trash. {1}
Le logo n’a pas pu être mis à la corbeille. {1}⇥The logo could not be moved to the Trash. {1}
Placer dans un coin⇥Place in a Corner
Redresser⇥Straighten
Changer le numéro⇥Change Number
OneShoot n’a pas pu se rouvrir. {1}⇥OneShoot could not reopen. {1}
Coller le style⇥Paste Style
L’export a échoué. {1}⇥The export failed. {1}
Les images n’ont pas pu être copiées. {1}⇥The images could not be copied. {1}
Copie⇥Copy
{1} images copiées. Collez-les dans un e-mail, une discussion ou un dossier.⇥{1} images copied. Paste them into an email, a chat or a folder.
Export⇥Export
{1} : image {2} sur {3}⇥{1}: image {2} of {3}
{1} impossible : aucune des {2} images n’a pu être écrite.⇥{1} failed: none of the {2} images could be written.
Le plan de travail n’a pas pu être créé.⇥The board could not be created.
Plan de travail⇥Board
Le plan de travail n’a pas pu être créé. {1}⇥The board could not be created. {1}
L’élément n’a pas pu être collé. {1}⇥The item could not be pasted. {1}
Poser une image⇥Place Image
Poser des images⇥Place Images
Seules les {1} premières images ont été posées.⇥Only the first {1} images were placed.
L’image n’a pas pu être posée. {1}⇥The image could not be placed. {1}
Titre de la capture⇥Capture Title
Retirer les titres⇥Remove Titles
Avant⇥Before
Après⇥After
Le montage n’a pas pu être créé.⇥The composition could not be created.
Avant / après⇥Before / after
Guide⇥Guide
Le guide n’a pas pu être créé.⇥The guide could not be created.
Le guide n’a pas pu être enregistré. {1}⇥The guide could not be saved. {1}
Zone d’édition de la capture⇥Capture editing area
Retirer un point⇥Remove Point
Déplacer⇥Move
Courber⇥Curve
Redimensionner⇥Resize
Copier la zone⇥Copy Area
Copier le texte de la zone⇥Copy Text in Area
Copier la zone en tableau⇥Copy Area as Table
Aucun texte n’a été trouvé dans cette zone.⇥No text was found in this area.
Aucun tableau n’a été trouvé. Tracez un cadre autour du tableau, sans son titre, puis recommencez.⇥No table was found. Draw a frame around the table, without its title, then try again.
Tableau copié : {1} lignes, {2} colonnes. Collez-le dans Numbers ou Excel.⇥Table copied: {1} rows, {2} columns. Paste it into Numbers or Excel.
Texte de l’image⇥Text in the image
Texte de la zone⇥Text in the area
En tableau⇥As a table
Copier un tableau en lignes et colonnes, pour Numbers ou Excel⇥Copy a table in rows and columns, for Numbers or Excel
Copier toute l’image⇥Copy Whole Image
Recadrer à la zone⇥Crop to Area
Copier l’image⇥Copy Image
les éléments⇥Items
l’élément⇥Item
Copier {1}⇥Copy {1}
Couper {1}⇥Cut {1}
Coller ici⇥Paste Here
Mettre au premier plan⇥Bring to Front
Mettre à l’arrière-plan⇥Send to Back
Glissez pour déplacer le widget⇥Drag to move the widget
Fermer⇥Close
Fermer le widget⇥Close the widget
Remettre sous l’icône⇥Put back under the icon
Le widget reprend sa place sous la barre de menus⇥The widget goes back to its place under the menu bar
Capturer⇥Capture
Fond⇥Backdrop
Aucun⇥None
Ouvrir l’éditeur⇥Open the editor
Sinon, une petite vignette s’affiche en bas de l’écran⇥Otherwise, a small thumbnail appears at the bottom of the screen
Pointeur de la souris⇥Mouse pointer
Minuteur : {1} s⇥Timer: {1} s
{1} secondes⇥{1} seconds
Préréglages d’image⇥Image presets
Garder ces réglages⇥Keep these settings
Enregistre les choix du haut sous un nom⇥Saves the choices above under a name
Appuyez sur la nouvelle combinaison. ⌫ retire le raccourci, Échap annule.⇥Press the new key combination. ⌫ removes the shortcut, Esc cancels.
Choisissez vos réglages en haut, puis « Garder ces réglages » pour les retrouver ici.⇥Choose your settings above, then “Keep these settings” to find them here.
Nom⇥Name
Capturer avec ce préréglage⇥Capture with this preset
+ Raccourci⇥+ Shortcut
Raccourci pour {1} : {2}⇥Shortcut for {1}: {2}
Renommer⇥Rename
Remplacer par les réglages du haut⇥Replace with the settings above
Reprendre ces réglages en haut⇥Load these settings above
Actions pour {1}⇥Actions for {1}
Image⇥Image
Vidéo⇥Video
Filmer⇥Film
Zone ou fenêtre⇥Area or window
Écran entier⇥Whole screen
Images⇥Images
Images par seconde⇥Frames per second
30 par seconde⇥30 per second
60 par seconde⇥60 per second
Sur⇥On
Une nouvelle vidéo⇥A new video
Son du Mac⇥Mac sound
Micro⇥Microphone
Pointeur et clics⇥Pointer and clicks
Décompte de 3 s⇥3 s countdown
Terminer⇥Finish
Enregistrer⇥Record
Cliquer pour annuler⇥Click to cancel
Capture dans {1} secondes⇥Capture in {1} seconds
Taille réduite, pour un e-mail⇥Smaller size, for an email
Exporter⇥Export
Dans quel dossier exporter ces {1} images ?⇥Which folder should these {1} images be exported to?
Format :⇥Format:
Moderne⇥Modern
Ronde⇥Rounded
Classique⇥Classic
Code⇥Code
Manuscrite⇥Handwritten
Chercher une police⇥Search for a font
Aucune police de ce nom⇥No font with this name
Guide pas à pas⇥Step-by-step guide
Titre du guide⇥Guide title
Le texte de chaque étape est gardé avec la capture.⇥The text of each step is kept with the capture.
Créer le PDF⇥Create the PDF
Que faut-il faire à cette étape ?⇥What should be done at this step?
Texte de l’étape {1}⇥Text for step {1}
Monter l’étape {1}⇥Move step {1} up
Descendre l’étape {1}⇥Move step {1} down
Retirer l’étape {1}⇥Remove step {1}
Cette langue n’est pas proposée par ce Mac.⇥This Mac does not offer this language.
La langue n’a pas été téléchargée.⇥The language was not downloaded.
Autorisez OneShoot dans Réglages Système > Confidentialité et sécurité > Reconnaissance vocale.⇥Allow OneShoot in System Settings > Privacy & Security > Speech Recognition.
Il faut macOS 26 ou plus récent.⇥macOS 26 or later is required.
Français⇥French
Anglais⇥English
Espagnol⇥Spanish
Allemand⇥German
Italien⇥Italian
Portugais⇥Portuguese
Télécharger cette langue ?⇥Download this language?
macOS doit d’abord la télécharger chez Apple, une seule fois. Ensuite, votre voix est lue sur ce Mac, sans Internet.⇥macOS must first download it from Apple, only once. After that, your voice is read on this Mac, without the Internet.
Télécharger⇥Download
L’ouverture au démarrage n’a pas pu être changée. {1}⇥The login setting could not be changed. {1}
Autorisez OneShoot dans Réglages Système > Général > Ouverture.⇥Allow OneShoot in System Settings > General > Login Items.
Rien n’a été reçu de l’écran ou du micro.⇥Nothing was received from the screen or the microphone.
Fermer toutes les images épinglées⇥Close All Pinned Images
Glissez pour déplacer, molette pour agrandir, double-clic pour fermer.⇥Drag to move, scroll to enlarge, double-click to close.
Capture épinglée : {1}⇥Pinned capture: {1}
Rectangle⇥Rectangle
Rectangle arrondi⇥Rounded rectangle
Ellipse⇥Ellipse
Triangle⇥Triangle
Rectangle plein⇥Solid rectangle
Rectangle arrondi plein⇥Solid rounded rectangle
Ellipse pleine⇥Solid ellipse
Triangle plein⇥Solid triangle
Rectangle en pointillé⇥Dashed rectangle
Rectangle arrondi en pointillé⇥Dashed rounded rectangle
Ellipse en pointillé⇥Dashed ellipse
Triangle en pointillé⇥Dashed triangle
Rectangle teinté⇥Tinted rectangle
Rectangle arrondi teinté⇥Tinted rounded rectangle
Ellipse teintée⇥Tinted ellipse
Triangle teinté⇥Tinted triangle
Pointe fine⇥Thin tip
Double pointe⇥Double tip
Effilée⇥Tapered
Courbe⇥Curved
Pointillée⇥Dashed
Départ rond⇥Round start
Trait simple⇥Plain line
Étiquette⇥Label
Encadré⇥Framed
Bord blanc⇥White outline
Simple⇥Plain
Étiquette ronde⇥Rounded label
Titre classique⇥Classic title
Manuscrit⇥Handwritten
Rien⇥Nothing
L’image⇥The image
Le texte lu dedans⇥The text read in it
 + copier le texte⇥ + copy the text
 dans {1} s⇥ in {1} s
, fond {1}⇥, {1} background
Zone + copier le texte⇥Area + copy the text
Zone avec fond marine⇥Area with navy background
Plein écran dans 5 s⇥Full screen in 5 s
Marine⇥Navy
Rouge⇥Red
Bleu⇥Blue
Gris clair⇥Light gray
Blanc⇥White
Pause⇥Pause
En pause, {1}⇥Paused, {1}
Enregistrement, {1}⇥Recording, {1}
Reprendre⇥Resume
macOS bloque le micro pour OneShoot. Activez-le dans Réglages Système > Confidentialité et sécurité > Micro, ou éteignez le micro dans « Enregistrer ».⇥macOS is blocking the microphone for OneShoot. Turn it on in System Settings > Privacy & Security > Microphone, or turn off the microphone in “Record”.
Aucun micro n’a été trouvé. Branchez-en un, ou éteignez le micro dans « Enregistrer ».⇥No microphone was found. Plug one in, or turn off the microphone in “Record”.
Cette zone est trop petite pour une vidéo.⇥This area is too small for a video.
Enregistrement de l’écran⇥Screen recording
Grand repère⇥Large crosshair
Cible⇥Target
Croix⇥Cross
Viseur⇥Viewfinder
Normale⇥Normal
Grande⇥Large
Très grande⇥Very large
Vert⇥Green
Jaune⇥Yellow
macOS bloque l’enregistrement de l’écran pour OneShoot.⇥macOS is blocking screen recording for OneShoot.
OneShoot a été mise à jour pendant qu’elle était ouverte.⇥OneShoot was updated while it was open.
Aucun écran n’a pu être capturé.⇥No screen could be captured.
Faites défiler doucement vers le bas⇥Scroll down slowly
Trop vite : remontez un peu⇥Too fast: scroll back up a little
Hauteur : {1} px⇥Height: {1} px
Glisser : zone   ·   Cliquer : fenêtre   ·   Espace : plein écran   ·   Flèches : ajuster   ·   M : autre mire   ·   Échap : annuler⇥Drag: area   ·   Click: window   ·   Space: full screen   ·   Arrows: adjust   ·   M: other crosshair   ·   Esc: cancel
Espace⇥Space
Touche {1}⇥Key {1}
Même zone⇥Same area
Enregistrer une vidéo⇥Record a Video
Un préréglage de capture⇥A capture preset
Copier l’élément⇥Copy Item
Copier le style⇥Copy Style
Gras⇥Bold
Italique⇥Italic
Souligné⇥Underline
Relever une couleur⇥Pick a Color
Lire un QR code⇥Read a QR Code
Copier le texte de l’image⇥Copy Text from Image
Épingler à l’écran⇥Pin to Screen
Ajuster à la fenêtre⇥Fit to Window
Taille réelle⇥Actual Size
Ajoutez ⌘, ⌥ ou ⌃ à la touche.⇥Add ⌘, ⌥ or ⌃ to the key.
{1} sert déjà dans tous les logiciels Mac.⇥{1} is already used by all Mac software.
{1} sert déjà à « {2} ».⇥{1} is already used for “{2}”.
{1} est pris par macOS.⇥{1} is taken by macOS.
{1} est déjà pris par une autre app.⇥{1} is already used by another app.
Image de la vidéo⇥Video image
Un fichier de cette vidéo est introuvable ou illisible.⇥A file of this video is missing or unreadable.
Vidéos⇥Videos
Revenir à la liste⇥Back to the list
Annuler (⌘Z)⇥Undo (⌘Z)
Rétablir (⇧⌘Z)⇥Redo (⇧⌘Z)
Arrêter l’export⇥Stop export
Pause (Espace)⇥Pause (Space)
Lire (Espace)⇥Play (Space)
Lire⇥Play
Couper ici⇥Split here
Coupe en deux ce qui est choisi, sous la tête de lecture⇥Splits what is selected in two, under the playhead
Ce qui est choisi dans la frise ou sur l’image (⌫)⇥What is selected in the timeline or on the image (⌫)
Écoute de la voix…⇥Listening to the voice…
Retirer les silences⇥Remove Silences
Ranger cette image dans la bibliothèque, pour l’annoter⇥Put this image in the library, to annotate it
Ranger cette image dans la bibliothèque⇥Put this image in the library
{1} à {2}⇥{1} at {2}
L’image n’a pas pu être prise. {1}⇥The image could not be taken. {1}
Silences⇥Silences
Trouve les moments où l’on n’entend rien.⇥Finds the moments where nothing is heard.
Retirer⇥Remove
Accélérer⇥Speed Up
« Accélérer » garde l’image, plus vite et sans le son : utile quand l’écran bouge encore.⇥“Speed Up” keeps the picture, faster and without sound: useful when the screen is still moving.
Accélérer les silences⇥Speed Up Silences
Accélérer 1 silence⇥Speed Up 1 Silence
Accélérer {1} silences⇥Speed Up {1} Silences
Volume pendant les paroles⇥Volume during speech
MP4 vertical pour téléphone, 1080 × 1920⇥Vertical MP4 for phones, 1080 × 1920
MP4 carré, 1080 × 1080⇥Square MP4, 1080 × 1080
Baisser quand on parle⇥Lower During Speech
Pour une musique : toute la piste s’adoucit pendant les paroles, puis remonte⇥For music: the whole track softens during speech, then comes back up
Durée minimale⇥Minimum length
Bruit de fond⇥Background noise
Faible⇥Low
Normal⇥Normal
Fort⇥High
« Fort » : un souffle ou un ventilateur compte comme un silence. « Faible » : seul le vrai silence part.⇥“High”: hiss or a fan counts as silence. “Low”: only true silence goes.
Aucun silence de cette durée.⇥No silence of this length.
Une musique compte comme un son, sauf si « Baisser quand on parle » est allumé sur sa piste.⇥Music counts as sound, unless “Lower During Speech” is on for its track.
{1} en moins, en rouge dans la frise⇥{1} shorter, in red in the timeline
Retirer 1 silence⇥Remove 1 Silence
Retirer {1} silences⇥Remove {1} Silences
⌘Z les remet tous d’un coup⇥⌘Z puts them all back at once
Écoute du son…⇥Listening to the sound…
Couper la vidéo déplace aussi les autres pistes. Cliquez pour les laisser en place.⇥Cutting the video also moves the other tracks. Click to leave them in place.
Les autres pistes restent en place quand on coupe la vidéo. Cliquez pour qu’elles suivent.⇥The other tracks stay in place when the video is cut. Click to make them follow.
Les pistes suivent la vidéo⇥Tracks follow the video
Agrandir la frise⇥Zoom the timeline
Modifier le texte⇥Edit Text
Montage⇥Editing
Couper : placez le trait rouge, puis « Couper ici ».⇥Split: place the red line, then “Split here”.
Raccourcir : tirez le bord d’un passage dans la frise.⇥Shorten: drag the edge of a clip in the timeline.
Changer l’ordre : glissez un passage.⇥Change the order: drag a clip.
Annoter : choisissez un outil à gauche, puis dessinez sur l’image.⇥Annotate: choose a tool on the left, then draw on the image.
Ajouter une voix, une musique ou un sous-titre : « Ajouter ».⇥Add a voice, music or a caption: “Add”.
Poser un repère : touche M, 1 à 8 pour choisir sa couleur, I pour un début et O pour une fin. ↑ et ↓ vont de l’un à l’autre.⇥Place a marker: M key, 1 to 8 to choose its color, I for a start and O for an end. ↑ and ↓ go from one to the next.
Enregistrer sur une piste : allumez son rond rouge, puis « Enregistrer ».⇥Record on a track: turn on its red circle, then “Record”.
Vos fichiers d’origine ne changent jamais.⇥Your original files never change.
Passage⇥Clip
Durée : {1}⇥Length: {1}
Vitesse⇥Speed
Changer la vitesse⇥Change Speed
Son : {1} %⇥Sound: {1} %
Changer le son⇥Change Sound
Volume du passage⇥Clip volume
Remettre le son⇥Restore sound
Couper le son⇥Mute
Détacher le son⇥Detach sound
Le met sur une piste à lui, pour le couper ou le déplacer à part⇥Puts it on its own track, to cut or move it separately
Transition avec le passage d’avant⇥Transition from the previous clip
Transition⇥Transition
Aucune⇥None
0,5 s⇥0.5 s
Partout pareil⇥Same everywhere
Met cette transition, ou aucune, à toutes les coupes⇥Puts this transition, or none, at every cut
Couleurs⇥Colors
D’origine⇥Original
Pour toute la vidéo⇥For the whole video
Animation⇥Animation
À l’entrée⇥On entry
À la sortie⇥On exit
Cadre autour de la vidéo⇥Frame around the video
Transition à la coupe la plus proche⇥Transition at the nearest cut
Il n’y a qu’un seul passage. Coupez la vidéo, ou ajoutez-en une autre, pour mettre une transition entre les deux.⇥There is only one clip. Split the video, or add another one, to put a transition between the two.
Par le noir⇥Through black
Par le blanc⇥Through white
Pousser⇥Push
Glisser⇥Slide
Volet⇥Wipe
Cercle⇥Circle
S’élever⇥Rise
Surgir⇥Pop
Vives⇥Vivid
Chaudes⇥Warm
Froides⇥Cool
Douces⇥Soft
Noir et blanc⇥Black and white
Modèle d’effets⇥Effect template
Sobre⇥Simple
Vif⇥Lively
Vitrine⇥Showcase
Récit⇥Story
Retire les transitions, les animations, les couleurs et le cadre⇥Removes transitions, animations, colors and the frame
Fondus courts, rien d’autre⇥Short fades, nothing else
Les passages se poussent, les annotations surgissent, les couleurs sont vives⇥Clips push each other, annotations pop, colors are vivid
Vidéo encadrée sur un fond marine, passages qui glissent⇥Video framed on a navy background, sliding clips
Passages par le noir, couleurs chaudes⇥Cuts through black, warm colors
Fondu⇥Fade
Écrivez ce qui est dit⇥Write what is said
Suivant⇥Next
Passe au sous-titre suivant, ou en ajoute un juste après⇥Goes to the next caption, or adds one right after
Visible {1}. Tirez sa barre dans la frise pour changer le moment.⇥Visible {1}. Drag its bar in the timeline to change the moment.
Pour tous les sous-titres⇥For all captions
Taille⇥Size
Taille des sous-titres⇥Caption Size
Petit⇥Small
Moyen⇥Medium
Grand⇥Large
Place⇥Position
Place des sous-titres⇥Caption Position
En bas⇥Bottom
En haut⇥Top
Exporter le texte (SRT)…⇥Export the text (SRT)…
Fichier de sous-titres à part, pour YouTube ou un lecteur vidéo⇥Separate caption file, for YouTube or a video player
Repère⇥Marker
Ex. : Début de la narration⇥E.g. Start of narration
Nommer le repère⇥Name Marker
Sorte⇥Type
Changer le repère⇥Change Marker
Piste⇥Track
Déplacer le repère⇥Move Marker
Région⇥Region
Région de {1}. Tirez ses poignées pour la régler.⇥Region of {1}. Drag its handles to adjust it.
Poser une région⇥Place Region
Garder la plage⇥Keep Range
Retirer la plage⇥Remove Range
Il ne resterait rien de la vidéo principale.⇥Nothing would be left of the main video.
Il n’y a pas d’étiquette à exporter.⇥There is no label to export.
Les étiquettes n’ont pas pu être exportées. {1}⇥The labels could not be exported. {1}
Choisissez un fichier d’étiquettes : une par ligne, début, fin et nom, comme ceux d’Audacity⇥Choose a label file: one per line, start, end and name, like Audacity’s
« {1} » n’a pas d’étiquette lisible dans la durée de cette vidéo.⇥“{1}” has no readable label within this video’s duration.
Importer des étiquettes⇥Import Labels
Importer des étiquettes…⇥Import Labels…
Exporter les étiquettes…⇥Export Labels…
Exporter toutes les étiquettes…⇥Export All Labels…
Des étiquettes écrites dans un fichier texte, comme ceux d’Audacity⇥Labels written in a text file, like Audacity’s
Les étiquettes de cette piste, dans un fichier texte qu’Audacity sait lire⇥This track’s labels, in a text file that Audacity can read
Retirer cette partie de la vidéo⇥Remove this part of the video
Ne garder que cette partie⇥Keep only this part
Étiqueter la plage⇥Label the range
Étiqueter la plage (⌘B)⇥Label the range (⌘B)
Nom de l’étiquette⇥Label name
Plage de {1} à {2}⇥Range from {1} to {2}
Étiqueter⇥Label
Pose une étiquette sur toute la plage (⌘B)⇥Puts a label over the whole range (⌘B)
Retire cette partie de la vidéo⇥Removes this part of the video
Ne garder que ça⇥Keep Only This
Retire tout le reste de la vidéo⇥Removes everything else from the video
Ne plus choisir de plage (Échap)⇥Clear the range (Esc)
Poser une région ici⇥Place a region here
Monter⇥Move Up
Monter, devant les autres⇥Move Up, in Front of Others
Descendre, derrière les autres⇥Move Down, Behind Others
{1} : glissez pour changer l’ordre des pistes⇥{1}: drag to change the track order
Descendre⇥Move Down
Déplacer la piste⇥Move Track
Passage de {1}, du début à la fin⇥Section of {1}, from start to end
Exporter ce passage⇥Export this section
Écrit seulement cette partie de la vidéo⇥Writes only this part of the video
Poser la fin ici⇥Place the end here
Placez d’abord le trait rouge à la fin du passage⇥First place the red line at the end of the section
Précédent⇥Previous
Repère précédent (↑)⇥Previous marker (↑)
Repère suivant (↓)⇥Next marker (↓)
Les repères ne se voient pas dans la vidéo exportée.⇥Markers do not appear in the exported video.
Repères⇥Markers
Chaque passage à part ({1})⇥Each Passage Separately ({1})
Choisissez le dossier où écrire les passages⇥Choose the folder for the passages
Exporter ici⇥Export Here
Exporter les {1} passages⇥Export {1} Passages
Un fichier par passage, dans le dossier de votre choix⇥One file per passage, in the folder you choose
Montrer tous les repères⇥Show all markers
Seulement cette couleur : {1}⇥Only this color: {1}
Tous⇥All
Poser un repère de couleur⇥Place Colored Marker
Couleur des prochains repères⇥Color of Next Markers
Différente à chaque fois⇥Different each time
Violet⇥Purple
Turquoise⇥Turquoise
Rose⇥Pink
Poser un repère ici⇥Place a marker here
À la tête de lecture (M)⇥At the playhead (M)
Copier la liste⇥Copy the list
Le moment et l’étiquette de chaque repère, un par ligne⇥The time and label of each marker, one per line
Double-cliquez sur la piste pour en poser un à cet endroit. Glissez une étiquette pour la déplacer, ou un chevron « < > » pour l’étendre sur une région.⇥Double-click the track to place one at that point. Drag a label to move it, or a chevron “< >” to stretch it into a region.
Supprimer la piste⇥Delete Track
Aucun repère sur cette piste.⇥No marker on this track.
Aller à ce repère⇥Go to this marker
Volume⇥Volume
Vidéo par-dessus⇥Video on top
Son⇥Sound
Durée : {1}, sur « {2} »⇥Length: {1}, on “{2}”
Place sur l’image⇥Position on the image
En haut à gauche⇥Top left
En haut à droite⇥Top right
En bas à gauche⇥Bottom left
En bas à droite⇥Bottom right
Toute l’image⇥Whole image
Ou glissez-la sur l’image, et tirez un coin.⇥Or drag it on the image, and pull a corner.
Fondu de l’image et du son⇥Image and sound fade
Au début⇥At the start
À la fin⇥At the end
Zoom⇥Zoom
Agrandissement : {1}×⇥Magnification: {1}×
Régler le zoom⇥Adjust Zoom
Agrandissement⇥Magnification
Glissez le cadre sur l’image, ou tirez un coin. La lecture montre le résultat.⇥Drag the frame on the image, or pull a corner. Playback shows the result.
Tirez sa barre dans la frise pour changer le moment et la durée.⇥Drag its bar in the timeline to change the moment and the length.
Supprimer le zoom⇥Delete Zoom
Placer la vidéo⇥Position Video
Enregistrer dessus⇥Record on it
Changer la source⇥Change Source
Ne plus enregistrer ici⇥Stop recording here
Enregistrer sur cette piste⇥Record on this track
L’enregistrement commence à la tête de lecture et remplace ce qui se trouve dessous.⇥Recording starts at the playhead and replaces what is underneath.
Son de la vidéo⇥Video sound
Votre texte⇥Your text
Façon de cacher⇥Way of hiding
Changer le floutage⇥Change Blur
Pavés⇥Pixels
Flou⇥Blur
Cache⇥Block
Forme ovale⇥Oval shape
Force⇥Strength
Épaisseur⇥Thickness
Forme pleine⇥Solid shape
Visible {1}. Tirez sa barre dans la frise, ou :⇥Visible {1}. Drag its bar in the timeline, or:
Commence ici⇥Starts here
Finit ici⇥Ends here
Pendant toute la vidéo⇥For the whole video
Changer le moment⇥Change Timing
Orange⇥Orange
Noir⇥Black
Frise du montage⇥Editing timeline
Zoom {1}⇥Zoom {1}
Couleur⇥Color
Supprimer le repère⇥Delete Marker
Poser un début ici⇥Place a Start Here
Poser une fin ici⇥Place an End Here
Raccourcir⇥Shorten
Déplacer le morceau⇥Move Piece
Déplacer le passage⇥Move Clip
Sans titre⇥Untitled
Enregistrer à la suite⇥Record at the end
Renommer la piste⇥Rename Track
{1} : voir la liste⇥{1}: see the list
Cacher les traits de ces repères⇥Hide the lines of these markers
Montrer les traits de ces repères⇥Show the lines of these markers
Montrer ou cacher les repères⇥Show or Hide Markers
Poser un repère à la tête de lecture (M)⇥Place a marker at the playhead (M)
Éteindre la piste⇥Turn the track off
Allumer la piste⇥Turn the track on
Éteindre {1}⇥Turn off {1}
Allumer {1}⇥Turn on {1}
Choisie : le prochain enregistrement ira ici⇥Selected: the next recording will go here
Allumer ou éteindre la piste⇥Turn Track On or Off
Poser une vidéo du Mac…⇥Place a video from the Mac…
Poser un son du Mac…⇥Place a sound from the Mac…
Un sous-titre ici⇥A caption here
Un repère ici⇥A marker here
Sous-titres d’après la voix⇥Captions from the voice
Nouvelle piste⇥New track
Voix (micro)⇥Voice (microphone)
Musique ou son du Mac…⇥Music or sound from the Mac…
Musique⇥Music
Nouvelle piste de repères⇥New marker track
À la suite⇥At the end
Un fichier vidéo…⇥A video file…
Image fixe, pendant 4 secondes⇥Still image, for 4 seconds
Dans la vidéo, ici⇥In the video, here
Un sous-titre, un repère, une piste, un son, une image ou une autre vidéo⇥A caption, a marker, a track, a sound, an image or another video
Début⇥Start
Fin⇥End
Poser un repère ici (M)⇥Place a marker here (M)
Poser un début ici (I)⇥Place a start here (I)
Poser une fin ici (O)⇥Place an end here (O)
Repères : en poser un, ou aller à l’un d’eux (touches ↑ et ↓)⇥Markers: place one, or go to one of them (↑ and ↓ keys)
Un fichier image…⇥An image file…
À la suite de la vidéo⇥At the end of the video
Nouvelle piste : voix (micro)⇥New track: voice (microphone)
Nouvelle piste : son du Mac⇥New track: Mac sound
Nouvelle piste : vidéo par-dessus⇥New track: video on top
Faire une nouvelle vidéo⇥Make a new video
Enregistrer sur⇥Record on
La réponse de GitHub n’a pas pu être lue. Réessayez plus tard.⇥The answer from GitHub could not be read. Try again later.
Le fichier téléchargé est incomplet. Réessayez.⇥The downloaded file is incomplete. Try again.
Le fichier téléchargé ne porte pas la signature de OneShoot. Rien n’a été changé.⇥The downloaded file does not carry OneShoot’s signature. Nothing has been changed.
OneShoot ne peut pas se remplacer là où elle se trouve. Glissez-la d’abord dans le dossier Applications.⇥OneShoot cannot replace itself where it is. First drag it to the Applications folder.
Terminez d’abord l’enregistrement ou l’export en cours.⇥First finish the recording or export in progress.
La mise à jour n’a pas pu être installée. Téléchargez OneShoot.dmg sur {1}, puis glissez OneShoot dans Applications.⇥The update could not be installed. Download OneShoot.dmg from {1}, then drag OneShoot to Applications.
OneShoot est à jour (version {1}).⇥OneShoot is up to date (version {1}).
OneShoot n’a pas pu se mettre à jour. {1}⇥OneShoot could not update. {1}
Rechercher une mise à jour⇥Check for updates
Mettre à jour⇥Update
Relancer pour mettre à jour⇥Relaunch to update
Relancer⇥Relaunch
Rechercher une mise à jour. Version {1}.⇥Check for updates. Version {1}.
Recherche d’une mise à jour…⇥Checking for updates…
Installe la version {1}, puis rouvre OneShoot⇥Installs version {1}, then reopens OneShoot
Téléchargement de la mise à jour…⇥Downloading the update…
La version {1} est prête : OneShoot se ferme et se rouvre⇥Version {1} is ready: OneShoot closes and reopens
Ce fichier n’a pas de son lisible.⇥This file has no readable sound.
MP4, qualité d’origine⇥MP4, original quality
MP4 léger, 1280 pixels⇥Light MP4, 1280 pixels
GIF animé, sans son⇥Animated GIF, no sound
Vidéo du {1}⇥Video of {1}
La vidéo n’a pas pu être ouverte. Son fichier reste dans le dossier de OneShoot. {1}⇥The video could not be opened. Its file stays in the OneShoot folder. {1}
Vidéo reprise du {1}⇥Video recovered from {1}
Prise retrouvée⇥Recovered take
La vidéo n’a pas pu être mise à la corbeille. {1}⇥The video could not be moved to the Trash. {1}
Supprimer le passage⇥Delete Clip
Supprimer le sous-titre⇥Delete Caption
Supprimer la piste de repères⇥Delete Marker Track
Supprimer le morceau⇥Delete Piece
Zoomer⇥Zoom
Poser un repère⇥Place Marker
Poser une fin⇥Place End
Ajouter une piste de repères⇥Add Marker Track
Il n’y a pas la place pour un sous-titre à cet endroit. Avancez ou reculez le trait rouge.⇥There is no room for a caption at this point. Move the red line forward or back.
Ajouter un sous-titre⇥Add Caption
Cette vidéo n’a pas de son.⇥This video has no sound.
Aucune parole n’a été reconnue. Vérifiez la langue choisie, et que la voix s’entend bien.⇥No speech was recognized. Check the chosen language, and that the voice can be heard well.
Il y a déjà des sous-titres à tous ces endroits.⇥There are already captions at all these points.
Sous-titres automatiques⇥Automatic Captions
La voix n’a pas pu être écrite. {1}⇥The voice could not be written down. {1}
Aucun sous-titre n’a de texte.⇥No caption has any text.
Les sous-titres n’ont pas pu être exportés. {1}⇥The captions could not be exported. {1}
La vidéo n’a pas pu être ajoutée. {1}⇥The video could not be added. {1}
« {1} » n’a pas pu être ajouté. {2}⇥“{1}” could not be added. {2}
Ajouter un son⇥Add Sound
Ajouter une vidéo⇥Add Video
Ajouter une image⇥Add Image
L’image n’a pas pu être ajoutée. {1}⇥The image could not be added. {1}
« {1} » n’est pas une image lisible.⇥“{1}” is not a readable image.
Choisissez une image⇥Choose an image
Voix⇥Voice
Ajouter une piste⇥Add Track
à la suite de la vidéo⇥at the end of the video
Enregistrer sur les pistes⇥Record on Tracks
La prise n’a pas pu être posée dans le montage. Son fichier reste dans le dossier de OneShoot. {1}⇥The take could not be placed in the edit. Its file stays in the OneShoot folder. {1}
Choisissez un son : MP3, M4A, WAV, AIFF, ou une vidéo dont prendre le son⇥Choose a sound: MP3, M4A, WAV, AIFF, or a video to take the sound from
Choisissez une vidéo MP4 ou MOV⇥Choose an MP4 or MOV video
« {1} » n’a pas pu être importé. {2}⇥“{1}” could not be imported. {2}
Ce passage est après la fin de la vidéo principale.⇥This section is after the end of the main video.
Enregistrer un son⇥Record sound
Le montage défile pendant que vous parlez. Un casque évite que le micro l’entende.⇥The edit plays while you speak. Headphones keep the microphone from hearing it.
macOS demande votre accord la première fois⇥macOS asks for your permission the first time
Montrer les clics⇥Show clicks
Décompte de 3 secondes⇥3-second countdown
Écran⇥Screen
{1} démarre et arrête, depuis n’importe quelle app.⇥{1} starts and stops, from any app.
Pour arrêter : « Terminer », ou l’icône dans la barre de menus.⇥To stop: “Finish”, or the icon in the menu bar.
Aucune vidéo pour l’instant⇥No videos yet
Filmez une zone, une fenêtre ou tout l’écran. Vos vidéos restent sur ce Mac.⇥Film an area, a window or the whole screen. Your videos stay on this Mac.
1 vidéo⇥1 video
{1} vidéos⇥{1} videos
Une vidéo MP4 ou MOV de votre Mac⇥An MP4 or MOV video from your Mac
Ouvrir⇥Open
Mettre à la corbeille⇥Move to Trash
Renommer la vidéo⇥Rename the video
Titre⇥Title
GIF animé : une minute au plus⇥Animated GIF: one minute at most
Un problème est survenu⇥Something went wrong
Effacer l’original pour de bon ?⇥Erase the original for good?
Effacer⇥Erase
Ce qui est flouté ou recadré sera retiré de l’image gardée par OneShoot. Vous ne pourrez plus enlever ces floutages, élargir le cadre, ni annuler. Les captures posées dessus se fondent dans l’image.\n\nUne forme pleine posée sur un détail ne l’efface pas : utilisez Flouter pour cela.⇥What is blurred or cropped will be removed from the image kept by OneShoot. You will no longer be able to remove these blurs, widen the frame, or undo. Captures placed on top merge into the image.\n\nA solid shape placed over a detail does not erase it: use Blur for that.
Mettre les vieilles captures à la corbeille ?⇥Move old captures to the Trash?
1 capture a plus de {1} et part tout de suite.⇥1 capture is older than {1} and goes right away.
{1} captures ont plus de {2} et partent tout de suite.⇥{1} captures are older than {2} and go right away.
 Les suivantes partiront en atteignant cet âge. Vos favoris et vos dossiers restent.⇥ The next ones will go when they reach that age. Your favorites and folders stay.
OneShoot a été mise à jour⇥OneShoot was updated
Plus tard⇥Later
Relancez OneShoot pour pouvoir capturer. Vos captures sont conservées.⇥Relaunch OneShoot to be able to capture. Your captures are kept.
Autorisation nécessaire⇥Permission needed
Ouvrir les Réglages⇥Open Settings
macOS bloque l’enregistrement de l’écran. Activez OneShoot dans Réglages Système > Confidentialité et sécurité > Enregistrement de l’écran, puis relancez l’app.\n\nElle est déjà activée ? Choisissez « Réparer l’autorisation ». OneShoot se rouvre, et macOS redemande votre accord.⇥macOS is blocking screen recording. Turn on OneShoot in System Settings > Privacy & Security > Screen Recording, then relaunch the app.\n\nIs it already on? Choose “Repair Permission”. OneShoot reopens, and macOS asks for your permission again.
1. Ouvrez les Réglages et activez OneShoot dans la liste.\n2. Choisissez « Quitter et rouvrir » si macOS le propose. Sinon, revenez ici et relancez OneShoot.⇥1. Open Settings and turn on OneShoot in the list.\n2. Choose “Quit & Reopen” if macOS offers it. Otherwise, come back here and relaunch OneShoot.
Relancer OneShoot⇥Relaunch OneShoot
Réparer l’autorisation⇥Repair Permission
OneShoot n’est pas ouverte depuis Applications : macOS oubliera votre accord. Quittez-la, glissez-la dans Applications, puis ouvrez-la de là.⇥OneShoot was not opened from Applications: macOS will forget your permission. Quit it, drag it to Applications, then open it from there.
L’autorisation n’a pas pu être réparée. Dans Réglages Système > Confidentialité et sécurité > Enregistrement de l’écran, retirez OneShoot avec le bouton « − », puis relancez l’app.⇥The permission could not be repaired. In System Settings > Privacy & Security > Screen Recording, remove OneShoot with the “−” button, then relaunch the app.
Capturer · {1} s⇥Capture · {1} s
Widget⇥Widget
Fermer le widget de capture⇥Close the capture widget
Ouvrir le widget de capture, à placer où vous voulez dans l’écran⇥Open the capture widget, to place anywhere on the screen
Ouvrir le widget de capture⇥Open the capture widget
Filmer une zone, une fenêtre ou l’écran⇥Film an area, a window or the screen
Options⇥Options
Minuteur, mire et raccourcis clavier⇥Timer, crosshair and keyboard shortcuts
Bibliothèque⇥Library
Éditeur⇥Editor
Copier l’image, ou la zone tracée (⌘C). Pour la mettre dans une autre capture, ouvrez-la et faites ⌘V.⇥Copy the image, or the selected area (⌘C). To put it in another capture, open that one and press ⌘V.
Exporter en PNG, JPEG ou PDF⇥Export as PNG, JPEG or PDF
Jamais⇥Never
un an⇥one year
{1} jours⇥{1} days
Mire⇥Crosshair
Raccourcis⇥Shortcuts
Général⇥General
Ouvrir OneShoot au démarrage du Mac⇥Open OneShoot when the Mac starts
Durée⇥Duration
Choisissez d’abord la zone. Le décompte s’affiche à côté : vous avez {1} secondes pour ouvrir un menu ou préparer la fenêtre, puis l’image est prise.⇥First choose the area. The countdown appears next to it: you have {1} seconds to open a menu or prepare the window, then the image is taken.
Sans minuteur, l’image est prise dès que vous avez choisi la zone.⇥Without a timer, the image is taken as soon as you have chosen the area.
Copier après chaque capture⇥Copy after each capture
Montrer une vignette au lieu d’ouvrir l’éditeur⇥Show a thumbnail instead of opening the editor
Pour une capture lancée au clavier depuis une autre app⇥For a capture started from the keyboard in another app
Inclure OneShoot dans les captures⇥Include OneShoot in captures
Pour capturer la fenêtre de OneShoot elle-même. Sinon, elle s’efface.⇥To capture the OneShoot window itself. Otherwise, it hides.
Montrer le pointeur de la souris⇥Show the mouse pointer
Il est posé là où il se trouvait. Dans l’éditeur, vous pouvez le déplacer ou l’enlever.⇥It is placed where it was. In the editor, you can move or remove it.
Mettre les vieilles captures à la corbeille⇥Move old captures to the Trash
Âge⇥Age
Après {1}⇥After {1}
Les favoris et les captures rangées dans un dossier restent toujours. La corbeille permet de les reprendre.⇥Favorites and captures kept in a folder always stay. You can get the others back from the Trash.
Reprendre la dernière zone⇥Take the last area again
Page longue, en défilant⇥Long page, by scrolling
Réunit toute une page pendant que vous la faites défiler⇥Joins a whole page while you scroll through it
Mises à jour⇥Updates
{1} : {2}⇥{1}: {2}
Seulement quand je clique⇥Only when I click
Me prévenir⇥Tell me
Installer toutes seules⇥Install by themselves
Version {1}⇥Version {1}
OneShoot ne cherche rien sur Internet tant que vous ne cliquez pas.⇥OneShoot looks for nothing on the Internet until you click.
Une recherche par jour sur GitHub. Le bouton « Mettre à jour » apparaît en haut quand une version est prête.⇥One check a day on GitHub. The “Update” button appears at the top when a version is ready.
Une recherche par jour sur GitHub. La nouvelle version s’installe quand vous quittez OneShoot.⇥One check a day on GitHub. The new version is installed when you quit OneShoot.
Loupe à côté de la mire⇥Magnifier next to the crosshair
Essayer⇥Try it
Pendant la capture, M change de mire et les flèches ajustent.⇥During capture, M changes the crosshair and the arrow keys adjust.
Cliquez sur un raccourci pour le changer.⇥Click a shortcut to change it.
Capturer, depuis n’importe quelle app⇥Capture, from any app
Rétablir les raccourcis d’origine⇥Restore original shortcuts
Recadrer ou agrandir la feuille⇥Crop or enlarge the sheet
Zone de {1} × {2} pixels⇥Area of {1} × {2} pixels
Copier la zone (⌘C)⇥Copy the area (⌘C)
Ne garder que la zone⇥Keep only the area
Cacher la zone, avec vos réglages de floutage⇥Hide the area, with your blur settings
Encadrer⇥Frame
Entourer la zone d’un cadre⇥Draw a frame around the area
Glissez la zone pour la déplacer, ou tirez une poignée.⇥Drag the area to move it, or pull a handle.
Copier pour coller dans une autre capture⇥Copy to paste into another capture
Supprimer (touche Effacer)⇥Delete (Delete key)
Pour le coller sur un autre élément⇥To paste it on another item
Tracez un cadre sur l’image pour copier cette zone. Cliquez sur une annotation pour la modifier ; avec Maj, choisissez-en plusieurs.⇥Draw a frame on the image to copy that area. Click an annotation to edit it; with Shift, choose several.
Lecture de l’image…⇥Reading the image…
Copier le texte⇥Copy the text
Copier le texte lu dans l’image⇥Copy the text read in the image
Cliquez sur une couleur…⇥Click a color…
Relever une couleur dans l’image⇥Pick a color in the image
Agrandir la feuille…⇥Enlarge the sheet…
Ajouter de la place autour de l’image, ou la recadrer⇥Add space around the image, or crop it
Ajuster⇥Fit
Épingler au-dessus des autres fenêtres⇥Pin above the other windows
{1} éléments choisis⇥{1} items selected
Capture posée⇥Placed capture
Donner ici le style copié⇥Apply the copied style here
Aligner à gauche⇥Align left
Centrer en largeur⇥Center horizontally
Aligner à droite⇥Align right
Aligner en haut⇥Align top
Centrer en hauteur⇥Center vertically
Aligner en bas⇥Align bottom
Même espace entre eux⇥Equal space between them
Répartir en largeur⇥Distribute horizontally
Répartir en hauteur⇥Distribute vertically
À partir de trois éléments⇥From three items
Glissez l’un d’eux pour les déplacer ensemble. Avec Commande, ils ne s’aimantent plus aux autres.⇥Drag one of them to move them together. With Command, they no longer snap to the others.
Fond autour de l’image⇥Background around the image
Sans fond⇥No background
Fond {1}⇥{1} background
Marge : {1} pt⇥Margin: {1} pt
Marge du fond⇥Background margin
Tracez de haut en bas la partie à enlever. Le haut et le bas de l’image se rejoignent.⇥Draw from top to bottom over the part to remove. The top and bottom of the image join up.
Bande choisie : {1} px⇥Selected strip: {1} px
Retirer⇥Remove
Le résultat devient une nouvelle capture. Celle-ci reste entière.⇥The result becomes a new capture. This one stays whole.
Tirez les poignées vers l’intérieur pour recadrer, ou vers l’extérieur pour agrandir la feuille autour de l’image. Vous pouvez aussi tracer la zone à garder.⇥Pull the handles inward to crop, or outward to enlarge the sheet around the image. You can also draw the area to keep.
Ajouter de la place⇥Add space
Tout autour⇥All around
À gauche⇥Left
À droite⇥Right
Couleur de la feuille⇥Sheet color
Appliquer⇥Apply
Image entière⇥Whole image
Capture trop longue⇥Capture too long
Retirer une bande…⇥Remove a strip…
Enlève une partie au milieu et rapproche le haut et le bas⇥Removes a part in the middle and brings the top and bottom together
Styles rapides⇥Quick styles
{1} (Maj pendant le tracé : carré ou cercle parfait)⇥{1} (Shift while drawing: perfect square or circle)
Mes styles⇥My styles
Mon style {1}⇥My style {1}
Clic droit pour retirer ce style⇥Right-click to remove this style
Retirer ce style⇥Remove this style
Garder les réglages actuels comme style⇥Keep the current settings as a style
Garder ces réglages comme style⇥Keep these settings as a style
À revoir⇥To review
Confidentiel⇥Confidential
Brouillon⇥Draft
Payé⇥Paid
Urgent⇥Urgent
Rechercher un tampon⇥Search for a stamp
Importer des images ou un dossier⇥Import images or a folder
Catégorie⇥Category
Tous les tampons⇥All stamps
Mes tampons⇥My stamps
Mettre ce tampon à la corbeille⇥Move this stamp to the Trash
Mettre toute la catégorie « {1} » à la corbeille⇥Move the whole “{1}” category to the Trash
Fond du symbole⇥Symbol background
Vos propres tampons⇥Your own stamps
Importer des images…⇥Import images…
Ou déposez ici des images ou un dossier. Ils restent sur ce Mac.⇥Or drop images or a folder here. They stay on this Mac.
Symboles⇥Symbols
Aucun tampon ne porte ce nom.⇥No stamp has this name.
Votre logo⇥Your logo
Logo (clic droit pour le retirer de la liste)⇥Logo (right-click to remove it from the list)
Retirer de la liste⇥Remove from the list
Choisir une image : logo, signature, cachet⇥Choose an image: logo, signature, seal
Mots⇥Words
Autre texte⇥Other text
Moins de symboles⇥Fewer symbols
Plus de symboles⇥More symbols
Cliquez sur l’image pour poser le tampon.⇥Click the image to place the stamp.
Incliné⇥Tilted
Titre sous la capture⇥Title under the capture
Retirer tous les titres⇥Remove all titles
Coins⇥Corners
Droits⇥Square
Arrondis⇥Rounded
Glissez la capture pour la déplacer, ou tirez un coin pour changer sa taille. L’outil Recadrer agrandit la feuille.⇥Drag the capture to move it, or pull a corner to change its size. The Crop tool enlarges the sheet.
Trouve et floute les e-mails, téléphones, IBAN et numéros de carte⇥Finds and blurs emails, phone numbers, IBANs and card numbers
Effacer l’original…⇥Erase the original…
Retire pour de bon ce qui est flouté ou recadré de l’image gardée par OneShoot⇥Removes for good what is blurred or cropped from the image kept by OneShoot
Mode⇥Mode
Ombre⇥Shade
Forme⇥Shape
Ovale⇥Oval
Pinceau⇥Brush
Taille du pinceau : {1} pt⇥Brush size: {1} pt
Taille du pinceau⇥Brush size
Zone à assombrir⇥Area to darken
Zone à cacher⇥Area to hide
Zone concernée⇥Area concerned
Dedans⇥Inside
Autour⇥Outside
Force : {1} %⇥Strength: {1} %
Attire l’œil sur une zone. Ce qui est assombri reste lisible : ce mode ne cache rien.⇥Draws the eye to an area. What is darkened stays readable: this mode hides nothing.
Rien ne reste de la zone dans l’image copiée ou exportée. L’original reste dans la bibliothèque, sauf si vous l’effacez.⇥Nothing is left of the area in the copied or exported image. The original stays in the library, unless you erase it.
Pour un mot de passe ou un numéro, préférez « Cache » : lui ne laisse rien deviner.⇥For a password or a number, prefer “Block”: it leaves nothing to guess.
Numéro : {1}⇥Number: {1}
Double-clic sur la pastille pour taper un numéro. Les suivantes continuent après lui.⇥Double-click the badge to type a number. The next ones continue from it.
Cliquez pour poser le numéro {1}.⇥Click to place number {1}.
Carrée⇥Square
Grossissement : ×{1}⇥Magnification: ×{1}
Grossissement⇥Magnification
Trait⇥Line
Plein⇥Solid
Pointillé⇥Dashed
Cliquez et écrivez, ou tracez d’abord la zone d’écriture.⇥Click and type, or first draw the writing area.
Courbure⇥Curvature
Tirez le point sombre au milieu de la flèche pour la courber.⇥Pull the dark point in the middle of the arrow to curve it.
Tirez un point sombre pour ajouter une courbe. Double-clic sur un point blanc pour le retirer.⇥Pull a dark point to add a curve. Double-click a white point to remove it.
Suivre le texte⇥Follow the text
Le surligneur se cale sur les lignes de texte trouvées. Tenez Commande pour un simple rectangle.⇥The highlighter snaps to the lines of text found. Hold Command for a plain rectangle.
Épaisseur : {1} pt⇥Thickness: {1} pt
Dessinez à main levée. Tenez Maj pour un trait droit.⇥Draw freehand. Hold Shift for a straight line.
Appuyez sur le détail à agrandir, puis glissez jusqu’à l’endroit de la loupe. Un détail flouté le reste dans la loupe.⇥Press on the detail to enlarge, then drag to where the magnifier goes. A blurred detail stays blurred in it.
Glissez la loupe, ou le point au centre du détail. Tirez un coin pour l’agrandir.⇥Drag the magnifier, or the point at the center of the detail. Pull a corner to enlarge it.
Appuyez sur ce que vous voulez montrer, glissez jusqu’à l’endroit de la bulle, puis écrivez.⇥Press on what you want to show, drag to where the callout goes, then type.
Glissez la bulle ou le bout de sa pointe. Tirez un bord ou un coin pour l’agrandir, même pendant l’écriture. Double-clic pour changer le texte.⇥Drag the callout or the end of its tip. Pull an edge or a corner to enlarge it, even while typing. Double-click to change the text.
Tolérance : {1} %⇥Tolerance: {1} %
Tolérance⇥Tolerance
Plus elle est haute, plus les nuances voisines sont prises⇥The higher it is, the more similar shades are included
Dans toute l’image⇥In the whole image
Change cette couleur partout, même dans des endroits séparés⇥Changes this color everywhere, even in separate places
Cliquez sur la surface à colorer. La couleur s’arrête aux bords visibles, y compris ceux de vos formes.⇥Click the surface to color. The color stops at visible edges, including those of your shapes.
Changez la couleur ou la tolérance, ou cliquez ailleurs pour remplir une autre surface.⇥Change the color or the tolerance, or click elsewhere to fill another surface.
Copier le code {1}⇥Copy code {1}
Lire les QR codes et codes-barres de l’image⇥Read the QR codes and barcodes in the image
Ouvrir le site⇥Open the site
Police⇥Font
Police : {1}⇥Font: {1}
Barré⇥Strikethrough
Centrer⇥Center
Plus petit⇥Smaller
Taille du texte⇥Text size
Plus grand⇥Larger
Opacité : {1} %⇥Opacity: {1} %
Modifier l’opacité⇥Change Opacity
Opacité⇥Opacity
Pleine⇥Solid
Contour⇥Outline
Pensée⇥Thought
Captures récentes⇥Recent captures
Vous pourrez les retrouver dans la corbeille du Mac.⇥You will find them in the Mac’s Trash.
 L’une d’elles est un favori.⇥ One of them is a favorite.
 {1} d’entre elles sont des favoris.⇥ {1} of them are favorites.
Toutes⇥All
Renommer le dossier…⇥Rename the folder…
Retirer le dossier, garder les captures⇥Remove the folder, keep the captures
Sans dossier⇥No folder
Cliquez sur les images, ou tracez un cadre autour⇥Click the images, or draw a frame around them
1 image choisie⇥1 image selected
{1} images choisies⇥{1} images selected
Copier les images choisies (⌘C)⇥Copy the selected images (⌘C)
Exporter les images choisies dans un dossier⇥Export the selected images to a folder
Dossier⇥Folder
Ranger dans un dossier, par client ou par projet⇥Put in a folder, by client or project
Guide PDF, une étape par image…⇥PDF guide, one step per image…
Plan de travail, de 2 à {1} images⇥Board, with 2 to {1} images
Avant / après, avec 2 images⇥Before / after, with 2 images
Réunir⇥Combine
Guide PDF, plan de travail ou avant / après⇥PDF guide, board or before / after
Supprimer ({1})⇥Delete ({1})
Mettre à la corbeille du Mac (⌘⌫)⇥Move to the Mac’s Trash (⌘⌫)
Aucune capture pour l’instant⇥No captures yet
Votre première capture apparaîtra ici. Les raccourcis se règlent dans Options.⇥Your first capture will appear here. Shortcuts are set in Options.
Faire une capture⇥Take a capture
Rechercher un titre, une application ou un mot dans l’image⇥Search for a title, an app or a word in the image
Favoris⇥Favorites
Ne rien choisir⇥Select none
Tout choisir⇥Select all
Les images montrées (⌘A)⇥The images shown (⌘A)
Sélectionner⇥Select
Choisir plusieurs images. Vous pouvez aussi tracer un cadre autour, depuis un espace vide.⇥Choose several images. You can also draw a frame around them, from an empty space.
Aucune capture ne correspond à « {1} ».⇥No capture matches “{1}”.
Aucun favori ici.⇥No favorites here.
Aucun favori. Survolez une capture et cliquez sur l’étoile.⇥No favorites. Point at a capture and click the star.
Supprimer {1} images ?⇥Delete {1} images?
Nouveau dossier⇥New folder
Nom du client ou du projet⇥Client or project name
Créer⇥Create
Renommer le dossier⇥Rename the folder
Nom du dossier⇥Folder name
Nouveau dossier…⇥New folder…
Sortir du dossier⇥Take out of the folder
Choisir, pour en prendre plusieurs⇥Select, to choose several
Retirer des favoris⇥Remove from favorites
Ajouter aux favoris⇥Add to favorites
Copier les images⇥Copy images
Exporter les images…⇥Export images…
Supprimer les images⇥Delete images
Renommer la capture⇥Rename the capture
Ouvrir dans l’éditeur⇥Open in the editor
Poser sur l’image ouverte⇥Place on the open image
Cliquer pour annoter, ou glisser vers une autre app⇥Click to annotate, or drag to another app
Annoter la capture {1}⇥Annotate the capture {1}
Annoter⇥Annotate
Épingler⇥Pin
L’image n’a pas pu être encodée en PNG.⇥The image could not be encoded as PNG.
PNG, qualité parfaite⇥PNG, perfect quality
JPEG, plus léger⇥JPEG, lighter
Page {1} sur {2}⇥Page {1} of {2}
Oui⇥Yes
Non⇥No
Question⇥Question
Attention⇥Warning
Étoile⇥Star
J’aime⇥Like
Je n’aime pas⇥Dislike
Content⇥Happy
Neutre⇥Neutral
Mécontent⇥Unhappy
Idée⇥Idea
Vers le haut⇥Up
Vers le bas⇥Down
Vers la gauche⇥Left
Vers la droite⇥Right
Objectif⇥Goal
Lieu⇥Place
En attente⇥Waiting
Date limite⇥Deadline
Étape⇥Milestone
En cours⇥In progress
Anomalie⇥Bug
Rapide⇥Fast
Verrouillé⇥Locked
Déverrouillé⇥Unlocked
Protégé⇥Protected
Interdit⇥Forbidden
À voir⇥To see
Masqué⇥Hidden
Enlever⇥Remove
Information⇥Information
À refaire⇥To redo
Rechercher⇥Search
Lecture⇥Play
Personne⇥Person
Téléphone⇥Phone
Message⇥Message
Accueil⇥Home
Site web⇥Website
Euro⇥Euro
Dollar⇥Dollar
Pourcentage⇥Percent
Achat⇥Purchase
Document⇥Document
Graphique⇥Chart
Trophée⇥Trophy
Médaille⇥Medal
Liste vérifiée⇥Checklist
Stop⇥Stop
Danger⇥Danger
Travaux⇥Construction
Échanger⇥Swap
Synchroniser⇥Synchronize
Chronomètre⇥Stopwatch
Arrêter⇥Stop
Envoyer⇥Send
Rond plein⇥Solid circle
Rond vide⇥Empty circle
Carré⇥Square
Sceau⇥Seal
Panneau stop⇥Stop sign
Panneau triangle⇥Triangle sign
Importés⇥Imported
Sans nom⇥Unnamed
Son détaché⇥Detached sound
Appuyez…⇥Press…
Sous-titre⇥Caption
Sous-titres⇥Captions
transition⇥transition
muet⇥muted
aucun⇥none
Renommer…⇥Rename…
Par-dessus⇥On top
Importer…⇥Import…
Importation…⇥Importing…
Ajouter…⇥Add…
Rect.⇥Rect.
Exporter…⇥Export…
Cœur⇥Heart
E-mail⇥Email
1 image sur {1} n’a pas pu être écrite. Les autres sont prêtes.⇥1 image of {1} could not be written. The others are ready.
{1} images sur {2} n’ont pas pu être écrites. Les autres sont prêtes.⇥{1} images of {2} could not be written. The others are ready.
Diapositive⇥Slide
Diapositives⇥Slides
Une diapositive⇥A slide
Nouvelle diapositive⇥New slide
Modifier la diapositive⇥Edit slide
Enregistrer la diapositive⇥Save slide
Ajouter une diapositive⇥Add slide
Ajouter une présentation⇥Add presentation
Modifier le texte…⇥Edit text…
Chapitre⇥Chapter
Liste⇥List
Deux colonnes⇥Two columns
Citation⇥Quote
Fin de vidéo⇥Ending
Sous le titre⇥Below the title
Au-dessus du titre⇥Above the title
Un point par ligne⇥One point per line
Une ligne vide sépare les deux colonnes⇥An empty line separates the two columns
Auteur⇥Author
Tutoriel⇥Tutorial
Démonstration de produit⇥Product demo
Formation⇥Training
Réponse à une question⇥Answer to a question
Partir d’un modèle⇥Start from a template
Des diapositives déjà en ordre, avec un repère partout où il reste à filmer⇥Slides already in order, with a marker wherever something is left to film
Logo⇥Logo
Choisir…⇥Choose…
Changer…⇥Change…
Ici⇥Here
Un titre au début et une fin⇥A title at the start and an ending
Une présentation en PDF, ici…⇥A PDF presentation, here…
Ici, à la tête de lecture⇥Here, at the playhead
Un fichier vidéo du Mac…⇥A video file from this Mac…
Choisissez une présentation en PDF. PowerPoint et Keynote savent l’enregistrer ainsi.⇥Choose a presentation in PDF. PowerPoint and Keynote can save it that way.
Titre et fin⇥Title and ending
À filmer⇥To film
La diapositive n’a pas pu être écrite. {1}⇥The slide could not be written. {1}
La présentation n’a pas pu être ajoutée. {1}⇥The presentation could not be added. {1}
La vidéo n’a pas pu être préparée. {1}⇥The video could not be prepared. {1}
« {1} » n’est pas un PDF lisible, ou il demande un mot de passe.⇥“{1}” is not a readable PDF, or it needs a password.
Seules les {1} premières pages ont été ajoutées.⇥Only the first {1} pages were added.
Titre de la vidéo⇥Video title
Ce que l’on va apprendre⇥What you will learn
Nom du chapitre⇥Chapter name
Étape 1⇥Step 1
Étape 2⇥Step 2
Au programme⇥What’s inside
Premier point\nDeuxième point\nTroisième point⇥First point\nSecond point\nThird point
Avant et après⇥Before and after
Avant\nCe qui posait problème\n\nAprès\nCe qui a changé⇥Before\nWhat was wrong\n\nAfter\nWhat has changed
Une phrase à retenir⇥A sentence to remember
Son auteur⇥Its author
Merci !⇥Thank you!
Une question ? Écrivez-nous⇥Any questions? Write to us
Comment faire…⇥How to…
Le résultat en une phrase⇥The result in one sentence
Première étape⇥First step
Deuxième étape⇥Second step
Filmer l’étape 1⇥Film step 1
Filmer l’étape 2⇥Film step 2
C’est terminé⇥All done
Nom du produit⇥Product name
Ce qu’il change pour vous⇥What it changes for you
Filmer la démonstration⇥Film the demo
Titre de la formation⇥Course title
Module 1⇥Module 1
Objectifs⇥Goals
Partie 1⇥Part 1
Filmer la partie 1⇥Film part 1
À retenir⇥Key takeaways
Fin du module⇥End of the module
Rendez-vous au prochain⇥See you in the next one
Votre question⇥Your question
La réponse en images⇥The answer in pictures
Filmer la réponse⇥Film the answer
Un assistant⇥An assistant
Le serveur MCP n’a pas pu démarrer.⇥The MCP server could not start.
Refuser⇥Refuse
Autoriser la capture⇥Allow the capture
{1} demande une capture d’écran⇥{1} asks for a screenshot
L’image ira dans votre bibliothèque, et l’assistant pourra la regarder.⇥The image will go to your library, and the assistant will be able to look at it.
Vous choisirez ensuite la zone ou la fenêtre.⇥You will then choose the area or the window.
Tout l’écran sera pris, avec ce qui s’y voit.⇥The whole screen will be captured, with everything on it.
Fenêtre qui sera prise : {1}.⇥Window to be captured: {1}.
Capture : {1}⇥Capture: {1}
Vidéo : {1}⇥Video: {1}
et {1} de plus⇥and {1} more
{1} veut mettre 1 élément à la corbeille⇥{1} wants to move 1 item to the Trash
{1} veut mettre {2} éléments à la corbeille⇥{1} wants to move {2} items to the Trash
Vous pourrez les reprendre dans la corbeille du Mac tant qu’elle n’est pas vidée.⇥You can take them back from the Mac’s Trash until it is emptied.
Poser des étiquettes⇥Add Labels
Ajouter des sous-titres⇥Add Captions
Laisser un assistant se servir de OneShoot⇥Let an assistant use OneShoot
Les images et les textes qu’il consulte partent chez le fournisseur de l’assistant. Un mot de passe visible sur une capture partirait aussi : floutez-le avant.⇥The images and texts it looks at are sent to the assistant’s provider. A password visible in a capture would go too: blur it first.
Il peut chercher et regarder vos captures et vos vidéos, les annoter, écrire des guides et préparer des montages. Il peut aussi faire une capture d’écran et mettre des éléments à la corbeille du Mac.⇥It can search and look at your captures and videos, annotate them, write guides and prepare edits. It can also take a screenshot and move items to the Mac’s Trash.
Demander avant chaque capture⇥Ask before each capture
Éteint, la capture se fait dès que l’assistant la demande.⇥When off, the capture is taken as soon as the assistant asks for it.
M’alerter avant de mettre à la corbeille⇥Alert me before moving to the Trash
Éteint, les éléments partent sans question. Ils restent dans la corbeille du Mac tant qu’elle n’est pas vidée.⇥When off, items go without a question. They stay in the Mac’s Trash until it is emptied.
Seules les apps de ce Mac peuvent s’y relier. Rien n’est ouvert sur le réseau.⇥Only apps on this Mac can connect to it. Nothing is open on the network.
Relier un assistant⇥Connect an assistant
Copier la commande pour Claude Code⇥Copy the Claude Code command
Copier le réglage pour une autre app⇥Copy the settings for another app
À coller dans le Terminal⇥Paste it in Terminal
À coller dans le fichier de réglages MCP de l’app, Claude Desktop ou Cursor par exemple⇥Paste it in the app’s MCP settings file, Claude Desktop or Cursor for example
Copié⇥Copied
Dernières demandes⇥Latest requests
Non abouti : {1}⇥Not completed: {1}
A parcouru les captures⇥Browsed the captures
A regardé une capture⇥Looked at a capture
A parcouru les vidéos⇥Browsed the videos
A regardé une vidéo⇥Looked at a video
A fait une capture⇥Took a capture
A annoté une capture⇥Annotated a capture
A rangé une capture⇥Organized a capture
A écrit un guide⇥Wrote a guide
A préparé une vidéo⇥Prepared a video
A ajouté des diapositives⇥Added slides
A posé des étiquettes⇥Added labels
A ajouté des sous-titres⇥Added captions
A réglé les effets⇥Set the effects
A renommé une vidéo⇥Renamed a video
A exporté une vidéo⇥Exported a video
A ouvert un élément⇥Opened an item
A mis à la corbeille⇥Moved to the Trash
"""#
}
