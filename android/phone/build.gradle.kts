// Android_Companion (namespace futbol.phone); dependencies are the design's Android_Companion stack.
// Task 6.1 is the only phone task that edits this file (phase 6 phone plan, "Batches").
import org.jetbrains.kotlin.gradle.dsl.JvmTarget

plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.compose)
    alias(libs.plugins.roborazzi)
}

android {
    namespace = "futbol.phone"
    // API 37.1 (design "Technology stack"; spike S3: current AndroidX fails checkDebugAarMetadata below it).
    compileSdk {
        version = release(libs.versions.compileSdk.get().toInt()) {
            minorApiLevel = libs.versions.compileSdkMinor.get().toInt()
        }
    }
    defaultConfig {
        // Same applicationId and certificate as :wear: the Data Layer connects only such apps.
        applicationId = "io.github.rrivaden.futbol"
        minSdk = libs.versions.phoneMinSdk.get().toInt()
        targetSdk = libs.versions.targetSdk.get().toInt()
        versionCode = 1
        versionName = "0.1"
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
    }
    signingConfigs {
        // Debug-only key committed as android/debug.keystore (docs/testing.md); never for release.
        getByName("debug") {
            storeFile = rootProject.file("debug.keystore")
            storePassword = "android"
            keyAlias = "androiddebugkey"
            keyPassword = "android"
        }
    }
    buildTypes {
        getByName("debug") { signingConfig = signingConfigs.getByName("debug") }
    }
    buildFeatures { compose = true }
    // Build with JDK 21; bytecode stays Java 17 (design "Technology stack", Java row).
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    testOptions { unitTests { isIncludeAndroidResources = true } }
    // Instrumented tests (6.6, 6.34) read the shared fixtures from the test APK assets:
    // assets/match-record/*.json, assets/fit/*.fit (see src/androidTest/.../AndroidFixtures.kt).
    sourceSets.getByName("androidTest").assets.srcDir(rootProject.projectDir.resolve("../shared/fixtures"))
}

kotlin {
    jvmToolchain(libs.versions.jvmToolchain.get().toInt())
    compilerOptions { jvmTarget = JvmTarget.JVM_17 }
}

// Robolectric 4.18 needs a Java 21 test JVM for SDK 35+ sandboxes (spike S3).
tasks.withType<Test>().configureEach {
    javaLauncher.set(javaToolchains.launcherFor { languageVersion.set(JavaLanguageVersion.of(libs.versions.jvmToolchain.get().toInt())) })
    // Roborazzi baselines (task 6.5 and later) are an input, as in :wear.
    inputs.dir(layout.projectDirectory.dir("src/test/screenshots"))
        .withPathSensitivity(PathSensitivity.RELATIVE).optional().withPropertyName("roborazziBaselines")
}

dependencies {
    implementation(project(":core"))
    implementation(platform(libs.compose.bom))
    implementation(libs.activity.compose)
    implementation(libs.core.ktx)
    implementation(libs.compose.material3)
    implementation(libs.health.connect.client)
    implementation(libs.play.services.wearable)
    // Garmin FIT Java SDK for FIT_Import (decision 3 C): :phone only, never :core or :wear.
    implementation(libs.garmin.fit)
    implementation(libs.kotlinx.coroutines.android)

    testImplementation(libs.junit4)
    testImplementation(libs.robolectric)
    testImplementation(libs.roborazzi)
    testImplementation(libs.roborazzi.compose)
    testImplementation(platform(libs.compose.bom))
    testImplementation(libs.compose.ui.test.junit4)
    debugImplementation(libs.compose.ui.test.manifest)

    androidTestImplementation(libs.androidx.test.runner)
    androidTestImplementation(libs.androidx.test.core)
    androidTestImplementation(libs.androidx.test.ext.junit)
    androidTestImplementation(platform(libs.compose.bom))
    androidTestImplementation(libs.compose.ui.test.junit4)
    androidTestImplementation(libs.kotlinx.coroutines.android)
    // Stubbed document picker in the FIT import E2E (task 6.34).
    androidTestImplementation(libs.espresso.intents)
}
