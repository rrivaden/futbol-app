# Spikes (phase 0)

Throwaway projects that answered design questions before the apps were written. Each is kept as a record; they are not built by CI and not maintained. Results and findings are in `docs/testing.md`, section "Spike records (phase 0)". S2, S3 and S9 have no project here; they ran on the Build_Host against the real packages.

| Spike | What it proved | `docs/testing.md` section |
|---|---|---|
| S1 `s1-watch` | A watch app with HealthKit builds and runs on the simulator without a paid account | "Spike S1: Mac toolchain" |
| S2 (no project) | Apple core tests run on Linux in the `swift` Docker image | "Spike S2: Swift on Linux" |
| S3 (no project) | Android builds and Robolectric/Roborazzi run natively on the Build_Host | "Spike S3: Android on the Build_Host (Linux)" |
| S4 `s4-wear` | A Wear OS emulator runs the foreground workout service, with the fallbacks found | "Spike S4: Wear emulator on the Mac" |
| S5 `s5-data-layer` | A data item with a 500 KB asset reaches the phone app and is acked | "Spike S5: Data Layer" |
| S6 `s6-workout` | A watchOS workout session saves to HealthKit, with a manual HealthKit grant | "Spike S6: watchOS workout" |
| S7 `s7-watchconnectivity` | WatchConnectivity transfers work between paired simulators with a `wcd` shim (now `apple/tools/wcd-shim/`) | "Spike S7: WatchConnectivity" |
| S8 `s8-health-connect` | Health Connect records read back and overwrite as designed | "Spike S8: Health Connect" |
| S9 (no project) | A handwritten vector becomes a generated Monkey C test (`tools/vectorgen`) | "Spike S9: Vector generator" |

No prebuilt APKs are tracked in Git (`git ls-files` shows none under `spikes/s4-wear`).
