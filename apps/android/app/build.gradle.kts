import java.util.Properties

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.plugin.compose")
    id("org.jetbrains.kotlin.plugin.serialization")
}

val genere = rootProject.file("generated")

/**
 * La signature de diffusion, lue dans `apps/android/key.properties`, hors du dépôt, à
 * côté de la clé. **La même clé que l'application Flutter** (`apps/mobile/android`) :
 * Play refuse une mise à jour dont le certificat change, et c'est en mettant à jour
 * `ch.stackops.ghostcal` que cette application remplace l'ancienne chez les utilisateurs.
 * Sans le fichier, la diffusion sort non signée, donc ininstallable : voulu.
 */
val proprietesDeLaCle = Properties().apply {
    val fichier = rootProject.file("key.properties")
    if (fichier.exists()) fichier.inputStream().use { load(it) }
}

android {
    namespace = "ch.stackops.ghostcal"
    compileSdk = 36

    defaultConfig {
        applicationId = "ch.stackops.ghostcal"
        // Comme l'application Flutter : personne ne perd la mise à jour.
        minSdk = 24
        targetSdk = 36
        // L'application Flutter est arrivée à 15 : Play exige un numéro plus grand.
        versionCode = 100
        versionName = "2.0.0"
        ndk {
            abiFilters += listOf("arm64-v8a", "armeabi-v7a", "x86_64")
        }
    }

    sourceSets {
        getByName("main") {
            jniLibs.srcDir(File(genere, "jniLibs"))
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // `java.time`, dont le noyau se sert partout, n'existe qu'à partir de l'API 26.
        isCoreLibraryDesugaringEnabled = true
    }

    signingConfigs {
        if (proprietesDeLaCle.isNotEmpty()) {
            create("release") {
                storeFile = rootProject.file(proprietesDeLaCle.getProperty("storeFile"))
                storePassword = proprietesDeLaCle.getProperty("storePassword")
                keyAlias = proprietesDeLaCle.getProperty("keyAlias")
                keyPassword = proprietesDeLaCle.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("release")
        }
    }

    buildFeatures {
        compose = true
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
    implementation(project(":noyau"))
    // L'`@aar` porte les bibliothèques natives de JNA pour chaque ABI.
    implementation("net.java.dev.jna:jna:5.17.0@aar")

    implementation(platform("androidx.compose:compose-bom:2025.09.00"))
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.material:material-icons-extended")
    implementation("androidx.compose.ui:ui-tooling-preview")
    implementation("androidx.activity:activity-compose:1.9.3")
    implementation("androidx.lifecycle:lifecycle-viewmodel-compose:2.8.7")
    implementation("androidx.lifecycle:lifecycle-runtime-compose:2.8.7")
    implementation("androidx.lifecycle:lifecycle-process:2.8.7")
    implementation("androidx.security:security-crypto:1.1.0-alpha06")
    implementation("androidx.biometric:biometric:1.1.0")
    implementation("androidx.fragment:fragment:1.8.5")
    implementation("androidx.appcompat:appcompat:1.7.0")
    implementation("androidx.core:core-ktx:1.15.0")
    implementation("androidx.glance:glance-appwidget:1.1.1")
    implementation("androidx.glance:glance-material3:1.1.1")
}
