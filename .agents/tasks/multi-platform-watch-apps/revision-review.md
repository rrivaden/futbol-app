# Revision review 4: multi-platform-watch-apps

Reviewed: `.kiro/specs/multi-platform-watch-apps/` (requirements.md, design.md, tasks.md, .config.kiro), uncommitted on main.
Decision 1 (two native app families) is a user decision and is not reviewed as open. Decisions 2 and 3 stay recommendations with trade-offs, as the brief allows.

## Prior findings

### design-review.md (first review)
- HIGH 1: not applicable (decision 1 is the user's decision).
- MEDIUM/NIT 2-25: Closed in earlier rounds; nothing in this revision reopens them.

### revision-review 3
1. MEDIUM, empty reduced type set on a system restart: **Closed.** The "System restart" bullet (design.md line 445) skips `startForeground` when `forGranted(perms)` minus LOCATION is empty and takes the notification path. The catch is widened to `ServiceStartNotAllowedException` or `SecurityException` in the bullet and in the error row (line 621). Requirement 4.10 treats a restart with no permitted background type as refused. Task 5.9 and the Tests bullet add the location-only case. Risks names it.
2. NIT, how root is obtained for `kill -9`: **Closed.** S4 row and task 0.4 record whether `adb root` works, else use `adb shell am crash io.github.rrivaden.futbol`. The Tests bullet and task 5.12 use the recorded method. The unverified claim is gone.
3. NIT, `create()` false meaning: **Closed.** Start gate Result bullet (line 437) and task 5.3 now include the failed capability check.
4. NIT, notification hidden without `POST_NOTIFICATIONS`: **Closed.** Covered in the System restart bullet, error row, Permissions (Wear OS), Requirement 4.10, Risks and task 5.9.

## New findings

1. **NIT.** The S4 fallback (design.md line 450, "Spike S4 outcome") says "Requirement 4.10's first sentence changes to 'SHALL post a "Match recovered" notification that opens the app'". Requirement 4.10's first sentence now holds both the restart clause and the refused-restart clause, including "keep the Match_Journal", "complete recovery when the user opens the app" and "not shown if the user denied notifications". Replacing the whole first sentence with the quoted text would drop those clauses. Fix: in the S4 outcome bullet, give the full replacement: "IF the system kills the Wear_App process during a Match, THEN THE Wear_App SHALL post a 'Match recovered' notification that opens the app (not shown if the user denied notifications), keep the Match_Journal, and complete recovery when the user opens the app." The second sentence of 4.10 stays.
2. **NIT.** Task 5.9 (tasks.md line 131) is hard to parse. The parenthetical "(replay with an active exercise; build a STOPPED record without one, or LOST if the journal holds `recorderLost`; discard an unreadable journal), 'Match recovered' toast; JVM tests" now follows the new `POST_NOTIFICATIONS` case, so it reads as part of that case. It belongs to "recovery at service start". Fix: move that parenthetical and the toast back directly after "recovery at service start", and end the task with the list of JVM/Robolectric cases.
3. **NIT.** The design Tests bullet (line 449) lists a `startForeground` that throws `MissingForegroundServiceTypeException` **or** `ForegroundServiceStartNotAllowedException`. Task 5.9 names only `MissingForegroundServiceTypeException`. Fix: task 5.9 reads "`startForeground` throwing `MissingForegroundServiceTypeException` or `ForegroundServiceStartNotAllowedException` takes the notification path".

## Verified assumptions
- `MissingForegroundServiceTypeException` extends `ForegroundServiceTypeException`, which extends `ServiceStartNotAllowedException` (API 34). `ForegroundServiceStartNotAllowedException` also extends `ServiceStartNotAllowedException` (API 31). Catching the parent plus `SecurityException` covers the cases named.
- On API 34+ a background-started service may not start foreground with a while-in-use type such as `location`, so removing LOCATION on a null-intent restart is correct.
- `adb shell am kill` only kills processes the system considers safe to kill (background), so it is unsuitable for a foreground-service process. `am crash` and `kill -9` (root) are valid alternatives.
- Without `POST_NOTIFICATIONS` (API 33+), notifications posted by the app are not shown, so the "recovery waits for app start" path is needed.
- The Start gate, `HsRecorder.create`, error rows 619-621, Requirement 7.11 and tasks 5.3/5.9/5.12 agree on when "Can't start" appears.

## Unverified / wrong assumptions
- None that block. Whether `startForeground(health)` succeeds on a `START_STICKY` restart and whether `adb root` works on the Wear OS 5 image are open by design and recorded by spike S4, with a fallback defined for each.

## Verdict
HIGH: 0, MEDIUM: 0, NIT: 3. **APPROVED.**
