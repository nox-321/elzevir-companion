# Spec — Barres de lecture du module (1.4.2)

**Statut : validé.** Module seul, développé après les polices et livré avec elles.

## Base

Repartir de `elzevirtopbar.lua` (notre ancien patch de barre du haut), généralisé en deux barres. Acquis à conserver : la barre est un « view module » de `ReaderView` (jamais `UIManager:show`), sa hauteur s'ajoute aux marges appliquées par KOReader, rien n'est posé sur les classes de KOReader, barre désactivée = aucune trace.

## Menus

Elzevir → **Barre d'état du haut** et **Barre d'état du bas**. Chaque barre s'active séparément.

Pour chaque élément : afficher ou non, et position **gauche, centre, droite** ; plusieurs éléments d'une même position sont séparés par un espace, dans l'ordre du menu.

| Élément | Par défaut |
|---|---|
| Titre du livre | haut, centre |
| Titre du chapitre | non |
| Auteur | non |
| Heure | haut, droite |
| Icône Wi-Fi (seulement si le Wi-Fi est activé) | non |
| Batterie (icône et pourcentage) | non |
| Page `x / xx` | bas, gauche |
| Avancement en % | bas, droite |
| Pages restantes dans le chapitre | non |
| Temps restant (chapitre ou livre, d'après les statistiques de KOReader ; rien si désactivées) | non |

Tout élément est disponible dans les deux barres.

## Réglages par barre

- **Marge en pixels** par rapport au haut (barre du haut) ou au bas (barre du bas) de l'écran : 0 à 100, pas de 1. Elle s'ajoute à la place réservée sur la page.
- Taille du texte, trait de séparation.
- Barre du bas : ligne de progression fine avec repères de chapitres.

## Gestes

| Geste | Action | Option |
|---|---|---|
| Appui sur la barre du haut | menu du haut de KOReader | oui / non |
| Appui sur la barre du bas | au choix : menu des réglages de lecture (défaut), **page suivante**, ou rien de propre à la barre | liste |
| Appui long sur la barre du bas | navigation rapide dans le livre (« Survol du document » de KOReader) | oui / non |

Les gestes ne portent que sur la surface de la barre. Option désactivée : le geste de KOReader à cet endroit reprend. Un geste, à régler dans « Gestes » de KOReader, masque ou affiche les barres.

## Barres de KOReader

À l'activation d'une barre, la barre équivalente de KOReader (alternative en haut, barre d'état en bas) est masquée. **« Revenir aux barres de KOReader »** restaure exactement les réglages d'avant.

## Comportement

- Rafraîchissement au changement de page ; l'heure seulement quand la minute change, sans rafraîchissement supplémentaire si l'écran n'a pas à changer.
- Un texte trop long est coupé avec « … » ; les éléments ne se chevauchent jamais.
- **CBZ et PDF** : barres masquées par défaut (la page n'a pas de marge à réserver) ; activables, elles recouvrent alors l'image.
- Mode défilement continu : la barre du haut recouvre le texte (limite connue) ; à documenter ou masquer.
- Un aperçu immédiat : chaque réglage s'applique au livre ouvert.
- Textes fr/en.

## À prouver sur l'émulateur avant le reste

- Réservation de la marge basse sans texte recouvert ni double rendu, avec rotation, changement de police et de marges.
- Zones tactiles : priorité sur celles de KOReader, et retour intact quand l'option est désactivée.
- Restauration exacte des barres de KOReader.
- Puis essai sur la Vivlio.

## Critères

- Désactiver les deux barres, ou retirer le plugin, laisse KOReader comme avant.
- Une erreur dans une barre la désactive sans gêner la lecture.
- La position de lecture et la progression synchronisée ne changent pas.

## Choix faits

Constats sur l'émulateur, là où la spec laissait un choix ou se trompait.

- **Barres de KOReader : aucun réglage écrit.** Elles sont masquées en mémoire, sur les objets du livre ouvert. Un redémarrage, un arrêt
  brutal ou la suppression du module les rendent donc telles quelles, sans rien à restaurer.
- **EPUB en défilement continu : les barres du module se retirent** et celles de KOReader reviennent. Les laisser par-dessus le texte
  ferait perdre des lignes à chaque page tournée.
- **PDF et CBZ** : seule la barre du haut recouvre l'image. Celle du bas prend la place de celle de KOReader, pour laquelle il
  réduit déjà l'image, y compris en défilement.
- **Priorité des gestes** : sur la bande de la barre, l'appui passe aussi avant les gestes de coin (signet en haut à droite). Juste en
  dessous, rien ne change.
- **Option d'appui désactivée** : KOReader ouvre souvent le même menu à cet endroit. Son appui en haut ouvre d'ailleurs les deux menus,
  celui de la barre seulement le menu du haut.
- **Appui en bas « page suivante »** : même action que l'appui de page de KOReader (`GotoViewRel`), donc vers la suite du livre dans les
  deux sens de lecture. Elle vaut même si les appuis de page sont désactivés dans KOReader.
- **Geste « masquer »** : la place reste réservée, pour ne pas refaire la mise en page ; elles reviennent au redémarrage de KOReader ou dès qu'un de leurs réglages change.
- **Ancienne barre** : `elzevirtopbar.lua` est supprimé, son réglage repris. Tant qu'un ancien patch `2-elzevir-topbar.lua` agit, la barre
  du haut du module ne s'affiche pas.
