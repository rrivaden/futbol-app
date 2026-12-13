import FutbolCore
import SwiftUI

/// One-shot overlays from `OverlayEvents` (design "Overlays and toasts"): the GOAL flash, the
/// end-of-half and decided banners cover the whole screen; toasts are opaque full-width capsules
/// at the top of the Content_Area. Durations and texts are unchanged (Parity F26). Only the
/// Health access toast takes a tap; every other overlay lets taps through to the screen.
struct EventOverlayView: View {
    let event: OverlayEvents.Event
    var onTap: () -> Void = {}

    static func duration(_ e: OverlayEvents.Event) -> Double {
        switch e {
        case .endOfHalfBanner, .decidedBanner: return 3
        case .goalFlash: return 1.5
        case .recorderLostToast, .toast: return 2.5
        }
    }

    /// GOAL flash and banners are full screen; the rest are toasts.
    static func isFullScreen(_ e: OverlayEvents.Event) -> Bool {
        switch e {
        case .endOfHalfBanner, .decidedBanner, .goalFlash: return true
        case .recorderLostToast, .toast: return false
        }
    }

    /// The only toast with a tap action (`MatchHost.toastTapped`).
    static func takesTap(_ e: OverlayEvents.Event) -> Bool {
        if case .toast(let id, _) = e { return id == "HealthAccessNeeded" }
        return false
    }

    var body: some View {
        if Self.isFullScreen(event) {
            FullScreenOverlay(event: event).allowsHitTesting(false)
        } else if Self.takesTap(event) {
            ToastView(event: event).onTapGesture { onTap() }
        } else {
            ToastView(event: event).allowsHitTesting(false)
        }
    }
}

/// GOAL flash, end-of-half banner, decided banner: opaque black, a 40 pt symbol, the text and
/// the sub-text in Hero.
struct FullScreenOverlay: View {
    let event: OverlayEvents.Event

    var body: some View {
        let text = OverlayEvents.text(event)
        VStack(spacing: 4) {
            GlyphImage(glyph: glyph, base: 40).foregroundStyle(color)
            Text(text)
                .font(.system(.title2, design: .rounded, weight: .bold))
                .foregroundStyle(color)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
            if let s = OverlayEvents.subText(event) {
                Text(s).heroFont(50).foregroundStyle(Theme.Role.text.color)
            }
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
        .ignoresSafeArea()
        .accessibilityIdentifier("futbol.overlay")
        .accessibilityLabel(text)
    }

    private var glyph: Glyph {
        switch event {
        case .goalFlash: return .symbol("soccerball")
        case .decidedBanner: return .symbol("trophy.fill")
        default: return .whistle
        }
    }

    private var color: Color {
        switch event {
        case .goalFlash(let home, _, _, _): return (home ? Theme.Role.home : Theme.Role.away).color
        case .decidedBanner(let homeWins, _, _, _): return (homeWins ? Theme.Role.home : Theme.Role.away).color
        case .endOfHalfBanner(let kind, _, _):
            return (kind == .endHalfTime || kind == .endEtHalfTime ? Theme.Role.stoppage : Theme.Role.text).color
        default: return Theme.Role.text.color
        }
    }
}

/// A toast: a full-width opaque capsule (8 pt side insets, at least 44 pt tall) 2 pt below the
/// top of the Content_Area; ACCENT for ok and info, BAD for errors and the recorder-lost toast.
struct ToastView: View {
    let event: OverlayEvents.Event
    @Environment(\.scaffoldTopInset) private var topOverride

    private var fill: Theme.Role {
        switch event {
        case .toast(_, .error), .recorderLostToast: return .bad
        default: return .accent
        }
    }

    private var ok: Bool {
        if case .toast(_, .ok) = event { return true }
        return false
    }

    var body: some View {
        let text = OverlayEvents.text(event)
        // The outer reader respects the safe area and sees the top inset (see MatchScaffold).
        GeometryReader { outer in
            let top = topOverride ?? outer.safeAreaInsets.top
            GeometryReader { _ in
                toast(text, top: top)
            }
            .ignoresSafeArea()
        }
    }

    private func toast(_ text: String, top: CGFloat) -> some View {
        HStack(spacing: 6) {
            if ok { Image(systemName: "checkmark") }
            Text(text).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
        }
        .font(.headline)
        .foregroundStyle(fill.textOnColor)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: 44)
        .background(Capsule().fill(fill.color))
        .padding(.horizontal, UIMetrics.actionBarSideInset)
        // Opaque backing so nothing behind shows past the capsule ends (Requirement 3.2).
        .padding(.vertical, 2)
        .background(Color.black)
        .accessibilityIdentifier("futbol.overlay")
        .accessibilityLabel(text)
        .padding(.top, top)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

/// Always On (design "Always On"): the awake Data Page 0 layout in the same scaffold, dimmed.
/// The header is the Period label in MUTED, the clock a `Text(timerInterval:)` the system
/// advances, pills and metrics the snapshot taken at wrist drop (Playing only), and the
/// Action_Bar an outline. Every other state shows this same face.
struct AlwaysOnScreen: View {
    let model: AlwaysOnModel
    /// The Data Page 0 values at wrist drop; nil outside Playing.
    let snapshot: DataPageModel.Primary?
    let bar: ActionBarModel?

    var body: some View {
        MatchScaffold {
            Headers.dataPage(model.periodLabel, dimmed: true)
        } content: {
            DataPage0View(face: DataPage0Face.dimmed(model, snapshot: snapshot))
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("futbol.alwayson")
        } bar: {
            if let bar { ActionBar(model: bar, locked: false, alwaysOn: true) {} }
        }
    }
}
