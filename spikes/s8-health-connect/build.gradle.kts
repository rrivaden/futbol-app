// AGP 9 has built-in Kotlin; the Kotlin plugin line only pins the KGP version (2.4.x, as in the design).
plugins {
    id("com.android.application") version "9.5.3" apply false
    id("org.jetbrains.kotlin.android") version "2.4.21" apply false
}
