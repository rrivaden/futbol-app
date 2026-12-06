# Design review: multi-platform-watch-apps

Reviewed: `.kiro/specs/multi-platform-watch-apps/{requirements.md, design.md, tasks.md}` (untracked on `main`, HEAD 9cde260) against the user's brief and messages, the four existing specs, `source/`, `test/`, `scripts/` and `tools/`.

**Verdict: CHANGES_REQUESTED** (1 HIGH, 15 MEDIUM, 9 NIT)

The spec is thorough. The Parity Matrix covers F1 to F28 plus G1 to G5 with per-platform APIs, and decisions 2 and 3 have options, trade-offs and recommendations. The blocking problem is decision 1. The spec records "two fully native apps" as decided by the user. The user did not decide that: they asked what its benefit is and lean toward a shared core. The remaining findings are smaller gaps that a coder would otherwise have to resolve alone.

## Findings

### 1. HIGH: Open decision 1 is presented as decided, contrary to the brief and the user's messages

Where:
- requirements.md, "Decisions taken by the user", bullet 2 ("Open decision 1 is decided: two fully native app families")
- Req 1.5, Req 17.1
- Out of Scope, bullet 3 (excludes Kotlin Multiplatform)
- design.md, Overview, and "Decision 1 (decided by the user)" ("It was rejected by the user")
- tasks.md, Overview

The user's message 5 item 2 is a question: "What is the benefit of two fully native apps?". The brief lists decision 1 as open, says "the user leans toward a shared core (e.g. Kotlin Multiplatform)", and requires a comparison on code sharing, watchOS toolchain maturity, binary size and memory on the watch, health/workout API fit, and maintenance. The design lists native benefits only and gives a two-sentence rejection note. It has no comparison on those dimensions and no recommendation. The user's reorganization answer ("re-organized if we can get to share the source code") also depends on this decision, so decision 2 is framed on an outcome the user has not chosen.

Fix:
- Rename the section to "Open decision 1: shared core vs two native families" and remove "decided"/"rejected by the user" everywhere listed above. Change Req 17.1 to "THE design SHALL analyze open decision 1 … with a recommendation", and move KMP out of Out of Scope.
- Add a comparison table with one row per brief dimension plus two rows the codebase makes relevant. Columns: KMP shared core (native UI and health adapters) | Two native families. Facts to put in it:
  - Code sharing. About 2,700 lines of rules (`source/core`) and about 21,000 lines of Garmin tests (`test/*.mc`). KMP ports both once; the native option ports both twice.
  - watchOS toolchain maturity. `watchosArm64`/`watchosSimulatorArm64` are tier 2. Apple Watch Series 4 to 8 use arm64_32. Kotlin/Native builds Apple targets on macOS only. The Swift interop route (Obj-C header, SKIE, or Swift export) needs to be named.
  - Binary size and memory on the watch. Kotlin/Native runtime plus core framework versus pure Swift. Give a measured figure or put the question in a spike.
  - Health/workout API fit. Identical for both options, because Health Services, HealthKit and Health Connect stay in native adapters either way. State this explicitly.
  - Maintenance. One core plus one vector run versus three cores kept in step by vectors.
  - Linux testability. KMP `commonTest` runs on the JVM on the Build_Host. The native option runs Swift in Docker.
  - Debugging on the watch.
- Give an explicit recommendation, conditional on a new spike if needed. Example: "S10 KMP on watchOS: build a 3k-line core for `watchosSimulatorArm64` and `watchosArm64`, call it from SwiftUI, measure the `.app` size delta and resident memory in the simulator; pass if the size delta is under N MB and the 1 Hz tick runs."
- Show what changes per option:
  - Layout. KMP: `core/` Gradle KMP module with `commonMain`, `jvmTest` and Apple targets, consumed by `android/` and `apple/`. Native: today's `android/core` plus `apple/FutbolCore`.
  - Tasks. KMP merges phases 4 and 7 into one core phase plus an XCFramework build task on the Mac.
  - Reqs 1.1 to 1.5.
  - Tag tasks `[D1-KMP]` / `[D1-NATIVE]` the way D2/D3 tasks are already tagged.
- Reword decision 2 so it covers both D1 outcomes. Under KMP, the move into `garmin/` sits next to a genuinely shared `core/`. That is the case the user said would justify the reorganization.

### 2. MEDIUM: The text-parity rule conflicts with the Action_Bar labels and with new-platform texts

Where: Req 2.5, Req 3.1, Req 11.7, Property 8.

Req 2.5 requires the Garmin text for "every shared label". "Shared" is never defined as a list. Req 3.1 introduces the labels "Start", "On pitch" and "Options", which do not exist in `resources/strings/strings.xml`. Some Garmin hints assume a physical button: `PressToStart` "Press to start", `NextPeriodHint` "Press for $1$", `OptionsHint` "Press for options". Those hints are wrong next to an on-screen Action_Bar. New texts ("Match recovered", "Recording ended by the watch", "Health access needed", "Another workout is active", "n not synced", "Not in Health Connect") have no ids. A coder cannot write Property 8 without guessing.

Fix: add a "Strings" table to design.md with three explicit lists:
- (a) Shared ids that must equal `strings.xml`. Enumerate them, e.g. `Sideline`, `Resume`, `Stop`, `Half1st`, … `AwayWinsFormat`.
- (b) Garmin ids not used on the new platforms, each with a reason: `PressToStart`, `NextPeriodHint`, `OptionsHint`, `RecordingTip`, `RecordingTipText`.
- (c) New-platform-only ids with exact texts: the Action_Bar labels (`ActStart` "Start", `ActOnPitch` "On pitch", `ActOptions` "Options", and so on) and the new toasts.

Property 8 then checks list (a) only.

### 3. MEDIUM: The source of `elapsedTimeMs` (Summary "Elapsed") is undefined on the new platforms

Where: design.md, Ports (`MetricsSnapshot`), `HsMetrics`, `HKMetrics`, Parity F20.

`MatchController.summaryElapsedMs()` and `_freezeElapsed` read `MetricsSnapshot.elapsedTimeMs`. On Garmin that is `Activity.Info.elapsedTime` (`source/platform/ActivityMetrics.mc:21`), which is wall-clock time and includes stopped time. Neither adapter says where the value comes from. The obvious platform values, Health Services active duration and `HKLiveWorkoutBuilder.elapsedTime`, exclude paused time. After Stop → Save menu → Resume (`rec.stop()` pauses the exercise), Elapsed would therefore differ from Garmin.

Fix: in both adapters, set `elapsedTimeMs = TimeSource.nowMs() − createdAtMs`, where `createdAtMs` is recorded when `RecorderPort.create` succeeds. Take `timerTimeMs` from the platform active duration (diagnostic only, as on Garmin). Add a vector "stop, wait 60 s in the Save menu, resume, stop again" that asserts `summaryElapsedMs`, and state the rule in Parity F20.

### 4. MEDIUM: Wear OS foreground-service type and Health Services data types are not tied to granted permissions

Where: Wear `MatchService` (`startForeground(..., HEALTH or LOCATION)`), `HsRecorder.create`, Error Handling row "Permission request … Denied → Match still starts".

On API 34+ (Wear OS 5, the spike image), `startForeground` with type `health` requires one of `ACTIVITY_RECOGNITION`, `BODY_SENSORS` or `HIGH_SAMPLING_RATE_SENSORS` (or the API 36 health permissions). Type `location` requires a granted location permission. Otherwise it throws `SecurityException`. Health Services also rejects data types whose permission is missing. The design's "Match still starts with HR --" path would crash.

Fix: add this rule to `MatchService` and `HsRecorder`:
- type = `HEALTH` if (`ACTIVITY_RECOGNITION` or `BODY_SENSORS`/`READ_HEART_RATE` granted), plus `LOCATION` if `ACCESS_FINE_LOCATION` granted.
- If the type is empty, `create()` returns false and the toast reads "Permissions needed" (new string id), which opens the permission flow.
- `ExerciseConfig` data types = supported ∩ permitted (HR types only with the HR permission; `LOCATION`, plus `isGpsEnabled`, only with location).

Add JVM tests for each permission combination.

### 5. MEDIUM: Data Layer prerequisites and the watch-side retry trigger are unspecified

Where: Decision 3 sync, Wear `Outbox`/`DataLayerSync`, `PhoneListenerService`, Req 9.2 and 9.4, layout (`futbol.wear`, `futbol.phone` are code packages only).

The Wear Data Layer delivers only between apps with the same `applicationId` and the same signing certificate. The design names Kotlin packages but no `applicationId` and no signing key. APKs built on the Build_Host and on the Mac get different debug keys. Req 9.4 says "retry when the phone is reachable" without a mechanism. If the ack message is lost after the phone deleted the data item, nothing in the design resends.

Fix:
- Set `applicationId = "io.github.rrivaden.futbol"` in both `:wear` and `:phone` (namespaces may differ).
- Use one debug keystore for both modules on every machine: `android/debug.keystore`, debug-only, committed, documented as non-secret.
- Retry rule: on `MatchService` start, on each PreMatch display, and on `CapabilityClient` capability `futbol_phone` becoming reachable, re-put every `pending` record. Use `PutDataRequest.setUrgent()` and include a `sentAtMs` field so that each put is a change.
- The phone re-acks duplicates (already specified).

### 6. MEDIUM: HealthKit authorization in automated simulator tests is unspecified

Where: Req 13.6, task 8.10, S6, Testing Strategy Watch_App row.

Android grants permissions with `adb shell pm grant`. Apple has no equivalent: `xcrun simctl privacy` has no HealthKit service, and the authorization sheet blocks an unattended XCTest.

Fix: add a setup XCUITest `HealthAuthSetupTest`. It launches the app, triggers `requestAuthorization`, and taps the sheet's "Turn On All" and "Allow" buttons (watch the system alert from the UI test). It runs first in `watch-ui-test` and `watch-test`. Add "authorization persists across test runs until simulator erase" to S6's pass condition. Fallback: a manual one-time grant per simulator, documented in `docs/testing.md`. Location: `xcrun simctl privacy <udid> grant location <bundle-id>`.

### 7. MEDIUM: The Health Connect `SpeedRecord` has no data source in the Match_Record

Where: Health store mapping ("`SpeedRecord` from route speeds"), Match_Record (`route` items are `[epochMs, lat, lon, accuracyM]`).

The route carries no speed. The companion would have to derive speed from positions, which the design does not specify.

Fix: make route items `[epochMs, lat, lon, accuracyM, speedMps|null]`, filled from the Health Services location/speed or `CLLocation.speed` (null when `speedAccuracy` < 0). Update the schema, the validator (speed 0..15 or null) and the fixtures. `SpeedRecord` samples come from that fifth element.

### 8. MEDIUM: The HealthKit mapping drops the per-Period FIT lap fields and mislabels the field ids

Where: Health store mapping row "Developer fields 2–13" → workout metadata; Req 8.3.

`FitSchema.mc` lap fields are 0 `period`, 1 `stoppage_time`, 10 `playing_time` and 11 `sideline_time`. Session fields are 2 to 9, 12 and 13. The HealthKit metadata lists only match-level keys plus `FutbolPeriod`. Per-Period stoppage, Playing Time and Sideline time are lost from HealthKit, and with D3 option B they are lost entirely.

Fix: on each `.segment` event, add the metadata `FutbolPeriod`, `FutbolStoppageSeconds`, `FutbolPlayingSeconds` and `FutbolSidelineSeconds`. Keep the session keys on the workout, mapped to field ids 2 to 9, 12 and 13. Correct the row labels accordingly. For Health Connect, state which per-lap values go into the session `notes` (format string), or mark them "Match_Record only".

### 9. MEDIUM: The Max HR zone bounds are ambiguous

Where: Req 6.3 ("five zones at 50, 60, 70, 80 and 90 %") vs Property 5 ("6 ascending bounds").

`HrZones.zoneFor` needs 6 values `[z1min, z1max, z2max, z3max, z4max, z5max]`. The requirement gives 5 percentages and no rounding rule.

Fix: `fromMaxHr(m) = [round(0.5m), round(0.6m), round(0.7m), round(0.8m), round(0.9m), m]`, using integer round-half-up. HR below `round(0.5m)` shows no zone; HR above `m` shows zone 5 (existing `zoneFor`). Add a table vector for m = 100, 185 and 230.

### 10. MEDIUM: The foreground-service lifetime conflicts between requirements and design

Where: Req 4.1 ("WHILE a Match is in progress (kickoff to Summary)") vs Wear `MatchService` ("`stopForeground` after Save/Discard").

If the requirement wins, the process can be killed in the Save menu with an unsaved Match.

Fix: Req 4.1 reads "from kickoff until Save or Discard completes (including Summary and the Save menu)". Apply the same wording to the `HKWorkoutSession` lifetime and to Req 4.2.

### 11. MEDIUM: The "Recording ended by the watch" path is ambiguous

Where: Req 4.9 ("enter the Summary Screen, save what was recorded … offer no Resume") vs Error Handling ("Save menu without Resume; Save writes the Match_Record").

It is unclear whether the app saves automatically or the user chooses Save, and whether Discard is offered.

Fix (choose one and write it in both places). Recommended: "enter Summary with `EndReason.LOST`; the Save menu offers Save and Discard, no Resume; nothing is written until the user chooses." Also state what happens if the app is killed in this state: the journal holds `recorderLost`, and recovery takes the Req 4.6 STOPPED path.

### 12. MEDIUM: Req 6.2 conflicts with the design's Apple "Not saved" adaptation

Where: Req 6.2 ("a failed write SHALL show 'Not saved'" for both apps) vs Parity F22 watchOS ("`UserDefaults` cannot report failure, so 'Not saved' never shows").

Fix: Req 6.2 reads "THE Wear_App SHALL show 'Not saved' when `commit()` returns false; THE Watch_App cannot detect a failed `UserDefaults` write and shows no toast (Parity F22 adaptation)."

### 13. MEDIUM: The batched Garmin test runner cannot see `test/generated/`

Where: design "Generated Monkey C tests" ("the batcher treats generated files as test files"), tasks 2.2 and 2.3.

`plan_test_batches` in `scripts/build.sh` uses `os.listdir(test_dir)`, which is flat, and `cmd_run_tests_batched` copies `"$PROJECT_ROOT/test/$f"`. Files in a subdirectory are never planned or copied. The design does not say how this changes.

Fix (pick one and specify it): (a) change the planner to scan `test/*.mc` and `test/generated/*.mc` and emit paths relative to `test/`, with `cp` using that relative path and a flat destination name (`Vec*` names are unique); or (b) have the generator write flat files `test/Vec<Name>Test.mc` and git-ignore `test/Vec*Test.mc` (`garmin/test/Vec*Test.mc` under D2-A). Option (b) needs no planner change. In both cases, state that `scripts/build.sh test` picks the files up through the `source;test` sourcePath.

### 14. MEDIUM: The new Mailbox actions run Build_Host-supplied code on the Mac, and the design does not say so

Where: design "Build split and automation", Mailbox actions; Req 14.3; task 3.4.

Today the allowlisted words run fixed logic in the Mac's own `mac-sim.sh`. The new words rsync the Build_Host tree and then run `scripts/android.sh`/`apple.sh` and Gradle from it. Anyone who can write to the Build_Host tree can then execute arbitrary code on the Mac. That widens trust, and the user should approve it knowingly.

Fix: add a "Trust" paragraph stating this explicitly. Mitigations:
- rsync only `git ls-files` output plus the generated inputs, into `~/futbol-src`, with `--delete` confined to that directory.
- No credentials or keychain access are needed by the actions.
- The actions are run by the user's normal account.
- The user enables the new words with a `mac-sim.sh --allow-build-actions` flag.

### 15. MEDIUM: The Build_Host's glibc 2.26 is not considered for the Android toolchain and Roborazzi

Where: Req 14.1, S3, Technology stack.

The Build_Host runs glibc 2.26 (`ldd --version`). The earlier feasibility report found Garmin native tools unusable for exactly this reason. Robolectric native graphics, which Roborazzi needs, and other native SDK binaries may need a newer glibc. S3's fallback moves screenshots to the Mac. A closer fallback already exists in this repo: Docker on the Build_Host, as `tools/sim-docker` does for Garmin.

Fix: S3 records glibc and runs one Roborazzi test natively. If that fails, the fallback is an Ubuntu 22.04 JDK 17 Docker image wrapping `scripts/android.sh` (`tools/android-docker/`). The Mac is the last resort. Update Req 14.1 to "natively or in Docker".

### 16. MEDIUM: Two Garmin cues are missing from the parity mapping

Where: Req 5, Parity F5 and F18.

- The unlock cue: hold-to-unlock plays a 100 ms vibration (`InputDelegates.mc` `_shortVibe`). It is not in Req 5.1/5.2 or F18.
- The end-of-half tone: `Alerts.endOfHalf` also plays `TONE_ALARM` where the device supports tones and `tonesOn`. Req 5.3 ("no tone of their own") is a fair choice, but it is not recorded as an adaptation with a reason.

Fix: add to Req 5.1 "unlock 100 ms", to Req 5.2 "unlock `.click`", and to F18 "unlock cue". Add a Parity F5 note: "Garmin plays an alarm tone where supported (not on vívoactive 3 Music); new apps play none because watch speakers are off by default during workouts and system sound settings apply (adaptation)."

### 17. NIT: The Behaviour_Vector example contradicts its own title

Where: design "Behaviour_Vector format".

The title says "… End shootout, Resume, Save". `final` has `state: SAVE_MENU`, and `recorder` ends with `stop`, with no second `start` or `save`.

Fix: either end the title at "End shootout" or use `final.state: PRE_MATCH` and `recorder: [..., "stop", "start", "stop", "save"]`.

### 18. NIT: The 0.8 s hold is attributed to Garmin

Where: Req 3.5 ("at least 0.8 s … as on the Garmin_App").

Garmin uses the system `onHold`, whose duration the device decides.

Fix: "at least 0.8 s (new-platform value; Garmin uses the system hold)".

### 19. NIT: The layout puts the developer key under `bin/`

Where: Repository layout (`bin/  developer_key.*`).

`scripts/build.sh` uses `$PROJECT_ROOT/developer_key.der`.

Fix: show `developer_key.*` at the root and `bin/` separately (both git-ignored).

### 20. NIT: The move commit leaves an intermediate commit that does not build

Where: Req 12.1 and task 1.2 ("no content changes"), then task 1.3 updates `scripts/build.sh`.

Fix: do 1.2 and 1.3 in one commit ("moves plus the `GARMIN_DIR` path edits in `scripts/build.sh`"), and keep `git log --follow` working by making no other content changes.

### 21. NIT: Req 15.2 calls workout processing an entitlement

Where: Req 15.2.

`workout-processing` is a `WKBackgroundModes` Info.plist value; the entitlement is `com.apple.developer.healthkit`.

Fix: "no entitlement beyond HealthKit; Info.plist background mode `workout-processing` only."

### 22. NIT: Some watchOS input and status claims have no spike

Where: Input on watchOS (hidden button with `.handGestureShortcut(.primaryAction)` while visually hidden), Parity F1 (HR status from `HKAnchoredObjectQuery` during `prepare()`).

Fix: add both to S6. Double Tap fires on a zero-opacity button, and HR samples are available before `startActivity`. If not, the fallback is "HR status `--` until kickoff".

### 23. NIT: F28 says the correction happens "at start"

Where: Parity F28 ("`SettingsModel` correction at start").

Garmin forces 2 in `FutbolApp.onStart` (app start), not at kickoff.

Fix: "forced to 2 at app start, as `FutbolApp.onStart`".

### 24. NIT: Calories differ between platforms and the difference is not stated

Where: Parity F9 watchOS.

HealthKit's live builder gives active energy; Garmin `calories` is total. Fix: state "watchOS shows active kcal (adaptation)", or add basal energy if collected (S6).

### 25. NIT: The deliverable is not yet committed

Where: `git status`.

`.kiro/specs/multi-platform-watch-apps/` is untracked. The brief's proof of done includes the commit.

Fix: after revision, commit `requirements.md`, `design.md`, `tasks.md` and `.config.kiro` on `main` (no push).

## Verified Assumptions

- The Garmin core read-model and intent names used by the vectors exist in `source/core/MatchController.mc`: `onButton`, `onResumeTapped`, `onStopTapped`, `onEndHalfConfirmed`, `onFullTimeEndMatch`, `onExtraTimeChosen`, `onPenaltiesChosen`, `onKick`, `onUndoKick`, `onEndShootoutConfirmed`, `onEndMatchConfirmed`, `onResumeChosen`, `onSaveChosen`, `onDiscardConfirmed`, `tick`, `setLocked`, `onGoal`, `onUndoGoal`, `onAppExit`, `apply*`, `clockMs`, `stoppageMs`, `periodPlayingMs`, `summaryElapsedMs`, `alertCount`, `decidedCount`, `offersExtraTime`, `breakKind`, `startFailed`.
- `Ports.mc` has `setLapFields`, `refreshLive`, `setSessionFields` and `setKnockoutFields`, which `updateFacts` replaces. `MetricsSnapshot` fields match the design's list.
- `test/Fakes.mc` defines `FakeTime`, `FakeRecorder` (with a call log and field values), `FakeMetrics`, `FakeGps`, `FakeAlerts` and `MemoryStore`. `test/Prng.mc` is the LCG `s' = (s·1103515245 + 12345) mod 2^31`.
- Settings keys, ranges and defaults match `SettingsModel.mc`: halfLen 1..60/45, position 0..4/0, scoreOn true, clockDown true, etLen 1..halfLen/15 with the cap write, knockout false, remindOff. numPeriods is 1..4 in the core and forced to 2 by `FutbolApp.onStart`.
- Haptics: end of half is 1000/300/1000 ms, Shootout decided is the same without a tone, goal is 150 ms, Sideline is 600 ms on and 300 ms off (`Alerts.mc`).
- Shootout cap is 30 Kicks per team (`Shootout.MAX_KICKS`), consistent with the validator.
- InputPolicy rules match the design: integer w/2 and h/2 quadrants, goals on page 0 only, `onBack` and `consumesUnmapped` per state.
- FIT field ids 0 to 13 and the Training/Cardio sport pair with the name "Soccer" (`FitSchema.mc`, `SessionRecorder.mc`).
- `Renderer.periodName`/`endText`/`endHalfLabel` and `Toast.halfTimeIfDue` exist and are the presenter references.
- `monkey.jungle` and `tour.jungle` use relative paths. `scripts/build.sh` derives every path from `PROJECT_ROOT`. Commands are `release`, `test`, `run-tests`, `run-tests-batched`, `tour` and `tour-shots`.
- `mac-sim.sh` has `--watch` and `REMOTE_DIR`; `sim-request.sh` has an allowlist that rejects unknown actions.
- The Build_Host has no `/dev/kvm`, JDK 17 and Node 20 (≥ 18), and Docker is available. The current date is Nov 2026, consistent with the research notes.
- `.config.kiro` exists in the new spec folder, following the existing spec conventions.
- Every Garmin feature in the four specs and in `source/ui` maps to an F row or a G row, except the cues in finding 16.
- Core size is about 2,700 lines (`source/core`), close to the design's "about 3,000"; tests are about 21,000 lines.

## Unverified / Wrong Assumptions

- **Wrong:** "Open decision 1 is decided … rejected by the user" (finding 1).
- **Wrong:** "Developer fields 2–13" mapped as session metadata. Fields 10 and 11 are lap fields, and fields 0, 1, 10 and 11 per Period are dropped (finding 8).
- **Wrong:** "SpeedRecord from route speeds". Route items carry no speed (finding 7).
- **Wrong:** "the batcher treats generated files as test files" with files in `test/generated/`. The planner is flat (finding 13).
- **Wrong:** the 0.8 s hold is "as on the Garmin_App" (finding 18).
- **Unverified:** Kotlin 2.4.0 release date, the Health Connect client version and `compileSdk 36` requirement, and the claim that Wear OS 4+ synthetic data is incompatible with GPX playback. These cannot be checked offline; S3, S4 and S8 should record the actual versions.
- **Unverified:** Robolectric native graphics and the Android SDK native tools run on glibc 2.26 (finding 15).
- **Unverified:** `WearableButtons.getButtonCount(context) > 1` means a usable `KEYCODE_STEM_1` exists. Whether the count includes the primary button should be confirmed in S4.
- **Unverified:** Health Connect accepts writes from a `WearableListenerService` in the background (the design already hedges with foreground retry).
- **Unverified:** the watchOS simulator delivers HR, energy and distance builder samples for `.soccer`, haptics play in Always On, Double Tap works on a hidden button, and HR samples arrive during `prepare()` (S6, finding 22).
- **Unverified:** HealthKit capability without a paid developer account (S1 covers it).
