import FutbolCore
import SwiftUI
/// The iOS_Companion entry point. `init` builds `AppServices` (store, `PhoneSync`, the
/// `WCSession` delegate) before the first scene, which shows the match list (task 9.2).
@main
struct FutbolPhoneApp: App {
    init() {
        _ = AppServices.shared
    }
    var body: some Scene {
        WindowGroup {
            RootView(store: AppServices.shared.store)
        }
    }
}
