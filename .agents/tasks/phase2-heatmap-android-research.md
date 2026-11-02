# Phase 2 research: heat map and soccer stats on Android

Scope: read-only research for the Futbol Activity Tracker (Connect IQ watch-app, vívoactive 3 Music, API 3.2). The user's phone is Android. Content from web sources is paraphrased. "UNVERIFIED" marks claims I could not confirm from a primary source or by testing.

## 1. How the reference app produces its heat map

Source: the store JSON at https://apps.garmin.com/api/appsLibraryExternalServices/api/asw/apps/12073c82-4910-4f2d-ba61-17562a53efe9 and the App Store page https://apps.apple.com/us/app/soccer-fitness-tracker/id6756504677.

- The watch app is only a recorder. It saves a native Garmin soccer activity with GPS, HR, distance and speed. Its permissions are `Fit`, `Positioning`, `FitContributor`, `Sensor`. It does not have `Communications`, so it cannot talk to a phone app.
- The heat map, sprints, speed and HR zones, fatigue and training load all live in a separate iPhone app, "Soccer Fitness Tracker" (iOS 17+, plus Apple Watch). The store JSON has `iosAppUrl` set and `additionalAndroidAppUrls: []`. No Android version is listed.
- The data path is a manual `.fit` export. The user opens the activity on connect.garmin.com in a browser, chooses Export Original, unzips it if needed, and imports the `.fit` in the iPhone app (History → More → Import Activity File). The store text says the app's "native sync" needs the iPhone app. In practice the only route described is manual export.
- No Connect IQ Mobile SDK and no Garmin Connect API are used. The iPhone app parses the FIT/TCX/GPX file on the device ("Import FIT, TCX, and GPX files from Garmin Connect, Strava, Polar, and more", per the App Store page).
- A Google Play search found no Android listing by this developer. The developer has no website. The only contact is a Gmail support address in the store JSON.

Conclusion: on Android the user cannot get the reference app's heat map. If the heat map the user saw was in the store screenshots, it came from the iPhone app. It may also have been Garmin Connect's own heat map (see section 5).

## 2. Android options for heat map and soccer stats

Target stats: heat map, sprints, distance per half, minutes played, and HR intensity per half. The MVP writes one lap per Period, and the Session timer is paused while the player is off the pitch or at halftime. So distance per half and minutes played come straight from the FIT `lap` messages (`total_distance`, `total_timer_time`) and from the timer start/stop `event` messages. Heat map, sprints and HR intensity come from `record` messages (`position_lat/long`, `enhanced_speed`, `heart_rate`, `timestamp`).

### (a) Browser tool or PWA that parses the exported `.fit` (RECOMMENDED)

- How it works: a static web page, installable on Android as a PWA. The user picks the `.fit` file with a file input. The page decodes it in the browser with Garmin's official JavaScript FIT SDK, `@garmin/fitsdk`. Per its README, it runs in Node 14+ or a modern browser and exposes `Decoder.read()`, which returns all messages ([npm](https://www.npmjs.com/package/@garmin/fitsdk), [GitHub](https://github.com/garmin/fit-javascript-sdk)). The page then draws the points with [Leaflet.heat](https://github.com/Leaflet/Leaflet.heat), a small heatmap plugin that grid-clusters points for speed, on OpenStreetMap tiles. Stats are computed in JS.
- Getting the `.fit` on Android:
  1. Use the Garmin Connect website (desktop mode in the phone's browser) and choose activity → gear → Export Original. The Garmin Connect Android app has no Export Original. Forum answers say to use the web version, including on the phone ([forum](https://forums.garmin.com/apps-software/mobile-apps-web/f/garmin-connect-mobile-andriod/356839/direct-fit-export-not-possible-anymore/1716453), [forum](https://forums.garmin.com/apps-software/mobile-apps-web/f/garmin-connect-mobile-andriod/284375/how-to-export-gpx-file-from-an-activity-in-android-connect-app), [forum](https://forums.garmin.com/outdoor-recreation/outdoor-recreation/f/descent-mk2-mk2i/279852/export-fit-files-to-android-phone)).
  2. Or copy it from the watch's `GARMIN/Activity/` folder over USB/MTP on the Mac ([forum](https://forums.garmin.com/apps-software/mobile-apps-web/f/garmin-connect-mobile-andriod/250009/not-anymore-the-speed-information-graphs-on-connect-mobile-apps-that-s-fine-on-the-web-version-but-not-on-the-android-version/1191423)). Android USB-OTG to the watch is UNVERIFIED.
- Effort: low to medium. It is a single-page app with no backend. It can be hosted as a static site, for example GitHub Pages, or opened locally. The file never leaves the phone.
- Pros:
  - Works on Android, Mac and anything else with a browser.
  - No Garmin approvals and no phone-watch messaging.
  - Reads the FIT developer fields we write (see section 3).
  - Can be developed and tested on the Linux desktop with real `.fit` files.
  - Same data path the reference app uses, so it is proven.
- Cons:
  - Manual export step after each match, about 30 seconds.
  - Pitch-relative views (rotate or fit to the pitch, thirds or zones) need the user to mark the pitch once on the map.
- Hosting note: a public static page that processes files only on the client exposes no user data. If anything is ever uploaded to a server, auth becomes a release requirement.

### (b) Native Android app with the Connect IQ Mobile SDK

- SDK: Garmin's `connectiq-android-sdk`. The README lists the Maven artifact `com.garmin.connectiq:ciq-companion-app-sdk` at 2.2.0 ([GitHub](https://github.com/garmin/connectiq-android-sdk)). A 2026 forum report uses 2.4.0 as the latest on Maven Central ([bug report](https://forums.garmin.com/developer/connect-iq/i/bug-reports/gcm-5-27-3-android-accepts-communications-transmit-messages-from-watch-app-but-never-delivers-them-to-the-companion-app)). The watch side uses `Toybox.Communications.transmit()` and `registerForPhoneAppMessages()`, which are in the API docs and available on CIQ 3.x devices ([API docs](https://developer.garmin.com/connect-iq/api-docs/Toybox/Communications.html)). This needs the `Communications` permission. The vívoactive 3 Music is a BLE CIQ device, so this should work at API 3.2. The exact "since" levels were not shown in the page I fetched.
- Limits:
  - No fixed message-size limit. The real limit is free watch memory ([forum](https://forums.garmin.com/developer/connect-iq/f/discussion/2524/ble-data-transmission)).
  - Only about 3 transmits can be in flight at once ([forum](https://forums.garmin.com/developer/connect-iq/f/discussion/5135/comm-transmit---communications-transmit-queue-full-error-in-comm-callback)).
  - With about 124 KB of app memory, the watch cannot hold a 90-minute 1 Hz GPS track (about 5,400 points) as Monkey C objects. It would have to stream chunks during the match, so the phone must be in BLE range of the pitch, or it would have to keep a compact ByteArray buffer.
- Reliability risk: a 2026 bug report says Garmin Connect Mobile 5.27.3 on Android accepts watch→phone `transmit` messages but never delivers them to companion apps. The report says this started around June 2026, reproduced it with sideloaded and store builds, and links similar reports ([bug report](https://forums.garmin.com/developer/connect-iq/i/bug-reports/gcm-5-27-3-android-accepts-communications-transmit-messages-from-watch-app-but-never-delivers-them-to-the-companion-app)).
- Effort: high.
  - Android Studio and Kotlin app.
  - New watch permission and protocol.
  - Chunking, retry and resume logic.
  - The phone must sit near the pitch.
- Pros: automatic, with no export step, and live data is possible.
- Cons: most work, a fragile transport, adds memory pressure on the watch, and duplicates data the FIT file already contains.

### (c) Garmin Connect Developer Program (Activity/Health API)

- Until recently it was business-only: "only for business use", per the program FAQ ([Garmin FAQ, search snippet](https://developer.garmin.com/gc-developer-program/program-faq/); the page returned 404 when fetched directly). It closed to new applicants in March 2026.
- In October 2026 Garmin reopened it with a free **Personal** tier. It gives instant API keys for one person's own data, and includes full `.FIT` activity files plus JSON summaries ([DC Rainmaker](https://www.dcrainmaker.com/2026/10/garmin-connect-api-revamps-connect-developer.html), [Garmin Rumors](https://garminrumors.com/garmin-connect-developer-program-personal-starter-enterprise/)). DC Rainmaker notes that Garmin may strip some "proprietary" data from API-delivered FIT files. Whether Connect IQ developer fields survive that is UNVERIFIED.
- Effort: medium to high. It needs a server-side endpoint to receive and pull files, which means OAuth plus a hosted backend, and that brings auth and security work.
- Pros: no manual export.
- Cons: needs a backend, the program is new and has changed recently, and the FIT content may differ from Export Original.
- Verdict: good for a later Phase 3 add-on that automates (a). Not the Phase 2 base.

### Recommendation for Phase 2

Option (a): a client-side web app/PWA using `@garmin/fitsdk` and Leaflet.heat on OSM tiles, fed by Export Original. Add (c) Personal API later only if the manual export step becomes annoying.

## 3. FitContributor fields from sideloaded apps

- **Garmin Connect display: NOT shown for sideloaded apps.** Garmin Connect only charts or lists developer fields from apps whose `.iq` bundle (with the fitcontributor labels in the resources) was uploaded to the store. This applies to public or beta apps. Sources:
  - [forum 6793](https://forums.garmin.com/developer/connect-iq/f/discussion/6793/fitcontributor-custom-filed-how-to-visualize-it-in-garmin-connect/45646)
  - [forum 299371](https://forums.garmin.com/developer/connect-iq/f/discussion/299371/sideloaded-datafield-app-doesn-t-seem-to-save-fit-contributor-fields-to-fit-file). A developer confirmed that the same build showed data only after uploading it as a beta app.
  - [FIT SDK forum](https://forums.garmin.com/developer/fit-sdk/f/discussion/255702/fit-file-developer-data-looks-correct-but-does-not-display-in-garmin-connect)
  - [forum 167052](https://forums.garmin.com/developer/connect-iq/f/discussion/167052/value-in-fit-file-not-viewed-in-gc/906735)
- A beta app is the workaround if we want Garmin Connect to show the fields. It is private to the developer, installed from the store website, and needs `.iq` export plus upload ([forum 299371](https://forums.garmin.com/developer/connect-iq/f/discussion/299371/sideloaded-datafield-app-doesn-t-seem-to-save-fit-contributor-fields-to-fit-file)).
- A secondary risk: one developer reported that custom fields were not shown on the CIQ web view with a non-generic sport, but were shown with `SPORT_GENERIC` ([forum 338490](https://forums.garmin.com/developer/connect-iq/f/discussion/338490/recording-boulder/1708469)). This affects Garmin Connect display only.
- **In the FIT file: YES, written regardless.** The watch writes developer fields into the activity FIT. In forum 167052, a developer saw values in the FIT file that Garmin Connect did not display. The data is self-describing: each field has a Field Description message (name, units, base type) inside the file, so any FIT 2.0 decoder can read it with no prior knowledge ([FIT cookbook: Developer Data](https://developer.garmin.com/fit/articles/cookbook/developer_data.html)). `@garmin/fitsdk` decodes developer fields.
- That Export Original returns the device's original file, including developer data, is widely stated on the forums but UNVERIFIED by test. The first Phase 1 field test should confirm it: export one match and decode it with `@garmin/fitsdk`.
- Implication: the Phase 2 web tool can read every FitContributor field we write, even though Garmin Connect will not show them for a sideloaded app.

## 4. GPS quality on the vívoactive 3 Music

- The watch has a user setting at Settings → System → **Data Recording**: Smart (default) or **Every Second** ([va3 Music manual](https://www8.garmin.com/manuals/webhelp/vivoactive3music/EN-US/GUID-CE4F91AB-1F4F-4AE3-8937-CBB98C4C6442.html)).
- A Connect IQ app **cannot** change or read this setting ([forum 3216](https://forums.garmin.com/developer/connect-iq/f/discussion/3216/override-smart-recording)). `MESG_TYPE_RECORD` is written once a second with Every Second, or only "when needed" with Smart, which can be 5+ seconds apart ([forum 4193](https://forums.garmin.com/developer/connect-iq/f/discussion/4193/fitcontributor-question)).
- With Smart, the GPS still samples every second. Only fewer points are written to the FIT, so the app's live screen is unaffected ([forum 285415](https://forums.garmin.com/developer/connect-iq/f/discussion/285415/what-limits-apply-to-recording-long-sessions), [forum 3216](https://forums.garmin.com/developer/connect-iq/f/discussion/3216/override-smart-recording)).
- A forum expert says FitContributor use "will impact" Smart Recording, which implies record-level developer fields may force more frequent record writes ([forum 285415](https://forums.garmin.com/developer/connect-iq/f/discussion/285415/what-limits-apply-to-recording-long-sessions)). This is UNVERIFIED and should not be relied on.
- For heat maps and sprints, Every Second is needed. Smart's irregular gaps under-sample stop-start soccer movement and make speed-threshold sprint detection unreliable. Cost: more battery and storage. A 90-minute match at 1 Hz is still small.
- Accuracy: 1 Hz wrist GPS in good open-sky conditions is typically a few metres. One forum estimate for recent chips is about 2 m, varying ([forum](https://forums.garmin.com/outdoor-recreation/outdoor-recreation/f/fenix-7-series/348100/gps-measurement-distance-for-golf-wrong-by-10-meters-help)). The va3 Music is a 2018 chip, and its error is UNVERIFIED but likely worse. Wrist side also matters ([forum](https://forums.garmin.com/outdoor-recreation/outdoor-recreation/f/fenix-6-series/194329/gps-accuracy---left-right-wrist)). On a 105×68 m pitch this is good enough for a zone-level heat map (which third, which flank). It is not good enough for precise positioning. Sprint counts at 1 Hz should be treated as estimates.
- Bench effect: Garmin's own soccer heat maps show a hotspot at the bench ([forum](https://forums.garmin.com/sports-fitness/healthandwellness/f/vivoactive-4-series/389550/how-can-i-change-the-setting-from-heat-tracking-back-to-the-standard-tracks)). Our design pauses the Session timer when subbed off and at halftime. The FIT then has no records for those periods, so our heat map avoids that hotspot.

## 5. Garmin's built-in soccer heat map

- Garmin Connect now draws activity maps as a **heat map instead of a track for Team Sports and Racket Sports activity types**, soccer/football included. A Garmin moderator stated this in Oct 2024 and said there are no plans to revert ([forum](https://forums.garmin.com/sports-fitness/healthandwellness/f/vivoactive-4-series/389550/how-can-i-change-the-setting-from-heat-tracking-back-to-the-standard-tracks)). The example in that thread is a **vívoactive 4S recording with a third-party Connect IQ app** (F3b). This suggests rendering is chosen by activity type in Garmin Connect, not by watch model.
- Implication (UNVERIFIED for va3 Music): a GPS activity our app saves with `SPORT_SOCCER` should show a heat map in the Garmin Connect Android app at no extra cost. This may be the heat map the user saw. To test it today without our app, change an existing outdoor GPS run's activity type to Soccer in Garmin Connect and look at the map.
- Native soccer recording on newer watches: native Team Sports/Soccer profiles exist on newer models. The forum names Instinct 2X in the Instinct family ([forum](https://forums.garmin.com/apps-software/mobile-apps-web/f/garmin-connect-web/399090/football-soccer)), and recent vívoactive/Forerunner/fēnix lines have them. I could not find an authoritative device list or confirm native sprint metrics. UNVERIFIED. The vívoactive 3 Music has no native soccer profile, which is why a Connect IQ app is needed.
- Garmin Connect's heat map does not split by half, count sprints or show HR intensity per half. Those still need Phase 2.

## VERDICT

**Is a Phase 2 heat map on Android possible? Yes.** Two layers:

1. **Free baseline (likely, verify in the first field test):** Garmin Connect on Android should render its own heat map for our `SPORT_SOCCER` activities, because Team Sports activities are drawn as heat maps.
2. **Phase 2 proper:** a client-side web app/PWA. The user exports the original `.fit` from connect.garmin.com in the phone browser, or copies it from the watch, and opens it in the page. `@garmin/fitsdk` decodes it, including our developer fields. Leaflet.heat on OSM draws the heat map. The page shows per-half distance, minutes played, sprints and HR-zone time. There is no backend, no Garmin approval, and no phone-watch messaging. The Connect IQ Mobile SDK (high effort, Android delivery bug reported in 2026) and the Connect API Personal tier (needs a backend) are rejected for Phase 2. The Personal tier is a possible Phase 3 automation.

**Phase 1 (MVP watch app) requirements to enable Phase 2:**

- Record with `ActivityRecording.createSession({:sport => SPORT_SOCCER, :subSport => SUB_SPORT_GENERIC})` and keep `Position.enableLocationEvents` on while the timer runs, so every `record` has `position_lat/long`, `enhanced_speed`, `heart_rate` and `distance`.
- **Every Second recording:** the app cannot set this. Document it as a one-time setup step (Settings → System → Data Recording → Every Second). Show a one-time reminder on the pre-match screen, for example "For heat maps set Data Recording to Every Second". Do not rely on FitContributor to force 1 s writes.
- **One lap per Period** (`session.addLap()` at End Half). The lap boundaries are what Phase 2 uses to split stats by half.
- **Use the Session timer (stop/start, not discard) for halftime and for sub off/on**, so the FIT `event` timer start/stop messages give minutes played and keep bench time out of the heat map. This matches Requirement 3 and the user's sub-in/out comment.
- **Stable FitContributor schema** with fixed field ids and names, documented in the repo so Phase 2 can rely on them:
  - lap-level `period` (uint8) and `stoppage_time` (uint16, s), as Requirement 4.3 already specifies
  - session-level `half_length` (uint8, min) and `num_periods` (uint8)
  - session-level `position` (uint8 enum, optional; 0 = not set), matching the user's optional position setting
  - session-level `home_score`/`away_score` when Requirement 9 is built
- Avoid record-level FitContributor fields in the MVP. They are not needed, because the native record fields carry what Phase 2 needs, and they may change recording behaviour.
- Keep HR zones derivable. The FIT already carries HR per record. Phase 2 can take zones from the user's profile data in the file or ask for max HR. Whether va3 Music FIT files include zone messages is UNVERIFIED. If they do not, a later Phase 1 update could add session-level zone-boundary developer fields.
- Field-test acceptance: export one real match with Export Original, decode it with `@garmin/fitsdk`, and confirm:
  - records about every 1 s with positions
  - one lap per Period
  - timer events at subs and halftime
  - our developer fields present
  - Garmin Connect Android showing a heat map

  Repeat this check after any change to recording code.
- Remove "Heatmaps…" and "`.fit` export tooling" from Phase 1 only as features. The data requirements above stay in Phase 1. Add a Phase 2 requirement (the user's @AI note under Requirement 5) for a post-match phone view: heat map, per-half distance, minutes played, sprints and HR intensity, delivered as a web app/PWA.
