// AGP 9 has built-in Kotlin for Android modules; the Kotlin plugin lines pin the KGP version (2.4.x)
// for :core (kotlin("jvm")) and the compose and serialization compiler plugins.
plugins {
    alias(libs.plugins.android.application) apply false
    alias(libs.plugins.kotlin.jvm) apply false
    alias(libs.plugins.kotlin.compose) apply false
    alias(libs.plugins.kotlin.serialization) apply false
    alias(libs.plugins.roborazzi) apply false
}
