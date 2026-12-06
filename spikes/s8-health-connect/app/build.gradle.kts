import org.jetbrains.kotlin.gradle.dsl.JvmTarget

plugins {
    id("com.android.application")
}

android {
    namespace = "futbol.spike.s8"
    // API 37.1, as in the design's technology stack (spike S3: current AndroidX needs it).
    compileSdk { version = release(37) { minorApiLevel = 1 } }

    defaultConfig {
        applicationId = "io.github.rrivaden.futbol.spike.s8"
        minSdk = 34 // Health Connect built into the framework
        targetSdk = 36
        versionCode = 1
        versionName = "0.1"
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
    }

    // Two variants answer the S8 question "does read-back need READ_* declared?":
    // writeonly declares only the WRITE_* permissions the companion needs;
    // readback also declares READ_EXERCISE, READ_EXERCISE_ROUTE, READ_HEART_RATE (+ the other reads).
    flavorDimensions += "perms"
    productFlavors {
        create("writeonly") {
            dimension = "perms"
            applicationIdSuffix = ".writeonly"
        }
        create("readback") {
            dimension = "perms"
            applicationIdSuffix = ".readback"
        }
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
    implementation("androidx.health.connect:connect-client:1.1.0")
    // connect-client brings coroutines 1.7.3; consistent resolution would pin the test
    // classpath to it and reject the 1.11.0 below, so the app declares 1.11.0 too.
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.11.0")

    androidTestImplementation("androidx.test:runner:1.7.0")
    androidTestImplementation("androidx.test:core:1.7.0")
    androidTestImplementation("androidx.test.ext:junit:1.3.0")
    androidTestImplementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.11.0")
}
