# Garmin Futbol App – Feasibility Report (vívoactive 3 Music)

## Summary answer

- Can we build it here? Yes, with conditions. The compiler (`monkeyc`) is pure Java and runs on this Amazon Linux 2 cloud desktop once a JDK is installed (Corretto 11/17 are in the AL2 repos). The Garmin GUI tools (SDK Manager, simulator) do not run natively here: their binaries need glibc 2.28/2.29 and this host has glibc 2.26, and there is no display. Workarounds: use Docker (available and working on this host) with an Ubuntu 22.04 image, and fetch device files with the headless `connect-iq-sdk-manager-cli`, or copy them from the user's laptop. Testing in the simulator works best on the user's laptop.
- Can the user install it on the watch? Yes. vívoactive 3 Music is still a supported Connect IQ target (API level 3.2) in the current SDK 9.3.0 (released Oct 20, 2026). Sideload means copying the `.prg` into `GARMIN/APPS` over USB. The watch uses MTP, not mass storage. On macOS that needs OpenMTP or Android File Transfer. On Windows it shows up in File Explorer.
- Manual steps the user must do: create a free Garmin developer account, log in to the SDK Manager or CLI to download the `vivoactive3m` device files, copy the `.prg` from the cloud desktop to the laptop (`scp`), then copy it to the watch over USB/MTP.
- Reference app: "Soccer Fitness Tracker" does support vívoactive 3 Music. It is a simple activity recorder. The MVP below matches it and adds soccer-specific features (score, halves, cards).

## 1. Reference app

Source: the Connect IQ Store JSON API, `https://apps.garmin.com/api/appsLibraryExternalServices/api/asw/apps/12073c82-4910-4f2d-ba61-17562a53efe9`. The store page at https://apps.garmin.com/en-US/apps/12073c82-4910-4f2d-ba61-17562a53efe9 is JS-rendered and only returns the title.

- Name: Soccer Fitness Tracker, by UmangDesai. Version 1.2.2, watch-app type (`typeId 2`), about 1000 downloads.
- Features (from the description, paraphrased):
  - Start, pause, resume and save a native Garmin soccer activity.
  - Live screen shows elapsed time, distance, heart rate, speed and time of day.
  - Records GPS route, HR, distance, speed, calories and elevation.
  - The activity syncs to Garmin Connect.
  - Deep analysis (heatmaps, sprints, zones) lives in a companion iPhone app, using a manual `.fit` export.
- It does NOT advertise score tracking, halves/periods, cards or vibration alerts. Those are differentiators for our app.
- Permissions: `Fit`, `Positioning`, `FitContributor`, `Sensor`.
- Supported devices: 185 device-type ids. These include vívoactive 3 Music ids `87` (006-B2988-00) and `101` (006-B3163-00) but not `108` (006-B3066-00). The plain vívoactive 3 (ids 79, 85, 129) is not included. Device ids come from `.../api/asw/deviceTypes`.
- Binary size on the va3 Music (id 87): 14,332 bytes (`fileSizeInfo.byteCountByDeviceTypeId`). That is tiny, so memory is not a concern for this class of app.

## 2. Device capabilities: vívoactive 3 Music

| Item | Value | Source |
|---|---|---|
| SDK product id | `vivoactive3m` (LTE variant: `vivoactive3mlte`) | `id="vivoactive3m"` found in SDK 9.3.0 `samples/*/manifest.xml` |
| Max Connect IQ API | 3.2 (LTE variant: 3.1) | https://developer.garmin.com/connect-iq/compatible-devices/ |
| Screen | 240×240, round, MIP 64 colors | same page |
| Input | Touchscreen + one button (plus swipe/back gestures) | owner's manual: https://www8.garmin.com/manuals/webhelp/vivoactive3music/EN-US/Vivoactive_3_Music_OM_EN-US.pdf |
| Watch-app memory | about 124 KB for CIQ 3.x devices of this generation (not verified from the device's `compiler.json`, which needs the SDK Manager login) | https://forums.garmin.com/developer/connect-iq/f/discussion/6654/vivoactive-instant-crash-out-of-memory-error-on-launch, https://forums.garmin.com/developer/connect-iq/f/discussion/269253/max-runtime-memory-available |
| Sensors | GPS, wrist HR, accelerometer | owner's manual |

APIs available at API level 3.2 that we need:
- `Toybox.ActivityRecording.createSession({:sport => SPORT_SOCCER, ...})`. `SPORT_SOCCER`, `SUB_SPORT_GENERIC` and `createSession` are all present in SDK 9.3.0 `bin/api.debug.xml`.
- `Toybox.Attention.vibrate` (also in `api.debug.xml`).
- `Toybox.Timer`, `Toybox.Position` (Positioning permission), `Toybox.Sensor` / `Activity.getActivityInfo()` (HR, distance, speed).
- `Toybox.FitContributor` (custom FIT fields, such as score).
- `Toybox.Application.Storage` (API 2.4+).
- `WatchUi.Menu2` (API 3.0+).

API 3.3+ and 4.x features (e.g. newer graphics, `Toybox.Complications`) are NOT available, so we must code against API 3.2.

## 3. SDK support status

- The latest SDK is 9.3.0, released October 20, 2026 (from `https://developer.garmin.com/downloads/connect-iq/sdks/sdks.json`). The Linux zip is `connectiq-sdk-lin-9.3.0-2026-10-20-95888f262.zip`, and downloading it returned HTTP 200 without login.
- vívoactive 3 Music is still listed on the official compatible-devices page. SDK 9.3.0 samples still declare `vivoactive3m` in their manifests, so legacy devices have not been dropped. Device support comes from per-device files, not the SDK version, so there is no need to pin an old SDK. If ever needed, older SDKs (8.x) are still listed in `sdks.json`.
- Device definitions are NOT in the SDK zip. They download separately into `~/.Garmin/ConnectIQ/Devices/` through the SDK Manager, which requires a Garmin account login (https://forums.garmin.com/developer/connect-iq/f/discussion/236053/can-i-download-the-new-sdk-on-linux-without-sdk-manager/1119750). Without the `vivoactive3m` device folder, `monkeyc -d vivoactive3m` cannot build.

## 4. Toolchain

- SDK Manager: 1.0.16, Linux zip `connectiq-sdk-manager-linux.zip` (from `https://developer.garmin.com/downloads/connect-iq/sdk-manager/sdk-manager.json`). It is a GUI WebKitGTK app and needs a login.
- Headless alternative: [lindell/connect-iq-sdk-manager-cli](https://github.com/lindell/connect-iq-sdk-manager-cli). It is a CLI that can log in and download the SDK and only the devices listed in a manifest. It was recommended for headless Linux in [this 2026 Fedora setup gist](https://gist.github.com/vitaliebumbu/c96658c1438ddca0ef0a66d768c548fb). It is a third-party tool, so the user should approve it before we enter Garmin credentials into it.
- Java: `bin/monkeyc` is a bash wrapper around `java -classpath monkeybrains.jar` (inspected in SDK 9.3.0). Its classes are bytecode major version 52, so Java 8+ works. Recommend Corretto 17.
- VS Code Monkey C extension: optional, since the CLI is enough here.
- Developer key, from the SDK docs bundled in the zip:
  ```
  openssl genrsa -out developer_key.pem 4096
  openssl pkcs8 -topk8 -inform PEM -outform DER -in developer_key.pem -out developer_key.der -nocrypt
  ```
- Build command: `monkeyc -d vivoactive3m -f monkey.jungle -o bin/futbol.prg -y developer_key.der` (the project file is `monkey.jungle`).
- Simulator: `bin/simulator` is a native GUI binary. It needs an X display plus `libwebkit2gtk-4.0`, `libjpeg.so.8`, `libpng16` and glibc ≥2.29. Ubuntu 22.04 is the known-good distro ([forum](https://forums.garmin.com/developer/connect-iq/i/bug-reports/sdk-manager-does-not-work-on-ubuntu-24-04)).

## 5. Local environment check

| Check | Result |
|---|---|
| OS | Amazon Linux 2, kernel 5.10 x86_64 |
| Host | `dev-dsk-rirandel-2a-...us-west-2.amazon.com`, `/apollo` present, so this is a **remote cloud desktop** |
| glibc | 2.26 |
| Java | not installed (`java: command not found`). `java-11/17-amazon-corretto` are available via yum |
| Existing CIQ SDK | none (`~/.Garmin` absent) |
| Display | `$DISPLAY` and `$WAYLAND_DISPLAY` empty, no `xvfb-run` |
| Docker | installed, daemon reachable (`docker ps` works) |
| HTTPS | developer.garmin.com → 200, apps.garmin.com → 200 |
| Libraries | webkitgtk4 2.54, libjpeg-turbo, libsecret present, but `ldd` on SDK 9.3.0 shows `simulator` needs GLIBC_2.27/2.28/2.29, GLIBCXX_3.4.26, ZLIB_1.2.9, `libjpeg.so.8` and `libpng16.so.16` (all missing). `sdkmanager` needs ZLIB_1.2.9, libjpeg.so.8 and libpng16 (missing). |

To check this, I temporarily downloaded the SDK and SDK Manager zips to `/tmp` and ran `ldd`/`objdump` on them. I deleted them afterwards. Nothing was installed.

## 6. Installing on the watch

- Sideload: connect the watch by USB and copy `futbol.prg` into `GARMIN/APPS/`. Disconnect, and the app appears in the watch's apps list. This is documented in the SDK guide in the zip: "Copy the generated PRG files to your device's GARMIN/APPS directory".
- MTP: Garmin music watches, including the vívoactive 3 Music, use MTP only, with no mass storage mode ([forum](https://forums.garmin.com/sports-fitness/sports-fitness/f/vivoactive-3-3-music/156405/mass-storage-mode-for-va3m/866262)).
  - Windows: the watch appears in File Explorer as a portable device, so you can drag the file into `GARMIN\APPS`.
  - macOS: install [OpenMTP](https://openmtp.ganeshrvel.com/) or [Android File Transfer](https://www.android.com/filetransfer/) ([forum](https://forums.garmin.com/developer/connect-iq/f/discussion/403198/log-file-how-to-guide/1916699)), and quit Garmin Express first.
  - Linux laptop: gvfs/`jmtpfs` work.
- Because the build machine is a remote cloud desktop, the watch cannot be plugged into it. Flow:
  1. Build here.
  2. Run `scp dev-dsk-...:~/workplace/futbol-garmin-app/bin/futbol.prg ~/Downloads/` on the laptop.
  3. Copy the file to the watch over MTP.
- MTP quirk: re-copying a file with the same name can be silently ignored ([forum PSA](https://forums.garmin.com/apps-software/mac-windows-software/f/garmin-express/440708/psa-why-your-mp3s-disappear-on-garmin-watches-via-mtp-and-how-to-actually-fix-it)). If an update doesn't take, delete the old `.prg` first or rename the file.
- Debug logs: create an empty `GARMIN/APPS/LOGS/<APPNAME>.TXT` file on the watch to capture `System.println` output.
- Alternative: publish to the Connect IQ Store as a beta/private app and install it via the Connect IQ phone app. This needs a `.iq` export (`monkeyc -e`) and store review. It is slower, but avoids USB.

## 7. Risks / blockers

1. **Device files need a Garmin login** (blocking). The user must create a free Garmin developer account. Then either:
   - (a) run the SDK Manager on their laptop, download "vívoactive 3 Music", and `scp` `~/.Garmin/ConnectIQ/Devices/vivoactive3m` (plus the SDK, or just the devices folder) to the desktop, or
   - (b) approve using `connect-iq-sdk-manager-cli` here with their credentials.
2. **No simulator on this host** (medium). glibc 2.26 is too old and there is no display. Options:
   - Run the simulator on the user's laptop (macOS/Windows SDK). This is recommended for UI checks.
   - Use an Ubuntu 22.04 Docker container with Xvfb for headless `monkeydo` runs. This is possible but unverified.
   - Rely on compile-time type checking (`monkeyc --typecheck`) plus testing on the real watch.
3. **Installing Java** on the desktop (`sudo yum install java-17-amazon-corretto-headless`) is a medium-risk change that needs approval.
4. **Memory of about 124 KB** (low). The reference app is 14 KB, so a soccer app with score, timer and recording fits easily. Avoid big bitmaps and large fonts.
5. **API 3.2 ceiling** (low). Don't use 4.x-only APIs. Set `minApiLevel="3.2.0"` and list only `vivoactive3m` in `manifest.xml`.
6. **Touch + one button UX** (low). Use the button for start/stop/lap. Use taps and swipes for score and menus.

## 8. Suggested MVP scope

1. Start, pause, resume and save a native **Soccer** activity (`ActivityRecording`, `SPORT_SOCCER`), which syncs to Garmin Connect.
2. Main screen (240×240 round): match clock, current half, home–away score, HR, distance.
3. Score tracking: tap the left or right half of the screen to add a goal, with undo via a menu. The score is saved to the FIT file through `FitContributor` fields.
4. Halves: configurable half length (default 45 min) and halftime. Vibrate and beep at the end of each half (`Attention.vibrate`/`playTone`), with a stoppage-time counter after.
5. Menu (`Menu2`): end half, undo goal, settings (half length, number of periods), save/discard.
6. GPS + HR recording through the session (`Position.enableLocationEvents`).

Later: yellow/red cards per team, a referee mode with a log of events (FIT laps/markers), substitutions, and a post-match summary screen.

## Recommendations

1. User: create a Garmin developer account and install OpenMTP (macOS) if needed.
2. Approve installing Corretto 17 on the desktop, and choose how to get the device files (laptop SDK Manager + scp, or the third-party CLI).
3. Plan the build around CLI `monkeyc` on this desktop, with simulator checks on the laptop and final checks on the watch.
