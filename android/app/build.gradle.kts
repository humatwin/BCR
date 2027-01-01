plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.plugin.compose")
    id("org.jetbrains.kotlin.plugin.serialization")
}

// L’essai de mort du processus a son propre identifiant et aucun accès depuis l’application.
val probe = providers.gradleProperty("controlePiles").orNull == "true"

// `-Pboutique=true` : achats Google Play. Sans ce réglage, ni bibliothèque ni permission d’achat dans l’app.
val shop = providers.gradleProperty("boutique").orNull == "true"

android {
    namespace = "ca.bcr.app"
    compileSdk = 37

    defaultConfig {
        applicationId = "ca.bcr.app"
        minSdk = 26
        targetSdk = 37
        // `-PbcrVersion=2` : essai local d’une mise à jour.
        versionCode = providers.gradleProperty("bcrVersion").orNull?.toInt() ?: 1
        versionName = "1.0"
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
    }

    flavorDimensions += "environment"
    productFlavors {
        create("staging") {
            dimension = "environment"
            applicationIdSuffix = if (probe) ".staging.controle" else ".staging"
            versionNameSuffix = "-staging"
            // Certificat de débogage de cet ordinateur : la version optimisée de staging ne sert qu’aux essais.
            signingConfig = signingConfigs.getByName("debug")
            // Clé publiable, faite pour être embarquée. Les droits sont vérifiés par le serveur.
            buildConfigField("String", "BCR_ENVIRONMENT", "\"staging\"")
            buildConfigField("String", "BCR_SUPABASE_URL", "\"https://tfhofsevbgrdeypryuqk.supabase.co\"")
            buildConfigField("String", "BCR_SUPABASE_KEY", "\"sb_publishable_2V083zJ4EuhMT8MbEJpQCg_Sqj5Ap9M\"")
        }
        create("production") {
            dimension = "environment"
            // Aucune signature ici : la clé d’envoi appartient au propriétaire. Voir `docs/play/GUIDE.md`.
            // Clé publiable, la même que dans l’app iPhone.
            buildConfigField("String", "BCR_ENVIRONMENT", "\"production\"")
            buildConfigField("String", "BCR_SUPABASE_URL", "\"https://lzqcugneykyvfzttbjdm.supabase.co\"")
            buildConfigField("String", "BCR_SUPABASE_KEY", "\"sb_publishable_5Em7s8uYnPwd5actc9zeOw_UTreCChA\"")
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"))
        }
    }
    // La langue se choisit dans l’app : les deux doivent toujours être installées.
    bundle { language { enableSplit = false } }

    if (probe) {
        sourceSets.getByName("debug") {
            kotlin.directories += "src/controlePiles/java"
            manifest.srcFile("src/controlePiles/AndroidManifest.xml")
        }
    }

    sourceSets.getByName("main").kotlin.directories += if (shop) "src/boutique/java" else "src/sansBoutique/java"
    if (shop) sourceSets.getByName("androidTest").kotlin.directories += "src/boutiqueTest/java"

    // Faux serveur BCR commun aux tests locaux et aux tests sur appareil, jamais dans l’app.
    sourceSets.getByName("test").kotlin.directories += "src/sharedTest/java"
    sourceSets.getByName("androidTest").kotlin.directories += "src/sharedTest/java"

    buildFeatures {
        compose = true
        buildConfig = true
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    androidResources {
        localeFilters += setOf("fr", "en")
        noCompress += listOf("mp4", "tflite")
    }
}

// LiteRT 2.5.0 est compilé avec Kotlin 2.4, plus récent que celui d’Android Gradle Plugin 9.2.1. Son API
// se lit sans problème ; à retirer dès que le projet passe à Kotlin 2.3 ou plus. Voir `docs/DEPENDANCES.md`.
kotlin { compilerOptions { freeCompilerArgs.add("-Xskip-metadata-version-check") } }

// Production : version optimisée seulement, jamais avec la boutique ni l’essai de mort du processus.
androidComponents {
    beforeVariants { variant ->
        variant.enable = when (variant.productFlavors.single().second) {
            "staging" -> true
            "production" -> variant.buildType == "release" && !shop && !probe
            else -> false
        }
    }
}

dependencies {
    val compose = platform("androidx.compose:compose-bom:2026.03.01")
    implementation(compose)
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.foundation:foundation")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.activity:activity-compose:1.12.4")
    implementation("androidx.appcompat:appcompat:1.7.1")
    implementation("androidx.core:core-splashscreen:1.2.0")
    implementation("androidx.lifecycle:lifecycle-runtime-compose:2.10.0")
    implementation("androidx.lifecycle:lifecycle-viewmodel-compose:2.10.0")
    implementation("androidx.lifecycle:lifecycle-viewmodel-navigation3:2.10.0")
    implementation("androidx.navigation3:navigation3-runtime:1.0.1")
    implementation("androidx.navigation3:navigation3-ui:1.0.1")
    implementation("org.jetbrains.kotlinx:kotlinx-serialization-core:1.9.0")
    implementation("org.jetbrains.kotlinx:kotlinx-serialization-json:1.9.0")
    implementation("com.squareup.okhttp3:okhttp:5.3.2")
    implementation("io.coil-kt.coil3:coil-compose:3.3.0")
    implementation("io.coil-kt.coil3:coil-network-okhttp:3.3.0")
    implementation("androidx.media3:media3-exoplayer:1.10.2")
    implementation("androidx.media3:media3-ui-compose:1.10.2")
    // Lit les images d’une vidéo aux mêmes instants que le lecteur.
    implementation("androidx.media3:media3-inspector:1.10.2")
    implementation("androidx.work:work-runtime:2.12.0")
    // Réseaux de l’Analyste, calculés sur le téléphone.
    implementation("com.google.ai.edge.litert:litert:2.5.0")
    implementation("com.google.ai.edge.litert:litert-gpu:2.5.0")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.10.2")
    if (shop) implementation("com.android.billingclient:billing:9.2.1")
    // Amenée par Media3. Version relevée pour CVE-2026-102554.
    constraints { implementation("com.google.guava:guava:33.7.2-android") }

    testImplementation("junit:junit:4.13.2")
    testImplementation("org.jetbrains.kotlinx:kotlinx-coroutines-test:1.10.2")
    testImplementation("com.squareup.okhttp3:mockwebserver3:5.3.2")
    androidTestImplementation(compose)
    androidTestImplementation("androidx.test:runner:1.7.0")
    androidTestImplementation("androidx.test.ext:junit:1.3.0")
    androidTestImplementation("androidx.compose.ui:ui-test-junit4")
    // La version reçue de Compose appelle InputManager.getInstance, retiré d’Android 17.
    androidTestImplementation("androidx.test.espresso:espresso-core:3.7.0")
}
