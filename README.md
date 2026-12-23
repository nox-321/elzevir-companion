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

- Rotation / changement de taille d'écran non géré en cours de session (redémarrer KOReader).
- Dépend d'API internes : une mise à jour majeure de KOReader peut le casser.
- Testé sur **v2026.07.1** uniquement (émulateur Linux x86_64, 600×800).

### Détails techniques (pour plus tard)

| Point | Ce qu'il faut savoir |
|---|---|
| Point d'accroche | `ReaderUI.init` s'exécute **avant** `UIManager:show(reader)` : afficher la barre immédiatement la fait recouvrir par la page. D'où `UIManager:scheduleIn(1, …)`. |
| Ne pas insérer dans l'arbre | `WidgetContainer:paintTo` ne peint **que `self[1]`** : un enfant ajouté à `ReaderUI` n'est jamais dessiné. Il faut passer par la pile (`UIManager:show`). |
| Rafraîchissement | `UIManager:setDirty` ne fonctionne que sur les widgets **de la pile** (« we only ever check the dirty flag on top-level widgets »). |
| Marge | `document:setPageMargins()` avec la hauteur de la barre ajoutée à la marge haute. |
| Piège | `require("ui/screen")` n'existe pas dans cette version : utiliser `Device.screen`. |
