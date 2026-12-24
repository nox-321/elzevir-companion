# Spec — Bandes dessinées au format CBZ

Après la 1.1.0 du module. Fichiers attendus : moins de 300 Mo.

## Lot 1 — Serveur

- CBZ accepté à l'envoi : 300 Mo au plus (l'EPUB reste à 100 Mo). Vérifié par son contenu, pas par son nom : archive ZIP d'images (JPEG, PNG, WebP, GIF). CBR refusé avec un message.
- Archive hostile refusée : chemins hors dossier, chiffrement, nombre de fichiers ou taille décompressée démesurés.
- Jamais chargé entier en mémoire.
- Couverture : première image en tri naturel (`2` avant `10`).
- Métadonnées : `ComicInfo.xml` s'il existe (titre, série, tome, auteurs, résumé, langue, sens de lecture) ; sinon titre et tome tirés du nom de fichier.
- **Les modifications restent dans la base : le fichier n'est jamais réécrit.** Réécrire 300 Mo à chaque correction coûterait cher et changerait l'empreinte qui sert à la synchronisation.
- Recherche de métadonnées en ligne désactivée pour les CBZ.
- OPDS : type `application/vnd.comicbook+zip`.
- L'envoi d'un fichier de 300 Mo doit tenir avec une connexion lente : le délai de requête de 5 minutes du serveur est à relever pour les envois.

## Lot 2 — Module

- Inventaire et « Envoyer les livres absents » prennent aussi les `.cbz`, avec la limite de 300 Mo.
- Envoi et empreinte sans charger le fichier en mémoire.
- Progression (kosync) : à vérifier sur la Vivlio, les pages d'un CBZ étant des numéros.

## Lot 3 — Lecteur web

- **Le serveur sert les pages une par une** : le navigateur ne télécharge pas l'archive entière.
- Page simple, ajustement à la largeur ou à la hauteur, sens droite à gauche, préchargement de la page suivante.
- Progression partagée avec la liseuse.

## Lot 4 — Écrire les corrections dans le CBZ

Remplace « le fichier n'est jamais réécrit » du lot 1.

- Une correction de la fiche (titre, série, tome, auteurs, résumé, langue, date, ISBN, éditeur) met à jour `ComicInfo.xml` dans l'archive, comme pour un EPUB.
- **Sans recopier le fichier** : la nouvelle entrée est ajoutée à la fin et l'index ZIP réécrit. Les images ne sont ni recompressées ni déplacées. Les corrections suivantes ne font pas grossir le fichier indéfiniment.
- **Coupure** : la fin d'origine est conservée avant écriture et restaurée au démarrage si l'écriture n'est pas terminée. Le livre n'est jamais laissé illisible.
- Les champs inconnus du `ComicInfo.xml` existant sont conservés ; un `ComicInfo.xml` illisible n'est pas écrasé sans pouvoir le restaurer.
- Empreintes mises à jour, les anciennes restent reconnues (inventaire, accusé, progression).
- Retour à la version précédente, comme pour les EPUB, sans copie complète du fichier.
- Archive non modifiable sans risque (ZIP64 non pris en charge, commentaire, données après l'index…) : la correction reste dans la base et l'interface le dit.
- La liseuse ne reçoit la nouvelle version qu'après avoir recoché le livre.

## Lot 5 — Afficher la fiche des CBZ sur la liseuse (module)

KOReader ne lit pas `ComicInfo.xml`. Le module remplit à sa place la fiche personnalisée du livre (`custom_metadata.lua`), sans modifier le fichier.

- Après le téléchargement d'un CBZ, et une fois pour les CBZ déjà présents dans le dossier de synchronisation : titre, auteurs, série, tome, langue et résumé lus dans son `ComicInfo.xml`. Lecture de cette seule entrée, jamais de l'archive entière.
- Source : le fichier lui-même. Aucun changement serveur ; les corrections arrivent donc avec le fichier retéléchargé (lot 4).
- Un champ **modifié à la main** sur la liseuse n'est jamais écrasé : le module retient ce qu'il a écrit.
- `ComicInfo.xml` absent ou illisible : rien ne change. Jamais bloquant, jamais de fenêtre.
- La bibliothèque et l'accueil (KOReader et SimpleUI) affichent la fiche sans redémarrage.

À prouver avant de livrer : affichage du titre, de l'auteur et de la série dans SimpleUI (vérifié seulement par lecture de son code), puis sur la Vivlio.

## Hors périmètre

CBR, PDF, conversion, retouche des images, double page.

## Critères

- Un CBZ de 300 Mo est envoyé, affiché avec sa couverture, téléchargé par la liseuse et lu dans le navigateur d'un téléphone.
- La mémoire du serveur ne grossit pas avec la taille du fichier.
- Les EPUB se comportent comme avant.
