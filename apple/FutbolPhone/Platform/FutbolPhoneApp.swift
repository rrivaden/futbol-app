import FutbolCore
import SwiftUI
/// The iOS_Companion entry point. `init` builds `AppServices` (store, `PhoneSync`, the
/// `WCSession` delegate) before the first scene; the match list arrives in task 9.2.
@main
struct FutbolPhoneApp: App {
    init() {
        _ = AppServices.shared
    }
    var body: some Scene {
        WindowGroup {
            Text("Futbol")
                .accessibilityIdentifier("futbol.placeholder")
        }
    }
}
