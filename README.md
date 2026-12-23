# Réglages liseuse (Vivlio + KOReader)

Contenu de ce dossier : ce qui se règle **sur la liseuse**, pas dans l'application Elzevir.

## Ce que ça donne

![Aperçu en lecture](captures/apercu-lecture.png)

- **Haut** : titre du livre centré, heure à droite, **aucun trait de séparation**
- **Bas** : uniquement `page / total`, centré, **sans trait**

## 1. Réglages KOReader (aucun code, 2 minutes)

### Bas de l'écran — pages seules, centrées, sans trait

`Menu supérieur` → ⚙ Paramètres → **Barre d'état**

| Réglage | Valeur |
|---|---|
| Configurer les éléments | **Numéro de page** coché, **tout le reste décoché** (dont « Barre de progression » : c'est elle qui dessine le trait) |
| Afficher tous les éléments sélectionnés en même temps | **activé** |
| Alignement | **centre** (inactif tant que la barre de progression est cochée) |
| Afficher le séparateur de la barre d'état | **désactivé** |
| Séparateur d'éléments | **aucun** |

Testé sur KOReader 2026.07.1 : c'est le réglage qui produit la capture ci-dessus.

### Barre d'état alternative — à laisser DÉSACTIVÉE

`Menu supérieur` → ⚙ Paramètres → **Barre d'état** → **Barre d'état alternative**

Elle sait afficher le titre et l'heure, mais :
- le titre y est **à gauche** (placement figé par crengine, aucun réglage d'alignement) ;
- elle dessine un **trait** sous l'en-tête, et aucune propriété crengine ne permet de le retirer
  (vérifié dans les chaînes de `libkoreader-cre.so` : `window.status.title/author/clock/battery/line/pos.*`,
  rien pour la règle).

C'est précisément ce que le patch ci-dessous remplace.

## 2. Le patch `2-elzevir-topbar.lua`

Barre haute maison : titre centré (tronqué avec `…` si trop long), heure à droite
avec une marge de 5 px (`CLOCK_RIGHT_MARGIN`), fond blanc sans bordure, marge haute réservée
pour ne pas recouvrir le texte, horloge rafraîchie seulement quand la minute change
(économie de rafraîchissements e-ink).

### Installation

1. Brancher la liseuse en USB.
2. Copier `patches/2-elzevir-topbar.lua` dans le dossier `patches/` de KOReader :

   | Appareil | Chemin |
   |---|---|
   | Vivlio / PocketBook | `applications/koreader/patches/` |
   | Kobo | `.adds/koreader/patches/` |

3. Redémarrer KOReader.

Le nom commence par `2-` : KOReader applique les patches dans l'ordre de leur préfixe, et `2`
signifie « après que l'interface est prête ». Vérifiable dans le journal : `Applying patch: …`.

### Désinstallation

Supprimer le fichier et redémarrer. Aucun réglage n'est modifié en base, rien d'autre à nettoyer.

### Limites connues

- Mode défilement continu : aucune marge haute n'y est appliquée, la barre recouvre le haut du texte.
- Dépend d'API internes : une mise à jour majeure de KOReader peut le casser.
- Testé sur **v2026.07.1** (émulateur Linux x86_64, 600×800 et 1404×1872), **entrées vérifiées** : un tap en haut
  ouvre bien le menu KOReader.

### Détails techniques (pour plus tard)

| Point | Ce qu'il faut savoir |
|---|---|
| **⚠ Piège majeur : ne JAMAIS utiliser `UIManager:show()`** | Un widget plein écran posé sur la pile **capture toutes les entrées** : taps, gestes et boutons deviennent inertes, KOReader est inutilisable. C'est le bug de la v1 du patch. |
| Bon mécanisme de peinture | `ReaderView:paintTo` : on appelle l'original puis on peint la barre par-dessus, dans le même blitbuffer. C'est exactement ce que fait `ReaderFooter` (`ReaderView` peint `self[2] = footer`). Aucun impact sur les entrées. |
| Ne pas insérer dans l'arbre | `WidgetContainer:paintTo` ne peint **que `self[1]`** : un enfant ajouté à `ReaderUI` n'est jamais dessiné. |
| Rafraîchissement | `UIManager:setDirty(ui, "ui")` sur le `ReaderUI` : c'est lui le widget de pile, et sa repeinte redessine la page **et** notre barre. |
| Marge | Hauteur de la barre ajoutée à la marge haute dans `CreDocument:setPageMargins`, par où passe chaque changement de réglage : pas de cumul, et rien n'est écrit dans les réglages du livre. |
| **⚠ Hauteur de la barre** | Mesurer le cadre, pas le `TopContainer` : sa taille est celle de l'écran, et crengine plafonne alors la marge à 1/3 de la hauteur (tiers haut vide, pagination fausse). |
| Modules | `ReaderView` est dans `apps/reader/modules/readerview` (un mauvais chemin fait échouer le patch, KOReader affiche alors « Error applying patch »). |
| Divers | `require("ui/screen")` n'existe pas dans cette version : utiliser `Device.screen`. |

## 3. Le patch `2-elzevir-sync.lua`

Ajoute l'action **Synchroniser** au choix des onglets de SimpleUI. Un appui lance la synchronisation forcée
des catalogues OPDS : les livres marqués « Envoyer à la liseuse » dans Elzevir sont téléchargés, puis démarqués.

1. Copier `patches/2-elzevir-sync.lua` au même endroit que le patch précédent, puis redémarrer KOReader.
2. Dans le catalogue OPDS de KOReader (une seule fois) : cocher la synchronisation du catalogue Elzevir
   (`…/opds/recent`) et choisir le dossier de synchronisation dans le menu du catalogue.
   Le plugin Elzevir (§ 4) s'en charge.
3. Dans les réglages de la barre de navigation de SimpleUI → **Onglets**, ajouter **Synchroniser**.
   La barre accepte 6 onglets (4 avec la pagination dans la barre).

À savoir :

- un fichier de même nom déjà présent est écrasé sans confirmation ;
- 50 fichiers au plus par catalogue et par synchro (réglable dans le menu du catalogue OPDS) ;
- à 6 onglets, le libellé est tronqué (« Synchron… ») ;
- avant de supprimer le patch, retirer l'onglet ; sinon SimpleUI l'écarte lui-même au démarrage suivant ;
- « Synchroniser maintenant » du plugin Elzevir (§ 4) passe par ce patch : le recopier en même temps que le plugin.

## 4. Le plugin « Elzevir »

- **Configurer Elzevir** : une seule fenêtre pour le catalogue OPDS et la synchronisation de la progression, sans
  recopier la clé de synchronisation.
- **Mode simple** : des menus courts, les mêmes dans la bibliothèque et en lecture.
- **Sauvegarde des réglages** de KOReader et de SimpleUI sur Elzevir, et restauration.

### Installation

1. Brancher la liseuse en USB.
2. Copier le **dossier** `plugins/elzevir.koplugin` (avec son dossier `icons`) dans le dossier `plugins/` de KOReader :

   | Appareil | Chemin |
   |---|---|
   | Vivlio / PocketBook | `applications/koreader/plugins/` |
   | Kobo | `.adds/koreader/plugins/` |

3. Copier aussi `patches/2-elzevir-sync.lua` (§ 3), puis redémarrer KOReader.

Tout est dans le menu supérieur → Outils → **Elzevir** (deuxième page du menu), depuis l'explorateur ou en lecture.

### Configurer Elzevir

Saisir l'adresse (`https://` est ajouté s'il manque), l'identifiant et le mot de passe, puis **Configurer**.

- La **clé de synchronisation est remplacée** : les autres liseuses doivent être reconfigurées. C'est demandé avant.
- Les autres catalogues OPDS sont gardés, sauf demande contraire. Une liseuse neuve en contient six, fournis par
  KOReader.
- « Action quand le Wi-Fi est coupé » passe sur « activer », sans quoi KOReader refuse la synchronisation
  automatique.
- Le dossier de synchronisation déjà choisi est conservé ; à défaut, c'est le dossier d'accueil.
- Les réglages prennent effet sans redémarrer. En cas d'échec, la fenêtre garde la saisie : corriger et recommencer.

Retrouver les anciens catalogues : KOReader fermé, remplacer `settings/opds.lua` par
`settings/opds.lua.avant-elzevir`. Cette copie date de la première configuration et n'est jamais écrasée.

### Mode simple

Outils → Elzevir → **Activer le mode simple**, puis redémarrer. Le menu supérieur n'a plus que ces onglets :

| Onglet | Contenu |
|---|---|
| Livre (en lecture) | Table des matières, Aller à la page, Rechercher dans le livre, Signets, Retour à la bibliothèque |
| Elzevir | Synchroniser maintenant, Configurer Elzevir, Sauvegarder les réglages, Restaurer une sauvegarde, Dernière sauvegarde |
| Appareil | Wi-Fi, Lumière, Mode nuit, Veille, Redémarrer KOReader, Éteindre |
| Avancé | Réglages de SimpleUI, Dictionnaires, Modules, Mises à jour, **Afficher tous les menus** |

- **Revenir en arrière** : Avancé → Afficher tous les menus, puis redémarrer. Les anciens fichiers d'ordre des menus
  sont remis tels quels.
- Rien n'est désactivé : gestes, raccourcis et menu du bas ne changent pas.
- Une entrée absente de la liseuse (Veille, par exemple) n'est pas affichée.
- Le panneau rapide de SimpleUI, s'il est activé, reste le premier onglet.
- Plugin désactivé ou supprimé : les menus complets reviennent seuls au démarrage suivant.
- En dernier recours, par USB : supprimer `settings/reader_menu_order.lua` et
  `settings/filemanager_menu_order.lua`, puis renommer ceux qui finissent par `.avant-elzevir` en retirant cette fin.

### Sauvegarder et restaurer les réglages

Utilise l'identifiant et le mot de passe du catalogue OPDS Elzevir ; il faut un serveur Elzevir à jour.

- **Sauvegardé** : affichage, polices, barre d'état, menu du bas par défaut, gestes, raccourcis clavier, réglages de
  SimpleUI, ordre des menus, mode simple.
- **Jamais envoyé** : mots de passe, clés, jetons, Wi-Fi, adresses de serveurs, dossiers et chemins. Seuls les réglages
  d'une liste connue partent (`elzevirsettings.lua`).
- **Pas sauvegardé non plus** : livres, progression, statistiques, profils, dictionnaires, feuilles de style, images de
  veille ou de fond, icônes et citations ajoutées, boutons de SimpleUI qui lancent une fonction d'un plugin.
- **Restaurer** remplace ces réglages et redémarre KOReader. Un réglage absent de la sauvegarde reprend sa valeur par
  défaut. Un plugin désactivé sur la liseuse le reste.
- Sur une liseuse neuve : Configurer Elzevir d'abord, puis Restaurer une sauvegarde.
- Avant de restaurer, les fichiers actuels sont copiés dans `settings/elzevir-avant-restauration/<date>/`. Ces copies
  restent sur la liseuse et **contiennent ses mots de passe éventuels** ; elles ne sont jamais effacées.
- Restaurer de préférence avec les mêmes versions de KOReader et de SimpleUI.

### Désactivation

En mode simple : Avancé → Modules. Sinon : Outils → Plus d'outils → Gestion des modules d'extension → **second** « Plugins intégrés » (la traduction française
donne le même nom aux deux listes) → décocher **Elzevir**, puis redémarrer. Le catalogue et la progression
restent configurés.

### Limites connues

- Le mot de passe est enregistré en clair dans `settings/opds.lua`, comme à la saisie manuelle.
- **KOReader ne vérifie pas les certificats HTTPS** (tous plugins confondus) : la connexion est chiffrée, mais un
  faux serveur ne serait pas détecté. Éviter les Wi-Fi publics.
- « Configurer Elzevir » disparaît si le plugin OPDS ou « Synchronisation de la progression » est désactivé ; une ligne
  `elzevir:` de `crash.log` le signale.
- Dépend d'API internes : une mise à jour majeure de KOReader peut le casser.
- Testé sur **v2026.07.1** (émulateur Linux x86_64, 1404×1872), avec et sans SimpleUI. À valider sur la Vivlio :
  clavier, activation du Wi-Fi, HTTPS, redémarrage, Veille et Éteindre en mode simple.

### Détails techniques (pour plus tard)

| Point | Ce qu'il faut savoir |
|---|---|
| Réglages OPDS | Passer par `ui.opds` (`loadSettings`, `settings`, `servers`) : écrire le fichier à côté serait écrasé par l'instance chargée. |
| Réglages kosync | `settings_obj` est partagé par la **classe** du plugin, qui n'a pas d'instance hors lecture : la prendre dans `PluginLoader.enabled_plugins`. |
| **⚠ `auto_sync`** | kosync le coupe au démarrage si « Action quand le Wi-Fi est coupé » n'est pas sur « activer ». |
| `LuaSettings:flush` | Ne signale pas un échec d'écriture : relire le fichier. |
| Onglets de menu | Un plugin peut en créer : une entrée `{ icon = … }` dans `addToMainMenu`, citée dans `KOMenu:menu_buttons`. L'icône est cherchée depuis `resources/icons/mdlight`. |
| **⚠ `*_menu_order.lua`** | Lu sans protection à l'ouverture du menu ; KOReader plante si une entrée vise un menu absent, et boucle si un menu se contient. Nos fichiers demandent donc l'ordre au plugin (`elzevirmenu.lua`) et rendent l'ordre précédent s'il manque. |
| Réglages reçus | JSON décodé, jamais exécuté ; noms de fichiers d'une liste fixe ; écrits à la fermeture, après le dernier enregistrement de KOReader. |
| Session Elzevir | Cookie `elzevir_session` à renvoyer soi-même ; le serveur n'exige ni `Origin` ni autre en-tête que `Content-Type: application/json`. |

---

## Versions figées et assemblage

Tout ce qui tourne sur la liseuse est épinglé dans **[`VERSIONS.md`](VERSIONS.md)** : KOReader `v2026.07.1`
(+ empreinte SHA-256 de l'archive officielle), SimpleUI au commit `cdb3a87` du **fork `nox-321`**
(sous-module `device/upstream/simpleui.koplugin`), et le plugin et les patches de ce dossier.

Pour produire une arborescence prête à copier sur la liseuse, exactement à ces versions :

```sh
git submodule update --init --recursive
./device/install.sh
```

Sous Windows (PowerShell 5.1, fourni avec Windows 10 et 11, ou PowerShell 7), installer d'abord
[Git pour Windows](https://git-scm.com/download/win), puis :

```bat
git submodule update --init --recursive
device\install.bat
```

`install.bat` peut aussi être lancé par double-clic : il exécute `install.ps1` sans modifier la stratégie
d'exécution de Windows et garde la fenêtre ouverte à la fin. `device\install.bat -Force` (`--force` pour
`install.sh`) retélécharge l'archive KOReader.

Les deux scripts font la même chose : ils vérifient le commit du sous-module, téléchargent l'archive KOReader,
**contrôlent son sha256**, puis assemblent dans `build/device/` : KOReader + SimpleUI du fork + notre plugin +
nos patches. `build/` n'est pas versionné.

Aucune mise à jour amont ne s'applique sans mettre à jour `VERSIONS.md` et revalider le rendu **et les
entrées** sur l'émulateur (procédure complète dans §4 de `VERSIONS.md`).

