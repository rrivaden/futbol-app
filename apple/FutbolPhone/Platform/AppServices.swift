import Foundation
import FutbolCore
/// Builds the iOS_Companion's services once per process (phase 9 plan, 9.1). `FutbolPhoneApp`
/// creates it in `init`, so the `WCSession` delegate is set and `activate()` called before the
/// app finishes launching (needed for background deliveries).
@MainActor
final class AppServices {
    static let shared = AppServices()
    let log: PhoneLog
    let store: MatchStore
    let sync: PhoneSync
    private let wc: PhoneSessionAdapter
    private init() {
        let log = OSLogger.make()
        self.log = log
        let fm = FileManager.default
        let base = (try? fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? fm.temporaryDirectory
        var dir = base.appendingPathComponent("futbol").appendingPathComponent(MatchStore.dirName)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        // Not in iCloud or device backups (as Android's allowBackup=false). The default file
        // protection (completeUntilFirstUserAuthentication) is kept, so a delivery while the
        // phone is locked can still be stored (D9).
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? dir.setResourceValues(values)
        store = MatchStore(io: FileStoreIo(dir: dir), log: log)
        let wc = PhoneSessionAdapter()
        let sync = PhoneSync(session: wc, store: store, scheduler: MainScheduler(), log: log)
        wc.sync = sync
        self.wc = wc
        self.sync = sync
        sync.start()
    }
}
