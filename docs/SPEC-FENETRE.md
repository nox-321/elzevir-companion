# Fenêtre de réglages Elzevir (1.5.0, lots 1 et 2)

Statut : validé pour développement. Référence visuelle : la maquette (66 écrans).

## Lot 1 : la fenêtre
- Menu KOReader réduit à : Synchroniser maintenant, Envoyer des livres au serveur, Réglages Elzevir…
  « Envoyer l'inventaire » disparaît (fait par la synchro).
- Fenêtre plein écran propre au module (indépendante de SimpleUI) : accueil avec état, Synchronisation,
  Lecture (barres, éléments, positions, marges, taille, appui), Polices, Liseuse et compte, Sauvegarde,
  Mise à jour, À propos. Tous les réglages et actions actuels y ont une place ; aucune perte.
- Position d'un élément réglée dans la liste. Aperçu des barres en haut des pages de barres.
- Les gestes, les réglages enregistrés et la sauvegarde restent compatibles.
- « Afficher tous les menus » reste accessible (issue de secours du mode simple).

## Lot 2 : nouveautés (module seul)
Préréglages Minimal / Complet / Mes réglages (ne touchent ni marges, ni taille, ni gestes) ; résumé après
synchro manuelle ; historique des synchros et alertes d'accueil ; mise à jour signalée (au plus une
vérification par jour, seulement si le réseau est déjà là, jamais de Wi-Fi allumé pour ça) ; sauvegarde
avant mise à jour (un seul réglage) ; dossier des livres ; polices reçues et refusées ; test de connexion ;
journal (sans secret ni mot de passe) ; rafraîchir la bibliothèque ; version du serveur (`GET /device/info`)
et date de dernière vérification ; pages d'information.

Aucun bouton d'association par code tant que SPEC-APPAIRAGE n'est pas livrée.
