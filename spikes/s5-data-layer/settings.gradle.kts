// Throwaway project for spike S5 (Wear OS Data Layer, watch -> phone). Not part of android/.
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
rootProject.name = "s5-data-layer"
include(":wear", ":phone")
