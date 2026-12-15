import Foundation
import FutbolCore

/// Builds the iOS_Companion's services once per process (phase 9 plan, 9.1, 9.29). `FutbolPhoneApp`
/// creates it in `init`, so the `WCSession` delegate is set and `activate()` called before the
/// app finishes launching (needed for background deliveries).
@MainActor
final class AppServices {
    static let shared = AppServices()
    let log: PhoneLog
    let store: MatchStore
    let sync: PhoneSync
    let settings: SettingsSync
    let live: LiveClient
    private let wc: PhoneSessionAdapter

    private init() {
        let log = OSLogger.make()
        self.log = log
        let debug = DebugLaunch.current
        let matchDir = Self.dir(MatchStore.dirName)
        let settingsDir = Self.dir(SettingsSync.dirName)
        if debug.resetStore {
            DebugLaunch.empty(matchDir)
            DebugLaunch.empty(settingsDir)
        }
        store = MatchStore(io: FileStoreIo(dir: matchDir), log: log)
        debug.seedStore(store)
        let wc = PhoneSessionAdapter()
        wc.log = log
        let sync = PhoneSync(session: wc, store: store, scheduler: MainScheduler(), log: log)
        let time = SystemTime()
        let settings = SettingsSync(store: FileStoreIo(dir: settingsDir), session: wc, time: time, log: log)
        let live = LiveClient(session: wc, time: time, log: log,
                              units: DetailModel.units(regionCode: Locale.current.region?.identifier))
        sync.extensions = [{ settings.handle($0) }, { live.handle($0) }]
        sync.sessionReady = [{ settings.resendPending() }]
        wc.sync = sync
        self.wc = wc
        self.sync = sync
        self.settings = settings
        self.live = live
        if !debug.noWatch { sync.start() }
        if let r = debug.settingsReport { settings.onReport(r) }
        // A context that failed to send does not exist: send the stored push again (finding 6).
        // Before activation completes this throws and is logged; `sessionReady` sends it again.
        settings.resendPending()
    }

    /// `Application Support/futbol/<name>`, created and excluded from iCloud and device backups
    /// (as Android's allowBackup=false). The default file protection
    /// (completeUntilFirstUserAuthentication) is kept, so a delivery while the phone is locked can
    /// still be stored (D9).
    private static func dir(_ name: String) -> URL {
        let fm = FileManager.default
        let base = (try? fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? fm.temporaryDirectory
        var dir = base.appendingPathComponent("futbol").appendingPathComponent(name)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? dir.setResourceValues(values)
        return dir
    }
}
