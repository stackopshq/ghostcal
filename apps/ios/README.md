# GhostCal pour iPhone et iPad (SwiftUI)

L'application native, qui remplace l'application Flutter sur iOS. Décidé par Kevin le
2026-12-12 : le Liquid Glass d'Apple vient des composants du système (barres, feuilles,
menus, boutons), que Flutter redessine au lieu de les employer, et la fluidité suit. Android
et macOS restent sur `apps/mobile`.

Le contenu se chiffre et se déchiffre sur l'appareil par le cœur commun de la suite
(`ghost-crypto-ffi`, UniFFI), le même que GhostPass : les trois clients ouvrent les mêmes
sceaux.

## Construire

```sh
# le dépôt ghostsuite cloné à côté de celui-ci (ou GHOSTSUITE=/chemin)
brew install xcodegen
tools/ios/build-xcframework.sh     # GhostcalCrypto.xcframework + Generated/
cd apps/ios && xcodegen generate   # Ghostcal.xcodeproj depuis project.yml
open Ghostcal.xcodeproj
```

Ni le `.xcodeproj`, ni l'XCFramework, ni les liaisons générées ne sont versionnés.

## Tester

```sh
tools/ios/run-ios-tests.sh            # cœur, projet, compilation, tests unitaires
SKIP_CORE=1 tools/ios/run-ios-tests.sh
```

En CI, le job `ios` part sur le Mac (étiquette `macos`), rattaché au groupe stackopsplatform.
`CoeurTests` scelle et ouvre pour de vrai par le cœur Rust : c'est lui qui dit que la
liaison tient.

## Les règles de Liquid Glass suivies

Celles d'Apple (Materials ; Adoption de Liquid Glass), appliquées comme dans Le Terrier :

- **Le verre est pour les commandes et la navigation, jamais pour le contenu.** Barre
  d'onglets, barres d'outils, feuilles et menus sont ceux du système et le prennent seuls
  sur iOS 26. Le seul élément à soi en verre est l'annonce flottante (`HoteDAnnonce`).
- **Le contenu est sur un matériau standard** : `.regularMaterial`, plus épais, pour le
  texte. Ni teinte ni bordure dessinée : le matériau du système s'adapte à « Réduire la
  transparence » et à « Augmenter le contraste », une couleur posée dessus non.
- **Texte secondaire : `.secondary`** du système, accordé à chaque matériau.
- **Les confirmations partent du bouton qui les demande** (`confirmationDialog` attaché au
  bouton).
- **Pas d'arrière-plan à soi dans les barres** : la barre d'onglets se réduit au défilement
  (`tabBarMinimizeBehavior`) et devient une barre latérale sur iPad (`sidebarAdaptable`).
- Avant iOS 26, les mêmes éléments retombent sur le matériau standard.

## La fluidité

Ce qui saccadait dans l'application Flutter, et ce qui le remplace ici :

- chaque carte se floutait elle-même (`BackdropFilter`), à chaque image du défilement : le
  fond est maintenant un seul dégradé, dessiné une fois ;
- l'ouverture des sceaux et la dérivation de clé (Argon2) se font dans l'acteur `Coffre`,
  hors du fil principal ;
- l'agenda charge le mois et une semaine de chaque côté : passer d'un jour, d'une semaine
  ou d'une vue à l'autre ne refait pas d'appel ;
- la grille des heures est un seul `Canvas` ; défilement, transitions, feuilles et retour
  haptique sont ceux d'iOS.

## Le widget

`GhostcalWidget` affiche les prochains rendez-vous sur l'écran d'accueil (petit, moyen,
grand) et l'écran verrouillé (rectangulaire, en ligne). Il ne déchiffre rien : la clé du
coffre ne vit qu'en mémoire dans l'application. À chaque chargement de l'agenda,
l'application dépose les sept prochains jours, et les tâches qui tombent dedans, dans une
entrée du trousseau partagée avec le widget (groupe `ch.stackops.ghostcal.partage`,
`Ghostcal/Partage/ApercuDuWidget.swift`), lisible dès le premier déverrouillage de
l'appareil, jamais sauvegardée, effacée à la déconnexion.

Les titres n'y vont que si « Titres dans le widget » est activé dans les Réglages, coupé
par défaut : sans lui, le widget montre des créneaux « Occupé ». Couper l'interrupteur
retire les titres du dépôt tout de suite.

Pas de groupe d'applications : la signature automatique ne le crée pas (premier envoi
TestFlight, 2026-12-12), alors que le trousseau partagé est couvert par tout profil de
l'équipe.

## Où on en est

**Étape 1 (cette version)** : connexion avec second facteur, coffre et phrase de
récupération, verrouillage automatique, agenda jour, semaine, mois et liste, filtre des
calendriers, lecture, création, modification et suppression d'un événement (occurrence ou
série), réglages de base, français et anglais.

**Étape 2** : tâches, réunions, sondages, types de rendez-vous et leurs questions,
disponibilités, équipe, profil, recherche, saisie rapide, vue année.

**Étape 3** : Face ID, rappels de réservation, captures App Store, envoi sur TestFlight.
L'application Flutter iOS reste publiée jusque-là ; même identifiant
(`ch.stackops.ghostcal`), version 2.0.0 (build 16) pour passer devant la 1.8.3 (15). La
session Flutter n'est pas reprise : il faudra se reconnecter une fois.
