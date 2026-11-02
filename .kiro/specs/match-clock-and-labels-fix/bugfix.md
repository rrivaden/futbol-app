# Bugfix Requirements Document

## Introduction

Testing the current build in the Mac simulator (vivoactive3m) turned up six problems in the Futbol watch app. Terminology follows `.kiro/specs/futbol-activity-tracker/` (Period, Half Length, Playing Time, Stoppage, Halftime, Summary, Session). In this document the "last regulation half" is the Period whose number equals Number of Periods (the 2nd half with the default of 2 Periods).

1. The pre-match "Tip: set Recording to Every Second" reminder takes too much of the first screen. It moves to an info item in the Settings menu.
2. The team colours (home navy 0x0055AA, away red 0xAA0000) look unprofessional. The away red is also the same value as the Stop/error colour (Theme.BAD).
3. The end-of-half alert always says "HALF TIME", in every Period, and the button prompt is always titled "Half time?". In the last regulation half both must say full time.
4. Count down (`clockDown`) defaults to off. It must default to on. The user confirmed the countdown itself works in both halves.
5. The Paused screen (used while the player is subbed out) offers only Resume (top half) and Stop (bottom half). It must also offer ending the current half. The user chose a new layout: Resume in the top-left quadrant, Stop in the top-right quadrant, and End half as one button across the whole bottom half.
6. Elapsed keeps running after the match ends. In the current build Elapsed is shown only on the Summary Screen. `MatchController.summaryElapsedMs()` already freezes it when the match ends by finishing the last half (FINISHED) or by End Match from Halftime (ENDED_AT_HALFTIME), so those paths are fixed and are recorded below as preservation requirements. Summary(STOPPED), reached with Stop on the Paused screen, still shows the live Session elapsed time, which keeps growing every second until Save or Discard. That path is still broken.

Extra time and penalty shootouts are out of scope. The fix must keep `source/core` free of UI and device imports, stay under the 253-globals limit, use palette colours only (each RGB channel 00, 55, AA or FF), keep tour code `(:tour)`-only, and leave FIT output unchanged.

## Bug Analysis

### Current Behavior (Defect)

1.1 WHEN the Pre-Match screen is shown and the reminder has not been dismissed THEN the system draws the "Tip: set Recording to Every Second" block (up to 3 lines) on the Pre-Match screen, crowding the first screen

1.2 WHEN a goal is scored for the home team THEN the system shows the GOAL flash ring, the scorer's number and the home score pill in navy 0x0055AA, which reads poorly on black

1.3 WHEN a goal is scored for the away team THEN the system shows the GOAL flash ring, the scorer's number and the away score pill in red 0xAA0000, the same colour as Stop and errors (Theme.BAD)

1.4 WHEN the Match Clock reaches Half Length in the last regulation half THEN the system shows the amber "HALF TIME" banner

1.5 WHEN the button is pressed in Playing after Half Length has passed in the last regulation half THEN the system opens the prompt titled "Half time?"

1.6 WHEN settings are loaded with no stored `clockDown` value (first run or cleared storage) THEN the system defaults Count down to off and the Match Clock counts up

1.7 WHEN the Paused screen is shown and unlocked THEN the system maps every tap with y < h/2 to Resume and every tap with y >= h/2 to Stop, so the player cannot end the current half without opening the Match Menu with a hold, and a tap anywhere in the bottom half ends the match with Stop

1.8 WHEN the match is ended with Stop from the Paused screen and the Summary Screen is shown THEN the system shows a Session Elapsed value that keeps growing every second while the Summary Screen and Save menu stay open

### Expected Behavior (Correct)

2.1 WHEN the Pre-Match screen is shown THEN the system SHALL NOT draw the Data Recording reminder, AND the Settings menu SHALL contain an info item (for example "Recording tip") that, when selected, shows the full tip: set Settings > System > Data Recording to "Every Second" for heat maps and sprints. Back SHALL return to the Settings menu without changing any setting.

2.2 WHEN a goal is scored for the home team THEN the system SHALL use a new home team colour wherever the home team colour is used (GOAL flash ring, scorer's number, home score pill). The proposed value is sky blue 0x55AAFF, confirmable at review.

2.3 WHEN a goal is scored for the away team THEN the system SHALL use a new away team colour wherever the away team colour is used. The proposed value is white 0xFFFFFF, confirmable at review. Both team colours SHALL be palette colours, distinct from each other, from amber 0xFFAA00 (Stoppage), from pitch green 0x00AA55 (accent) and from Theme.BAD 0xAA0000, and readable on black. Text drawn on a team-colour pill SHALL stay legible.

2.4 WHEN the Match Clock reaches Half Length in the last regulation half THEN the system SHALL show the end-of-half banner with the text "FULL TIME", with the same amber ring, sub-text, timing and once-per-alert behaviour as the HALF TIME banner

2.5 WHEN the button is pressed in Playing after Half Length has passed in the last regulation half THEN the system SHALL open the prompt titled "Full time?", with the same items (Pause, "End 2nd half") and the same actions as today

2.6 WHEN settings are loaded with no stored `clockDown` value THEN the system SHALL default Count down to on, so the Match Clock shows "mm:ss ▼ left" before Half Length and "+mm:ss" Stoppage after it

2.7 WHEN the Paused screen is shown and unlocked THEN the system SHALL divide it into three tap areas on a w x h screen (integer w/2 and h/2): the top-left quadrant (x < w/2 and y < h/2) SHALL resume, the top-right quadrant (x >= w/2 and y < h/2) SHALL stop (Summary(STOPPED), as Stop does today), and the whole bottom half (y >= h/2, any x) SHALL be one End half button. The End half button SHALL be labelled with the half's name via `Renderer.endHalfLabel` (for example "End 1st half", "End 2nd half", "End Period 3"). Choosing it SHALL show the same confirmation as the Match Menu ("End 1st half?"), and confirming SHALL do exactly what End Half from the Match Menu does in that state (Halftime after a non-last Period, Summary(FINISHED) after the last). Declining SHALL return to the Paused screen with nothing changed. The screen SHALL show the Resume label on the left and the Stop label on the right of the top half, and the End half label in the bottom half, so each label sits inside its own tap area.

2.8 WHEN the match is ended with Stop from the Paused screen THEN the system SHALL freeze the Elapsed value read at the moment of Stop and show that value on the Summary Screen for as long as Summary or the Save menu is open. WHEN Resume is chosen from the Save menu THEN the system SHALL clear the frozen value, as it already does for FINISHED.

2.9 WHEN any end-of-half or end-of-Period text is shown (menu item, confirmation, prompt item, Paused option) THEN the system SHALL name the Period ("1st half", "2nd half", "Period N") rather than say a generic "End half"

### Unchanged Behavior (Regression Prevention)

3.1 WHEN the Match Clock reaches Half Length in a Period that is not the last regulation half THEN the system SHALL CONTINUE TO show the amber "HALF TIME" banner with the amber ring, once per end-of-half alert

3.2 WHEN the button is pressed in Playing after Half Length has passed in a Period that is not the last regulation half THEN the system SHALL CONTINUE TO open the "Half time?" prompt with Pause and the named End Half item

3.3 WHEN the match ends by ending the last half (Summary FINISHED) or by End Match from Halftime (Summary ENDED_AT_HALFTIME) THEN the system SHALL CONTINUE TO show the Elapsed value frozen at the moment the match ended, unchanged while the Summary Screen and Save menu stay open

3.4 WHEN Resume is chosen from the Save menu THEN the system SHALL CONTINUE TO return to the same states as today (Playing for STOPPED and FINISHED, Halftime for ENDED_AT_HALFTIME) with the halftime timer and Match Clock continuing from their held values

3.5 WHEN a stored `clockDown` value exists THEN the system SHALL CONTINUE TO use the stored value, and toggling Count down in Settings SHALL CONTINUE TO persist it

3.6 WHEN Count down is on THEN the system SHALL CONTINUE TO show remaining time "mm:ss ▼ left" before Half Length and count up with "+mm:ss" Stoppage after it, in every Period

3.7 WHEN the Paused screen is shown THEN the system SHALL CONTINUE TO resume on the button (even when locked), ignore every tap while locked (no Resume, Stop or End half), open the Match Menu on hold, and consume back; AND WHEN a tap arrives in any state other than Paused THEN the system SHALL CONTINUE TO map it to the same action as today. (The Paused tap areas for Resume and Stop change by design, see 2.7.)

3.8 WHEN a half is ended from any entry point THEN the system SHALL CONTINUE TO close the lap at the next kickoff, set lap fields, stop the Session timer and GPS at Halftime, and write the same FIT output as today

3.9 WHEN Halftime is shown THEN the system SHALL CONTINUE TO offer End Match from the Match Menu, and the Halftime screen title SHALL CONTINUE TO read "HALF TIME"

3.10 WHEN a goal is scored THEN the system SHALL CONTINUE TO show the GOAL flash on a black background with an 8 px ring and the scorer's number in the scoring team's colour, for the same duration and dismiss input

3.11 WHEN the Stoppage, accent, Stop/error and HR zone colours are drawn THEN the system SHALL CONTINUE TO use amber 0xFFAA00, pitch green 0x00AA55, 0xAA0000 and the existing ZONES values

3.12 WHEN settings are stored and reloaded THEN the system SHALL CONTINUE TO round-trip every existing key, including `reminderDismissed`, so previously stored values still load

3.13 WHEN the app is built for release THEN the system SHALL CONTINUE TO keep tour code `(:tour)`-only, keep `source/core` free of UI and device imports, and stay under the 253-globals limit
