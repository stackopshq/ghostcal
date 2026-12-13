// L'application Android de GhostCal, en Kotlin et Compose (Material 3).
//
// Même découpage que celle de GhostPass, pour les mêmes raisons :
// `noyau`      : les liaisons UniFFI du cœur et toute la logique qui n'a besoin d'aucune
//                API Android (client HTTP, coffre, agenda, saisie rapide, rappels).
// `app`        : l'APK, ses écrans et son widget.
// `coeur-hote` : le noyau et ses tests, exécutés sur la JVM du poste, sans émulateur.
pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

dependencyResolutionManagement {
    repositories {
        google()
        mavenCentral()
    }
}

rootProject.name = "ghostcal-android"

include(":noyau")
include(":app")
include(":coeur-hote")
