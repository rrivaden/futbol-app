// Android Gradle root (design "Repository layout"): :core (pure Kotlin), :wear (Wear_App), :phone (Android_Companion).
pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}
dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google()
        mavenCentral()
    }
}
rootProject.name = "futbol-android"
include(":core", ":wear", ":phone")
