import FutbolCore
import SwiftUI

/// Entry point (design "watchOS app"): the `AppDelegate` for workout recovery and the root view
/// over the shared `MatchHost`. The scene phase drives the 1 Hz tick (foreground or a Match in
/// progress).
@main
struct FutbolWatchApp: App {
    @WKApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView(host: AppServices.shared.host, healthAuthText: { AppServices.shared.healthAuthText })
                .onAppear { AppServices.shared.launch() }
        }
        .onChange(of: phase) { _, p in
            AppServices.shared.host.foreground = p == .active
        }
    }
}
