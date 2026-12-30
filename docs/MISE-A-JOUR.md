# Releases et mise à jour du module

Besoin et règles : [`SPEC-MAJ-MODULE.md`](SPEC-MAJ-MODULE.md). Usage sur la liseuse : [`README.fr.md`](README.fr.md) § 2.

## Publier une version

1. Mettre `version = "X.Y.Z"` dans `koreader/plugins/elzevir.koplugin/_meta.lua` (garder cette forme : elle est lue sans exécuter le fichier).
2. Ajouter une section `## X.Y.Z` à [`CHANGELOG.md`](../CHANGELOG.md). La liseuse en montre les 12 premières lignes, 600 octets au plus : du texte simple, l'essentiel d'abord. Ajouter la même section, traduite, à [`CHANGELOG.fr.md`](../CHANGELOG.fr.md) : elle est publiée à part (`notes-fr.md`) et montrée quand le module est en français. Sans elle, le run affiche un avertissement et la liseuse montre l'anglais. Le texte de la release reste en anglais : les modules jusqu'à 1.6.1 n'affichent que lui.
3. Valider sur l'émulateur puis sur la liseuse, compléter le journal de [`VERSIONS.md`](../VERSIONS.md), commiter.
4. Pousser sur `main`.
5. Sur GitHub, onglet Actions, ouvrir le run « Release » en attente : **Review deployments**, cocher `release`, **Approve and deploy**. Les notes et l'empreinte sont dans le résumé du run.

Ne pas créer le tag à la main : `.github/workflows/release.yml` contrôle la version et le journal, construit `elzevir-koplugin-X.Y.Z.zip` (le seul dossier `elzevir.koplugin`) et son `.sha256`, lance les tests, attend l'approbation, puis crée ensemble le tag `vX.Y.Z` et la release sur le commit testé. Seul le dernier travail peut écrire, et il n'exécute aucun fichier du dépôt.

| Cas | Effet |
|---|---|
| La version a déjà sa release | rien |
| Nouveau push avant l'approbation | le run en attente est annulé, celui du dernier commit le remplace ; seul le dernier commit de `main` peut être publié |
| Refus, ou pas de réponse en 30 jours | rien n'est publié ; pour reprendre, relancer le run du dernier commit |
| Échec passager | relancer le run du dernier commit (**Re-run jobs**) ; il faut approuver de nouveau |
| Le tag existe sans release | sur le même commit : la release est publiée ; sur un autre : échec, prendre une nouvelle version |
| Version plus petite que la dernière release | échec |
| Dernier commit poussé avec `[skip ci]` | pas de run, et les précédents ne peuvent plus publier : pousser un autre commit |

Un run interrompu pendant la publication peut laisser une release en brouillon, invisible des liseuses : la supprimer.

- Tant que le dépôt est privé, ou sans release, la liseuse affiche « GitHub a répondu 404 ».
- Ne jamais remplacer une release publiée : en publier une nouvelle.
- Le module accepte des noms en lettres sans accent, chiffres, « . », « _ » et « - » seulement, et des modules `elzevir….lua` tous présents. Une release qui ne respecte pas ces règles serait refusée par les liseuses.
- Qui contrôle le compte GitHub contrôle les liseuses : double authentification.

### Réglages du dépôt

À faire par le propriétaire, **avant** de pousser une version :

1. Settings → Environments → **New environment**, nommé `release` :
   - **Required reviewers** : cocher, ajouter `nox-321`, enregistrer avec **Save protection rules** ;
   - **Prevent self-review** : laisser décoché, sinon le propriétaire ne peut pas approuver ses propres pushes ;
   - **Allow administrators to bypass configured protection rules** : décocher ;
   - **Deployment branches and tags** : **Selected branches and tags**, avec la seule branche `main`.
2. Settings → Rules → Rulesets → `releases` (tags `v*`) : décocher **Restrict creations**, garder **Restrict updates** et **Restrict deletions**. Sans cela, le workflow ne peut pas créer le tag.

### Ce que garantit l'approbation

GitHub crée sans protection un environnement qui n'existe pas. Le workflow lit donc ses réglages (permission `actions: read`), avant l'attente puis avant de publier, et échoue sans relecteur requis.

- **Garanti** : avec ce workflow, un push sur `main` ne publie rien sans l'accord d'un relecteur, et seul le commit testé est publié.
- **Pas garanti** : l'approbation protège d'une publication par erreur, pas d'une personne ou d'un jeton qui peut écrire dans le dépôt. Celui-ci peut modifier le workflow, pousser un tag sur un commit qui contient l'ancien workflow (jusqu'à la 1.0.1, il publie dès qu'un tag est poussé), ou créer directement tag et release, puisque la création des tags `v*` n'est plus interdite. Réserver l'accès en écriture.
- Un administrateur peut changer ces réglages. Il échappe aussi à la règle sur les tags tant qu'il figure dans sa **Bypass list**.
- L'approbation ne remplace pas la relecture : elle porte sur tout le contenu du commit.

## Sécurité

KOReader ne vérifie aucun certificat (`verify = "none"` dans LuaSec). `elzevirhttps.lua` a donc son propre connecteur. Il sert à la mise à jour, et aux échanges du module avec le serveur Elzevir (`Https.call`, plus bas). Pour la mise à jour :

- chaîne vérifiée par LibreSSL avec `data/ca-bundle.crt`, fourni par KOReader ; le fichier est le même, octet pour octet, dans l'archive PocketBook et dans celle de l'émulateur (v2026.07.1, 118 autorités) ;
- nom d'hôte contrôlé par le module, dans les noms DNS du certificat (`subjectAltName`), car LuaSec ne le fait pas ;
- TLS 1.2 au moins ; rien n'est envoyé avant ces contrôles ;
- redirections suivies par le module : chaque adresse doit être en `https`, sans port ni identifiant, sur l'un des quatre hôtes de la spec, et sa connexion est vérifiée de même ;
- sans magasin d'autorités, ou à travers un proxy HTTP : refus. Aucun repli.

La révocation des certificats n'est pas contrôlée.

### Échanges avec le serveur Elzevir

`Https.call` met ce connecteur à la place de celui de KOReader le temps d'un appel, puis rend l'ancien. Même contrôle, avec ces différences :

- port libre, adresse IP admise si elle figure comme adresse IP dans le certificat ;
- proxy de KOReader : tunnel `CONNECT`, le certificat est contrôlé à travers lui ;
- option « Accepter un certificat non vérifié », par adresse et port (`unverified_servers` dans `settings/elzevir.lua`) : le connecteur de KOReader sert alors tel quel. Elle ne vaut jamais pour la mise à jour ;
- `http` : rien ne change.

Le catalogue OPDS ouvert dans KOReader et son plugin de progression gardent le connecteur de KOReader.

Essais sur l'émulateur (2026-12-30), avec un serveur local et une autorité de test : certificat valable (nom, adresse IP, port non standard, à travers un proxy) accepté pour l'association, la synchronisation, la reprise d'un téléchargement, l'envoi et les couvertures ; autre nom, adresse IP écrite comme un nom, expiré, pas encore valable, auto-signé, magasin absent : refusés, aucune requête reçue. À faire sur la Vivlio : une synchronisation avec un certificat Let's Encrypt.

### Preuve sur l'émulateur (2026-12-24)

KOReader v2026.07.1, LuaSec 1.3.2, LibreSSL 4.3.2. Faux GitHub local sur le port 443, sous les vrais noms, dans un espace réseau isolé ; son autorité de test a été ajoutée au magasin de la copie de KOReader. Témoin : `ssl.https` de KOReader accepte le certificat autosigné.

| Cas | Résultat |
|---|---|
| Certificat valable, avec intermédiaire, avec joker | accepté |
| Autosigné, autorité inconnue, intermédiaire manquant, signé par un certificat qui n'est pas une autorité | refusé, aucune requête reçue |
| Expiré, pas encore valable, réservé aux clients | refusé, aucune requête reçue |
| Autre hôte, nom dans le CN seulement, `*.com`, `*`, `github.com.example.com`, octet nul dans le nom | refusé, aucune requête reçue |
| TLS 1.1 | refusé |
| Redirection vers un hôte admis dont le certificat est mauvais | refusée, aucune requête reçue par cet hôte |
| Redirection vers `http`, un autre hôte, un autre port, une adresse avec identifiants, une boucle | refusée |
| Magasin d'autorités absent, vide, abîmé, ou sans l'autorité du serveur | refusé |
| Coupure, empreinte fausse, zip tronqué, chemin hors du dossier, lien, doublon, bombe, Lua invalide, fichier manquant, autre version | refusé, module inchangé |

`koreader/tests/update_test.lua` couvre ce qui ne dépend pas des bibliothèques de KOReader.

### À prouver sur la Vivlio, avant d'annoncer la fonction

1. **Le vrai GitHub est accepté** : « Rechercher une mise à jour » répond « Elzevir est à jour ». L'émulateur n'a pas pu le joindre directement.
2. **Un faux certificat est refusé** : sur un Wi-Fi dont le DNS envoie `api.github.com` vers un serveur au certificat autosigné, le message « L'identité de GitHub n'a pas pu être vérifiée » s'affiche. Essai plus simple, mais partiel : régler la date de la liseuse en 2040.
3. Mise à jour vers une version d'essai, redémarrage, retour, redémarrage. La mémoire (FAT) et la libc diffèrent de l'émulateur.

## Sur la liseuse

| Dossier, à côté du module | Contenu |
|---|---|
| `elzevir.koplugin.precedent` | version précédente ; KOReader ne la charge pas |
| `elzevir.koplugin.nouveau` | version en préparation, effacée ensuite |
| `elzevir.koplugin.ancien` | le temps d'un échange |

Deux cas demandent un ordinateur, par USB : supprimer `elzevir.koplugin` s'il existe, puis renommer `elzevir.koplugin.precedent` en `elzevir.koplugin`.

- La nouvelle version ne démarre pas : le menu Elzevir, donc le retour, a disparu.
- Coupure de courant entre les deux renommages : il n'y a plus de dossier `elzevir.koplugin`.
