import Foundation
import FutbolCore

/// Debug-only launch arguments for the XCUITests (phase 9 plan D11), parsed once. Task 9.29 adds
/// the reset, the settings report and the live status; task 9.30 adds `-FutbolSeed` (needed by
/// its heat map screenshots, ahead of task 9.3) and 9.31 `-FutbolImportFixture` here. In a
/// Release build every value is empty.
///
/// - `-FutbolResetStore`: empty match store and no `settings-*.json`, before anything opens them.
/// - `-FutbolSettingsReport <json>`: a report fed to `SettingsSync.onReport` at launch, as if the
///   watch had sent it.
/// - `-FutbolLiveStatus playing|sideline|break|none`: a status fed to the `LiveClient` each time
///   the live screen opens; `none` (or no argument) leaves the screen without a status.
/// - `-FutbolSeed <name,name:noroute,...>`: bundled `valid-<name>.json` fixtures copied into the
///   store after the reset (the `valid-` prefix is optional); `:noroute` strips the route in
///   memory, as Android's `record.copy(route = emptyList())`, and gives the copy its own id
///   (`noRouteId`), so `regulation,regulation:noroute` seeds two rows.
/// - `-FutbolNoWatch`: the `WCSession` is not activated, so nothing the paired watch simulator
///   left queued (its last settings report, a held record) reaches the screens a UI test seeds
///   (task 9.34). The D3-C and sync end to end tests do not pass it.
/// - `-FutbolImportFixture <name>`: the bundled `<name>.fit` is fed through `FitImporter` once
///   when the list's import entry appears (task 9.31; `ImportEntry`).
struct DebugLaunch {
    let resetStore: Bool
    let noWatch: Bool
    let seed: [String]
    let settingsReport: Data?
    let liveStatus: Data?
    let importFixture: String?

    static let current = DebugLaunch(ProcessInfo.processInfo.arguments)

    init(_ args: [String]) {
        #if DEBUG
        func value(_ name: String) -> String? {
            guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
            return args[i + 1]
        }
        resetStore = args.contains("-FutbolResetStore")
        noWatch = args.contains("-FutbolNoWatch")
        seed = (value("-FutbolSeed") ?? "").split(separator: ",").map { String($0) }.filter { !$0.isEmpty }
        settingsReport = value("-FutbolSettingsReport").map { Data($0.utf8) }
        liveStatus = value("-FutbolLiveStatus").flatMap(Self.status).map(LiveStatusCodec.encode)
        importFixture = value("-FutbolImportFixture").flatMap { $0.isEmpty ? nil : $0 }
        #else
        resetStore = false
        noWatch = false
        seed = []
        settingsReport = nil
        liveStatus = nil
        importFixture = nil
        #endif
    }

    /// Removes every file in `dir` (the directory stays).
    static func empty(_ dir: URL) {
        let fm = FileManager.default
        for name in (try? fm.contentsOfDirectory(atPath: dir.path)) ?? [] {
            try? fm.removeItem(at: dir.appendingPathComponent(name))
        }
    }

    /// Writes the `-FutbolSeed` fixtures into `store`; a missing or invalid fixture is skipped.
    @MainActor
    func seedStore(_ store: MatchStore, bundle: Bundle = .main) {
        #if DEBUG
        for spec in seed {
            let parts = spec.split(separator: ":").map(String.init)
            let base = parts[0].hasPrefix("valid-") ? parts[0] : "valid-" + parts[0]
            guard let url = bundle.url(forResource: base, withExtension: "json"),
                  let data = try? Data(contentsOf: url),
                  case .ok(var record) = MatchRecordCodec.decode(data) else { continue }
            if parts.dropFirst().contains("noroute") {
                record.route = []
                record.id = Self.noRouteId(record.id)
            }
            try? store.put(record.id, MatchRecordCodec.encode(record))
        }
        #endif
    }
    /// The id of a `:noroute` copy: the first character of the last group becomes `e`, so the
    /// copy is a second record next to the fixture with its route (plan 9.3) and stays a UUID.
    static func noRouteId(_ id: String) -> String {
        guard let dash = id.lastIndex(of: "-"), id.index(after: dash) < id.endIndex else { return id }
        var s = id
        s.replaceSubrange(s.index(after: dash)...s.index(after: dash), with: "e")
        return s
    }
    /// Statuses built from the Core `LiveStatus` type (the codec encodes them), so no copy of
    /// the wire format exists here. 2 x 45 min, score 1-0, 52:10 played.
    #if DEBUG
    private static func status(_ name: String) -> LiveStatus? {
        let len: Int64 = 2_700_000
        switch name {
        case "playing": return LiveStatus(1, .playing, 1, 1_930_000, true, false, len, 0, 1, 0, 1_930_000, true, 3_420.0, 152)
        case "sideline": return LiveStatus(1, .paused, 1, 2_010_000, false, false, len, 0, 1, 0, 1_850_000, false, 3_510.0, 118)
        case "break": return LiveStatus(1, .halftime, 1, len, false, false, len, 0, 1, 0, 2_700_000, true, 4_480.0, 104)
        default: return nil
        }
    }
    #endif
}
