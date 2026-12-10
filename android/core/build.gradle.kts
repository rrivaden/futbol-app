// Android_Core (package futbol.core): pure Kotlin/JVM, kotlinx-serialization-json only; tests kotlin.test on JUnit 5.
import org.jetbrains.kotlin.gradle.dsl.JvmTarget

plugins {
    alias(libs.plugins.kotlin.jvm)
    alias(libs.plugins.kotlin.serialization)
}

// Build with JDK 21; bytecode stays Java 17 because :core ends up in both APKs (design "Technology stack", Java row).
java {
    sourceCompatibility = JavaVersion.VERSION_17
    targetCompatibility = JavaVersion.VERSION_17
}
kotlin {
    jvmToolchain(libs.versions.jvmToolchain.get().toInt())
    compilerOptions { jvmTarget = JvmTarget.JVM_17 }
}

dependencies {
    implementation(libs.kotlinx.serialization.json)
    testImplementation(libs.kotlin.test)
    testImplementation(platform(libs.junit.bom))
    testImplementation(libs.junit.jupiter)
    testRuntimeOnly(libs.junit.platform.launcher)
}

// Vector_Runner (task 4.5): the shared vectors and the Garmin strings are test inputs, so editing
// one reruns :core:test instead of reporting PASS from stale results.
val sharedDir = rootProject.projectDir.resolve("../shared").canonicalFile
val garminStrings = sharedDir.resolve("../garmin/resources/strings/strings.xml").canonicalFile
tasks.test {
    useJUnitPlatform()
    systemProperty("futbol.shared", sharedDir.path)
    inputs.dir(sharedDir).withPathSensitivity(PathSensitivity.RELATIVE).withPropertyName("futbolShared")
    inputs.file(garminStrings).withPathSensitivity(PathSensitivity.RELATIVE).withPropertyName("garminStrings")
}
