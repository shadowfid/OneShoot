# OneShoot sur le Mac App Store : feuille de route

**Décision du 27 décembre 2026 :** OneShoot reste d'abord sur GitHub. Ce document prépare la suite. Rien n'est commencé, et aucune date n'est fixée.

## Le but

Proposer OneShoot dans le Mac App Store, à côté de la version de GitHub. Le code reste commun. Deux versions sortent de la même base.

## Ce qui change pour l'utilisateur

| | GitHub | Mac App Store |
|---|---|---|
| Installation | télécharger, glisser dans Applications | un clic |
| Mises à jour | bouton dans OneShoot | par l'App Store |
| Contrôle d'Apple | automatique, à chaque version | examen de l'app, avec un refus possible |
| Accès au Mac | normal | limité par le « bac à sable », un espace protégé |

## Les étapes

### 1. Essai dans le bac à sable

La plus grosse inconnue. À faire en premier, car le résultat décide de la suite.

- Fabriquer une version d'essai protégée, avec sa propre bibliothèque.
- Tester chaque fonction : zone, fenêtre, écran, page longue, vidéo, son du Mac, micro, sous-titres.
- Tester les raccourcis globaux et le widget.
- Tester l'ouverture au démarrage du Mac.
- Tester l'import et l'export vers un dossier choisi.
- Noter ce qui casse, et ce que cela coûte à réparer.

**Fini quand :** chaque fonction est notée « marche », « à adapter » ou « impossible ».

### 2. Une version sans mise à jour intégrée

L'App Store s'occupe des mises à jour. Le code qui remplace l'app doit être absent, pas seulement caché.

- Retirer le bouton « Mises à jour », ses options et son entrée de menu.
- Retirer la recherche de version sur GitHub.
- Ajouter le bac à sable, et seulement les autorisations utiles.

**Fini quand :** une commande fabrique la version App Store, sans changer celle de GitHub.

### 3. Les captures existantes

La version App Store range sa bibliothèque ailleurs. Une personne qui change de version ne doit rien perdre.

- Proposer d'importer l'ancienne bibliothèque, choisie par l'utilisateur.
- Copier, ne jamais déplacer : l'ancienne reste intacte.
- Prévoir le cas où les deux versions sont installées sur le même Mac.

**Fini quand :** une bibliothèque complète est reprise, avec ses annotations, ses dossiers et ses vidéos.

### 4. Le compte et l'identité

- Choisir le nom du vendeur : personnel ou Olorun Technologies. Un nom de société demande un compte développeur d'entreprise.
- Choisir l'identifiant définitif de l'app. Il ne change plus après la première publication.
- Vérifier que le nom « OneShoot » est libre dans l'App Store.
- Créer les certificats pour l'App Store.

**Fini quand :** la fiche vide existe chez Apple, au bon nom.

### 5. La fiche

- Description, mots-clés et images d'écran, en français et en anglais.
- Page de confidentialité et adresse d'assistance.
- Déclaration des données : OneShoot n'en collecte aucune.
- Prix : gratuit ou payant.
- Note pour Apple : pourquoi l'app enregistre l'écran, et comment l'essayer.

**Fini quand :** la fiche est complète et relue.

### 6. Essais, puis envoi

- Faire essayer la version avec TestFlight, l'outil de test d'Apple.
- Envoyer à Apple, répondre aux remarques, corriger.
- Publier seulement après un accord explicite.

**Fini quand :** l'app s'installe depuis l'App Store sur un Mac neuf.

## Les risques

- **Refus d'Apple.** L'enregistrement de l'écran est sensible : son usage doit être clair dans l'app et dans la note.
- **Fonction perdue.** Si le bac à sable bloque une fonction, elle restera réservée à la version de GitHub.
- **Deux versions à entretenir.** Chaque nouveauté se teste deux fois.
- **Sortie plus lente.** L'examen d'Apple s'ajoute à chaque version.

## Les décisions à prendre

1. Le nom du vendeur : à régler avant l'étape 4, car il est difficile à changer ensuite.
2. L'identifiant définitif de l'app.
3. Gratuit ou payant.
4. Le sort de la version de GitHub : la garder à côté, ou l'arrêter un jour.

## Quand commencer

Quand la version signée par Apple aura servi sur plusieurs Mac sans souci, et qu'une mise à jour par le bouton aura réussi.
