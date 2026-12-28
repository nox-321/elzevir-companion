# Spec — Synchronisation automatique et menu en sous-menus

Dépôt concerné : `elzevir-companion`. Version 1.1.0, après le correctif 1.0.1.

## 1. Menu Elzevir

- **Synchroniser ›** : Synchroniser maintenant, Envoyer l'inventaire local, Envoyer les livres absents du serveur, Configurer la synchronisation.
- **Sauvegarde des réglages ›** : Sauvegarder les réglages, Restaurer les réglages, Dernière sauvegarde.
- Le reste ne change pas. Menus complet et simple. L'onglet « Synchroniser » de SimpleUI, les gestes et les identifiants d'action sont conservés.

## 2. Configurer la synchronisation

Nouvelle fenêtre. Tout est désactivé par défaut.

| Réglage | Sens |
|---|---|
| À l'allumage | au démarrage de KOReader et au réveil |
| À l'extinction | à la mise en veille et à l'extinction |
| Toutes les | jamais, 1, 3, 6, 12 ou 24 heures |

Elle affiche la date et le résultat de la dernière synchronisation automatique.

Depuis la 1.4.3, ces trois réglages font partie de la sauvegarde ; le résultat et ce qui reste à rattraper n'en font pas partie. Après une restauration, l'intervalle repart de zéro.

## 3. Synchronisation automatique

- Elle télécharge les livres marqués et envoie l'inventaire. Jamais d'envoi de livres ni de sauvegarde. La progression reste à kosync.
- **Wi-Fi** : si éteint, elle l'allume et tente un réseau **enregistré** ; sans connexion au bout de 30 s, elle abandonne. Elle l'éteint ensuite, réussite ou échec. Aucune liste de réseaux, aucune demande de mot de passe, aucune fenêtre.
- Elle n'éteint **que le Wi-Fi qu'elle a allumé** : déjà allumé, il reste allumé. Si l'utilisateur se sert du réseau entre-temps (action manuelle), elle ne le coupe pas.
- **Silencieuse** : aucune fenêtre, ni progression, ni erreur, ni « à jour ». L'échec est seulement journalisé et visible dans la fenêtre de configuration.
- **Sans blocage** : la lecture reste utilisable ; « Synchroniser maintenant » reste comme aujourd'hui.
- Pas deux synchronisations à la fois ; au moins 10 minutes entre deux automatiques.
- L'intervalle ne court pas pendant la veille : une échéance dépassée est rattrapée au réveil.
- Un téléchargement interrompu ne laisse aucun fichier partiel, et le livre reste à télécharger. (Depuis la 1.2.1, un CBZ est repris : `SPEC-1.2.1-NOUVEAUTES.md` §1.)

## 4. À prouver avant de livrer

- **Allumage silencieux du Wi-Fi sur PocketBook** : le système peut ouvrir sa propre fenêtre de connexion. Si on ne peut pas l'empêcher, le dire avant de livrer.
- **Extinction et veille** : la Vivlio coupe peut-être le Wi-Fi ou le processus avant la fin. À essayer sur la liseuse. Si c'est impossible, l'option est retirée et la synchronisation se fait au réveil suivant. La mise en veille n'est jamais retardée de plus de quelques secondes.
- La synchronisation actuelle (plugin OPDS) bloque et affiche des fenêtres : vérifier qu'elle peut tourner en silence, sinon télécharger par le module.
- Le serveur décoche un livre dès son envoi : une coupure ne doit pas le perdre.

## 5. Critères

- Aucun réseau connu : rien ne s'affiche, le Wi-Fi est éteint après 30 s.
- Wi-Fi déjà allumé : il le reste.
- Chaque déclencheur fonctionne seul et combiné aux autres, sans doublon.
- Options désactivées : aucun accès réseau de plus qu'aujourd'hui.
