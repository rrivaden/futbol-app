# Parity checklist

This file is the checklist form of the Parity Matrix in
`.kiro/specs/multi-platform-watch-apps/design.md` (Requirements 1.6, 2.2, 2.3).
The design's table is the source of truth for components, APIs and adaptations.
This file only records which test proves each row on each platform.

## How to fill it

- Rows use the design's IDs and short names: F1 to F28 (Garmin features), G1 to G5
  (Garmin-only items), C1 to C4 (decision 3 C companion features).
- Columns: Core (Kotlin) = Android_Core, Core (Swift) = Apple_Core, Wear = Wear_App,
  watchOS = Watch_App, Android comp. = Android_Companion, iOS comp. = iOS_Companion.
- Each open cell is `[ ]`. When a passing test covers the row on that platform, change it
  to `[x]` followed by the test name, for example `[x] MatchControllerTest.stoppageAfterLengthChange`
  or `[x] vector stoppage-*`. Several tests are separated by `;`.
- An adapted behaviour (footnotes and the design's "adaptation" notes) needs a test of the
  adapted behaviour on that platform (Requirement 2.3).
- `n/a — reason` cells are fixed by the design and need no test. Do not turn an open cell
  into `n/a` without changing the design first.
- A row is done only when every cell is `[x] <test>` or `n/a — reason`. Task 10.4 checks
  that every row is done.
- Who fills what: task 4.14 Core (Kotlin), task 7.8 Core (Swift), task 5.13 Wear,
  task 8.11 watchOS, task 6.7 Android comp., task 9.4 iOS comp.; rows C1 to C4 are filled by
  tasks 6.35 (Android columns) and 9.34 (Apple columns).

## Garmin features (F1 to F28)

| # | Feature | Core (Kotlin) | Core (Swift) | Wear | watchOS | Android comp. | iOS comp. |
|---|---|---|---|---|---|---|---|
| F1 | Pre-match: GPS/HR status, "45 min × 2", start hint, Settings, back exits [^f1] | [x] vector present-prematch-01; PreMatchAndActionBarTest | [ ] | [x] RoundScreenshotTest/SquareScreenshotTest preMatch; PreMatchStarterTest; StartGateTest; BackHandlerTest.backWithNoOverlayDuringAMatchDoesNothingAndOnPreMatchFinishes | [ ] | n/a — companion shows nothing live | n/a — companion shows nothing live |
| F2 | Start: Session + Period 1, "Can't start" | [x] MatchControllerLifecycleTest.startFromPreMatch; MatchControllerLifecycleTest.createFailureStaysInPreMatch | [ ] | [x] WearIntegrationTest.matchFromKickoffToSaveLeavesOnePendingValidRecord; HsRecorderTest.createFailsWithoutGateCapabilitiesOnApiErrorOrUnbound; HsRecorderTest.firstStartStartsLaterStartResumes | [ ] | n/a — watch only | n/a — watch only |
| F3 | Match Clock per Period, Count down display | [x] MatchClockPropertyTest; SettingsClockDownPropertyTest; vector regulation-01 | [ ] | [x] TickerTest; AmbientControllerTest.modelCountDownRoundsMinutesUpAndHidesScoreWhenOff; OngoingMatchTest.countDownUntilThePeriodLengthThenUp | [ ] | n/a — watch only | n/a — watch only |
| F4 | Stoppage "+mm:ss" | [x] vector regulation-01; MatchControllerPeriodLengthPropertyTest; FormatPropertyTest | [ ] | [x] AmbientControllerTest.modelCountUpRoundsMinutesDown; OngoingMatchTest.countUpStatusPerState; ScreenshotTest state(stoppage) | [ ] | [ ] | [ ] |
| F5 | End-of-half alert + banner, re-arm on length change [^f5] | [x] MatchControllerP6Test; vector length-changes-*; OverlayEventsPropertyTest | [ ] | [x] HapticsTest.eachCuePlaysItsWaveform; ScreenshotTest overlays; androidTest DemoEndPathsTest.finishedAfterTwoHalves | [ ] | n/a — watch only | n/a — watch only |
| F6 | Half prompt on the Primary_Action once due | [x] vector present-action-bar-01; PreMatchAndActionBarTest.actionBarPerState | [ ] | [x] WearRootTest.routesEveryStateFromPreMatchToTheSaveMenu; KeyMappingTest.stem1RunsThePrimaryActionOncePerPress; DemoEndPathsTest.stem1IsPrimaryAction | [ ] | n/a — watch only | n/a — watch only |
| F7 | On pitch / Sideline toggle, Sideline screen, timer keeps running | [x] vector sideline-01; vector present-sideline-01; MatchControllerSidelinePropertyTest [^gsl] | [ ] | [x] RoundScreenshotTest/SquareScreenshotTest sideline; BackHandlerTest.backOnAConfirmationInSidelineClosesOnlyTheDialog; WearRootTest.routesEveryStateFromPreMatchToTheSaveMenu | [ ] | n/a — watch only | n/a — watch only |
| F8 | Playing/Sideline time, on-pitch odometer [^core] | [x] MatchControllerP4Test; MatchControllerPlayingTimeEquivalencePropertyTest | [ ] | [x] HsMetricsTest.stopWait60sResumeScript; HsMetricsTest.distanceAndCaloriesValidation; HsMetricsTest.locationFallbackPath; DemoMetricsTest | [ ] | [ ] | [ ] |
| F9 | Two Data Pages, cyclic swipe, "--", units [^f9] | [x] vector present-data-page-*; vector units-01; UnitsPropertyTest | [ ] | [x] WearRootTest.verticalDragShowsTheSecondDataPage; InputDetectorTest.verticalDragOf60dpIn300msChangesThePageWithNoHoldOrTap; UnitsLocaleTest; HsMetricsTest.heartRateValidationAndOwnAccumulators; ScreenshotTest dataPages | [ ] | [ ] | [ ] |
| F10 | HR zone (from the Max HR setting) | [x] vector hr-zones-01; vector hr-zones-max-hr-01; HrZonesMaxHrPropertyTest | [ ] | [x] HsMetricsTest.heartRateValidationAndOwnAccumulators; ScreenshotTest dataPages (zone colour) | [ ] | n/a — zone shown only on the watch | n/a — zone shown only on the watch |
| F11 | End half from Match Menu with confirmation | [x] vector present-menus-01; MatchControllerEndHalfOutcomePropertyTest | [ ] | [x] BackHandlerTest.backOnTheMatchMenuClosesOnlyTheMenu; ScreenshotTest menus; DemoEndPathsTest.endedAtHalftime | [ ] | n/a — watch only | n/a — watch only |
| F12 | Break screens with stats and hint | [x] vector present-break-01; MatchControllerBreakInvariantPropertyTest | [ ] | [x] ScreenshotTest breaks; WearRootTest.routesEveryStateFromPreMatchToTheSaveMenu; DemoEndPathsTest.endedAtHalftime | [ ] | n/a — watch only | n/a — watch only |
| F13 | End match in a Break | [x] vector end-paths-halftime-01; MatchControllerEndMatchTest | [ ] | [x] DemoEndPathsTest.endedAtHalftime (androidTest) | [ ] | n/a — watch only | n/a — watch only |
| F14 | Knockout, Full-Time Decision, FULL TIME screen | [x] vector end-paths-full-time-01; MatchControllerFullTimeTest; vector ko-off-* | [ ] | [x] DemoEndPathsTest.fullTimeEndMatch; DemoEndPathsTest.extraTimeThenFullTime (androidTest); ScreenshotTest fullTime | [ ] | n/a — watch only | n/a — watch only |
| F15 | Extra Time (ET1/ET2, ET Length, banners, prompts) | [x] vector extra-time-*; MatchControllerKnockoutFieldsPropertyTest | [ ] | [x] DemoEndPathsTest.extraTimeThenFullTime (androidTest); TourScriptTest.fullTourEndsWhereTheVectorsFinalSays | [ ] | [ ] | [ ] |
| F16 | Shootout: quadrants, marks, Undo kick, cap 30, decided, End shootout | [x] vector shootout-*; vector shootout-decided-01; vector present-shootout-01; MatchControllerShootoutPropertyTest; InputPolicyShootoutPropertyTest | [ ] | [x] ScreenshotTest shootout; DemoEndPathsTest.endedAtShootout (androidTest); TourScriptTest | [ ] | [ ] | [ ] |
| F17 | Score: goals, cue, GOAL flash, Undo Goal, "Next match" | [x] vector score-*; MatchControllerP16Test | [ ] | [x] WearRootTest.goalTapOnTheLeftHalfScoresHomeAndFlashes; HapticsTest; SettingsScreenTest.inMatchScoreTrackingShowsNextMatch | [ ] | [ ] | [ ] |
| F18 | Lock: input ignored, hold to unlock with cue, Primary_Action still works [^f18] | [x] vector lock-*; InputPolicyTest | [ ] | [x] InputDetectorTest.pressOf850msCallsOnHoldOnce; KeyMappingTest.unmappedKeysAreConsumedDuringAMatchOnly; WearRootTest | [ ] | n/a — watch only | n/a — watch only |
| F19 | Back never exits during a Match [^f19] | [x] vector input-back-01; InputPolicyTest | [ ] | [x] BackHandlerTest.backWithNoOverlayDuringAMatchDoesNothingAndOnPreMatchFinishes; DemoEndPathsTest.backConsumedDuringMatch (androidTest) | [ ] | n/a — watch only | n/a — watch only |
| F20 | Summary: totals + per-Period pages, Elapsed, score line | [x] vector present-summary-01; vector summary-elapsed-01; MatchControllerSummaryElapsedTest | [ ] | [x] ScreenshotTest summaryPages; WearRootTest.routesEveryStateFromPreMatchToTheSaveMenu; DemoEndPathsTest.finishedAfterTwoHalves | [ ] | [ ] | [ ] |
| F21 | Save menu, Discard confirm, Resume, failure toasts | [x] vector end-paths-*; vector recorder-fails-save-01; vector recorder-fails-discard-01; vector recorder-lost-save-menu-01 | [ ] | [x] HsRecorderTest.saveWritesPendingBeforeEndingTheExercise; HsRecorderTest.discardEndsTheOwnedExercise; HsRecorderTest.permissionLostEndIsLostWithHeldCopyThenSaveWorks; HsRecorderTest.outboxWriteFailureThenRetryHasOneRecordWithTheSameId; OutboxTest; DataLayerSyncTest; DemoEndPathsTest.lostWhilePlaying | [ ] | [x] paired-emulator sync, `sync` selection, request 20261214-010022-e77cb20d, PASS: SyncE2eTest.phoneConnected; SyncE2eTest.saveDemoMatch; SyncE2eTest.resendAcked; SyncE2eTest.phoneDisconnected (androidTest, Wear side); SyncedRecordCheckTest.synced_match_is_stored_and_in_health_connect (androidTest, phone side). Save on the watch reaches the phone store and Health Connect; a lost ack is re-put and deduplicated; with the phone unreachable the saved Match stays pending and is delivered and acked after reconnecting | [ ] |
| F22 | Settings, persistence, "Not saved" [^f22] | [x] vector settings-load-01; vector settings-set-01; SettingsRoundTripPropertyTest; SettingsExampleTest.halfLengthWriteFailure | [ ] | [x] SettingsScreenTest (all, incl. failedWriteShowsNotSavedAndKeepsTheValue); PrefsStoreTest; WearIntegrationTest.settingsChangeThroughMainActivityAccessIsPersisted | [ ] | [ ] | [ ] |
| F23 | Native activity, one lap per Period, match facts [^f23] | [x] MatchControllerP7Test; MatchControllerLapsPropertyTest; MatchFactsTest; MatchRecordBuilderTest [^gsl] | [ ] | [x] HsRecorderTest.startFutureFailureIsLost; HsRecorderTest.firstStartStartsLaterStartResumes; SyntheticExerciseTest (androidTest); WearIntegrationTest.matchFromKickoffToSaveLeavesOnePendingValidRecord. Real-time 2 × 10 min Match with Health Services synthetic data, saved to the outbox: RealMatchTest (androidTest, `real-match`, request 20261213-175212-cdd00fc5, PASS) | [ ] | [x] HealthConnectInstrumentedTest.write_read_back_and_rewrite_without_duplicates (request 20261213-184951-c55b9201); HealthMapperTest.session_laps_notes_and_times; paired-emulator sync, `sync` selection, request 20261214-010022-e77cb20d, PASS: SyncE2eTest.phoneConnected; SyncE2eTest.saveDemoMatch; SyncE2eTest.resendAcked; SyncE2eTest.phoneDisconnected (androidTest, Wear side); SyncedRecordCheckTest.synced_match_is_stored_and_in_health_connect (androidTest, phone side) | n/a — the Watch_App writes HealthKit itself |
| F24 | GPS on in Periods, off in Breaks and after Save/Discard | [x] MatchControllerP10Test | [ ] | [x] RouteGateTest; HsRecorderTest.createUsesTheGateCacheAndGpsOnlyWithFineLocation; MatchServiceRecoveryTest.preMatchShownWarmsUpGpsAndHr. RealMatchTest (request 20261213-175212-cdd00fc5) plays a real-time Match but does not assert GPS timing | [ ] | [ ] | [ ] |
| F25 | Focus-loss hardening, journal recovery | [x] vector journal-*; JournalReplayTest; JournalRoundTripPropertyTest; vector recorder-lost-* | [ ] | [x] FileJournalTest; JournalCodecTest; RecoveryCoordinatorTest; MatchServiceRecoveryTest; MatchServiceRestartTest; emu-test phases recovery-crash (outcome=lost), recovery-forcestop | [ ] | n/a — watch only | n/a — watch only |
| F26 | Toasts and overlays never change state | [x] OverlayEventsPropertyTest | [ ] | [x] WearRootTest; ScreenshotTest overlays; HapticsTest | [ ] | n/a — watch only | n/a — watch only |
| F27 | Broadcast look: palette, team colours, icons | [x] EndModelsTest.themeColoursAsGarmin; PreMatchAndActionBarTest.weakAndOkStatusColours | [ ] | [x] RoundScreenshotTest/SquareScreenshotTest (112 baselines, round and square) | [ ] | [ ] | [ ] |
| F28 | Number of Periods fixed at 2 [^core] | [x] vector periods-01; MatchControllerP14Test | [ ] | [x] WearIntegrationTest.matchFromKickoffToSaveLeavesOnePendingValidRecord; DemoEndPathsTest.finishedAfterTwoHalves (two Periods) | [ ] | n/a — watch only | n/a — watch only |

## Garmin-only items (G1 to G5)

| # | Item | Core (Kotlin) | Core (Swift) | Wear | watchOS | Android comp. | iOS comp. |
|---|---|---|---|---|---|---|---|
| G1 | Recording tip (Every Second) | n/a — not ported | n/a — not ported | n/a — Health Services records at its own rate | n/a — HealthKit records at its own rate | n/a — Garmin only | n/a — Garmin only |
| G2 | FIT file, `tools/fit-check`, `tools/match-report` | n/a — not ported | n/a — not ported | n/a — replaced by Match_Record (F21, F23) | n/a — replaced by Match_Record (F21, F23) | n/a — replaced by the match detail (F20) | n/a — replaced by the match detail (F20) |
| G3 | Memory budget, globals, `(:tour)` rule | n/a — Garmin only | n/a — Garmin only | [ ] [^g3] Requirement 16.2 real-time part: RealMatchTest (request 20261213-175212-cdd00fc5, PASS); 16.1 and the 16.2 demo-mode long Match still need a test (related: TickerTest.aSlowTickDoesNotAccumulateDrift) | [ ] [^g3] | n/a — Garmin only | n/a — Garmin only |
| G4 | Screenshot tour build → demo mode + screenshots | [x] vector tour-01 | [ ] | [x] TourScriptTest.fullTourEndsWhereTheVectorsFinalSays; DemoMetricsTest; DemoEndPathsTest | [ ] | n/a — Garmin only | n/a — Garmin only |
| G5 | Layout chord math (`Layout.mc`) | n/a — not ported | n/a — not ported | [x] RoundScreenshotTest/SquareScreenshotTest (round and square layouts) | [ ] [^g5] | n/a — Garmin only | n/a — Garmin only |

## Decision 3 C companion features (C1 to C4, not on Garmin)

| # | Feature | Core (Kotlin) | Core (Swift) | Wear | watchOS | Android comp. | iOS comp. |
|---|---|---|---|---|---|---|---|
| C1 | Settings editing from the phone (Req 18) | [ ] no Core test yet (settingsPush vectors, tasks 6.21-6.27) | [ ] | [ ] needs the phone (settings push, tasks 6.x); local settings: SettingsScreenTest | [ ] | [ ] | [ ] |
| C2 | Live match view (Req 19) | [ ] no Core test yet (liveStatus vectors, tasks 6.21-6.27) | [ ] | [ ] needs the phone (live status, tasks 6.x); watch side sends via DataLayerSyncTest only for match records | [ ] | [ ] | [ ] |
| C3 | Heat_Map (Req 20) | [ ] no Core test yet (heatMap vectors, tasks 6.21-6.27) | [ ] | n/a — nothing computed or shown on the watch | n/a — nothing computed or shown on the watch | [ ] | [ ] |
| C4 | Garmin FIT import (Req 21) | [ ] no Core test yet (FIT import, phase 6) | [ ] | n/a — import is phone only | n/a — import is phone only | [ ] | [ ] |

## Notes

[^f1]: watchOS has no back on the root screen; the HR status may show `--` until kickoff (S6).
[^f5]: Adaptation: no tone on either platform (design "F5 tone"); test the vibration/haptic only.
[^core]: The design names no platform API here (Core only); the watch columns still need an app-level test of the shown values.
[^f9]: watchOS calories are active + basal = total kcal, no adaptation left. Companion cells are the C2 live view (distance, HR); the C2 test may be cited.
[^f18]: Adaptation: the Action_Bar is ignored while locked; Water Lock on watchOS is independent.
[^f19]: Requirement 3.9: system buttons not delivered to apps (Wear primary crown button, Apple side button, Digital Crown press) are not used.
[^f22]: Adaptation (watchOS): `UserDefaults` cannot report a failed write, so "Not saved" never shows. Companion cells are the C1 settings screen; the C1 test may be cited.
[^f23]: Android_Companion writes Health Connect (design "Health store mapping"); imported Matches are never written (Req 21.6).
[^g3]: Replaced by Requirement 16; cite the Requirement 16 test.
[^g5]: Replaced by Compose (round and square) and SwiftUI layout; cite the screenshot test.
[^gsl]: Garmin-only checks not ported to Core (Kotlin) (task 4.4): they test the Garmin ActivityRecording device-lap mechanism or the FIT field table, which the Kotlin core does not have. `MatchControllerSidelinePropertyTest.deviceAutoLapHasPeriod` (lap closed by device firmware auto-lap, `externalLapClose`, H-latch `deviceLaps`) is omitted whole; `timeFieldsAndLiveValues` drops its FIT part (`FitSchema.FIELD_COUNT == 14`, `FitSchema.inSpec(10..13)`); `liveLapValuesA..D` (Property 4) drop the device-lap steps (`externalLapClose`) and their `deviceLaps` Period check. Vector `settings-load-remind-off-01` has no android target and is not run by Core (Kotlin).
