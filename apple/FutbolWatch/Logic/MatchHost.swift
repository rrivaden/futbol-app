import Foundation
import FutbolCore
import Observation

/// Local overlays opened over the state screen (design "Input on watchOS"): menus and prompts
/// as sheets, confirmations as dialogs. While a Match is in progress back closes only the top
/// overlay. The Save menu is the SAVE_MENU root, not an overlay, and ignores back.
enum Overlay: Equatable, Sendable {
    case matchMenu
    case halfPrompt
    case fullTimeMenu
    case settings
    /// A Settings value list (Half Length, ET Length, Position, Max HR).
    case settingsChoice(MenuModel.Item.Id)
    case confirm(Ask)

    enum Ask: Equatable, Sendable {
        case endHalf, endMatch, endShootout, discard
    }
}

/// The Watch_App host (design `MatchHost` row): owns the `MatchController`, the adapters and
/// the 1 Hz main-queue tick, and publishes the current screen model, the overlay stack and the
/// one-shot overlay events. Every Core call runs on the main actor (`MainThread.check` in debug).
///
/// `MatchController.onAppExit()` is never called: a kill is covered by recovery, and
/// `onAppExit` would call the synchronous `save()` without a prior `finalize()` (phase 8
/// progress file, decision 7).
@MainActor
@Observable
final class MatchHost {
    static let tag = "MatchHost"
    /// Recent overlay events kept for the UI (each shown once by sequence number).
    static let keepEvents = 8

    let env: WatchEnvironment
    let settings: SettingsModel
    let controller: MatchController

    private(set) var view: WatchView
    private(set) var overlays: [Overlay] = []
    private(set) var events: [SeqEvent] = []
    /// Data Page or Summary page index.
    private(set) var page = 0
    /// Set while the start gate is awaited (design "Start gate" UI rule).
    private(set) var starting = false
    /// Set while Save phase 1 (`finalize`) runs.
    private(set) var saving = false
    /// Set while launch recovery waits for the workout session; no screen is interactive.
    private(set) var recovering = false
    /// True while the app is in the foreground (scene phase active).
    var foreground = true {
        didSet { updateTimer() }
    }

    /// The start task of the last accepted PreMatch Primary_Action (tests await it).
    @ObservationIgnored private(set) var startTask: Task<Void, Never>?
    @ObservationIgnored private let overlayEvents = OverlayEvents()
    @ObservationIgnored private var seq = 0
    @ObservationIgnored private var lastState: MatchState.Id = .preMatch

    init(env: WatchEnvironment) {
        self.env = env
        let settings = SettingsModel(env.store)
        settings.load()
        self.settings = settings
        controller = MatchController(
            recorder: env.recorder, metrics: env.metrics, gps: env.gps, alerts: env.alerts,
            time: env.time, settings: settings, journal: env.journal, logger: env.log
        )
        view = WatchView.build(controller, settings, unsynced: 0, units: env.units)
        controller.setOnUpdate { [weak self] in self?.refresh() }
        controller.setOnStateChange { [weak self] in self?.stateChanged() }
        refresh()
        updateTimer()
    }

    // MARK: - Tick and refresh

    /// One 1 Hz tick: the Core reads metrics and recomputes; the callback rebuilds the view.
    func tick() {
        MainThread.check()
        controller.tick()
    }

    /// True while the 1 Hz tick must run: in the foreground, or while a Match is in progress.
    var tickWanted: Bool { foreground || controller.getState() != .preMatch }

    private func updateTimer() {
        if tickWanted {
            if !env.ticker.isRunning {
                env.ticker.start { [weak self] in self?.tick() }
            }
        } else if env.ticker.isRunning {
            env.ticker.stop()
        }
    }

    /// Unsynced count for "n not synced" (Requirement 9.4); 0 without an Outbox.
    var unsyncedCount: Int { env.outbox?.unsyncedCount() ?? 0 }

    /// Rebuilds the screen model and polls the overlay events.
    func refresh() {
        MainThread.check()
        view = WatchView.build(controller, settings, unsynced: unsyncedCount, units: env.units)
        for e in overlayEvents.poll(controller) { push(e) }
        closeStaleOverlays()
    }

    private func stateChanged() {
        let st = controller.getState()
        if st != lastState { page = 0 }
        lastState = st
        env.samples?.flush()
        updateTimer()
    }

    /// Adds a one-shot overlay event (toast, banner, GOAL flash).
    func push(_ e: OverlayEvents.Event) {
        seq += 1
        events.append(SeqEvent(seq: seq, event: e))
        if events.count > Self.keepEvents { events.removeFirst(events.count - Self.keepEvents) }
    }

    /// Overlays opened for a state close when the state moves on.
    private func closeStaleOverlays() {
        let st = view.state
        overlays.removeAll { o in
            switch o {
            case .halfPrompt: return st != .playing
            case .fullTimeMenu: return st != .fullTime
            case .matchMenu: return view.matchMenu == nil
            case .confirm(.endHalf): return st != .playing && st != .paused
            case .confirm(.endMatch): return st != .halftime
            case .confirm(.endShootout): return st != .shootout
            case .confirm(.discard): return st != .saveMenu
            case .settings, .settingsChoice: return false
            }
        }
    }

    // MARK: - Start rule (design "Start gate")

    /// PreMatch Primary_Action: sets `starting`, awaits the gate, shows the block's toast or
    /// calls `onButton()` only if the root is still PreMatch with no overlay open.
    func pressStart() {
        MainThread.check()
        if starting || recovering { return }
        starting = true
        startTask = Task { @MainActor [weak self] in
            await self?.runStart()
        }
    }

    private func runStart() async {
        defer { starting = false }
        let block = await env.startGate.check()
        if let block {
            env.log.w(Self.tag, "start blocked: \(block.textId)")
            push(.toast(textId: block.textId, kind: .error))
            return
        }
        guard controller.getState() == .preMatch, overlays.isEmpty else { return }
        controller.onButton()
        if controller.getState() == .preMatch && controller.startFailed() {
            push(OverlayEvents.cantStart())
        }
    }
}
