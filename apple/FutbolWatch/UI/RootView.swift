import FutbolCore
import SwiftUI

/// Root of the Watch_App UI (design "watchOS app" UI row, "Input on watchOS"; watch-ui-redesign
/// design "Layout system"): the screen of the current state in `MatchScaffold` with the
/// Action_Bar, the hidden Double Tap button, menus and prompts as sheets, confirmations as
/// dialogs, one-shot overlays, and the Always On view. Every action goes to `MatchHost`; the
/// views only lay out the presenter models.
struct RootView: View {
    let host: MatchHost
    let healthAuthText: () -> String
    @Environment(\.isLuminanceReduced) private var reduced
    @State private var crown = 0.0
    @State private var shownSeq = 0
    @State private var current: SeqEvent?
    /// Data Page 0 values at wrist drop (design "Always On"), so the 1 Hz update does not
    /// redraw them while dimmed; nil when awake or outside Playing.
    @State private var aoSnapshot: DataPageModel.Primary?

    var body: some View {
        let v = host.view
        ZStack {
            if reduced, let ao = v.alwaysOn {
                // The first dimmed frame draws before onChange stores the snapshot: the live
                // values are the same at that moment (spec review finding 12).
                AlwaysOnScreen(
                    model: ao, snapshot: v.state == .playing ? (aoSnapshot ?? v.dataPage?.primary) : nil,
                    bar: v.actionBar
                )
            } else {
                if v.state == .saveMenu {
                    saveMenu(v)
                } else {
                    MatchScaffold(pages: pages(v)) {
                        header(v)
                    } content: {
                        inputLayer(v)
                    } bar: {
                        if let bar = v.actionBar {
                            ActionBar(model: bar, locked: v.locked) { host.primaryAction() }
                        }
                    }
                }
                doubleTapButton
                debugOverlayLabel
                debugInputLabel
                if let e = current {
                    EventOverlayView(event: e.event) { host.toastTapped(e.event) }
                        .transition(.opacity)
                }
            }
        }
        .onChange(of: reduced) { _, dimmed in
            aoSnapshot = dimmed && host.view.state == .playing ? host.view.dataPage?.primary : nil
        }
        .onChange(of: v.state) { _, st in
            aoSnapshot = reduced && st == .playing ? host.view.dataPage?.primary : nil
        }
        .sheet(isPresented: sheetShown) { sheet }
        .confirmationDialog(confirmTitle, isPresented: confirmShown, titleVisibility: .visible) {
            if let ask = confirmAsk {
                Button(confirmLabel(ask), role: confirmDestructive(ask) ? .destructive : nil) { host.confirm(ask) }
                    .accessibilityIdentifier("futbol.confirm.yes")
                Button("✗", role: .cancel) { host.back() }.accessibilityIdentifier("futbol.confirm.no")
            }
        }
        .onChange(of: host.events, initial: true) { _, events in showNext(events) }
    }

    // MARK: - Screens

    private func pages(_ v: WatchView) -> PageInfo? {
        switch v.state {
        case .playing, .summary: return PageInfo(count: host.pageCount, current: host.page)
        default: return nil
        }
    }

    @ViewBuilder
    private func header(_ v: WatchView) -> some View {
        switch v.state {
        case .preMatch: if let m = v.preMatch { Headers.preMatch(m) }
        case .playing: if let m = v.dataPage { Headers.dataPage(m.primary.periodLabel) }
        case .paused: if let m = v.sideline { Headers.sideline(m) }
        case .halftime, .fullTime: if let m = v.breakModel { Headers.breakScreen(m) }
        case .shootout: if let m = v.shootout { Headers.shootout(m) }
        case .summary: if let m = v.summary { Headers.summary(m, page: host.page) }
        case .saveMenu: EmptyView()
        }
    }

    /// The Save menu: its own list buttons, no Action_Bar and no scaffold (as before).
    @ViewBuilder
    private func saveMenu(_ v: WatchView) -> some View {
        if let m = v.saveMenu {
            MenuList(model: m, busy: host.saving) { host.menuItem($0) }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("futbol.savemenu")
        }
    }

    /// One input layer over the whole Content_Area, for every screen with taps and holds
    /// (phase 8 Mac cycle 8: the per-screen gesture did not report the hold on the Break
    /// screen). The screen container carrying the identifier covers exactly the Content_Area.
    @ViewBuilder
    private func inputLayer(_ v: WatchView) -> some View {
        let screen = content(v).frame(maxWidth: .infinity, maxHeight: .infinity)
        switch v.state {
        case .playing, .summary: screen.matchInput(host: host, crown: $crown)
        default: screen.matchInput(host: host)
        }
    }

    private func content(_ v: WatchView) -> some View {
        ZStack {
            Color.clear
            screen(v)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(screenIdentifier(v.state))
    }

    private func screenIdentifier(_ st: MatchState.Id) -> String {
        switch st {
        case .preMatch: return "futbol.prematch"
        case .playing: return "futbol.datapage.\(host.page)"
        case .paused: return "futbol.sideline"
        case .halftime, .fullTime: return "futbol.break"
        case .shootout: return "futbol.shootout"
        case .summary: return "futbol.summary"
        case .saveMenu: return "futbol.savemenu"
        }
    }

    /// The state's screen; a missing model leaves the Content_Area empty (not reachable).
    @ViewBuilder
    private func screen(_ v: WatchView) -> some View {
        switch v.state {
        case .preMatch:
            if let m = v.preMatch { PreMatchScreen(model: m, debugHealth: debugHealthText, recovering: host.recovering) }
        case .playing:
            if let m = v.dataPage { DataPageScreen(model: m, page: host.page) }
        case .paused:
            if let m = v.sideline { SidelineScreen(model: m) }
        case .halftime, .fullTime:
            if let m = v.breakModel { BreakScreen(model: m) }
        case .shootout:
            if let m = v.shootout { ShootoutScreen(model: m) }
        case .summary:
            if let m = v.summary { SummaryScreen(model: m, page: host.page) }
        case .saveMenu:
            EmptyView()
        }
    }

    private var debugHealthText: String? {
        #if DEBUG
        return healthAuthText()
        #else
        return nil
        #endif
    }

    /// Debug builds: the texts of the recent overlay events (`futbol.debug.lastOverlay`), so the
    /// UI tests can check a toast that may already be gone (phase 8 Mac cycle 6). Not visible.
    @ViewBuilder
    private var debugOverlayLabel: some View {
        #if DEBUG
        Text(host.events.map { OverlayEvents.text($0.event) }.joined(separator: "|"))
            .font(.system(size: 1))
            .frame(width: 1, height: 1)
            .opacity(0.01)
            .allowsHitTesting(false)
            .accessibilityIdentifier("futbol.debug.lastOverlay")
        #endif
    }
    /// Debug builds: `MatchHost.inputDiagnostics` (`futbol.debug.input`). Not visible.
    @ViewBuilder
    private var debugInputLabel: some View {
        #if DEBUG
        Text(host.inputDiagnostics)
            .font(.system(size: 1))
            .frame(width: 1, height: 1)
            .opacity(0.01)
            .allowsHitTesting(false)
            .accessibilityIdentifier("futbol.debug.input")
        #endif
    }
    /// Double Tap (watchOS 11+): enabled while locked; not testable on the simulator (S6).
    @ViewBuilder
    private var doubleTapButton: some View {
        if #available(watchOS 11.0, *) {
            Button("") { host.primaryAction() }
                .handGestureShortcut(.primaryAction)
                .buttonStyle(.plain)
                .frame(width: 1, height: 1)
                .opacity(0.01)
                .accessibilityHidden(true)
        }
    }

    // MARK: - Overlays

    private var sheetOverlay: Overlay? {
        guard let top = host.overlays.last else { return nil }
        if case .confirm = top { return nil }
        return top
    }

    private var sheetShown: Binding<Bool> {
        Binding(get: { sheetOverlay != nil }, set: { if !$0 && sheetOverlay != nil { host.back() } })
    }

    @ViewBuilder
    private var sheet: some View {
        let v = host.view
        switch sheetOverlay {
        case .matchMenu:
            if let m = v.matchMenu { MenuList(model: m) { host.menuItem($0) } }
        case .halfPrompt:
            if let m = v.halfPrompt { MenuList(model: m) { host.menuItem($0) } }
        case .fullTimeMenu:
            if let m = v.fullTimeMenu { MenuList(model: m) { host.menuItem($0) } }
        case .settings:
            MenuList(model: host.settingsMenu) { host.menuItem($0) }
                .accessibilityIdentifier("futbol.settings")
        case .settingsChoice(let id):
            MenuList(model: host.choices(id)) { item in host.settingChosen(id, item.value) }
                .accessibilityIdentifier("futbol.choices")
        case .confirm, nil:
            EmptyView()
        }
    }

    private var confirmAsk: Overlay.Ask? {
        if case .confirm(let a) = host.overlays.last { return a }
        return nil
    }

    private var confirmShown: Binding<Bool> {
        Binding(get: { confirmAsk != nil }, set: { if !$0 && confirmAsk != nil { host.back() } })
    }

    private var confirmTitle: String {
        switch confirmAsk {
        case .endHalf: return host.view.endHalfConfirmText
        case .endMatch: return MenuModel.endMatchConfirmText()
        case .endShootout: return MenuModel.endShootoutConfirmText()
        case .discard: return MenuModel.discardConfirmText()
        case nil: return ""
        }
    }

    /// The confirm button names the action (design "Confirmation"), not a symbol.
    private func confirmLabel(_ ask: Overlay.Ask) -> String {
        switch ask {
        case .endHalf: return host.view.endHalfActionText
        case .endMatch: return Strings.text("EndMatch")
        case .endShootout: return Strings.text("EndShootout")
        case .discard: return Strings.text("Discard")
        }
    }

    private func confirmDestructive(_ ask: Overlay.Ask) -> Bool {
        switch ask {
        case .endHalf: return false
        case .endMatch, .endShootout, .discard: return true
        }
    }

    private func showNext(_ events: [SeqEvent]) {
        guard let e = events.last(where: { $0.seq > shownSeq }) else { return }
        shownSeq = e.seq
        withAnimation { current = e }
        let seq = e.seq
        let seconds = EventOverlayView.duration(e.event)
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            if current?.seq == seq { withAnimation { current = nil } }
        }
    }
}

/// Taps (clamped, through `InputPolicy`), the 0.8 s hold, vertical drags over 30 pt and, with
/// `crown`, Digital Crown detents as pages. The hold is `onLongPressGesture` (phase 8 Mac cycle
/// 7: `LongPressGesture.exclusively(before: SpatialTapGesture())` never reported the hold on
/// watchOS); a tap ending within 0.3 s of a hold, or in a press whose hold already fired,
/// belongs to that hold and is ignored. A press that lasted the hold time but still ends as a
/// tap (the long-press timer late on a busy main thread) is the hold unless it moved like a drag
/// (`InputMapper.tapIsHold`).
private struct MatchInput: ViewModifier {
    let host: MatchHost
    var crown: Binding<Double>?
    @State private var heldAt: Date?
    /// Touch-down time of the current press; a reference, so a press does not redraw the view.
    @State private var press = PressClock()

    func body(content: Content) -> some View {
        GeometryReader { geo in
            let input = content
                .frame(width: geo.size.width, height: geo.size.height)
                .contentShape(Rectangle())
                .onTapGesture(coordinateSpace: .local) { location in
                    let start = press.downAt
                    press.downAt = nil
                    if let h = heldAt, Date().timeIntervalSince(h) < 0.3 { return }
                    if let h = heldAt, let start, h >= start { return }
                    let seconds = start.map { Date().timeIntervalSince($0) }
                    let shown = seconds.map { String(format: "%.2f s", $0) } ?? "no touch-down"
                    if InputMapper.tapIsHold(pressedFor: seconds, movedPoints: press.moved) {
                        heldAt = Date()
                        host.notePress("hold from tap \(shown)")
                        host.hold()
                    } else {
                        host.notePress("tap \(shown)")
                        host.tap(x: location.x, y: location.y, w: geo.size.width, h: geo.size.height)
                    }
                }
                .onLongPressGesture(minimumDuration: InputMapper.holdSeconds) {
                    heldAt = Date()
                    host.notePress("hold timer")
                    host.hold()
                } onPressingChanged: { pressing in
                    if pressing {
                        press.downAt = Date()
                        press.moved = 0
                    }
                }
                .simultaneousGesture(
                    DragGesture(minimumDistance: InputMapper.pressMovePoints).onChanged { g in
                        press.moved = max(press.moved, Double(hypot(g.translation.width, g.translation.height)))
                    }.onEnded { g in
                        if let dir = InputMapper.dragDirection(dx: g.translation.width, dy: g.translation.height) {
                            host.swipe(dir)
                        }
                    }
                )
            if let crown {
                input
                    .focusable()
                    .digitalCrownRotation(
                        crown, from: -10_000, through: 10_000, by: 1, sensitivity: .low,
                        isContinuous: true, isHapticFeedbackEnabled: true
                    )
                    .onChange(of: crown.wrappedValue) { old, new in
                        for dir in InputMapper.crownSteps(from: old, to: new) { host.swipe(dir) }
                    }
            } else {
                input
            }
        }
    }
}

/// Touch-down time of the press `MatchInput` is tracking and how far it moved (pt).
private final class PressClock {
    var downAt: Date?
    var moved = 0.0
}

extension View {
    fileprivate func matchInput(host: MatchHost, crown: Binding<Double>? = nil) -> some View {
        modifier(MatchInput(host: host, crown: crown))
    }
}
