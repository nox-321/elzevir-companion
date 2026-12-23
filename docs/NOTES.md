# Notes de travail — liseuse

Ce qui a été mesuré ou appris sur KOReader et SimpleUI, repris de l'état du projet Elzevir au moment où le plugin a eu
son propre dépôt. L'usage est décrit dans [`README.fr.md`](README.fr.md), les versions dans
[`VERSIONS.md`](../VERSIONS.md).

## 1. Rafraîchissement de la bibliothèque SimpleUI — à finir

**Problème** : après une synchro OPDS, les nouveaux fichiers arrivent sur la liseuse, mais la bibliothèque SimpleUI
affichée ne les montre pas.

Mesuré le 2026-12-23 sur KOReader `v2026.07.1` émulé, captures de l'écran sans repeinture forcée :

| Cas | fork `cdb3a87` | avec le correctif proposé |
|---|---|---|
| Action « Simple UI: Refresh Library » (fichier ajouté, puis supprimé) | ✅ la vue se redessine | inchangé |
| Onglet **Synchroniser** (notre plugin), bibliothèque affichée | ✅ | ✅ |
| Téléchargement d'un livre à l'unité dans le catalogue OPDS | ✅ | ✅ |
| **Synchro native** du catalogue OPDS (normale ou forcée) | ❌ **vue périmée**, même après un passage par l'accueil | ✅ |
| Accueil affiché, module « Nouveaux livres » | ❌ à jour seulement à la réouverture de l'accueil | ✅ |

**Cause** : la synchro native appelle `downloadFile` dans un **sous-processus** ; l'accroche de `cdb3a87` y rafraîchit
une copie, sans effet sur l'écran. L'accroche se réinstalle aussi à chaque ouverture ou fermeture d'un livre.

**Contournement** : l'onglet **Synchroniser**, ou l'action « Refresh Library » après une synchro native.

**Reste à faire** : appliquer le correctif au fork (`main.lua` seul, testé sur une copie, **pas commité**), puis mettre à
jour le pointeur du sous-module, `install.sh`, `install.ps1` et `VERSIONS.md`. Limite connue : « Télécharger des
copies » (doublons) n'est pas suivi d'un rafraîchissement.

## 2. Configuration manuelle de KOReader

« Configurer Elzevir » fait les trois premières lignes. Adresse d'exemple : `https://elzevir.example`.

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
| Sous-module | après un commit dans le fork, HEAD est détaché : `git checkout -B main` puis `git push origin main`, sinon le commit reste local. |

Les autres points internes au plugin sont dans [`README.fr.md`](README.fr.md), « Détails techniques ».

## 4. À valider sur la Vivlio

- Barre du haut : le tiers haut de l'écran restait vide (marge mal mesurée) ; corrigé, vérifié sur émulateur seulement.
- Le reste est listé dans [`README.fr.md`](README.fr.md), « Limites connues », et dans le journal de
  [`VERSIONS.md`](../VERSIONS.md) § 5.
