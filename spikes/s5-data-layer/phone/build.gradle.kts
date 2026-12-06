import org.jetbrains.kotlin.gradle.dsl.JvmTarget
plugins {
    id("com.android.application")
}
android {
    namespace = "futbol.spike.s5.phone"
    // API 37.1, as in the design's technology stack (spike S3: current AndroidX needs it).
    compileSdk { version = release(37) { minorApiLevel = 1 } }
    defaultConfig {
        // The Data Layer connects only apps with the same applicationId and signing certificate.
        applicationId = "io.github.rrivaden.futbol"
        minSdk = 29
        targetSdk = 36
        versionCode = 1
        versionName = "0.1"
    }
    signingConfigs {
        // Debug-only key committed at the repository root (android/debug.keystore); never for release.
        getByName("debug") {
            storeFile = rootProject.file("../../android/debug.keystore")
            storePassword = "android"
            keyAlias = "androiddebugkey"
            keyPassword = "android"
        }
    }
    buildTypes {
        getByName("debug") { signingConfig = signingConfigs.getByName("debug") }
    }
    // Build with JDK 21; bytecode stays Java 17 (design "Technology stack", Java row).
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}
kotlin {
    jvmToolchain(21)
    compilerOptions { jvmTarget = JvmTarget.JVM_17 }
}
dependencies {
    implementation("com.google.android.gms:play-services-wearable:19.0.0")
}
