# Releases et mise à jour du module

Besoin et règles : [`SPEC-MAJ-MODULE.md`](SPEC-MAJ-MODULE.md). Usage sur la liseuse : [`README.fr.md`](README.fr.md) § 2.

## Publier une version

1. Mettre `version = "X.Y.Z"` dans `koreader/plugins/elzevir.koplugin/_meta.lua` (garder cette forme : elle est lue sans exécuter le fichier).
2. Ajouter une section `## X.Y.Z` à [`CHANGELOG.md`](../CHANGELOG.md). La liseuse en montre les 12 premières lignes, 600 octets au plus : du texte simple, l'essentiel d'abord.
3. Valider sur l'émulateur puis sur la liseuse, compléter le journal de [`VERSIONS.md`](../VERSIONS.md), commiter.
4. Pousser le tag : `git tag vX.Y.Z && git push origin vX.Y.Z`.

`.github/workflows/release.yml` vérifie que le tag égale la version, lance les tests, puis publie `elzevir-koplugin-X.Y.Z.zip` et son `.sha256`. L'archive ne contient que `elzevir.koplugin`. Le premier travail n'a qu'un accès en lecture ; seul le second peut écrire, et il n'installe rien.

- Tant que le dépôt est privé, ou sans release, la liseuse affiche « GitHub a répondu 404 ».
- Ne jamais remplacer une release publiée : en publier une nouvelle.
- Le module accepte des noms en lettres sans accent, chiffres, « . », « _ » et « - » seulement, et des modules `elzevir….lua` tous présents. Une release qui ne respecte pas ces règles serait refusée par les liseuses.
- Qui contrôle le compte GitHub contrôle les liseuses : double authentification, et règle de protection des tags `v*`.

## Sécurité

KOReader ne vérifie aucun certificat (`verify = "none"` dans LuaSec). `elzevirhttps.lua` a donc son propre connecteur, qui sert **seulement** à la mise à jour :

- chaîne vérifiée par LibreSSL avec `data/ca-bundle.crt`, fourni par KOReader ; le fichier est le même, octet pour octet, dans l'archive PocketBook et dans celle de l'émulateur (v2026.07.1, 118 autorités) ;
- nom d'hôte contrôlé par le module, dans les noms DNS du certificat (`subjectAltName`), car LuaSec ne le fait pas ;
- TLS 1.2 au moins ; rien n'est envoyé avant ces contrôles ;
- redirections suivies par le module : chaque adresse doit être en `https`, sans port ni identifiant, sur l'un des quatre hôtes de la spec, et sa connexion est vérifiée de même ;
- sans magasin d'autorités, ou à travers un proxy HTTP : refus. Aucun repli.

La révocation des certificats n'est pas contrôlée.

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

1. **Le vrai GitHub est accepté** : « Mettre à jour Elzevir » répond « à jour ». L'émulateur n'a pas pu le joindre directement.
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
