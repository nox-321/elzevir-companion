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
3. Dans les réglages de la barre de navigation de SimpleUI → **Onglets**, ajouter **Synchroniser**.
   La barre accepte 6 onglets (4 avec la pagination dans la barre).

À savoir :

- un fichier de même nom déjà présent est écrasé sans confirmation ;
- 50 fichiers au plus par catalogue et par synchro (réglable dans le menu du catalogue OPDS) ;
- à 6 onglets, le libellé est tronqué (« Synchron… ») ;
- avant de supprimer le patch, retirer l'onglet ; sinon SimpleUI l'écarte lui-même au démarrage suivant.

---

## Versions figées et assemblage

Tout ce qui tourne sur la liseuse est épinglé dans **[`VERSIONS.md`](VERSIONS.md)** : KOReader `v2026.07.1`
(+ empreinte SHA-256 de l'archive officielle), SimpleUI au commit `b931143` du **fork `nox-321`**
(sous-module `device/upstream/simpleui.koplugin`), et les patches de ce dossier.

Pour produire une arborescence prête à copier sur la liseuse, exactement à ces versions :

```sh
git submodule update --init --recursive
./device/install.sh
```

Le script vérifie le commit du sous-module, télécharge l'archive KOReader, **contrôle son sha256**, puis
assemble dans `build/device/` : KOReader + SimpleUI du fork + nos patches. `build/` n'est pas versionné.

Aucune mise à jour amont ne s'applique sans mettre à jour `VERSIONS.md` et revalider le rendu **et les
entrées** sur l'émulateur (procédure complète dans §4 de `VERSIONS.md`).

