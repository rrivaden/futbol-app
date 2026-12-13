import FutbolCore
import SwiftUI

/// Read-only live match view (task 9.29, plan D8; Android `LiveScreen.kt`). While the screen is
/// shown and `scenePhase == .active` it holds the lease through `LiveClient` (`open` at once and
/// every 10 s, from the 1 s ticker); leaving the screen or the app becoming inactive cancels the
/// task, which sends `close`. Texts come from `LiveView.present`.
struct LiveScreenView: View {
    let client: LiveClient = AppServices.shared.live
    @Environment(\.scenePhase) private var scenePhase
    @State private var model = LiveView.present(nil, 0)
    private static let tickNs: UInt64 = 1_000_000_000

    var body: some View {
        LiveContent(m: model)
            .navigationTitle(PhoneText.live)
            .task(id: scenePhase) {
                guard scenePhase == .active else {
                    client.stop()
                    return
                }
                client.onChange = { model = client.view() }
                client.start()
                #if DEBUG
                if let s = DebugLaunch.current.liveStatus { client.onStatus(s) }
                #endif
                while !Task.isCancelled {
                    client.tick()
                    model = client.view()
                    try? await Task.sleep(nanoseconds: Self.tickNs)
                }
                client.stop()
                client.onChange = nil
            }
    }
}

/// Stateless body of `LiveScreenView`.
struct LiveContent: View {
    let m: LiveViewModel

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                if let nc = m.notConnectedText {
                    Text(nc).foregroundStyle(PhoneTheme.bad).accessibilityIdentifier("futbol.live.notConnected")
                }
                Text(m.periodLabel).font(.title2).accessibilityIdentifier("futbol.live.period")
                Text(m.clockText).font(.system(size: 64, weight: .semibold, design: .rounded)).monospacedDigit()
                    .accessibilityIdentifier("futbol.live.clock")
                if let st = m.stoppageText {
                    Text(st).font(.title3).foregroundStyle(PhoneTheme.accent).accessibilityIdentifier("futbol.live.stoppage")
                }
                if let h = m.homeScoreText, let a = m.awayScoreText {
                    Text("\(h) - \(a)").font(.largeTitle).accessibilityIdentifier("futbol.live.score")
                }
                Text(m.pitchText).font(.title3).accessibilityIdentifier("futbol.live.pitch")
                HStack {
                    Text(Strings.text("SumPlay") + " " + m.playingTimeText).accessibilityIdentifier("futbol.live.play")
                    Spacer()
                    Text(m.distanceText).accessibilityIdentifier("futbol.live.distance")
                    Spacer()
                    Text(m.hrText).accessibilityIdentifier("futbol.live.hr")
                }
                .foregroundStyle(PhoneTheme.muted)
                .padding(.top, 16)
            }
            .frame(maxWidth: .infinity)
            .padding()
        }
        .accessibilityIdentifier("futbol.live")
    }
}
