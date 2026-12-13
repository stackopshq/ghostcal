plugins {
    id("org.jetbrains.kotlin.jvm")
    id("org.jetbrains.kotlin.plugin.serialization")
}

// Le noyau : les liaisons UniFFI générées, compilées ici et nulle part ailleurs, et toute
// la logique de GhostCal qui ne dépend pas d'Android. Elle s'éprouve ainsi sur la JVM du
// poste, en quelques secondes (`:coeur-hote:test`).
val genere = rootProject.file("generated")

sourceSets {
    named("main") { kotlin.srcDir(File(genere, "kotlin")) }
}

kotlin {
    jvmToolchain(21)
    // `:app` consomme ce module : même cible de bytecode que lui.
    compilerOptions {
        jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17)
    }
}

java {
    sourceCompatibility = JavaVersion.VERSION_17
    targetCompatibility = JavaVersion.VERSION_17
}

dependencies {
    // `compileOnly` : `:coeur-hote` apporte le `.jar` de JNA, `:app` l'`@aar`. En `api`,
    // l'APK recevrait les deux et D8 refuserait les classes dupliquées (voir GhostPass).
    compileOnly("net.java.dev.jna:jna:5.17.0")
    api("org.jetbrains.kotlinx:kotlinx-serialization-json:1.9.0")
    api("org.jetbrains.kotlinx:kotlinx-coroutines-core:1.10.2")
}
