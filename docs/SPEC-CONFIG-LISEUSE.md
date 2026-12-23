# Spec — « Configurer Elzevir » sur la liseuse

Statut : **développée** (plugin KOReader), vérifiée sur émulateur ; reste à valider sur la Vivlio.

## Besoin

Configurer en une seule fenêtre KOReader le catalogue OPDS et la synchronisation de progression, sans parcourir
les menus ni recopier la clé de synchronisation.

## Livrable

Un **plugin KOReader** nommé « Elzevir », `koreader/plugins/elzevir.koplugin/` (`_meta.lua`, `main.lua`),
et [`README.fr.md`](README.fr.md) ; `install.sh` le copie avec les patches. Aucun changement serveur : les routes
`POST /api/auth/login`, `POST /api/auth/sync-key` et `POST /api/auth/logout` existent. Aucun fichier de KOReader
modifié.

Entrée de menu **Configurer Elzevir**, dans le menu Outils, depuis l'explorateur de fichiers comme en lecture.

## Fenêtre

Trois champs, **tous vides** à l'ouverture : Adresse, Identifiant, Mot de passe (masqué, affichable).
Boutons **Annuler** et **Configurer**.

- L'adresse accepte `elzevir.example` ou `https://elzevir.example/` : `https://` est ajouté si le protocole
  manque, la barre finale est retirée.
- Une adresse `http://` est acceptée après un avertissement : le mot de passe circulerait en clair.
- En cas d'échec, la saisie est conservée pour correction.

## Déroulement

Rien n'est modifié sur la liseuse tant que les étapes 1 à 3 n'ont pas réussi.

1. Wi-Fi : activé au besoin par le mécanisme de KOReader.
2. **Connexion** à Elzevir. Messages distincts : serveur injoignable, identifiants refusés, trop d'essais,
   réponse qui n'est pas celle d'Elzevir.
3. **Confirmation** unique avant d'écrire : « La clé de synchronisation sera remplacée : les autres liseuses
   déjà configurées devront être reconfigurées. »
4. **Autres catalogues OPDS** : s'il en existe, les lister et demander « Supprimer les autres catalogues
   OPDS ? » — **Garder** ou **Supprimer**. Aucune question s'il n'y en a pas. Fermer la question vaut Garder.
5. **Sauvegarde** de `settings/opds.lua` en `opds.lua.avant-elzevir` avant toute écriture. Une sauvegarde
   existante n'est pas écrasée.
6. **Catalogue** « Elzevir » : `<adresse>/opds/recent`, identifiant, mot de passe, synchronisation du catalogue
   activée. S'il existe déjà (même adresse ou même chemin `/opds/recent` sous le titre « Elzevir »), il est mis
   à jour, pas dupliqué.
7. **Dossier de synchronisation** : conservé s'il est défini, sinon le dossier d'accueil de KOReader.
8. **Clé** : générée par la liseuse (`/api/auth/sync-key`), jamais affichée.
9. **Progression** (`kosync`) : serveur personnalisé = l'adresse, identifiant, MD5 de la clé, correspondance
   Binary, synchronisation automatique. Celle-ci exige « Action quand le Wi-Fi est coupé » sur « activer » :
   le réglage est modifié et cela est annoncé dans le bilan.
10. **Déconnexion** de la session ouverte à l'étape 2, y compris après un échec.
11. **Bilan** : ce qui a réussi, ce qui a échoué, le dossier de synchronisation retenu.

## Règles

- Les réglages sont écrits de façon à ne pas être écrasés par un plugin OPDS ou kosync déjà chargé en mémoire,
  et sont effectifs sans redémarrage (à défaut, le bilan le demande).
- Le mot de passe est enregistré en clair dans la configuration OPDS, comme à la saisie manuelle. Il ne figure
  ni dans `crash.log` ni ailleurs.
- Aucune vérification TLS n'est désactivée.
- API KOReader absente, ou plugin OPDS ou kosync désactivé : une ligne dans `crash.log`, pas d'entrée de menu,
  KOReader fonctionne normalement.
- Le plugin s'active et se désactive dans la gestion des modules d'extension de KOReader ; le désactiver ne retire
  pas les réglages déjà écrits.

## Vérifications (émulateur v2026.07.1, serveur local)

- Liseuse vierge : après la fenêtre, synchro forcée → les livres cochés arrivent ; lecture → la progression
  remonte dans Elzevir.
- Garder et Supprimer ; liste sans autre catalogue ; second passage sans doublon.
- Mauvais mot de passe, serveur injoignable, coupure entre les étapes : aucune perte de catalogue, message
  clair, saisie conservée.
- Redémarrage de KOReader : réglages toujours là.
- Depuis l'explorateur et pendant la lecture.
- Désactivation puis réactivation du plugin.
- `crash.log` sans erreur et sans mot de passe ni clé.

À confirmer sur la Vivlio : clavier, activation du Wi-Fi, certificat HTTPS.

## Hors périmètre

Plusieurs comptes Elzevir, réglages d'affichage (barres), installation du plugin et des patches eux-mêmes, onglet
Synchroniser de SimpleUI.
