// Wear_App (namespace futbol.wear); dependencies are the design's Wear_App stack (phase 5 plan §5).
import java.util.zip.ZipFile
import org.jetbrains.kotlin.gradle.dsl.JvmTarget

plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.compose)
    alias(libs.plugins.roborazzi)
}

android {
    namespace = "futbol.wear"
    // API 37.1 (design "Technology stack"; spike S3: current AndroidX fails checkDebugAarMetadata below it).
    compileSdk {
        version = release(libs.versions.compileSdk.get().toInt()) {
            minorApiLevel = libs.versions.compileSdkMinor.get().toInt()
        }
    }
    defaultConfig {
        // Same applicationId and certificate as :phone: the Data Layer connects only such apps.
        applicationId = "io.github.rrivaden.futbol"
        minSdk = libs.versions.wearMinSdk.get().toInt()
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
}

kotlin {
    jvmToolchain(libs.versions.jvmToolchain.get().toInt())
    compilerOptions { jvmTarget = JvmTarget.JVM_17 }
}

// Robolectric 4.18 needs a Java 21 test JVM for SDK 35+ sandboxes (spike S3).
tasks.withType<Test>().configureEach {
    javaLauncher.set(javaToolchains.launcherFor { languageVersion.set(JavaLanguageVersion.of(libs.versions.jvmToolchain.get().toInt())) })
    // Roborazzi baselines (task 5.7): the shots tests pass explicit paths under src/test/screenshots,
    // so declare them as an input; otherwise a changed baseline leaves verifyRoborazziDebug UP-TO-DATE.
    inputs.dir(layout.projectDirectory.dir("src/test/screenshots"))
        .withPathSensitivity(PathSensitivity.RELATIVE).optional().withPropertyName("roborazziBaselines")
}

dependencies {
    implementation(project(":core"))
    implementation(platform(libs.compose.bom))
    implementation(libs.activity.compose)
    implementation(libs.core.ktx)
    implementation(libs.wear.compose.material3)
    implementation(libs.wear.compose.foundation)
    implementation(libs.wear)
    implementation(libs.wear.ongoing)
    implementation(libs.health.services.client)
    implementation(libs.concurrent.futures.ktx)
    implementation(libs.play.services.wearable)
    implementation(libs.kotlinx.coroutines.android)
    implementation(libs.lifecycle.service)
    // JSON-tree codec of the journal (task 5.9); no serialization compiler plugin in :wear.
    implementation(libs.kotlinx.serialization.json)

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
}

// Demo assets (task 5.8): the shared tour vector, HR fixture and pitch route, copied into the
// debug APK only under assets/demo/. Release builds never see them (checkReleaseNoDemo).
abstract class DemoAssetsTask : DefaultTask() {
    @get:InputFiles abstract val sources: ConfigurableFileCollection
    @get:OutputDirectory abstract val outputDir: DirectoryProperty
    @TaskAction fun copy() {
        val out = outputDir.get().asFile.resolve("demo")
        out.deleteRecursively()
        out.mkdirs()
        sources.files.forEach { it.copyTo(out.resolve(it.name), overwrite = true) }
    }
}
val sharedDir = rootProject.projectDir.resolve("../shared").canonicalFile
val demoAssets = tasks.register<DemoAssetsTask>("generateDemoAssets") {
    sources.from(
        sharedDir.resolve("vectors/tour.json"),
        sharedDir.resolve("fixtures/hr/match-hr.csv"),
        sharedDir.resolve("fixtures/routes/pitch-loop.gpx"),
    )
}
androidComponents {
    onVariants(selector().withBuildType("debug")) { v ->
        v.sources.assets?.addGeneratedSourceDirectory(demoAssets, DemoAssetsTask::outputDir)
    }
}
// Release must not contain demo code or assets (Requirement 16.3, task 5.8): scans every dex of
// the release APK for the type prefix Lfutbol/wear/demo/ and the APK for assets/demo/ entries.
tasks.register("checkReleaseNoDemo") {
    dependsOn("assembleRelease")
    val apkDir = layout.buildDirectory.dir("outputs/apk/release")
    doLast {
        val apks = apkDir.get().asFile.listFiles { f -> f.name.endsWith(".apk") }.orEmpty()
        check(apks.isNotEmpty()) { "no release APK in ${apkDir.get().asFile}" }
        val needle = "Lfutbol/wear/demo/".toByteArray()
        apks.forEach { apk ->
            ZipFile(apk).use { zip ->
                zip.entries().asSequence().forEach { e ->
                    check(!e.name.startsWith("assets/demo/")) { "${apk.name}: demo asset ${e.name}" }
                    if (e.name.endsWith(".dex")) {
                        val b = zip.getInputStream(e).readBytes()
                        val hit = (0..b.size - needle.size).any { i -> needle.indices.all { b[i + it] == needle[it] } }
                        check(!hit) { "${apk.name}: ${e.name} contains futbol/wear/demo classes" }
                    }
                }
            }
        }
        println("checkReleaseNoDemo: ${apks.size} release APK(s) free of demo code and assets")
    }
}
