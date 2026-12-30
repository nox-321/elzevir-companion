<p align="center"><img src="icon.svg" alt="Elzevir" width="128" height="128"></p>

# Guide de la liseuse (Vivlio + KOReader)

Ce qui se règle **sur la liseuse**, pas dans l'application [Elzevir](https://github.com/nox-321/elzevir-server). Présentation du projet, en anglais :
[`README.md`](../README.md).

## Ce que ça donne

![Aperçu en lecture](../captures/apercu-lecture.png)

- **Haut** : chapitre à gauche, titre du livre centré ; heure, Wi-Fi et batterie à droite
- **Bas** : page, pages restantes dans le chapitre, avancement, temps restant, et une ligne de progression

Ce sont les [barres de lecture](#barres-de-lecture) du plugin, avec le préréglage « Complet ».

## 1. Sans les barres du plugin : réglages de KOReader

Inutile si les barres du plugin sont activées : elles masquent celles de KOReader.

### Bas de l'écran — pages seules, centrées, sans trait

`Menu supérieur` → ⚙ Paramètres → **Barre d'état**

| Réglage | Valeur |
|---|---|
| Configurer les éléments | **Numéro de page** coché, **tout le reste décoché** (dont « Barre de progression » : c'est elle qui dessine le trait) |
| Afficher tous les éléments sélectionnés en même temps | **activé** |
| Alignement | **centre** (inactif tant que la barre de progression est cochée) |
| Afficher le séparateur de la barre d'état | **désactivé** |
| Séparateur d'éléments | **aucun** |

Testé sur KOReader 2026.07.1.

### Barre d'état alternative (en haut)

`Menu supérieur` → ⚙ Paramètres → **Barre d'état** → **Barre d'état alternative**

Elle sait afficher le titre et l'heure, mais :
- le titre y est **à gauche** (placement figé par crengine, aucun réglage d'alignement) ;
- elle dessine un **trait** sous l'en-tête, et aucune propriété crengine ne permet de le retirer
  (vérifié dans les chaînes de `libkoreader-cre.so` : `window.status.title/author/clock/battery/line/pos.*`,
  rien pour la règle).

La barre du haut du plugin Elzevir n'a pas ces limites (§ 2).

## 2. Le plugin « Elzevir »

- **Réglages Elzevir** : une fenêtre plein écran où tout se règle, avec ou sans SimpleUI. Un geste ou [un bouton sur l'accueil de SimpleUI](#ouvrir-les-réglages) l'ouvrent aussi.
- **Association par un code** : catalogue OPDS et progression configurés sans saisir de mot de passe.
- **Bibliothèque Elzevir** : tous les livres du compte, avec couvertures et recherche ; en recevoir un sans passer par le site.
- **Synchroniser** : télécharge les livres marqués « Envoyer à la liseuse », depuis le menu ou un onglet de SimpleUI, puis affiche un résumé.
- **Inventaire** : signale à Elzevir les livres réellement présents sur la liseuse.
- **Surlignages et temps de lecture** : les passages surlignés, les notes et le temps lu, à retrouver dans Elzevir.
- **Corrections faites sur la liseuse** : un titre, un auteur ou une série modifiés dans KOReader sont proposés sur le site d'Elzevir.
- **Notes et avis** : ceux donnés à un livre dans KOReader se retrouvent dans Elzevir, pour toi seul.
- **Reçu du site** : surlignages, étagères, livres lus et notes ; la lecture reprend au même passage que sur le site.
- **Envoyer des livres au serveur** : ajoute à Elzevir les EPUB et les CBZ choisis dans une liste.
- **Nom de la liseuse** : distingue plusieurs liseuses dans Elzevir, même du même modèle.
- **Polices** : installe celles déposées dans Elzevir.
- **Barres de lecture** : une en haut, une en bas, avec les éléments de votre choix, ou un préréglage.
- **Mode simple** : des menus courts, les mêmes dans la bibliothèque et en lecture.
- **Sauvegarde des réglages** de KOReader et de SimpleUI sur Elzevir, et restauration.
- **Mise à jour du module** depuis GitHub : signalée par une pastille « ! », installée à la demande, avec retour à la version précédente.
- **Wi-Fi silencieux** (Vivlio et PocketBook) : les réseaux enregistrés sont essayés sans ouvrir la liste du système.
- **Dépannage** : test de connexion, historique des synchronisations, journal.

### Installation

1. Brancher la liseuse en USB.
2. Copier le **dossier** `elzevir.koplugin` (avec ses sous-dossiers) de la
   [dernière release](https://github.com/nox-321/elzevir-companion/releases/latest), ou `koreader/plugins/elzevir.koplugin` de ce dépôt, dans le dossier `plugins/` de KOReader :

   | Appareil | Chemin |
   |---|---|
   | Vivlio / PocketBook | `applications/koreader/plugins/` |
   | Kobo | `.adds/koreader/plugins/` |

3. Redémarrer KOReader.

Dans le menu supérieur → Outils → **Elzevir** (deuxième page du menu), depuis l'explorateur ou en lecture, trois entrées :
**Synchroniser maintenant**, **Envoyer des livres au serveur** et **Réglages Elzevir…**. En mode simple, elles ont leur onglet.
Une [nouvelle version](#mettre-à-jour-le-module) s'y ajoute en tête.

![Accueil des réglages Elzevir](../captures/reglages.png)

L'accueil des réglages montre le serveur, le compte, la dernière synchronisation et la version. Une synchronisation qui a échoué,
ou une nouvelle version (en haut), y apparaît en noir : un appui mène à la bonne page. La croix ferme la fenêtre, la flèche revient en arrière.

Le plugin suit la langue de KOReader : français ou anglais, et anglais pour les autres langues. En ajouter une :
[`TRANSLATING.md`](TRANSLATING.md).

### Ouvrir les réglages

![Accueil de SimpleUI avec le bouton Elzevir](../captures/accueil.png)

En plus du menu de KOReader :

- **Sur l'accueil de SimpleUI** : Réglages Elzevir → **Liseuse et compte** → **Ajouter à l'accueil**. Le bouton « Elzevir » rejoint la première
  rangée d'actions rapides visible qui a de la place ; sinon, une rangée est ajoutée au bas de la première page où elle tient, ou sur
  une page de plus si l'accueil est plein (ou en paysage). Le message dit laquelle. Rien d'autre ne change sur l'accueil, et
  recommencer n'ajoute rien. Pour le déplacer ou le retirer : réglages de SimpleUI.
- **Par un geste** : réglages des gestes de KOReader → Général → « Réglages Elzevir ». Vaut dans la bibliothèque et en lecture.
- **Ailleurs dans SimpleUI** (barre de navigation, actions rapides) : l'action « Elzevir » se choisit dans ses réglages.

Le bouton fait partie de la [sauvegarde des réglages](#sauvegarder-et-restaurer-les-réglages), comme le reste de l'accueil.
Restaurer une sauvegarde faite avant son ajout le retire : l'ajouter de nouveau. Si le plugin est supprimé, SimpleUI le masque.

### Venir des anciens patchs

`2-elzevir-sync.lua` et `2-elzevir-topbar.lua` sont maintenant dans le plugin. **Les laisser en place** en copiant le
plugin : au démarrage, il propose de les retirer.

- **Retirer** les renomme en `.disabled` (rien n'est supprimé), puis propose de redémarrer.
- **Garder** : rien ne casse et rien n'apparaît en double. La question n'est plus posée, mais « Retirer d'anciens
  fichiers d'Elzevir » reste dans Réglages Elzevir → **À propos et dépannage**.
- L'onglet **Synchroniser** déjà placé dans SimpleUI est conservé.
- La barre du haut reste affichée, une seule fois. Si le patch a été retiré à la main avant le premier démarrage du
  plugin, l'activer dans Réglages Elzevir → **Lecture** → **Barre du haut**.

### Barres de lecture

![Réglages de la barre du bas](../captures/menu-barre-du-bas.png)

Réglages Elzevir → **Lecture** → **Barre du haut** et **Barre du bas**. Chacune s'active séparément, et chaque réglage
s'applique aussitôt au livre ouvert. Un aperçu en haut de la page montre le résultat. Désactivées par défaut ; l'ancienne barre du haut, si elle
était activée, continue avec le titre au centre et l'heure à droite.

- **Préréglages** : **Minimal** (page et pourcentage), **Complet**, et **Mes réglages**, où vos choix sont gardés quand vous
  appliquez un autre préréglage. Un préréglage change les éléments, le trait et la ligne de progression ; ni les marges, ni la
  taille du texte, ni les gestes.
- **Éléments affichés**, au choix dans les deux barres, à gauche, au centre ou à droite : titre du livre, titre du chapitre,
  auteur, heure, icône Wi-Fi (seulement s'il est activé), batterie, page, avancement en %, pages restantes dans le chapitre, temps
  restant (chapitre ou livre). La page ne montre que les éléments de la barre : **Ajouter un élément** propose les autres,
  **Retirer** en enlève un. Un texte trop long est coupé avec `…` ; s'il manque encore de la place, les derniers éléments ne
  sont pas affichés.
- **Marge** depuis le bord de l'écran, de 0 à 100 pixels, **taille du texte**, **trait de séparation** ; en bas, **ligne de
  progression** avec un repère par chapitre.
- **Gestes**, sur la barre seulement, chacun désactivable : appui en haut, menu du haut ; appui en bas, au choix, réglages de lecture ou page
  suivante (toujours vers la suite du livre, même lu de droite à gauche) ;
  appui long en bas, « Feuilleter le document ». Sur la bande occupée par la barre, ils passent avant les gestes de coin.
  ![Choix de l'appui sur la barre du bas](../captures/menu-appui-barre-du-bas.png)
- **[Masquer ou afficher les barres](../captures/menu-masquer-barres.png)** par un geste : **Lecture** → **Masquer les barres d'un geste**. Au choix, un coin (appui ou
  appui long), un glissement le long d'un bord ou deux doigts ; **Aucun** le retire. La place reste réservée, le texte ne bouge pas.
  - Un geste qui sert déjà n'est remplacé qu'après confirmation. Il retrouve son action si vous en choisissez un autre ensuite.
  - Un coin choisi ici fonctionne même là où passe une barre.
  - Les autres gestes (plusieurs directions) se choisissent toujours dans les réglages de gestes de KOReader, « Elzevir : afficher
    ou masquer les barres ».
- **Revenir aux barres de KOReader** : elles sont seulement masquées, leurs réglages ne sont jamais modifiés.
- **PDF et bandes dessinées** : seulement si « Afficher aussi sur ces livres » est activé. La barre du haut recouvre
  alors le haut de l'image ; celle du bas prend la place de celle de KOReader.
- **Défilement continu** d'un EPUB : les barres de KOReader reviennent. Il n'y a pas de marge à réserver, et des lignes seraient
  cachées.
- Temps restant : d'après les statistiques de lecture de KOReader. Rien ne s'affiche si elles sont désactivées.

### Bibliothèque Elzevir

Menu Elzevir → **Bibliothèque Elzevir**, l'accueil des réglages, ou un geste. Tous les livres du compte, avec leur couverture :
recherche, séries, étagères, tri. La fiche d'un livre propose **Recevoir maintenant** (il est marqué, puis la synchronisation
part) ou **Ouvrir** s'il est déjà là. Il faut une connexion et un serveur Elzevir 1.6.1.

![Bibliothèque Elzevir](../captures/bibliotheque.png)

### Synchroniser

Outils → Elzevir → **Synchroniser maintenant** (aussi sur l'accueil des réglages) force la synchronisation des catalogues OPDS : les livres marqués « Envoyer à la liseuse »
dans Elzevir sont téléchargés, puis démarqués une fois arrivés. L'[association](#associer-la-liseuse-avec-un-code) prépare le catalogue et le dossier.

Une fenêtre montre l'avancement, et **Interrompre** l'arrête. Une fois les livres arrivés, **Masquer** la ferme sans rien arrêter :
l'inventaire, les surlignages, le temps de lecture et les polices partent ensuite. Puis un résumé donne les titres des livres
reçus, les livres présents aussi dans Elzevir ou seulement sur la liseuse, et les polices ; ce qui est à zéro n'y figure pas. Pour s'en passer : réglages, **Synchronisation** → **Résumé après une synchro** ; un problème
est toujours signalé.

- **Historique** (même page) : les 20 dernières synchronisations, manuelles et automatiques.
- **Dossier des livres** (même page) : où ils sont rangés. En changer ne déplace pas les livres déjà présents.

Pour l'avoir dans la barre de SimpleUI : réglages de sa barre de navigation → **Onglets** → ajouter **Synchroniser**.
La barre accepte 6 onglets (4 avec la pagination dans la barre).

- **Livre corrigé dans Elzevir puis recoché** : il remplace le fichier déjà présent ([ci-dessous](#livre-corrigé-puis-renvoyé)).
- Autres catalogues OPDS : un fichier de même nom déjà présent est écrasé sans confirmation.
- **Téléchargement coupé ou interrompu** : le livre reste marqué dans Elzevir, et viendra à la synchro suivante. Un CBZ reprend où il en était.
- 50 fichiers au plus par catalogue et par synchro (réglable dans le menu du catalogue OPDS).
- À 6 onglets, le libellé est tronqué (« Synchron… »).
- Plugin désactivé ou supprimé : SimpleUI efface l'onglet au démarrage suivant ; il faudra le rajouter.

### Livre corrigé puis renvoyé

Il **remplace le fichier déjà présent, sous son nom actuel** : progression, annotations et « Informations sur le livre » sont
conservées, et la bibliothèque affiche le nouveau titre. Vaut pour « Synchroniser maintenant » et les synchronisations
automatiques, pour le catalogue Elzevir seulement ; la synchronisation native du catalogue OPDS crée toujours un second fichier.

- Le nom du fichier est donné par la liseuse d'après le catalogue (auteur et titre) à la première arrivée. Il ne suit pas les
  corrections. Elzevir ne renomme pas non plus ses propres fichiers.
- **Jamais le fichier d'un autre livre** : le livre est retrouvé par son identifiant, puis le contenu est comparé. Hormis la
  fiche, tout doit être identique. Sinon, le livre arrive sous le nom habituel, ou « Titre (2) » si ce nom est pris par un
  autre livre, ou par la progression (`.sdr`) d'un livre disparu.
- Livre téléchargé avant la 1.2.1, copié à la main ou rangé dans un sous-dossier : reconnu aussi, si le serveur Elzevir est à
  jour. Avec un serveur plus ancien, seuls le sont ceux téléchargés depuis la 1.2.1, ou dont le nom n'a pas changé.
- Un livre ouvert n'est pas remplacé : il reste marqué, et « Synchroniser maintenant » le dit.
- Les doublons déjà présents ne sont pas supprimés : seul celui lu en dernier est mis à jour.
- L'accueil de SimpleUI garde l'ancien titre d'un EPUB commencé jusqu'à sa prochaine ouverture.
- Si KOReader range les métadonnées des livres par empreinte (réglage « hash »), tout fichier modifié est pour lui un nouveau
  livre : progression et annotations ne suivent pas. Le réglage par défaut n'est pas concerné.

### Synchronisation automatique

Réglages Elzevir → **Synchronisation**. Tout est désactivé par défaut.

| Réglage | Quand |
|---|---|
| À l'allumage | au démarrage de KOReader et au réveil |
| À l'extinction | à la mise en veille et à la fermeture de KOReader |
| Toutes les 1, 3, 6, 12 ou 24 h | liseuse allumée ; une échéance dépassée est rattrapée au réveil |

Elle télécharge les livres marqués et envoie l'inventaire, sans gêner la lecture ni rien afficher. L'accueil des
réglages et l'historique montrent la date et le résultat ; les échecs sont aussi dans `crash.log`.

- **Wi-Fi (Vivlio et PocketBook)** : s'il est éteint, le module l'allume, essaie les réseaux enregistrés pendant 30 secondes
  au plus, puis l'éteint. Un Wi-Fi déjà allumé le reste, de même si vous vous en servez entre-temps.
- **Autres liseuses** : le module n'allume pas le Wi-Fi. Il ne synchronise que si elle est déjà connectée.
- **À l'extinction**, il n'allume pas le Wi-Fi et ne télécharge aucun livre : le système peut figer KOReader à tout
  moment. Si le Wi-Fi est déjà connecté, l'inventaire part (et les accusés de réception en attente), en 4 secondes au plus. Le reste est fait au réveil ou au
  démarrage suivant.
- Au moins 10 minutes séparent deux synchronisations automatiques. Une action manuelle l'interrompt et passe devant.
- **Téléchargement coupé** : rien d'incomplet dans la bibliothèque, et le livre reste marqué. Un CBZ reprend où il en était, un EPUB du début.
- Le livre ouvert n'est pas remplacé : il reste marqué jusqu'à une synchronisation où il est fermé.
- Seul le catalogue Elzevir est lu, pas les autres catalogues OPDS.
- La progression reste gérée par KOReader, qui se connecte de lui-même quand un livre est ouvert et peut afficher ses
  propres fenêtres.

⚠ L'allumage silencieux passe par une commande PocketBook non documentée. D'autres l'ont
[essayée avec succès](https://github.com/szymonnogiec/koreader-pocketbook-wifi) sur InkPad 4 et Vivlio Verse, sans succès
sur InkPad Color 3. **Pas encore vérifié avec ce module sur la Vivlio** : si elle échoue, rien ne s'affiche et l'historique
indique « aucun réseau Wi-Fi enregistré disponible ».

**Accès refusé** (mot de passe changé, association annulée) : un essai par jour au plus, jusqu'à la nouvelle association.

### Wi-Fi des actions lancées à la main

Sur Vivlio et PocketBook, « Synchroniser maintenant », une sauvegarde ou toute autre action essaie les réseaux enregistrés pendant
30 secondes au plus, sans ouvrir la liste des réseaux du système. Si aucun ne répond, un message le dit ; son bouton **Choisir un
réseau** ouvre cette liste. Le Wi-Fi reste ensuite allumé. Les menus Wi-Fi de KOReader et sa synchronisation de la progression
ne changent pas.

### Rafraîchissement de la bibliothèque

La bibliothèque et l'accueil de SimpleUI affichent les nouveaux livres dès la fin d'un téléchargement : « Synchroniser »,
synchronisation native du catalogue OPDS, liste de téléchargements ou livre à l'unité.

- À la demande (livre copié ou supprimé autrement) : le geste **Elzevir : rafraîchir la bibliothèque**, à choisir dans les
  réglages des gestes, « Navigateur de fichiers ».
- Après « Écraser » ou « Télécharger des copies » (fichiers en double de la synchronisation native), utiliser ce geste.

**Module conseillé : [WifiIndicator](https://github.com/asxelot/wifiindicator.koplugin)** (GPL-3.0). Il remplace les fenêtres de
connexion Wi-Fi de KOReader par une petite icône. Sa connexion non bloquante vise les Kobo et les Kindle, pas la Vivlio.

**Venir du SimpleUI modifié (fork `nox-321`)** : copier le plugin Elzevir, puis remplacer le dossier `simpleui.koplugin` par
la version officielle et redémarrer. L'onglet Synchroniser, les réglages et le geste « Refresh Library » déjà choisi sont
conservés. Si l'ancien SimpleUI reste en place, rien ne casse et rien n'est fait en double, mais la synchronisation native
ne rafraîchit pas la bibliothèque.

### Inventaire de la liseuse

À la fin de chaque « Synchroniser », le plugin envoie à Elzevir les empreintes des livres (EPUB et CBZ) du **dossier de synchronisation**,
sous-dossiers compris. Aucun titre ni nom de fichier ne part. Le résumé de la synchronisation en donne le résultat ; il n'y a plus d'envoi à part.

- Chaque envoi remplace le précédent. Si le dossier ou un sous-dossier est illisible, rien n'est envoyé.
- Dossiers et fichiers cachés, dossiers `.sdr` et fichiers vides sont ignorés.
- Un livre rangé hors de ce dossier, ou modifié sur la liseuse, n'est pas reconnu.
- Un livre copié par USB est reconnu s'il a été envoyé depuis la liseuse, ou ajouté sur le web avec une version d'Elzevir
  qui accepte les livres de la liseuse. Sinon il reste « inconnu » jusqu'à son envoi (ci-dessous).
- La synchronisation native du catalogue OPDS n'envoie pas d'inventaire.
- 5 000 livres au plus ; au-delà, rien n'est envoyé.

### Surlignages, notes et temps de lecture

Ils partent après chaque inventaire, sans rien afficher. Elzevir les montre dans « Citations » et « Statistiques », à toi seul,
même pour un livre partagé. Ceux du site arrivent aussi sur la liseuse : voir [Reçu du site](#reçu-du-site).

- Surlignages et notes des livres connus d'Elzevir, dans le dossier de synchronisation. Les signets simples sont ignorés.
- Un surlignage effacé sur la liseuse l'est aussi dans Elzevir. Un livre retiré de la liseuse y garde ses citations, comme un
  livre dont la fiche a été réinitialisée.
- Surlignages faits avec une ancienne version de KOReader : ils partent une fois le livre rouvert.
- Temps de lecture : celui du plugin « Statistiques de lecture » de KOReader, par livre et par jour, tout l'historique la première
  fois. S'il est désactivé, rien ne part.
- Remettre les statistiques à zéro sur la liseuse n'efface pas celles d'Elzevir.
- Il faut un serveur Elzevir à jour ; avec un plus ancien, rien ne part.

### Corrections faites sur la liseuse

Le titre, les auteurs, la série, le tome, la langue et le résumé modifiés dans « Informations sur le livre » partent après
l'inventaire. Le site d'Elzevir les propose, champ par champ, avec la valeur actuelle : **Accepter** ou **Ignorer**.

- Rien n'est remplacé sans ton accord, ni dans Elzevir, ni sur la liseuse. Une valeur ignorée n'est pas reproposée.
- Rétablir la valeur d'origine sur la liseuse retire la proposition.
- Les corrections faites avant la 1.6.0 partent à la première synchro.
- La couverture et les mots-clés ne sont pas concernés. Un texte trop long pour Elzevir n'est pas envoyé.
- Pour ne rien envoyer : réglages, **Synchronisation** → **Remonter mes corrections**.
- Il faut un serveur Elzevir 1.6.0 ; avec un plus ancien, rien ne part.

### Notes et avis

Les étoiles et le commentaire de « État du livre » partent à chaque synchronisation, pour les livres connus d'Elzevir. Ils restent
privés, même pour un livre partagé.

- La dernière valeur saisie l'emporte, sur la liseuse ou sur le site.
- Effacer une note ou un avis sur la liseuse ne retire que ce qu'elle avait envoyé, jamais ce qui a été saisi sur le site.
- Un avis de plus de 20 000 caractères n'est pas envoyé en entier.
- Il faut un serveur Elzevir 1.6.0 ; avec un plus ancien, rien ne part.

### Reçu du site

Il faut un serveur Elzevir 1.6.1. Les trois premiers se coupent un par un : réglages, **Synchronisation**, « Reçu du site ».

- **Surlignages et notes** ajoutés, modifiés ou supprimés sur le site : appliqués à l'ouverture du livre ou, s'il est ouvert, au bout
  de quelques secondes sans menu, sélection ni fenêtre. Rien n'est écrit dans un livre fermé.
  Modifié des deux côtés : la version de la liseuse est gardée. Passage introuvable : rien n'est ajouté, et le site le dit.
- Avant toute modification, les surlignages du livre sont copiés dans `settings/elzevir-surlignages/` (trois copies par livre).
- **Étagères** : elles deviennent des collections de KOReader, avec les livres présents sur la liseuse. Tes propres collections ne sont
  jamais modifiées, même si elles portent le même nom. Option coupée : les collections restent telles quelles.
- **Livres lus et notes** : repris dans « État du livre », sauf si tu les as changés plus récemment sur la liseuse.
- **Reprise de la lecture** (EPUB) : la « Synchronisation de la progression » de KOReader fonctionne comme avant, avec ses réglages. Le
  module envoie en plus le texte du début de la page, et cherche dans le livre celui venu du site. Texte répété : même chapitre, puis
  pourcentage le plus proche. Introuvable : la page ne bouge pas, et une fenêtre propose d'aller au pourcentage.

### Polices

Celles déposées dans Elzevir (Réglages → Liseuse → Polices) sont installées après les livres, à chaque synchronisation, manuelle ou
automatique. Pour arrêter : réglages, **Polices** → **Synchroniser les polices** ; celles déjà installées restent. Cette page montre aussi les
polices reçues, chacune dans son dessin, et celles refusées.

- Une police ajoutée sert sans redémarrer. Le menu des polices la propose à la prochaine ouverture d'un livre.
- Une police supprimée d'Elzevir est retirée, si c'est le module qui l'a mise et que le fichier n'a pas changé. Elle reste dans les
  menus jusqu'au redémarrage de KOReader, que « Synchroniser maintenant » propose. La synchronisation automatique ne dit rien.
- Un livre qui utilisait une police retirée s'ouvre avec la police par défaut.
- Une police abîmée est refusée, et « Synchroniser maintenant » le dit. Elle est réessayée après une mise à jour de KOReader, ou si elle
  est déposée de nouveau.
- Seul le dossier `fonts/elzevir/` de KOReader est concerné. Tes autres polices ne sont jamais touchées.
- Il faut un serveur Elzevir 1.4.2 ; avec un plus ancien, rien ne change.

### Envoyer des livres au serveur

Outils → Elzevir → **Envoyer des livres au serveur**. Le plugin envoie
l'inventaire, puis liste les EPUB et les CBZ du dossier de synchronisation qu'Elzevir ne connaît pas.

- Chaque livre est présenté par son titre et ses auteurs, lus dans la fiche de KOReader ou dans le livre ; à défaut, par son nom
  de fichier.
- Rien n'est coché d'avance : cocher les livres, ou **Tout cocher**, puis **Envoyer (n)**. Seuls les livres cochés partent, avec leur nom de
  fichier.
- **Toujours ignorer** ne propose plus les livres cochés, même renommés. La liste reste sur la liseuse ; **Réafficher les
  livres ignorés** la vide.
- Les livres partent un par un. **Interrompre** arrête l'envoi ; un appui à côté ne fait rien. Un bilan s'affiche à la
  fin, puis un nouvel inventaire part.
- Un livre refusé n'arrête pas les suivants. Identifiants refusés, serveur injoignable ou trop d'envois : l'envoi
  s'arrête, et les livres restants seront proposés la fois suivante.
- Les livres supprimés d'Elzevir sont à part : **Livres supprimés d'Elzevir** ouvre leur liste, puis demande confirmation. Un
  livre encore à la corbeille en sort avec son état ; un livre purgé est ajouté de nouveau. Dans une bibliothèque commune,
  il revient pour tous : seuls celui qui l'avait ajouté et les administrateurs le voient dans cette liste. L'entrée
  n'apparaît pas avec un serveur Elzevir plus ancien.
- EPUB de 100 Mo au plus, CBZ de 300 Mo au plus ; les plus gros sont grisés. Un proxy devant Elzevir peut imposer une limite plus basse.
- Un envoi peut durer une heure (300 Mo à 0,7 Mbit/s) ; 5 minutes avec un serveur antérieur aux CBZ. Un proxy peut couper bien
  avant : 60 secondes pour Traefik 3 sans réglage. Le bilan indique alors « serveur injoignable ».
- Aucun fichier de la liseuse n'est modifié ni supprimé, et le livre n'est pas marqué « Envoyer à la liseuse ».

### Bandes dessinées (CBZ)

Elles suivent le même chemin que les EPUB : synchronisation, inventaire, envoi, progression (un numéro de page). Il faut un
serveur Elzevir qui les accepte ; un plus ancien les refuse et le bilan le dit, les EPUB partent quand même.

- **CBR** (archive RAR) refusé, même renommé en `.cbz` : à convertir.
- **Durée** : ni « Synchroniser maintenant » ni l'envoi n'ont de limite au total. Ils n'abandonnent que si plus rien ne passe,
  pendant 15 secondes en téléchargement ou 2 minutes en envoi.
- **Téléchargement coupé** : il reprend où il en était à la synchro suivante, à la main ou automatique, avec un serveur Elzevir à jour.
  Il repart du début si le livre a été corrigé entre-temps, ou avec un ancien serveur. D'ici là, un fichier caché
  (`.elzevir-….part`) reste dans le dossier de synchronisation ; il est effacé si le livre est décoché. Un *envoi* coupé repart du début.
- **Synchronisation automatique** : au bout de 15 minutes, elle termine le livre en cours sans en commencer d'autre, et s'arrête
  au bout d'une heure. Les livres restants viennent à la suivante. Une mise en veille interrompt le livre en cours.
- Pour un gros fichier, **préférer « Synchroniser » au catalogue OPDS** de KOReader : le téléchargement d'un livre à l'unité y fige
  l'écran jusqu'à la fin, et une coupure peut y laisser un fichier tronqué.
- **Titre, auteurs, série, tome, langue et résumé** : KOReader ignore le `ComicInfo.xml` des CBZ. Le plugin le lit après chaque
  synchronisation (et une fois après la mise à jour, pour ceux déjà présents dans le dossier de synchronisation), puis remplit
  « Informations sur le livre ». Le CBZ n'est pas modifié. Un champ modifié ou réinitialisé à la main n'est plus jamais touché.
  Sans `ComicInfo.xml` lisible, rien ne change.
- **Corrections faites dans Elzevir** : elles arrivent avec le fichier, une fois le livre recoché, à la place de l'ancien
  ([Livre corrigé puis renvoyé](#livre-corrigé-puis-renvoyé)).
- Si les types de fichiers sont limités dans les réglages de synchronisation du catalogue OPDS, y ajouter `cbz` : sinon, les
  bandes dessinées marquées sont sautées sans message.

### Associer la liseuse avec un code

![Le code à saisir sur le site](../captures/association.png)

Il faut un serveur Elzevir 1.5.0, en HTTPS.

1. Sur la liseuse : Réglages Elzevir → **Associer avec un code** (ou **Liseuse et compte** → **Associer avec un code**). Vérifier
   l'adresse : un code de six caractères s'affiche, valable 10 minutes.
2. Sur un ordinateur ou un téléphone, dans Elzevir : Réglages → Liseuse → **Associer une liseuse**. Saisir le code, vérifier le nom
   de la liseuse, confirmer.
3. La liseuse se configure seule en quelques secondes, puis propose de synchroniser et, avec SimpleUI, d'ajouter le bouton « Elzevir »
   à l'accueil.

- Elle reçoit **son propre accès**, limité au catalogue, aux échanges de la liseuse et à la progression. Aucun mot de passe n'y est
  enregistré, et **les autres liseuses ne changent pas**.
- Accès retiré sur le site, ou mot de passe changé : « Synchroniser maintenant » le dit et propose d'associer de nouveau.
- Les catalogues OPDS déjà présents sont gardés.

### Adresse et mot de passe

Pour un serveur plus ancien : Réglages Elzevir → **Liseuse et compte** → **Adresse et mot de passe**. Saisir l'adresse (`https://` est ajouté s'il manque), l'identifiant, le mot de passe et, au
besoin, le nom de la liseuse (son modèle par défaut), puis **Configurer**.

- La **clé de synchronisation est remplacée** : les autres liseuses doivent être reconfigurées. C'est demandé avant.
- Les autres catalogues OPDS sont gardés, sauf demande contraire. Une liseuse neuve en contient six, fournis par
  KOReader.
- « Action quand le Wi-Fi est coupé » passe sur « activer », sans quoi KOReader refuse la synchronisation
  automatique.
- Le dossier de synchronisation déjà choisi est conservé ; à défaut, c'est le dossier d'accueil.
- Les réglages prennent effet sans redémarrer. En cas d'échec, la page garde la saisie : corriger et recommencer.

Retrouver les anciens catalogues : KOReader fermé, remplacer `settings/opds.lua` par
`settings/opds.lua.avant-elzevir`. Cette copie date de la première configuration et n'est jamais écrasée.

### Nom de la liseuse

Réglages Elzevir → **Liseuse et compte** → **Nom de la liseuse** : 40 caractères au plus ; vide, le modèle est repris.

- Le nom se change sur la liseuse seulement. Elzevir l'applique à toutes ses données au prochain envoi (inventaire ou
  sauvegarde).
- Deux liseuses peuvent porter le même nom : un identifiant tiré au hasard les distingue. Il est gardé avec le nom dans
  `settings/elzevir.lua`, et n'est ni sauvegardé, ni changé par une restauration.
- **Ne pas copier `settings/elzevir.lua` vers une autre liseuse** : les deux passeraient pour la même. Si c'est fait,
  supprimer ce fichier sur l'une des deux, KOReader fermé.
- Un serveur Elzevir plus ancien refuse ces champs : l'envoi est refait sans eux, et les liseuses y restent distinguées
  par leur modèle seulement.

### Mode simple

Réglages Elzevir → **Liseuse et compte** → **Mode simple**, puis redémarrer. Le menu supérieur n'a plus que ces onglets :

| Onglet | Contenu |
|---|---|
| Livre (en lecture) | Table des matières, Aller à la page, Rechercher dans le livre, Signets, Retour à la bibliothèque |
| Elzevir | Bibliothèque Elzevir, Synchroniser maintenant, Envoyer des livres au serveur, Réglages Elzevir… |
| Appareil | Wi-Fi, Lumière, Mode nuit, Veille, Redémarrer KOReader, Éteindre |
| Avancé | Réglages de SimpleUI, Dictionnaires, Modules, Mises à jour, **Afficher tous les menus** |

- **Revenir en arrière** : Avancé → Afficher tous les menus, ou la page **Mode simple**, puis redémarrer. Les anciens fichiers d'ordre des menus
  sont remis tels quels.
- Rien n'est désactivé : gestes, raccourcis et menu du bas ne changent pas.
- Une entrée absente de la liseuse (Veille, par exemple) n'est pas affichée.
- Le panneau rapide de SimpleUI, s'il est activé, reste le premier onglet.
- Plugin désactivé ou supprimé : les menus complets reviennent seuls au démarrage suivant.
- En dernier recours, par USB : supprimer `settings/reader_menu_order.lua` et
  `settings/filemanager_menu_order.lua`, puis renommer ceux qui finissent par `.avant-elzevir` en retirant cette fin.

### Sauvegarder et restaurer les réglages

Réglages Elzevir → **Sauvegarde**. Utilise l'accès du catalogue OPDS Elzevir ; il faut un serveur Elzevir à jour.

- **Sauvegardé** : affichage, polices, barre d'état, menu du bas par défaut, gestes, raccourcis clavier, réglages de
  SimpleUI, ordre des menus, mode simple, barres de lecture, synchronisation des polices, synchronisation
  automatique (à l'allumage, à l'extinction, intervalle ; depuis la 1.4.3), « Mes réglages » des barres, résumé après une synchro, choix des mises à jour.
- **Jamais envoyé** : mots de passe, clés, jetons, Wi-Fi, adresses de serveurs, dossiers et chemins. Seuls les réglages
  d'une liste connue partent (`elzevirsettings.lua`).
- **Pas sauvegardé non plus** : résultat de la dernière synchronisation automatique, livres, progression, statistiques, profils, dictionnaires, feuilles de style, images de
  veille ou de fond, icônes et citations ajoutées, boutons de SimpleUI qui lancent une fonction d'un plugin.
- **Restaurer** remplace ces réglages et redémarre KOReader. Un réglage absent de la sauvegarde reprend sa valeur par
  défaut. Un plugin désactivé sur la liseuse le reste. Exception : la recherche de mises à jour de SimpleUI et son lanceur, absents des
  sauvegardes faites avant la 1.5.2, restent alors tels quels.
- La liste montre d'abord **Cette liseuse**, puis **Autres liseuses**, avec le nom et la mention « épinglée » donnés sur le site. Avant de restaurer la sauvegarde d'une autre
  liseuse, ou d'une liseuse non identifiée (envoyée par un ancien module), la confirmation la nomme.
- **Modèle différent ou inconnu** : la densité de l'écran (DPI) et l'éclairage de cette liseuse sont gardés. Même modèle :
  tout est appliqué.
- Sur une liseuse neuve : associer la liseuse d'abord, puis Restaurer les réglages.
- Avant de restaurer, les fichiers actuels sont copiés dans `settings/elzevir-avant-restauration/<date>/`. Ces copies
  restent sur la liseuse et **contiennent ses mots de passe éventuels** ; elles ne sont jamais effacées.
- Restaurer de préférence avec les mêmes versions de KOReader et de SimpleUI.

### Mettre à jour le module

Réglages Elzevir → **Mise à jour**. Rien n'est jamais installé sans votre accord. Les notes de la nouvelle version sont en français si elles ont
été traduites, en anglais sinon.

- **Vérifier automatiquement** (activé par défaut) : une recherche par jour au plus, à la fin d'une synchronisation manuelle ou
  automatique, ou à l'ouverture des réglages, seulement si la liseuse est déjà connectée. Le Wi-Fi n'est jamais allumé pour ça.
  Désactivé : rien n'est cherché ni signalé. La synchronisation « À l'extinction » est trop courte et ne fait pas cette recherche.
- Une nouvelle version est signalée par **Mettre à jour vers vX.Y.Z** et une pastille « ! », en tête du menu Elzevir et en haut des
  réglages : un appui ouvre cette page. La pastille est aussi sur l'onglet Elzevir du mode simple et sur le bouton de SimpleUI, sauf
  si une autre icône lui a été donnée dans SimpleUI.
- **Sauvegarder avant d'installer** : les réglages partent d'abord sur Elzevir. Si c'est impossible, le module demande quoi faire.
- Le module cherche la dernière version sur GitHub, montre ses nouveautés, puis la télécharge et la contrôle si vous
  acceptez. Elle est active au redémarrage de KOReader.
- **Revenir à la version X.Y.Z** échange les deux versions, dans un sens ou dans l'autre. Une seule version
  précédente est gardée.
- Les réglages ne changent pas. En cas d'échec, le module reste comme il était.
- « Une connexion Wi-Fi est déjà en cours » ou « Le Wi-Fi ne s'est pas connecté » : rien n'a été lancé, recommencer. Ces
  messages valent pour toutes les actions lancées à la main, jamais pour la synchronisation automatique.
- « L'identité de GitHub n'a pas pu être vérifiée » : vérifier d'abord la date de la liseuse, puis que le Wi-Fi n'attend
  pas une connexion sur une page web. Le module ne se met jamais à jour sans cette vérification.
- KOReader et SimpleUI ne sont pas concernés. À travers un proxy HTTP, la mise à jour est refusée.
- Le menu Elzevir a disparu après une mise à jour : voir [`MISE-A-JOUR.md`](MISE-A-JOUR.md), « Sur la liseuse ».

### Désactivation

En mode simple : Avancé → Modules. Sinon : Outils → Plus d'outils → Gestion des modules d'extension → **second** « Plugins intégrés » (la traduction française
donne le même nom aux deux listes) → décocher **Elzevir**, puis redémarrer. Le catalogue et la progression
restent configurés ; l'onglet Synchroniser et les barres de lecture disparaissent, et celles de KOReader reviennent.

### Limites connues

- Le mot de passe, ou l'accès reçu par un code, est enregistré en clair dans `settings/opds.lua`, comme à la saisie manuelle.
- Le module vérifie le certificat HTTPS du serveur avant tout envoi (autorité, adresse, dates). Certificat auto-signé :
  Réglages Elzevir → **Liseuse et compte** → **Accepter un certificat non vérifié**, pour cette seule adresse. **KOReader,
  lui, ne vérifie rien** : son propre catalogue OPDS et la progression de lecture ne sont pas concernés. Éviter les Wi-Fi publics.
- L'association n'est pas proposée si le plugin OPDS ou « Synchronisation de la progression » est désactivé ; une ligne
  `elzevir:` de `crash.log` le signale.
- Dépend d'API internes : une mise à jour majeure de KOReader peut le casser.
- Testé sur **v2026.07.1** (émulateur Linux x86_64, 1404×1872), avec et sans SimpleUI. À valider sur la Vivlio :
  synchronisation automatique ([`NOTES.md`](NOTES.md) § 4), clavier, activation du Wi-Fi, HTTPS, redémarrage, Veille et Éteindre en mode simple.

### Détails techniques (pour plus tard)

| Point | Ce qu'il faut savoir |
|---|---|
| **⚠ Onglet de SimpleUI** | SimpleUI efface de sa barre, **sur le disque aussi**, un onglet dont l'action est inconnue quand il démarre. L'action est donc enregistrée au premier appel de `PluginLoader:createPluginInstance` : tous les plugins sont chargés, aucun n'est créé. L'ordre de création suit le chemin du dossier : ne pas s'y fier. |
| Rafraîchissement de SimpleUI | La synchro et la liste de téléchargements appellent `downloadFile` dans un **sous-processus** : y rafraîchir ne change rien à l'écran. Attendre dans le processus principal la fin de `downloadPendingSyncs` et de `downloadDownloadList`. L'accueil garde sa propre liste (`ScreenEngine.refreshScreen`). |
| **⚠ Barres de lecture : jamais `UIManager:show()`** | Un widget plein écran posé sur la pile capture toutes les entrées : KOReader devient inutilisable. Les barres sont un « view module » (`ReaderView:registerViewModule`), peint par le lecteur. |
| Marges | Hauteur des barres ajoutée dans le `setPageMargins` du livre ouvert, par où passe chaque changement de réglage : pas de cumul, rien d'écrit dans les réglages du livre. KOReader y a déjà posé sa propre version (cache des appels) : la remettre en partant, sinon la marge ne change plus. |
| Barres de KOReader | Masquées en mémoire seulement, sur les objets du livre ouvert : aucun réglage de KOReader n'est écrit, donc rien à restaurer après un arrêt brutal ou un module supprimé. [`SPEC-BARRES.md`](SPEC-BARRES.md), « Choix faits ». |
| Gestes des barres | Traités dans `onGesture` du module : `ReaderUI` interroge ses modules avant ses propres zones tactiles. Rendre `nil` laisse faire KOReader. |
| Question au démarrage | L'accueil de SimpleUI s'ouvre juste après et la couvrirait : attendre une seconde. |
| Réglages OPDS | Passer par `ui.opds` (`loadSettings`, `settings`, `servers`) : écrire le fichier à côté serait écrasé par l'instance chargée. |
| Réglages kosync | `settings_obj` est partagé par la **classe** du plugin, qui n'a pas d'instance hors lecture : la prendre dans `PluginLoader.enabled_plugins`. |
| **⚠ `auto_sync`** | kosync le coupe au démarrage si « Action quand le Wi-Fi est coupé » n'est pas sur « activer ». |
| `LuaSettings:flush` | Ne signale pas un échec d'écriture : relire le fichier. |
| Onglets de menu | Un plugin peut en créer : une entrée `{ icon = … }` dans `addToMainMenu`, citée dans `KOMenu:menu_buttons`. L'icône est cherchée depuis `resources/icons/mdlight`. |
| **⚠ `*_menu_order.lua`** | Lu sans protection à l'ouverture du menu ; KOReader plante si une entrée vise un menu absent, et boucle si un menu se contient. Nos fichiers demandent donc l'ordre au plugin (`elzevirmenu.lua`) et rendent l'ordre précédent s'il manque. |
| Réglages reçus | JSON décodé, jamais exécuté ; noms de fichiers d'une liste fixe ; écrits à la fermeture, après le dernier enregistrement de KOReader. |
| Inventaire | Parcours, empreintes et envoi dans un sous-processus, sans `Trapper` : un appui n'importe où l'annulerait. Empreintes gardées dans `settings/elzevir-inventaire.lua` (supprimable). Une liste vide passe par `json.util.InitArray`, sinon elle est écrite `{}`. |
| Surlignages et temps de lecture | `elzevirreading.lua`, [`SPEC-1.2.1-NOUVEAUTES.md`](SPEC-1.2.1-NOUVEAUTES.md) §3 et §4. La réponse à l'inventaire donne l'état de chaque livre chez Elzevir ; seuls ceux qui diffèrent partent. États gardés dans `settings/elzevir-lectures.lua` (supprimable). |
| Corrections | `elzevircorrections.lua`, [`SPEC-METADONNEES.md`](SPEC-METADONNEES.md) §1. Lit `custom_metadata.lua` sans le modifier. Pour un CBZ, ce que le module y a écrit lui-même (`elzevircards.lua`) ne compte pas. États dans `settings/elzevir-lectures.lua`, comme les surlignages. |
| Notes et avis | `elzevirreviews.lua`, [`SPEC-LOT-1.6.0.md`](SPEC-LOT-1.6.0.md) §5. Lit `summary` dans la fiche du livre. Tout part à chaque fois ; le serveur ne retient que ce qui change. |
| Reçu du site | `elzevirsite.lua` demande d'abord les capacités du serveur (`features`). Surlignages en attente et résultats à confirmer : `settings/elzevir-surlignages.lua` (supprimable : le serveur les renvoie, et un surlignage déjà là n'est pas ajouté deux fois). |
| **⚠ Écrire un surlignage** | Seulement par `ReaderAnnotation` du livre ouvert : dans la fiche d'un livre ouvert, l'ajout serait écrasé à la fermeture. Positions vérifiées par le texte, sinon recherche. `highlight.selected_text` reste rempli après `clear()` : se fier à `hold_pos`. |
| Étagères | Une collection du module porte `elzevir` dans ses réglages (`coll_settings`). Collections ouvertes à l'écran : remis à la synchronisation suivante. |
| Reprise de la lecture | `elzevirpositions.lua` enveloppe `get_progress` et `update_progress` de `KOSyncClient` et rend à KOReader une réponse ordinaire : ses questions et ses réglages s'appliquent. Texte comparé sans espaces ni césures. Le site l'envoie sans espaces : la recherche est une expression rationnelle qui les accepte partout. |
| Geste des barres | `elzevirgestures.lua` écrit dans les données du module « Gestes », en lecture seulement. Ses méthodes `on…` sont des tables appelables, pas des fonctions (`pluginloader.lua`). |
| Polices | `elzevirfonts.lua`, [`SPEC-POLICES.md`](SPEC-POLICES.md). Journal dans le dossier lui-même, `fonts/elzevir/elzevir.lua` : le supprimer fait oublier au module les polices déjà retirées du compte, qui restent alors sur la liseuse. |
| **⚠ Police abîmée** | KOReader ouvre au démarrage tout `.ttf` ou `.otf` de `fonts/`, dossiers cachés compris, et crengine à l'ouverture d'un livre, dans le processus principal. Sur 460 fichiers abîmés exprès, aucun n'a empêché le démarrage, mais un a figé KOReader dès qu'un livre l'a utilisé. D'où l'essai dans un sous-processus, sous un nom en `.part`, avec une minuterie du système (`alarm`) : un minuteur de Lua ne passerait jamais. |
| **⚠ Police disparue** | crengine prend la plus ressemblante, pas la police par défaut, et ne sait pas en oublier une sans redémarrer. Le livre est corrigé dans `onReadSettings`, après `ReaderFont` et avant la mise en page. |
| Police ajoutée à chaud | `cre.registerFont`, puis `FontList.fontlist` et `fontinfo`, sans quoi `ReaderFont` échoue. Le menu des polices d'un livre ouvert est déjà construit. Les polices d'interface sont cherchées par nom de fichier : d'où l'empreinte dans le nom. |
| **⚠ `DocSettings:open`** | Efface du disque les fiches qu'il juge abîmées, même pour une simple lecture. Trouver la fiche soi-même et la lire par `openSettingsFile`. |
| **⚠ Base des statistiques** | L'ouvrir pendant que KOReader y écrit peut faire échouer son écriture. Le module en lit une copie (avec son `-wal`), refaite si l'original a changé entre-temps, puis effacée. |
| **⚠ Wi-Fi sur PocketBook** | `NetworkMgr:turnOnWifi` appelle `NetConnect` : il fige KOReader et ouvre la liste des réseaux du système si aucun n'est connu. `turnOffWifi` peut laisser la radio allumée. `isWifiOn` veut dire « connecté ». D'où `elzevirwifi.lua`, où tout appel au système se fait dans un sous-processus (`WiFiPower(0)` peut durer 20 s). Ne jamais appeler `netagent net off` : il désactive le réseau de toute la liseuse. |
| **⚠ Action sans connexion** | `NetworkMgr:runWhenConnected` oublie l'action sans rien dire si une connexion est en cours (`pending_connection`) ou si celle acceptée dans « Activer le Wi-Fi ? » échoue ; WifiIndicator masque en plus « Erreur lors de la connexion au réseau ». Une action de l'utilisateur passe donc par `elzevirconnect.lua`. |
| Synchronisation automatique | « Suspend » veut dire veille, couvercle fermé ou autre application au premier plan, et le système peut figer KOReader aussitôt. L'heure fait foi, pas les minuteurs. `NetworkConnected` n'est pas annoncé : kosync pourrait ouvrir une fenêtre. Options désactivées, `NetworkMgr` n'est pas modifié. |
| **⚠ Téléchargement OPDS de KOReader** | Il écrit directement dans le fichier final : une coupure y laisse un livre tronqué. Son délai « total » de 60 s ne coupe pas un téléchargement qui avance : LuaSocket le remet à zéro à chaque lecture (300 Mo en 85 s, vérifié). Pour le catalogue Elzevir, le module passe par un fichier caché, puis renomme. « Synchroniser maintenant » et la synchronisation automatique partagent ce travail (`elzevirdownload.lua`) ; les autres catalogues passent par le `downloadFile` du plugin OPDS. |
| Accusés de réception | Le serveur démarque un livre quand la liseuse confirme son empreinte (`elzevirreceipt.lua`, [`SPEC-ACCUSE-RECEPTION.md`](SPEC-ACCUSE-RECEPTION.md)). Livres arrivés mais pas encore confirmés : `settings/elzevir-recus.lua` ; le supprimer ne coûte qu'un nouveau téléchargement. Un serveur sans `/device/received` (404), ou le catalogue OPDS ouvert depuis KOReader, démarque dès l'envoi : une coupure à la toute fin y perd encore un petit livre, à marquer de nouveau. |
| Reprise d'un CBZ | `elzevirpartial.lua`, [`SPEC-1.2.1-NOUVEAUTES.md`](SPEC-1.2.1-NOUVEAUTES.md) §1. `Range` et `If-Range` (`ETag` : MD5 du fichier). Journal : `settings/elzevir-reprises.lua` (supprimable). LuaSocket ne donne les en-têtes qu'une fois le contenu reçu, et jamais après une coupure : ils sont lus au passage, sur la connexion (`create`). Le sous-processus est tué sans préavis : la taille sûre est notée tous les 4 Mo, après `fsync`. L'empreinte entière n'est vérifiée que pour un fichier repris. |
| Livre renvoyé | `elzevirplace.lua`, [`SPEC-DOUBLON.md`](SPEC-DOUBLON.md). KOReader nomme le fichier « Auteur - Titre » d'après le flux (`getFileName`). L'identifiant, dans l'adresse de téléchargement, ne sert qu'à trouver le fichier : un serveur réinstallé le redonne à un autre livre. La preuve est le contenu : noms, tailles et sommes de contrôle de l'archive, sans l'OPF ni `ComicInfo.xml`. Journal : `settings/elzevir-livres.lua` (supprimable : le serveur retrouve les livres). Un inventaire part avant le premier téléchargement, pour ses `book_ids`. |
| **⚠ Fichier remplacé** | « Explorateur avec couvertures » ne regarde ni la taille ni la date : la ligne d'un EPUB remplacé doit être effacée (`deleteBookInfo`) pour être refaite. `partial_md5_checksum` reste celle de la première ouverture : la progression part sous l'ancienne empreinte, qu'Elzevir connaît. |
| Fiches des CBZ | `elzevircards.lua` écrit `custom_metadata.lua` et y garde, sous `elzevir`, ce qu'il a mis : un champ différent a été modifié à la main. Journal : `settings/elzevir-fiches.lua` (supprimable, mais une fiche entièrement réinitialisée serait alors remplie de nouveau). |
| **⚠ Fiche modifiée par code** | Rien ne se met à jour sans `BookMetadataChanged`. `InvalidateMetadataCache` efface la ligne d'« Explorateur avec couvertures » : série et résumé disparaissent d'un accueil SimpleUI ouvert. D'où une correction sur place (`setBookInfoProperties`). SimpleUI 3.2.0 garde l'ancien titre sur un accueil ouvert, même après l'événement : appeler `markAllStale` puis `refreshScreen`. |
| Envoi des livres | Un sous-processus par livre (`elzevirtask.lua`), lu par morceaux de 16 Ko : la mémoire monte d'une centaine de Mo au plus sur l'émulateur (ramasse-miettes de Lua), puis ne suit plus la taille. Formats et limites : `elzevirformats.lua`. Le serveur peut refuser et couper avant la fin de l'envoi : lire quand même sa réponse (`step` de LuaSocket), sinon un « trop gros » passe pour une panne de réseau. Nom de fichier en `filename*` (RFC 5987), sinon les accents sont lus en latin-1. |
| Rotation | `SetRotationMode` ne prévient que la fenêtre de KOReader : une liste plein écran doit se redessiner elle-même aux nouvelles dimensions. |
| Fenêtre de réglages | `elzevirwindow.lua` (navigation, pages, appuis), `elzevirblocks.lua` (lignes, interrupteurs, cartes), `elzevirdraw.lua` (dessin), `elzevirpages.lua` et `elzevirreadingpages.lua` (contenu). Chaque page est une fonction qui rend des blocs ; la fenêtre les répartit sur autant d'écrans qu'il faut. Une seule fenêtre dans la pile de KOReader, sans rien de SimpleUI. |
| **⚠ Encre électronique** | Tout ce qui est peint doit être déclaré à `UIManager:setDirty`, sinon l'écran garde l'image précédente : la fenêtre se redéclare entière à chaque changement. |
| Association par un code | `elzevirpair.lua`, [`SPEC-APPAIRAGE.md`](SPEC-APPAIRAGE.md). L'accès n'est donné qu'une fois : une réponse déjà en route quand la page se ferme est attendue et enregistrée. |
| Avancement de la synchronisation | Le sous-processus l'écrit dans `settings/elzevir-avancement.txt`, que l'écran lit une fois par seconde. Rien n'est redessiné si rien n'a changé. |
| Identifiant de la liseuse | Lu dans `/dev/urandom` : `random.uuid()` part de l'heure, et deux liseuses pourraient tirer le même. S'il ne peut pas être enregistré, l'envoi se fait sans identité. |
| Mise à jour du module | Connecteur HTTPS propre au module, qui vérifie les certificats, aussi pour les échanges avec le serveur : [`MISE-A-JOUR.md`](MISE-A-JOUR.md). Remplacement par renommage de dossiers voisins ; le code reçu est compilé, jamais exécuté avant le redémarrage. |
| Nouvelle version signalée | `elzevirnotice.lua`. KOReader garde ses menus construits et ne sait pas les refaire : seules les listes du module sont corrigées sur place. Une ligne de menu n'accepte pas d'image : sa pastille est le caractère U+F06A de la police de symboles. SimpleUI redemande l'icône à chaque affichage (`get_icon`) : rien n'est enregistré, donc rien ne se périme. |
| Session Elzevir | Cookie `elzevir_session` à renvoyer soi-même ; le serveur n'exige ni `Origin` ni autre en-tête que `Content-Type: application/json`. |

---

## Versions figées et assemblage

Tout ce qui tourne sur la liseuse est épinglé dans **[`VERSIONS.md`](../VERSIONS.md)** : KOReader `v2026.07.1`
(+ empreinte SHA-256 de l'archive officielle), SimpleUI au commit `b931143` du dépôt officiel
`doctorhetfield-cmd` (sous-module `upstream/simpleui.koplugin`, non modifié), et le plugin de ce dépôt.

Pour produire une arborescence prête à copier sur la liseuse, exactement à ces versions :

```sh
git submodule update --init --recursive
./install.sh
```

Sous Windows (PowerShell 5.1, fourni avec Windows 10 et 11, ou PowerShell 7), installer d'abord
[Git pour Windows](https://git-scm.com/download/win), puis :

```bat
git submodule update --init --recursive
install.bat
```

`install.bat` peut aussi être lancé par double-clic : il exécute `install.ps1` sans modifier la stratégie
d'exécution de Windows et garde la fenêtre ouverte à la fin. `install.bat -Force` (`--force` pour
`install.sh`) retélécharge l'archive KOReader.

Les deux scripts font la même chose : ils vérifient le commit du sous-module, téléchargent l'archive KOReader,
**contrôlent son sha256**, puis assemblent dans `build/device/` : KOReader + SimpleUI + notre plugin.
`build/` n'est pas versionné.

### Archive du plugin seul

`build/elzevir-liseuse.zip` se décompresse à la racine de la Vivlio (fusionner les dossiers). Aucun script ne la
produit ; depuis la racine du dépôt :

```sh
rm -rf build/zip build/elzevir-liseuse.zip
mkdir -p build/zip/applications/koreader/plugins
cp -a koreader/plugins/elzevir.koplugin build/zip/applications/koreader/plugins/
(cd build/zip && zip -qrDX ../elzevir-liseuse.zip applications)
```

### Mises à jour amont

Aucune mise à jour amont ne s'applique sans mettre à jour `VERSIONS.md` et revalider le rendu **et les
entrées** sur l'émulateur (procédure complète dans §4 de `VERSIONS.md`).

