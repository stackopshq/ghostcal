# Notes de version

Un fichier par version, nommé comme son étiquette. Il devient le texte de la page Release de
`github.com/stackopshq/ghostcal`. Deux sortes d'étiquettes :

- `vX.Y.Z`, le **serveur** : notes en anglais, pour ceux qui hébergent GhostCal (ce qui
  change, ce qu'il faut régler dans `.env`, ce qu'il faut faire avant de mettre à jour) ;
- `mobile-vX.Y.Z`, les **applications** : notes en français, comme les précédentes.

## Publier une version du serveur

1. Dans une MR : la version dans `pyproject.toml` (`version = "0.2.0"`) et
   `docs/releases/v0.2.0.md`. La faire relire, la fusionner.
2. Attendre que le pipeline de `main` soit vert.
3. Poser l'étiquette `v0.2.0` sur ce commit de `main` (mainteneurs : l'étiquette est protégée).

Le pipeline de l'étiquette refait tous les contrôles, publie `ghcr.io/stackopshq/ghostcal:v0.2.0`
(job `images`), puis crée la Release `GhostCal v0.2.0` (job `release-github`). Il échoue si
l'étiquette ne correspond pas à `pyproject.toml`.

## Publier une version des applications

1. Dans une MR : la version dans `apps/mobile/pubspec.yaml` (`1.9.0+16`) et
   `docs/releases/mobile-v1.9.0.md`. La faire relire, la fusionner.
2. Poser l'étiquette `mobile-v1.9.0` sur ce commit de `main`. Seuls les mainteneurs le
   peuvent : l'étiquette est protégée, et c'est ce qui lui donne le jeton GitHub.
3. Le job `release-github` crée la Release, intitulée `GhostCal 1.9.0 (16)`, une fois que le
   miroir a poussé l'étiquette sur GitHub.
4. Le job `macos-dmg` construit l'application Mac, la signe en Developer ID, la notarise,
   l'agrafe, en fait l'image et la joint à la Release (`tools/macos/construire-dmg.sh`).
   Android ne passe plus par là : l'application Kotlin est publiée sur Google Play.
5. Le job manuel `macos-appcast` vérifie que l'image se télécharge sans jeton, la signe avec
   la clé Sparkle, l'inscrit en tête de l'appcast et met à jour le lien de la page GhostCal
   du site. C'est lui qui pousse la version au parc installé : le lancer est un accord.

Le job échoue s'il manque les notes ou si l'étiquette ne correspond pas au fichier de version. Il
ne fait rien si `GITHUB_RELEASE_TOKEN` est absent, et il ne remplace pas une Release qui
existe déjà.
