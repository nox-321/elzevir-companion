# Versions figées — liseuse (Vivlio InkPad 4)

Tout ce qui tourne sur la liseuse est **épinglé ici**. Aucune mise à jour n'est appliquée sans mettre ce
tableau à jour et revalider le plugin.

Dernière validation : **2026-12-28**, sur émulateur Linux x86_64 (1404×1872). Sur l'appareil réel (`PBInkPad4`), seul
SimpleUI `b931143` a été validé (cf. §5).

---

## 1. Composants

| Composant | Version figée | Source | Licence |
|---|---|---|---|
| **KOReader** | `v2026.07.1` | release GitHub `koreader/koreader` (asset `koreader-pocketbook-v2026.07.1.zip`) | AGPL-3.0 |
| ↳ empreinte de l'archive | `sha256:e8c97dde98678df163913233f4582bb9ae2c5876f246c397a966dde15a482fcb` (38 Mo) | — | — |
| **SimpleUI** | commit `b931143` (2026-12-22) — « fix(focus): let the D-pad enter the bar again after other code closes the bridge » | dépôt officiel `doctorhetfield-cmd/simpleui.koplugin`, non modifié | GPL-3.0 |
| **Plugin Elzevir** | `1.6.0` (cf. §3) | ce dépôt, `koreader/plugins/elzevir.koplugin/` | AGPL-3.0 (compatible) |
| Firmware liseuse | `V743g.6.11.2419` (PocketBook 611) | Vivlio | propriétaire |

## 2. Pourquoi KOReader n'est pas copié dans ce dépôt

Le dépôt KOReader pèse **74 Mo** et nous **ne modifions aucun fichier du cœur** : tout notre travail est
fait dans un plugin, chargé par le mécanisme officiel `plugins/`. Copier la source ici
n'apporterait aucune garantie supplémentaire et alourdirait chaque clone.

Le gel est donc **déclaratif et vérifiable** : version exacte + empreinte SHA-256 de l'archive officielle,
contrôlée par `./install.sh`. Si un jour nous devons modifier le cœur de KOReader, on ajoutera un
sous-module :

```sh
git submodule add https://github.com/nox-321/koreader upstream/koreader
git -C upstream/koreader checkout v2026.07.1
```

**SimpleUI, lui, est un sous-module** : `upstream/simpleui.koplugin` → dépôt officiel `doctorhetfield-cmd`, commit figé.
Il ne publie pas d'archive à ce commit, et nous ne le modifions pas. Le fork `nox-321` (un seul commit, `cdb3a87`,
rafraîchissement de la bibliothèque) est abandonné depuis le 2026-12-24 : le plugin Elzevir s'en charge.

## 3. Plugin Elzevir

Les anciens patchs `2-elzevir-topbar.lua` et `2-elzevir-sync.lua` y sont intégrés ; il n'y a plus de patch à copier.

| Fonction | Fichier | Dépendances internes |
|---|---|---|
| Fenêtre de réglages | `elzevirwindow.lua`, `elzevirblocks.lua`, `elzevirdraw.lua`, `elzevirdialog.lua`, `elzevirpages.lua`, `elzevirreadingpages.lua`, `main.lua` | `InputContainer`, `GestureRange`, `Device.input.group`, événement `SetRotationMode` ; `ImageWidget`, `TextBoxWidget`, `TextWidget`, `Font` ; `InputDialog` ; `PathChooser` |
| Configuration, association par un code | `elzevirsetup.lua`, `elzevirpair.lua` | `PluginLoader.enabled_plugins` ; OPDS : `loadSettings`, `servers`, `pending_syncs` ; kosync : `settings_obj`, `default_settings`, `registerEvents`, `getProgress`, `KOSyncQueue` |
| « Synchroniser » (menu et onglet de SimpleUI) | `elzevirsync.lua`, `elzevirhistory.lua`, `elzevirignored.lua` | `PluginLoader:createPluginInstance` ; OPDS : `loadSettings`, `servers`, `pending_syncs`, `updated` ; SimpleUI : `QA.register` |
| Réglages depuis un geste ou l'accueil de SimpleUI | `elzevirhome.lua` | `Dispatcher:registerAction` ; SimpleUI : `QA.register`, `QA.isRegistered`, `infra/sui_layout` (`load`, `save`, `entryId`, `pageRows`), `modules/sui_moduleregistry` (`get`, `baseId`, `createInstance`), `modules/sui_module_quick_actions` (`maxItems`), `infra/sui_store` ; réglages `simpleui_hs_qa_*_items` et `simpleui_hs_*_items`. Hauteur d'une page (à défaut, bouton sur une page de plus) : `getHeight` des modules, `infra/sui_config` (`getModuleGapPx`), `infra/sui_core` (`getContentHeight`, `getInnerW`, `isLandscape`, `MOD_GAP`), `features/sui_module_chrome` (`resolve`, `boxInset`), `engines/sui_section_label` (`describe`, `height`) |
| Synchronisation automatique | `elzevirauto.lua`, `elzevirdownload.lua` | événements `Suspend` et `Resume`, `Device.exit` ; OPDS : module `opdsbrowser` (`fillPendingSyncs`, `fetchFeed`, `downloadFile`, `pending_syncs`), `opds_settings` ; `socketutil`, `ffi/util` : `fsyncOpenedFile` |
| Reprise des CBZ coupés | `elzevirpartial.lua` | `socket.http` : `create`, `schemes`, `PROXY`, et la lecture ligne à ligne des en-têtes par `receive` ; `ffi/MD5` : `sumFile` ; `ffi/util` : `fsyncOpenedFile` ; `LuaSettings` |
| Rangement des livres reçus, sans doublon | `elzevirplace.lua`, `elzevirzip.lua` | OPDS : nom `file` et adresse `url` de `pending_syncs` ; `DocSettings` : `findSidecarFile`, `getSidecarDir`, `openSettingsFile`, clé `partial_md5_checksum` ; `BookInfoManager:deleteBookInfo` (dans `elzevirlibrary.lua`) ; `ffi/util` : `realpath` ; `ReaderUI.instance` |
| Connexion pour une action de l'utilisateur | `elzevirconnect.lua` | `NetworkMgr` : `runWhenConnected`, `isConnected`, `toggleWifiOn` (enveloppée), `pending_connection`, `pending_connectivity_check` ; `UIManager._window_stack` ; réglage `wifi_enable_action` ; texte « Error connecting to the network » |
| Accusés de réception | `elzevirreceipt.lua` | `util.partialMD5` ; `LuaSettings` |
| Wi-Fi silencieux (PocketBook) | `elzevirwifi.lua` | `ffi/inkview` : `WiFiPower`, `NetDisconnect`, `NetMgrPing` ; système : `/ebrmain/bin/netagent` (`net on`, `connect_silent`, `wifi off`, non documentés), `/sys/class/net/eth0/flags` ; `NetworkMgr` : `runWhen…`, `willRerunWhen…`, `goOnlineToRun`, `beforeWifiAction`, `enableWifi`, `disableWifi`, `pending_connection` |
| Rafraîchissement de la bibliothèque | `elzevirlibrary.lua` | OPDS : `downloadFile`, `downloadPendingSyncs`, `downloadDownloadList` ; `FileManager:onRefresh`, `Dispatcher:registerAction`, événement `BookMetadataChanged`, `BookInfoManager:setBookInfoProperties` ; SimpleUI : `sui_library_scan` (`invalidate`, `invalidateTextMeta`), `sui_screen_engine` (`knownScreenIds`, `refreshScreen`, `markAllStale`) |
| Identité de la liseuse | `elzevirdevice.lua` | `Device.model`, `ffi/sha2`, `random` ; `/dev/urandom` |
| Travail en arrière-plan | `elzevirtask.lua` | `ffi/util` : `runInSubProcess`, `isSubProcessDone`, `terminateSubProcess`, `getNonBlockingReadSize`, `readAllFromFD`, `writeToFD` ; `UIManager:preventStandby` |
| Inventaire | `elzevirinventory.lua` | `util.partialMD5` ; `json.util.InitArray` ; OPDS : `opds_settings.sync_dir` |
| Notes et avis | `elzevirreviews.lua` | `DocSettings.openSettingsFile`, clé `summary` (`rating`, `note`) ; `ReaderUI.instance.doc_settings` |
| Surlignages et temps de lecture | `elzevirreading.lua`, `elzevirhighlights.lua`, `elzevirstatistics.lua` | `DocSettings` : `getSidecarDir`, `getSidecarFilename`, `openSettingsFile`, `isHashLocationEnabled`, clé `annotations` (`drawer`, `text`, `note`, `chapter`, `pageref`, `pageno`, `datetime`) ; `ReaderUI.instance.annotation.annotations` ; `settings/statistics.sqlite3` : tables `book` et `page_stat_data` ; réglages `statistics.is_enabled` et `plugins_disabled` ; `lua-ljsqlite3` |
| Polices | `elzevirfonts.lua` | `fontlist` : `fontdir`, `fontlist`, `fontinfo`, `_readList` ; `libs/libkoreader-cre` : `registerFont`, `getFontFaces`, `setSkipTearDown`, `newDocView` ; `CreDocument` : `engineInit`, `default_font`, `setFontFace` ; `ReaderFont.font_face`, réglage `cre_font` ; `ffi/freetype` : `newFaceSize` ; `util.findFiles` ; `UIManager:askForRestart` ; `Version:getCurrentRevision` ; `ffi/sha2` |
| Fiches des bandes dessinées | `elzevircards.lua`, `elzevircomicinfo.lua` | `DocSettings` : `findCustomMetadataFile`, `openSettingsFile`, `flushCustomMetadata`, `findSidecarFile`, `getSidecarDir` ; `ffi/zlib_h`, `ffi.loadlib` ; `util` : `unicodeCodepointToUtf8`, `tableDeepCopy` |
| Formats (EPUB, CBZ) et leurs limites | `elzevirformats.lua` | aucune |
| Envoi des livres | `elzevirimport.lua`, `elzevirtitles.lua`, `elzevirupload.lua`, `elzevirnet.lua` | `socket.http` : `step` ; `DocSettings` : `findCustomMetadataFile`, `findSidecarFile`, `openSettingsFile`, clés `custom_props` et `doc_props` ; `ffi/util.strcoll` |
| Geste qui masque les barres | `elzevirgestures.lua` | plugin « Gestes » : `ui.gestures`, `data.gesture_reader`, `updated`, `onFlushSettings`, noms des gestes ; `Dispatcher` : `menuTextFunc`, `_removeFromOrder` ; `G_defaults` : `DTAP_ZONE_*` ; réglage `ignore_hold_corners` |
| Barres de lecture | `elzevirbars.lua`, `elzevirbaritems.lua`, `elzevirbarlayout.lua`, `elzevirpresets.lua`, `elzevirpreview.lua` | Méthodes remplacées sur les objets du livre ouvert, jamais sur les classes : `CreDocument` : `setPageMargins`, `setStatusLineProp` ; `ReaderFooter` : `getHeight`, `applyFooterMode`, `_updateFooterText`, `paintTo`, `TapFooter`, `onHoldFooter`, `onToggleFooterMode` ; `ReaderCoptListener:updateHeader` ; `ReaderDogear:updateDogearOffset` ; `ReaderThumbnail:_getPageImage`. Aussi `ReaderView` : `registerViewModule`, `view_modules`, `footer_visible` ; `ReaderTypeset.unscaled_margins` ; `ReaderStatistics:getTimeForPages` ; événements `ShowMenu`, `ShowConfigMenu`, `ShowSkimtoDialog`, `GotoViewRel`, `SetPageMargins`, `SetDimensions` ; `Dispatcher:registerAction` |
| Mode simple | `elzevirmenu.lua` | `MenuSorter`, `settings/*_menu_order.lua` |
| Nouvelle version signalée | `elzevirnotice.lua`, `elzevirhome.lua` | `TouchMenu` : `text_func`, `font_func`, liste et `icon` d'un onglet relues à chaque ouverture ; `nerdfonts/symbols.ttf` (U+F06A) ; SimpleUI : `get_icon` de `QA.register`, `sui_bottombar.refreshActionStates`, `sui_screen_engine.syncActionStates` |
| Sauvegarde des réglages | `elzevirbackup.lua`, `elzevirsettings.lua` | `G_reader_settings`, SimpleUI : `infra/sui_store` |
| Retrait des anciens patchs | `elzevirpatches.lua` | `userpatch.execution_status` |
| Test de connexion, journal | `elzevircheck.lua`, `elzevirjournal.lua` | `util.diskUsage` ; `crash.log` dans `DataStorage:getDataDir()` |
| Mise à jour du module | `elzevirupdate.lua`, `elzevirnews.lua`, `elzevirhttps.lua` | `ssl` (LuaSec), `socket.http` : `create` ; `data/ca-bundle.crt` ; `ffi/archiver`, `ffi/sha2` ; `ffi/util` : `fsyncOpenedFile`, `fsyncDirectory` ; dossiers en `.koplugin` seuls chargés par `PluginLoader` |
| Traductions | `elzevirlang.lua`, `elzevirlocales/` | réglage `language`, `gettext.current_lang` |

Règle : le plugin doit **au moins** se charger sans erreur et laisser les entrées fonctionnelles (tap → menu). Une
barre qui bloque les entrées est un bug bloquant (déjà arrivé une fois, cf. [`docs/README.fr.md`](docs/README.fr.md)).

## 4. Procédure de mise à jour

1. Choisir la nouvelle version amont (KOReader et/ou SimpleUI) et **lire les notes de version**.
2. Mettre à jour le tableau §1 (tag, commit, empreinte).
3. Pour SimpleUI : `git -C upstream/simpleui.koplugin fetch`, puis `git -C upstream/simpleui.koplugin checkout <commit>`, et commiter le
   nouveau pointeur de sous-module.
4. Rejouer `./install.sh` et **tester sur l'émulateur** (`koreader-linux-x86_64`) :
   rendu des barres de lecture et retour à celles de KOReader, **entrées fonctionnelles**, ouverture d'un catalogue OPDS, bibliothèque et accueil à jour après une synchro native.
   Refaire aussi la preuve des certificats ([`docs/MISE-A-JOUR.md`](docs/MISE-A-JOUR.md)) si LuaSec, LibreSSL ou `ca-bundle.crt` ont changé.
5. Seulement ensuite : copier sur la liseuse et cocher la case « validé » ci-dessous.

## 5. Journal de validation

| Date | KOReader | SimpleUI | Résultat |
|---|---|---|---|
| 2026-12-23 | v2026.07.1 | b931143 | ✅ barre haute (rendu + entrées), OPDS (401/200, synchro `/opds/recent`, 4 téléchargements), flag « Synchroniser » |
| 2026-12-23 | v2026.07.1 | cdb3a87 | ✅ émulateur seul (1404×1872) : barre haute (marge réelle, réglages, rotation, entrées), action « Synchroniser » (ajout, redémarrage, téléchargement, erreurs, entrées). ⏳ à valider sur l'appareil |
| 2026-12-23 | v2026.07.1 | cdb3a87 | ✅ émulateur seul : patchs intégrés au plugin. Onglet « Synchroniser » conservé (redémarrages, lecteur ↔ bibliothèque, téléchargement), barre du haut identique au pixel près à celle du patch, retrait des anciens patchs, mode simple, sauvegarde et restauration. ⏳ à valider sur l'appareil |
| 2026-12-23 | v2026.07.1 | cdb3a87 | ⚠ émulateur seul : la bibliothèque se redessine après l'onglet « Synchroniser », l'action « Refresh Library » et un téléchargement à l'unité, **pas après la synchro native du catalogue OPDS** (idem avec b931143, où l'onglet ne rafraîchissait pas non plus) ; cf. [`docs/NOTES.md`](docs/NOTES.md) §1 |
| 2026-12-23 | v2026.07.1 | cdb3a87 | ✅ émulateur seul, faux serveur : inventaire envoyé après « Synchroniser » (téléchargement, à jour ; interruption réelle sans SimpleUI seulement, cf. [`docs/NOTES.md`](docs/NOTES.md) §3) et depuis le menu ; empreinte identique à celle de la progression. ⏳ à valider sur l'appareil |
| 2026-12-24 | v2026.07.1 | cdb3a87 | ✅ émulateur seul : envoi des livres absents du serveur, contre un faux serveur (refus, coupures, interruption, 95 Mo) et contre le serveur Elzevir (ajout, déjà présent, supprimé, EPUB illisible, deux comptes). ⏳ à valider sur l'appareil : Wi-Fi, HTTPS, mémoire |
| 2026-12-24 | v2026.07.1 | b931143 | ✅ émulateur seul, serveur Elzevir : passage du fork `cdb3a87` à la version officielle avec les mêmes réglages (onglet « Synchroniser » conservé, redémarrages compris ; barre du haut affichée) ; bibliothèque et accueil à jour après « Synchroniser », la synchro native, la liste de téléchargements, un téléchargement à l'unité, le geste et une synchro lancée en lecture. Fork laissé en place : rien en double. ⏳ à valider sur l'appareil |
| 2026-12-24 | v2026.07.1 | — | ✅ émulateur seul, sans SimpleUI, contre un faux serveur et le serveur Elzevir avant et après la migration `013_devices.sql` : nom à la configuration et au menu (complet et simple), envoi refait sans identité sur un serveur ancien, reprise des données anciennes, deux liseuses du même modèle, renommage sans doublon, restauration depuis le même modèle et depuis un autre. ⏳ à valider sur l'appareil |
| 2026-12-24 | v2026.07.1 | — | ✅ émulateur seul, sans SimpleUI, contre le serveur Elzevir : livres supprimés remis depuis la liseuse (corbeille, purge, seuls ou avec des livres absents, ignorés, annulation) ; pas de bouton avec un serveur plus ancien. ⏳ à valider sur l'appareil |
| 2026-12-24 | v2026.07.1 | — | ✅ émulateur seul, sans SimpleUI, contre un faux GitHub : certificats et redirections refusés comme prévu, mise à jour, coupure, archive piégée, annulation, retour dans les deux sens, menus complet et simple ; détail dans [`docs/MISE-A-JOUR.md`](docs/MISE-A-JOUR.md). ⏳ à valider sur l'appareil : le vrai GitHub, un faux certificat, l'échange des dossiers |
| 2026-12-24 | v2026.07.1 | b931143 | ✅ émulateur seul, faux serveur et **Wi-Fi simulé** : synchronisation automatique (chaque déclencheur, combinés, options désactivées ; aucun réseau connu, Wi-Fi déjà allumé, action manuelle pendant la connexion et le téléchargement, veille, fermeture, coupures, radio qui ne s'éteint pas), sous-menus complets et simples, avec SimpleUI et WifiIndicator. ⏳ à valider sur l'appareil : tout le Wi-Fi, la veille ; liste dans [`docs/NOTES.md`](docs/NOTES.md) § 4 |
| 2026-12-24 | v2026.07.1 | b931143 | ✅ émulateur seul, serveur Elzevir local derrière un relais qui coupe la connexion : accusés de réception (1.1.1). « Synchroniser maintenant » et synchronisation automatique, fin d'un petit livre perdue, accusé perdu avant ou après le serveur, interruption par un appui, fichier déjà présent, livre effacé ou corrigé avant l'accusé, serveur antérieur ; onglet « Synchroniser » de SimpleUI. ⏳ à valider sur l'appareil |
| 2026-12-24 | v2026.07.1 | — | ✅ émulateur seul, sans SimpleUI, serveur Elzevir local (CBZ acceptés, puis serveur antérieur) à travers un relais limité à 4 Mo/s : CBZ (1.2.0), dont un de 298 Mo. Synchronisation manuelle (HTTP) et automatique (HTTPS), envoi (HTTPS), au-delà de 60 secondes ; interruption et reprise ; accusés, inventaire ; CBR, archive sans image et fichier trop gros ; lecture, progression dans les deux sens, menus simples. ⏳ à valider sur l'appareil ([`docs/NOTES.md`](docs/NOTES.md) § 4) |
| 2026-12-24 | v2026.07.1 | b931143 | ✅ émulateur seul, serveur Elzevir local : fiches des CBZ (1.2.0). Bibliothèque, onglet Séries et accueil de SimpleUI, explorateur de KOReader sans SimpleUI, « Informations sur le livre » ; CBZ déjà présent, synchronisation manuelle (accueil ouvert, pendant la lecture) et automatique, livre corrigé puis renvoyé, titre modifié à la main, archive abîmée. ⏳ à valider sur l'appareil ([`docs/NOTES.md`](docs/NOTES.md) § 4) |
| 2026-12-24 | v2026.07.1 | b931143 | ✅ émulateur seul, serveur Elzevir local, avec et sans SimpleUI : livre corrigé puis renvoyé (1.2.1). EPUB et CBZ, synchronisation manuelle et automatique : un seul fichier, page, annotations, fiche et progression sur le serveur conservées, titre à jour dans la bibliothèque ; livre ouvert ; homonymes ; livre d'avant la 1.2.1 et EPUB déplacé ; serveur réinstallé (identifiants réutilisés), autre compte, `.sdr` d'un livre disparu ; serveur antérieur. ⏳ à valider sur l'appareil ([`docs/NOTES.md`](docs/NOTES.md) § 4) |
| 2026-12-24 | v2026.07.1 | b931143 | ✅ émulateur seul, **Wi-Fi simulé** et faux GitHub, sans SimpleUI, avec, puis avec WifiIndicator : action demandée sans connexion (1.2.1). Connexion déjà en cours, échec, refus, réussite, annulation ; synchronisation automatique silencieuse ; mise à jour depuis la 1.2.0 et retour (sans SimpleUI). ⏳ à valider sur l'appareil |
| 2026-12-24 | v2026.07.1 | b931143 | ✅ émulateur seul, sans SimpleUI, serveur Elzevir local derrière un mandataire qui coupe : reprise d'un CBZ de 60 Mo (1.2.1). Connexion coupée, « Annuler », arrêt d'une synchronisation automatique, puis reprise ; fichier final identique à celui du serveur ; livre corrigé entre-temps, décoché entre-temps ; HTTP et HTTPS ; serveur antérieur (repart du début). ⏳ à valider sur l'appareil |
| 2026-12-24 | v2026.07.1 | — | ✅ émulateur seul, sans SimpleUI, serveur Elzevir local : surlignages, notes et temps de lecture (1.2.1). Livre ouvert et fermé, signet ignoré, effacement, livre retiré, deux liseuses, statistiques désactivées, rien de renvoyé sans changement, serveur antérieur ; totaux identiques à ceux de la base, fichiers de KOReader inchangés. Historique fictif de deux ans. ⏳ à valider sur l'appareil |
| 2026-12-27 | v2026.07.1 | — | ✅ émulateur seul, sans SimpleUI, serveur Elzevir local : polices (1.4.2). TrueType et OpenType ajoutées livre ouvert, appliquées sans redémarrer ; retrait d'une police utilisée, puis redémarrage ; fichier remplacé à la main ; polices abîmées ; réglage décoché ; synchronisation automatique muette ; serveur antérieur. 460 polices abîmées exprès : 112 refusées, KOReader démarre et ouvre un livre avec les autres. ⏳ à valider sur l'appareil ([`docs/NOTES.md`](docs/NOTES.md) § 4) |
| 2026-12-27 | v2026.07.1 | b931143 | ✅ émulateur seul, sans SimpleUI puis avec : barres de lecture (1.4.2). Marges, rotation, police, défilement ; gestes, options désactivées comprises ; minute ; erreur provoquée ; PDF et CBZ. Barres désactivées ou module retiré : page identique au pixel près à celle de KOReader seul, réglages de KOReader inchangés. Sans SimpleUI : ancien patch encore présent puis retiré, mise à jour depuis la 1.2.1 et retour, copie manuelle par-dessus la 1.2.1, sauvegarde et restauration. ⏳ à valider sur l'appareil ([`docs/NOTES.md`](docs/NOTES.md) § 4) |
| 2026-12-28 | v2026.07.1 | — | ✅ émulateur seul, sans SimpleUI, serveur Elzevir local : synchronisation automatique dans la sauvegarde (1.4.3). Aller-retour, redémarrage compris : choix rétablis, départ au démarrage ; valeurs falsifiées écartées. ⏳ à valider sur l'appareil |
| 2026-12-28 | v2026.07.1 | b931143 | ✅ émulateur seul, sans SimpleUI puis avec, serveur Elzevir 1.5.0 local : fenêtre de réglages, association et nouveautés (1.5.0). Toutes les pages, en français et en anglais, en 1404×1872 et 1072×1448 : aucun texte coupé, contrôles touchés à l'écran. Association confirmée, expirée, accès retiré puis associé de nouveau ; mot de passe ; synchronisation avec avancement, interruption, reprise, serveur éteint ; envoi, livres ignorés et supprimés ; polices reçues et retirées ; sauvegarde nommée et épinglée, restaurée ; mode simple aller et retour. Mise à jour et retour : échange des dossiers, version factice. Wi-Fi sans la liste des réseaux du système : tests Lua simulés seulement, pas l'émulateur. ⏳ à valider sur l'appareil ([`docs/NOTES.md`](docs/NOTES.md) § 4) |
| 2026-12-28 | v2026.07.1 | b931143 | ✅ émulateur seul, avec puis sans SimpleUI, serveur Elzevir 1.5.1 local : icône et bouton d'accueil (1.5.1). Onglet du mode simple, fenêtre et accueil, de jour et en mode nuit, 1404×1872 (onglet aussi en 1072×1448) ; « Ajouter à l'accueil », ouverture depuis l'accueil et retour, redémarrage ; sauvegarde sans puis avec le bouton, restauration de l'une puis de l'autre ; geste dans la bibliothèque et en lecture. ⏳ à valider sur l'appareil |
| 2026-12-28 | v2026.07.1 | b931143 | ✅ émulateur seul, avec puis sans SimpleUI, faux serveur et fausse version plus récente : mise à jour signalée (1.5.2). Menus complet et simple, bibliothèque et lecture, accueil et barre du bas de SimpleUI, fenêtre ; jour et nuit, français et anglais, 1404×1872 et 1072×1448 (sans SimpleUI). Pastille apparue après une synchronisation manuelle et automatique, sans redémarrer ; retirée après l'installation et l'option désactivée ; de retour après « Revenir à la version ». Synchronisation automatique, serveur éteint puis rallumé : la recherche a lieu à la synchronisation suivante. ⏳ à valider sur l'appareil |
| 2026-12-28 | v2026.07.1 | — | ✅ émulateur seul, sans SimpleUI, serveur Elzevir 1.5.2 local : envoi ciblé, module inchangé, synchronisation manuelle et automatique. Trois KOReader sur le même compte, deux associés par un code et un au mot de passe (sans module, synchro du catalogue OPDS) : envoi à une liseuse et à toutes, livre ancien après un récent, renvoi du dernier pris, annulation, accès révoqué puis associé de nouveau, tome suivant, marque d'avant la migration ; rien de sauté ni de téléchargé deux fois. ⏳ à valider sur l'appareil |
| 2026-12-28 | v2026.07.1 | — | ✅ émulateur seul, sans SimpleUI, serveur Elzevir 1.6.0 local : corrections et identifiant (1.6.0). Deux KOReader (modules 1.6.0 et 1.5.2), 64 livres fabriqués. Corrections proposées, acceptées, ignorées, annulées, réglage coupé ; bibliothèque marquée, arrêtée en plein travail puis reprise : aucun livre retéléchargé, progression, surlignages et temps de lecture inchangés ; polices obfusquées affichées à l'identique ; sauvegarde restaurée. ⏳ à valider sur l'appareil |
| 2026-12-28 | v2026.07.1 | b931143 | ✅ émulateur seul, serveur Elzevir 1.6.0 local avant et après l'ajout de `/device/reviews` : geste des barres, éléments, envoi des livres, notes et avis (1.6.0). Contrôles touchés à l'écran : coin libre, coin pris (annulé, confirmé), appui long, glissement, « Aucun », redémarrage, sauvegarde et restauration ; éléments retirés, ajoutés, déplacés ; titres, « Tout cocher », envoi de 9 livres ; note et avis envoyés, modifiés sur le site, changés puis effacés sur la liseuse. Français ; pages en anglais, 1404×1872, 1072×1448 et paysage. ⏳ à valider sur l'appareil, gestes à deux doigts compris |
