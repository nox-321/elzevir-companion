# Spec — Importer les livres de la liseuse

Suite de `SPEC-INVENTAIRE.md` : envoyer au serveur les EPUB présents sur la liseuse et absents de sa bibliothèque.

## 1. Principes

- **Jamais automatique** : l'utilisateur choisit les livres. Le dossier peut contenir des documents personnels.
- Ce qui a été supprimé sur le serveur ne revient pas par la liseuse.
- EPUB seulement, 100 Mo au plus (limite du web).

## 2. Contrat (mêmes contrôles que `/device/inventory`)

**`PUT /device/inventory`** : la réponse ajoute `unknown_books`, la liste des empreintes reçues qui ne correspondent à aucun livre visible du compte, **hors livres que ce compte a supprimés** (corbeille ou purge). `unknown` reste le total des non reconnus.

**`POST /device/books`** : `multipart/form-data`, champ `file`.

| Réponse | Sens |
|---|---|
| `201 { "status": "added" }` | ajouté à la bibliothèque du compte |
| `200 { "status": "present" }` | déjà dans la bibliothèque |
| `409 { "status": "removed", "error" }` | supprimé par ce compte : non réimporté |
| `413`, `422`, `429` + `error` | trop gros, EPUB illisible, trop d'envois |

Même import que le web (réécriture, doublons entre comptes sans rien révéler). Le livre n'est pas marqué pour la liseuse.

## 3. Serveur

- L'empreinte partielle du fichier **reçu** est conservée (web et liseuse) : la copie restée sur la liseuse est reconnue par l'inventaire, et sa progression de lecture est rattachée au livre, pour les seuls comptes qui l'ont envoyé ou le détiennent.
- Les empreintes d'un livre supprimé par un compte sont mémorisées pour ce compte, purge comprise. Un nouvel ajout par le web lève cette mémoire.
- Livres importés avant cette version : pas d'empreinte d'origine ; une copie arrivée hors Elzevir reste « inconnue » jusqu'à son envoi.

## 4. Module

- Entrée de menu « Envoyer les livres absents du serveur » (menus complet et simple).
- Parcours : inventaire, puis liste des fichiers inconnus à cocher (tous décochés), « Envoyer (n) », « Toujours ignorer » (liste gardée sur la liseuse, réinitialisable).
- Envoi un fichier à la fois, sans figer l'écran, interruptible ; bilan à la fin ; puis nouvel inventaire.
- Un échec n'arrête pas les suivants, sauf authentification, réseau ou limite d'envois.
- Aucun fichier de la liseuse n'est modifié ni supprimé.

## 5. Critères

- Un EPUB copié par USB puis envoyé est « Sur la liseuse » au rapport suivant, et n'est plus proposé.
- Un livre supprimé sur le serveur n'est pas proposé.
- Deux comptes envoyant le même fichier : un seul stocké.
