# Android_Companion (`:phone`)

Phone companion of the Wear_App (design "Android_Companion"; phase 6 phone plan in `.agents/tasks/multi-platform-watch-apps/phase-6-phone-plan.md`). Build and test with `scripts/android.sh` (`jvm-test`, `shots`, `lint`, `assemble`).

- JVM tests read the shared fixtures through `src/test/kotlin/futbol/phone/Fixtures.kt` (repository root found from `user.dir`).
- Instrumented tests read them from the test APK assets: `build.gradle.kts` adds `shared/fixtures` as an `androidTest` assets directory, so the APK has `assets/match-record/*.json` and `assets/fit/*.fit` (`src/androidTest/kotlin/futbol/phone/AndroidFixtures.kt`).
- Matches are stored in `filesDir/matches/` (`<id>.json`, `<id>.health`) by `store/MatchStore.kt`.
