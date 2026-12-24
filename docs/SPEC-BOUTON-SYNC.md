# SPEC — Action « Synchroniser » dans la barre de navigation de SimpleUI

Développée comme patch utilisateur, intégrée depuis au plugin (`elzevirsync.lua`). SimpleUI (`upstream/**`) reste inchangé.

## Besoin

Lancer d'un appui la synchronisation **forcée** des catalogues OPDS, qui télécharge les livres cochés
« Synchroniser » dans Elzevir. L'action est **proposée** dans les onglets configurables de la barre : c'est
l'utilisateur qui la place. La barre n'est pas modifiée par le patch.

## Changements

- Nouveau patch `2-elzevir-sync.lua` (aujourd'hui `koreader/plugins/elzevir.koplugin/elzevirsync.lua`).
- Il enregistre l'action par `QA.register` (`features/sui_quickactions.lua`) : `id = "elzevir_sync"`,
  libellé « Synchroniser », icône fournie par SimpleUI ou KOReader.
- L'appui fait ce que fait « Force sync all catalogs » (`opds.koplugin`), après connexion au réseau
  (`NetworkMgr:runWhenConnected`).
- [`README.fr.md`](README.fr.md) (installation, ajout de l'action à la barre) et [`VERSIONS.md`](../VERSIONS.md) §3.

## Exigences

- L'action apparaît dans le choix des onglets de SimpleUI et **reste en place après un redémarrage** :
  `Config.loadTabConfig` et les nettoyages de `simpleui_bar_tabs` écartent un identifiant non encore
  enregistré. L'enregistrement doit précéder leur première lecture.
- Sans SimpleUI, sans plugin OPDS ou avec une version incompatible : aucune erreur au démarrage, une ligne de
  journal.
- Dossier de synchro absent ou aucun catalogue coché : message clair, pas d'erreur.
- Hors réseau : comportement standard de KOReader.
- Fonctionne depuis l'accueil. Entrées (tap, menu) intactes après la synchro.

## Comportement à connaître

- La synchro forcée écrase sans demander un fichier déjà présent ; le livre est alors décoché
  ([`SPEC-ENVOI.md`](https://github.com/nox-321/elzevir-server/blob/main/docs/SPEC-ENVOI.md), côté serveur).
- 50 fichiers au plus par synchro (réglage KOReader).
- La barre de SimpleUI accepte 6 onglets (4 avec la pagination dans la barre).

## Vérification (émulateur, SimpleUI)

Action proposée et ajoutable ; présente après redémarrage ; appui → seuls les livres cochés sont téléchargés,
puis décochés ; second appui → aucun téléchargement ; serveur injoignable ; sans dossier de synchro.
