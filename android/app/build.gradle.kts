plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.plugin.compose")
    id("org.jetbrains.kotlin.plugin.serialization")
}

// L’essai de mort du processus a son propre identifiant et aucun accès depuis l’application.
val probe = providers.gradleProperty("controlePiles").orNull == "true"

android {
    namespace = "ca.bcr.app"
    compileSdk = 37

    defaultConfig {
        applicationId = "ca.bcr.app"
        minSdk = 26
        targetSdk = 37
        versionCode = 1
        versionName = "0.1"
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
    }

    flavorDimensions += "environment"
    productFlavors {
        create("staging") {
            dimension = "environment"
            applicationIdSuffix = if (probe) ".staging.controle" else ".staging"
            versionNameSuffix = "-staging"
        }
        create("production") { dimension = "environment" }
    }

    if (probe) {
        sourceSets.getByName("debug") {
            kotlin.directories += "src/controlePiles/java"
            manifest.srcFile("src/controlePiles/AndroidManifest.xml")
        }
    }

    buildFeatures { compose = true }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    androidResources {
        localeFilters += setOf("fr", "en")
        noCompress += "mp4"
    }
}

// Aucun paramètre externe ne peut activer une autre variante à cette étape.
androidComponents {
    beforeVariants { variant ->
        variant.enable = variant.productFlavors.singleOrNull() == ("environment" to "staging") &&
            variant.buildType == "debug"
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
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.10.2")

    testImplementation("junit:junit:4.13.2")
    testImplementation("org.jetbrains.kotlinx:kotlinx-coroutines-test:1.10.2")
    androidTestImplementation(compose)
    androidTestImplementation("androidx.test:runner:1.7.0")
    androidTestImplementation("androidx.test.ext:junit:1.3.0")
    androidTestImplementation("androidx.compose.ui:ui-test-junit4")
    // La version reçue de Compose appelle InputManager.getInstance, retiré d’Android 17.
    androidTestImplementation("androidx.test.espresso:espresso-core:3.7.0")
}
