plugins { id("com.android.application") }
android {
    namespace = "essai.analyste"
    compileSdk = 37
    defaultConfig { applicationId = "essai.analyste"; minSdk = 28; targetSdk = 37; ndk { abiFilters += "arm64-v8a" } }
    androidResources { noCompress += listOf("tflite", "task") }
}
dependencies {
    implementation("com.google.ai.edge.litert:litert:2.5.0")
    implementation("com.google.ai.edge.litert:litert-gpu:2.5.0")
    implementation("com.google.mediapipe:tasks-vision:1.5.0")
}
kotlin { compilerOptions { freeCompilerArgs.add("-Xskip-metadata-version-check") } }
