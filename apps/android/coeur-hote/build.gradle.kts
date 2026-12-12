plugins {
    id("org.jetbrains.kotlin.jvm")
    id("org.jetbrains.kotlin.plugin.serialization")
}

val genere = rootProject.file("generated")

// Le noyau et ses tests sur la JVM du poste : le cœur Rust compilé pour l'hôte, les mêmes
// liaisons que l'APK. Ne part dans aucun paquet.
sourceSets {
    named("test") {
        // Les vecteurs de contrat de la suite, lus tels quels (ADR-0002 de ghostsuite).
        resources.srcDir(File(System.getenv("GHOSTSUITE") ?: rootProject.file("../../../suite").path, "assets/vecteurs"))
    }
}

kotlin {
    jvmToolchain(21)
}

dependencies {
    implementation(project(":noyau"))
    implementation("net.java.dev.jna:jna:5.17.0")
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.jetbrains.kotlinx:kotlinx-coroutines-test:1.10.2")
}

tasks.test {
    useJUnit()
    systemProperty("jna.library.path", File(genere, "jvmLibs").absolutePath)
    testLogging {
        events("passed", "failed", "skipped")
        exceptionFormat = org.gradle.api.tasks.testing.logging.TestExceptionFormat.FULL
    }
}
