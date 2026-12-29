# Notes de travail — liseuse

Ce qui a été mesuré ou appris sur KOReader et SimpleUI, repris de l'état du projet Elzevir au moment où le plugin a eu
son propre dépôt. L'usage est décrit dans [`README.fr.md`](README.fr.md), les versions dans
[`VERSIONS.md`](../VERSIONS.md).

## 1. Rafraîchissement de la bibliothèque SimpleUI — fait dans le plugin

SimpleUI ne montre pas d'elle-même les fichiers arrivés par OPDS. Le fork `cdb3a87` ne couvrait ni la synchro native ni
l'accueil ouvert ; il est abandonné. `elzevirlibrary.lua` couvre « Synchroniser », la synchro native (normale ou forcée), la
liste de téléchargements, le téléchargement à l'unité et l'accueil (vérifié le 2026-12-24 sur émulateur, captures sans
repeinture forcée).

Limite connue : « Écraser » et « Télécharger des copies » (doublons de la synchro native) passent par une fonction
inaccessible du plugin OPDS et ne sont pas suivis d'un rafraîchissement ; le geste le fait.

## 2. Configuration manuelle de KOReader

L'association par un code, ou « Adresse et mot de passe », fait les trois premières lignes. Adresse d'exemple : `https://elzevir.example`.

- **Catalogue OPDS** : `https://elzevir.example/opds/recent`, **et non la racine `/opds/`**. La synchro de KOReader
  (`getSyncDownloadList`) exige un flux **d'acquisition** ; sur un flux de navigation, elle retourne une liste vide
  **silencieusement**.
- **Synchronisation de la progression** : serveur `https://elzevir.example`, puis **Connexion** (pas « Inscription ») avec
  la clé générée dans les Réglages d'Elzevir ; méthode « Binary » ; synchronisation automatique.
- **Dossier de synchro** : `/mnt/ext1/Books` sur la Vivlio.
- La synchro normale suffit ; « Force sync » n'est plus nécessaire pour les livres cochés après coup.
- **Barre d'état** : cf. [`README.fr.md`](README.fr.md) § 1.

## 3. Pièges de KOReader

| Piège | Réalité |
|---|---|
| **`UIManager:show()`** | un widget plein écran posé sur la pile **capture toutes les entrées** → KOReader inutilisable. Ne jamais faire ça pour un overlay. |
| Bon mécanisme | peindre avec le lecteur (« view module » de `ReaderView`, comme `ReaderFooter`), puis `UIManager:setDirty(ui, "ui")`. |
| **`InfoMessage` avec SimpleUI** | SimpleUI (`sui_native_widgets.lua`) le remplace et copie `dismiss_callback` à l'affichage. `Trapper` le pose après : un appui ferme « Téléchargement en cours… » **sans arrêter** le téléchargement. Le donner dès `InfoMessage:new`. |
| Arbre de widgets | `WidgetContainer:paintTo` ne peint **que `self[1]`** : un enfant ajouté à `ReaderUI` n'est jamais dessiné. |
| Chemins de modules | `ReaderView` = `apps/reader/modules/readerview` ; `require("ui/screen")` **n'existe pas** → `Device.screen`. |
| Patchs utilisateur | préfixes `0`/`1` = très tôt, `2` = après UIManager, **`8`/`9` = avant fermeture** (un patch de test en `9-` ne s'exécute pas au démarrage). |

Les autres points internes au plugin sont dans [`README.fr.md`](README.fr.md), « Détails techniques ».

## 4. À valider sur la Vivlio

- **Reçu du site** (1.6.1), serveur 1.6.1, un EPUB présent sur la liseuse :
  1. « Bibliothèque Elzevir » : temps d'affichage des couvertures en Wi-Fi, pages suivantes, « Recevoir maintenant ».
  2. Surligner sur le site, synchroniser, ouvrir le livre : passage exact. Le modifier, puis le supprimer sur le site.
  3. Lire sur le site, ouvrir le livre : même passage, puis l'inverse. Durée de la recherche dans un gros livre.
  4. Étagères dans les collections ; livre marqué lu sur le site.
- **Synchronisation automatique**, jamais essayée sur l'appareil. Dans l'ordre, un livre marqué à chaque fois et le résultat lu
  dans « Synchronisation » → « Historique » et `crash.log` (lignes `elzevir:`) :
  1. « À l'allumage », Wi-Fi éteint, réseau connu à portée, sans livre ouvert : le livre arrive, aucune fenêtre du système, le
     Wi-Fi est éteint ensuite. C'est la preuve de `netagent connect_silent` et des appels système depuis un sous-processus.
  2. Même essai, réseau hors de portée : rien ne s'affiche, l'écran répond, Wi-Fi éteint après 30 s, et une connexion à la main
     marche encore ensuite.
  3. Wi-Fi déjà allumé : il le reste. Puis « Synchroniser maintenant » pendant une synchronisation automatique.
  4. Mode avion : le module ne doit pas en sortir la liseuse (effet de `net on` inconnu).
  5. Lire et tourner des pages pendant la connexion et l'extinction du Wi-Fi.
  6. Veille courte puis longue, couvercle, bouton, pendant un téléchargement ; mise en veille non retardée.
  7. « À l'extinction », Wi-Fi allumé : l'inventaire a-t-il le temps de partir ?
  8. Batterie : une nuit avec « Toutes les 1 h » (rien ne doit se passer en veille).
- **Accusés de réception** (1.2.0) : « Synchroniser maintenant », Wi-Fi coupé pendant un téléchargement, puis rétabli. Le livre
  reste marqué, arrive à la synchro suivante, puis est démarqué.
- **Livre corrigé puis renvoyé** (1.2.1) : un EPUB et un CBZ commencés, titre corrigé dans Elzevir, recochés. Un seul fichier, même
  page, nouveau titre dans la bibliothèque.
- **Reprise d'un CBZ** (1.2.1), fichier d'environ 300 Mo : Wi-Fi coupé au milieu, puis « Annuler », puis mise en veille pendant une
  synchronisation automatique. Chaque synchro reprend où la précédente s'est arrêtée ; mesurer la vérification finale.
- **Surlignages et temps de lecture** (1.2.1) : un passage surligné, une note, puis « Synchroniser maintenant » livre ouvert et livre
  fermé. Durée du premier envoi avec tout l'historique ; pages tournées normalement pendant l'envoi ; temps du jour identique à
  celui des statistiques de KOReader.
- **Corrections et identifiant** (1.6.0) : un titre et une série modifiés dans « Informations sur le livre », puis une synchro : proposés
  sur le site. Après « Marquer la bibliothèque », une synchro ne télécharge rien, et livres, page et surlignages ne changent pas.
- **Notes et avis** (1.6.0) : une note et un avis donnés dans « État du livre », puis une synchro : présents sur le site.
- **Geste des barres** (1.6.0) : un coin choisi dans « Lecture », barres affichées puis masquées ; un coin déjà pris, refusé puis
  accepté ; les gestes à deux doigts, impossibles à essayer sur l'émulateur.
- **Envoi des livres** (1.6.0) : durée de « Lecture des titres… » avec toute la bibliothèque absente d'Elzevir (20 s au plus).
- **Wi-Fi qui ne se connecte pas** (1.5.0). Dans l'ordre, avec WifiIndicator puis sans, le Wi-Fi de la liseuse éteint au départ :
  1. **Box éteinte**, « Synchroniser maintenant » puis « Rechercher une mise à jour » : la liste des réseaux du système ne s'ouvre pas,
     l'écran répond pendant l'attente, un seul message après 30 s environ, Wi-Fi éteint ensuite.
  2. Sur ce message, « Choisir un réseau » : la liste du système s'ouvre ; la fermer sans rien choisir ne bloque rien.
  3. Box rallumée, même action : elle aboutit, sans fenêtre du système, et le Wi-Fi reste allumé.
  4. Couvercle fermé pendant l'attente : rien de bloqué au réveil, et le message attend.
- **Polices** (1.4.2), livre EPUB ouvert, avec une police de 100 Ko et une de près de 10 Mo :
  1. Les déposer dans Elzevir, « Synchroniser maintenant » : durée de l'essai de chaque police, pages tournées normalement pendant ce
     temps, message « Polices ajoutées : 2 ». Fichiers dans `applications/koreader/fonts/elzevir/`.
  2. Sans redémarrer, rouvrir le livre et choisir la police dans le menu : elle s'applique, accents et italique compris.
  3. Redémarrer : KOReader s'ouvre aussi vite, le livre garde sa police.
  4. La supprimer d'Elzevir, synchroniser, accepter le redémarrage : le livre s'ouvre avec la police par défaut.
  5. Même ajout par une synchronisation automatique : aucune fenêtre, police utilisable au livre suivant.
- **Barres de lecture** (1.4.2), livre EPUB ouvert :
  1. Après la mise à jour, l'ancienne barre du haut est toujours là : titre au centre, heure à droite, une seule barre.
  2. Activer celle du bas, changer la marge pixel par pixel : le bord de l'écran ne cache rien, aucun texte recouvert, pas de tiers
     d'écran vide.
  3. Appuis en haut et en bas, appui long en bas : faciles à atteindre du pouce malgré la hauteur d'environ 5 mm ? Sinon, augmenter
     la marge ou la taille.
  4. Tous les éléments : batterie réelle, icône Wi-Fi qui apparaît et disparaît, temps restant.
  5. Laisser la page ouverte quelques minutes : l'heure change sans clignotement de la page. Veille et réveil : heure juste.
  6. Rotation, puis « Revenir aux barres de KOReader » : tout est comme avant.
  7. Une bande dessinée avec « Aussi sur les PDF et les bandes dessinées ».
- **Fenêtre de réglages** (1.5.0) :
  1. Outils → Elzevir, puis chaque page de l'accueil : lisible, aucun texte coupé, retour et croix faciles à atteindre. Temps
     d'ouverture d'une page ; traces de l'écran précédent (rémanence) après quelques pages.
  2. Livre ouvert : interrupteurs, positions, « + » et « − » appuyés vite, préréglages. L'aperçu et le livre suivent sans clignoter trop.
  3. Clavier : nom de la liseuse, adresse, mot de passe.
  4. Paysage, puis fenêtre ouverte pendant une veille.
  5. Gestes déjà associés avant la mise à jour : barres, rafraîchissement ; onglet « Synchroniser » de SimpleUI.
- **Association par un code** (1.5.0), en HTTPS, serveur 1.5.0 : code affiché, saisi sur le site, confirmé ; la liseuse se configure seule.
  Puis « Synchroniser maintenant », et la progression d'un livre. Une autre liseuse déjà configurée fonctionne toujours. Couper le Wi-Fi
  pendant l'attente ; laisser expirer un code ; retirer l'accès sur le site, puis associer de nouveau.
- **Synchronisation manuelle** (1.5.0) : avancement et « Interrompre » pendant un gros CBZ, « Masquer » une fois les livres arrivés, résumé,
  historique, écran qui ne se met pas en veille.
- **Mise à jour signalée** (1.5.0, pastille 1.5.2) : Wi-Fi éteint, ouvrir les réglages ne l'allume pas ; connecté, une seule demande par jour.
  Pastilles lisibles sur l'encre électronique (menu, onglet, accueil de SimpleUI), et disparues après la mise à jour. Mise à jour
  réelle avec sauvegarde préalable.
- **Test de connexion et journal** (1.5.0) : place libre exacte sur la Vivlio, emplacement de `crash.log`, aucun mot de passe visible.
- **Sauvegardes nommées et épinglées** (1.5.0) sur le site : visibles dans « Restaurer les réglages ».
- **CBZ** (1.2.0), avec un fichier d'environ 300 Mo :
  1. « Synchroniser maintenant » : durée, écran qui se met en veille ou non pendant l'attente, Wi-Fi qui tient.
  2. Synchronisation automatique du même fichier, en lisant un autre livre : les pages se tournent normalement.
  3. Ouverture et temps de tourne ; couverture dans la bibliothèque ; mémoire (`crash.log`).
  4. Progression : quitter à une page, la retrouver dans Elzevir, puis l'inverse depuis une autre liseuse.
  5. « Envoyer des livres au serveur », en HTTPS à travers le proxy : au-delà de 60 secondes.
  6. Fiches : titre, auteur, série et tome d'un CBZ dans la bibliothèque et l'accueil de SimpleUI, sans redémarrer ; CBZ déjà
     présents, quelques secondes après la mise à jour ; un titre modifié à la main reste après un nouvel envoi.
- Le reste est listé dans [`README.fr.md`](README.fr.md), « Limites connues », et dans le journal de
  [`VERSIONS.md`](../VERSIONS.md) § 5.
