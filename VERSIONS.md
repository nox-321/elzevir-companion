# Versions figées — liseuse (Vivlio InkPad 4)

Tout ce qui tourne sur la liseuse est **épinglé ici**. Aucune mise à jour n'est appliquée sans mettre ce
tableau à jour et revalider les patches.

Dernière validation : **2026-12-23**, sur émulateur Linux x86_64 (1404×1872). Sur l'appareil réel (`PBInkPad4`), seul
SimpleUI `b931143` a été validé (cf. §5).

---

## 1. Composants

| Composant | Version figée | Source | Licence |
|---|---|---|---|
| **KOReader** | `v2026.07.1` | release GitHub `koreader/koreader` (asset `koreader-pocketbook-v2026.07.1.zip`) | AGPL-3.0 |
| ↳ empreinte de l'archive | `sha256:e8c97dde98678df163913233f4582bb9ae2c5876f246c397a966dde15a482fcb` (38 Mo) | — | — |
| **SimpleUI** | commit `cdb3a87` (2026-12-23) — « feat(library): rafraîchir la bibliothèque (action + hook OPDS) » | **fork** `nox-321/simpleui.koplugin` (amont : `doctorhetfield-cmd/simpleui.koplugin`) | GPL-3.0 |
| **Patches Elzevir** | voir §3 | ce dépôt, `device/koreader/patches/` | AGPL-3.0 (compatibles) |
| Firmware liseuse | `V743g.6.11.2419` (PocketBook 611) | Vivlio | propriétaire |

## 2. Pourquoi KOReader n'est pas copié dans ce dépôt

Le dépôt KOReader pèse **74 Mo** et nous **ne modifions aucun fichier du cœur** : tout notre travail est
fait de patches utilisateur, chargés par le mécanisme officiel `patches/`. Copier la source ici
n'apporterait aucune garantie supplémentaire et alourdirait chaque clone.

Le gel est donc **déclaratif et vérifiable** : version exacte + empreinte SHA-256 de l'archive officielle,
contrôlée par `device/install.sh`. Si un jour nous devons modifier le cœur de KOReader, on ajoutera un
sous-module :

```sh
git submodule add https://github.com/nox-321/koreader device/upstream/koreader
git -C device/upstream/koreader checkout v2026.07.1
```

**SimpleUI, lui, est un sous-module** précisément parce que nous allons le modifier :
`device/upstream/simpleui.koplugin` → fork `nox-321`, commit figé.

## 3. Patches Elzevir

| Fichier | Rôle | Dépendances internes KOReader |
|---|---|---|
| `2-elzevir-topbar.lua` | barre haute : titre centré + heure à droite, sans trait | `ReaderUI:init`, `ReaderView:paintTo`, `Device.screen`, `UIManager:setDirty`, `CreDocument:setPageMargins` |
| `2-elzevir-sync.lua` | action « Synchroniser » (synchro OPDS forcée) proposée dans les onglets de SimpleUI | `PluginLoader:loadPlugins`, `NetworkMgr:runWhenConnected`, `Trapper` ; OPDS : `loadSettings`, `fetchFeed`, `fillPendingSyncs`, `downloadPendingSyncs`, `pending_syncs` ; SimpleUI : `QA.register`, `refreshLibrary` |
| plugin `elzevir.koplugin` | « Configurer Elzevir » : catalogue OPDS et progression en une fenêtre | `PluginLoader.enabled_plugins`, `NetworkMgr:runWhenConnected`, `Trapper` ; OPDS : `loadSettings`, `servers`, `pending_syncs` ; kosync : `settings_obj`, `default_settings`, `registerEvents`, `getProgress`, `KOSyncQueue` |

Règle : chaque patch doit **au moins** être chargé sans erreur et laisser les entrées fonctionnelles
(tap → menu). Un patch qui bloque les entrées est un bug bloquant (déjà arrivé une fois, cf. README).

## 4. Procédure de mise à jour

1. Choisir la nouvelle version amont (KOReader et/ou SimpleUI) et **lire les notes de version**.
2. Mettre à jour le tableau §1 (tag, commit, empreinte).
3. Pour SimpleUI : `git -C device/upstream/simpleui.koplugin fetch && git checkout <commit>` puis commiter le
   nouveau pointeur de sous-module.
4. Rejouer `device/install.sh` et **tester sur l'émulateur** (`koreader-linux-x86_64`) :
   rendu de la barre haute, **entrées fonctionnelles**, ouverture d'un catalogue OPDS.
5. Seulement ensuite : copier sur la liseuse et cocher la case « validé » ci-dessous.

## 5. Journal de validation

| Date | KOReader | SimpleUI | Résultat |
|---|---|---|---|
| 2026-12-23 | v2026.07.1 | b931143 | ✅ barre haute (rendu + entrées), OPDS (401/200, synchro `/opds/recent`, 4 téléchargements), flag « Synchroniser » |
| 2026-12-23 | v2026.07.1 | cdb3a87 | ✅ émulateur seul (1404×1872) : barre haute (marge réelle, réglages, rotation, entrées), action « Synchroniser » (ajout, redémarrage, téléchargement, erreurs, entrées). ⏳ à valider sur l'appareil |
| 2026-12-23 | v2026.07.1 | cdb3a87 | ⚠ émulateur seul : la bibliothèque se redessine après l'onglet « Synchroniser », l'action « Refresh Library » et un téléchargement à l'unité, **pas après la synchro native du catalogue OPDS** (idem avec b931143, où l'onglet ne rafraîchissait pas non plus) ; cf. `docs/ETAT.md` §8.1 |
