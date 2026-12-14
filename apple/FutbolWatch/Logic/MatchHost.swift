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
        didSet {
            updateTimer()
            if foreground && !oldValue && controller.getState() == .preMatch { env.sync?.trigger("prematch") }
        }
    }

    /// The start task of the last accepted PreMatch Primary_Action (tests await it).
    @ObservationIgnored private(set) var startTask: Task<Void, Never>?
    @ObservationIgnored private let overlayEvents = OverlayEvents()
    @ObservationIgnored private var seq = 0
    @ObservationIgnored private var lastState: MatchState.Id = .preMatch
    /// Decision 3 C (task 9.28); nil without a session (demo mode, tests without one).
    @ObservationIgnored private(set) var settingsInbox: SettingsInbox?
    @ObservationIgnored private(set) var liveSender: LiveSender?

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
        env.recorder.onLost = { [weak self] in self?.recorderLost() }
        env.recorder.recordSource = { [weak self] in self?.currentRecord() }
        env.sync?.onChange = { [weak self] in self?.refresh() }
        if let session = env.settingsSession, let url = env.settingsPendingURL {
            let journal = env.journal
            let inbox = SettingsInbox(
                store: SettingsPendingStore(url: url, log: env.log), session: session, settings: settings,
                state: { [weak controller] in controller?.getState() ?? .preMatch },
                journalEmpty: { journal.readAll()?.isEmpty == true }, log: env.log
            )
            inbox.onApplied = { [weak self] in self?.refresh() }
            settingsInbox = inbox
            env.sync?.extensions.append { [weak inbox] m in inbox?.handle(m) ?? false }
        }
        if let session = env.liveSession {
            let live = LiveSender(session: session, controller: controller, settings: settings, time: env.time, log: env.log)
            liveSender = live
            env.sync?.extensions.append { [weak live] m in live?.handle(m) ?? false }
        }
        refresh()
        updateTimer()
    }

    // MARK: - Launch

    /// Outcome of the launch recovery; nil until it finished.
    private(set) var recoveryOutcome: Recovery.Outcome?

    /// Launch: recovery of a journaled Match (`recovering` while it waits for the session),
    /// then the "Match recovered" toast when a Match came back.
    func launch() {
        MainThread.check()
        env.sync?.start()
        // A push received while the app was not running applies now when idle; the report goes
        // out either way (repeated at activation, when the context can be updated).
        if let inbox = settingsInbox, !inbox.applyPending() { inbox.reportNow() }
        guard let recovery = env.recovery else {
            recoveryOutcome = .nothing
            return
        }
        recovery.run(
            controller: controller,
            record: { [weak self] in self?.currentRecord() },
            waiting: { [weak self] on in self?.recovering = on },
            done: { [weak self] outcome in self?.recovered(outcome) }
        )
    }

    private func recovered(_ outcome: Recovery.Outcome) {
        recoveryOutcome = outcome
        settingsInbox?.applyPending()
        if outcome == .adopted || outcome == .ended {
            push(.toast(textId: "MatchRecovered", kind: .info))
        }
        refresh()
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
        view = WatchView.build(controller, settings, unsynced: unsyncedCount, units: env.units, nowEpochMs: env.time.epochMs())
        for e in overlayEvents.poll(controller) { push(e) }
        closeStaleOverlays()
        // Every tick and every intent ends here (the Core's update callback).
        liveSender?.poll()
    }

    private func stateChanged() {
        let st = controller.getState()
        if st != lastState { page = 0 }
        if st == .preMatch && lastState != .preMatch {
            // Save or Discard completed (the Core cleared the journal first): the Outbox
            // re-send, and a push kept pending during the Match applies now (Android 6.7, 6.29).
            env.sync?.trigger("prematch")
            settingsInbox?.applyPending()
        }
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

    // MARK: - Input (design "Input on watchOS")

    /// True when the screen takes input: not while recovery waits for the session.
    var interactive: Bool { !recovering }

    /// The Primary_Action (Action_Bar button, Double Tap). Ignored while an overlay is open.
    func primaryAction() {
        MainThread.check()
        if !interactive || !overlays.isEmpty { return }
        env.beforePrimaryAction?(controller)
        let v = view
        switch v.state {
        case .preMatch:
            pressStart()
        case .playing:
            if v.endHalfDue && v.halfPrompt != nil { open(.halfPrompt) } else { controller.onButton() }
        case .paused, .halftime, .summary:
            controller.onButton()
        case .fullTime:
            if v.fullTimeMenu != nil { open(.fullTimeMenu) }
        case .shootout:
            open(.confirm(.endShootout))
        case .saveMenu:
            break
        }
    }

    /// 0.8 s hold: unlock while locked (with the unlock `.click`), else Settings in PreMatch or
    /// the Match Menu where it exists.
    func hold() {
        MainThread.check()
        holdsReceived += 1
        if !interactive { lastHold = "ignored: not interactive"; return }
        if !overlays.isEmpty { lastHold = "ignored: overlays \(overlays)"; return }
        if view.locked {
            controller.setLocked(false)
            env.unlockCue()
            lastHold = "unlocked"
        } else if view.state == .preMatch {
            open(.settings)
            lastHold = "settings opened"
        } else if view.matchMenu != nil {
            open(.matchMenu)
            lastHold = "matchMenu opened"
        } else {
            lastHold = "ignored: no Match Menu in \(view.state)"
        }
    }
    /// Hold diagnostics for the UI tests (debug label `futbol.debug.input`, phase 8 Mac cycle 8).
    private var holdsReceived = 0
    private var lastHold = "none"
    private var lastPress = "none"
    var inputDiagnostics: String {
        "holds \(holdsReceived), last \(lastHold), press \(lastPress), state \(view.state), overlays \(overlays)"
    }
    /// How the last press reached the host (`MatchInput`): "tap 0.12 s", "hold timer" or
    /// "hold from tap 1.23 s"; diagnostics only.
    func notePress(_ text: String) { lastPress = text }

    /// A tap at (x, y) in a w × h content area, clamped into it (design "Validation rules").
    func tap(x: Double, y: Double, w: Double, h: Double) {
        MainThread.check()
        if !interactive || !overlays.isEmpty { return }
        let (ix, iy, iw, ih) = InputMapper.clamp(x: x, y: y, w: w, h: h)
        let v = view
        switch InputPolicy.onTap(v.state, locked: v.locked, page: page, x: ix, y: iy, w: iw, h: ih, scoreOn: v.scoreOn) {
        case .none, .dismissReminder: break
        case .resume: controller.onResumeTapped()
        case .stop: controller.onStopTapped()
        case .endHalf: open(.confirm(.endHalf))
        case .goalHome: goal(true)
        case .goalAway: goal(false)
        case .kickHomeScored: controller.onKick(true, true)
        case .kickHomeMissed: controller.onKick(true, false)
        case .kickAwayScored: controller.onKick(false, true)
        case .kickAwayMissed: controller.onKick(false, false)
        }
    }

    private func goal(_ home: Bool) {
        controller.onGoal(home)
        if let flash = OverlayEvents.goalFlash(controller, home: home) { push(flash) }
    }

    /// Pages on screen: two Data Pages in Playing, one per Summary page, else one.
    var pageCount: Int {
        switch view.state {
        case .playing: return 2
        case .summary: return view.summary?.pages.count ?? 1
        default: return 1
        }
    }

    /// A page change (`InputPolicy.swipeUp` / `swipeDown`), from a drag or a crown detent.
    func swipe(_ dir: Int) {
        MainThread.check()
        if !interactive || !overlays.isEmpty { return }
        page = InputPolicy.onSwipe(locked: view.locked, dir: dir, page: page, pageCount: pageCount)
    }

    /// Back (swipe from the edge or a sheet's dismiss). With an overlay open it closes only that
    /// overlay; otherwise Summary goes to the Save menu and every other state ignores it (match
    /// screens have no back; the Save menu ignores it).
    func back() {
        MainThread.check()
        if !overlays.isEmpty {
            overlays.removeLast()
            return
        }
        if !interactive || InputPolicy.onBack(locked: view.locked, view.state) { return }
        if view.state == .summary { controller.onSummaryDone() }
    }

    private func open(_ o: Overlay) {
        overlays.append(o)
    }

    /// Closes the top overlay when it is `o`.
    private func close(_ o: Overlay) {
        if overlays.last == o { overlays.removeLast() }
    }

    /// An item chosen in the Match Menu, half prompt, Full-Time Decision, Save menu or Settings.
    func menuItem(_ item: MenuModel.Item) {
        MainThread.check()
        if !item.enabled { return }
        let top = overlays.last
        func closeTop() { if top != nil { overlays.removeLast() } }
        switch item.id {
        case .endHalf:
            closeTop()
            open(.confirm(.endHalf))
        case .endMatch:
            closeTop()
            if controller.getState() == .fullTime { controller.onFullTimeEndMatch() } else { open(.confirm(.endMatch)) }
        case .undoKick:
            closeTop()
            if !controller.onUndoKick() { push(OverlayEvents.noKicks()) }
        case .endShootout:
            closeTop()
            open(.confirm(.endShootout))
        case .settings:
            closeTop()
            open(.settings)
        case .lock:
            closeTop()
            controller.setLocked(true)
        case .undoGoal:
            closeTop()
            if !controller.onUndoGoal() { push(OverlayEvents.noGoals()) }
        case .pause:
            closeTop()
            controller.onButton()
        case .extraTime:
            closeTop()
            controller.onExtraTimeChosen()
        case .penalties:
            closeTop()
            controller.onPenaltiesChosen()
        case .save:
            chooseSave()
        case .discard:
            open(.confirm(.discard))
        case .resume:
            controller.onResumeChosen()
        case .halfLength, .etLength, .position, .maxHr:
            open(.settingsChoice(item.id))
        case .scoreTracking:
            controller.applyScoreEnabled(.bool(!settings.scoreEnabled()))
            settingsInbox?.onWatchChange(SettingsModel.keyScoreOn)
        case .countDown:
            controller.applyClockDown(.bool(!settings.clockDown()))
            settingsInbox?.onWatchChange(SettingsModel.keyClockDown)
        case .knockout:
            controller.applyKnockout(.bool(!settings.knockout()))
            settingsInbox?.onWatchChange(SettingsModel.keyKnockout)
        case .choice:
            break
        }
    }

    /// A value chosen in a Settings value list; the list closes, Settings stays open.
    func settingChosen(_ id: MenuModel.Item.Id, _ value: Int?) {
        MainThread.check()
        let v = value.map { Stored.int(Int32(clamping: $0)) }
        switch id {
        case .halfLength: controller.applyHalfLength(v)
        case .etLength: controller.applyEtLength(v)
        case .position: controller.applyPosition(v)
        case .maxHr: controller.applyMaxHr(value == nil || value == SettingsModel.maxHrOffStored ? nil : v)
        default: break
        }
        // The one place a Settings value list changes a setting on the watch: the watch wins.
        switch id {
        case .halfLength: settingsInbox?.onWatchChange(SettingsModel.keyHalfLen)
        case .etLength: settingsInbox?.onWatchChange(SettingsModel.keyEtLen)
        case .position: settingsInbox?.onWatchChange(SettingsModel.keyPosition)
        case .maxHr: settingsInbox?.onWatchChange(SettingsModel.keyMaxHr)
        default: break
        }
        close(.settingsChoice(id))
    }

    /// The confirmation dialog's Yes.
    func confirm(_ ask: Overlay.Ask) {
        MainThread.check()
        close(.confirm(ask))
        switch ask {
        case .endHalf: controller.onEndHalfConfirmed()
        case .endMatch: controller.onEndMatchConfirmed()
        case .endShootout: controller.onEndShootoutConfirmed()
        case .discard:
            if !controller.onDiscardConfirmed() { push(OverlayEvents.discardFailed()) }
        }
    }

    /// The model of a Settings value list.
    func choices(_ id: MenuModel.Item.Id) -> MenuModel {
        SettingsItems.choices(id, settings)
    }

    /// The Settings menu model.
    var settingsMenu: MenuModel { view.settingsMenu ?? MenuModel.settings(controller, settings) }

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

    /// A toast tap: "Health access needed" requests HealthKit authorization (design "Start gate").
    func toastTapped(_ e: OverlayEvents.Event) {
        if case .toast(let id, _) = e, id == StartBlock.healthAccess.textId {
            env.startGate.requestAccess()
        }
    }

    // MARK: - Save, recorder loss and the Match_Record

    /// The Save task of the last accepted Save (tests await it).
    @ObservationIgnored private(set) var saveTask: Task<Void, Never>?

    /// Save in the Save menu: phase 1 `finalize()` (async), then the Core's `onSaveChosen()`,
    /// whose `save()` returns the finalize result; a failure stays in the Save menu with
    /// "Save failed". Ignored while a Save runs.
    func chooseSave() {
        MainThread.check()
        if saving || controller.getState() != .saveMenu { return }
        saving = true
        saveTask = Task { @MainActor [weak self] in
            await self?.runSave()
        }
    }

    private func runSave() async {
        _ = await env.recorder.finalize()
        let ok = controller.onSaveChosen()
        saving = false
        push(OverlayEvents.saveResult(ok))
        if ok { saved() }
    }

    /// Hook after a successful Save (sync trigger, item 7).
    private func saved() {}

    /// The Match_Record of the Match in Summary or the Save menu, under its kickoff id.
    func currentRecord() -> RecordedMatch? {
        guard let epoch = controller.kickoffEpochMs() else { return nil }
        let id = MatchIds.fromKickoff(epoch)
        guard let r = MatchRecordBuilder.build(
            controller: controller, id: id, app: .watchos, appVersion: env.appVersion,
            route: env.samples?.route() ?? [], hr: env.samples?.hr() ?? []
        ) else { return nil }
        return RecordedMatch(id: id, record: r, data: MatchRecordCodec.encode(r))
    }

    /// The platform ended the workout: the Core's LOST path, then the record kept as `held`
    /// (as Wear does for a live loss), so it survives a kill before the user chooses.
    private func recorderLost() {
        MainThread.check()
        controller.onRecorderLost()
        if let rm = currentRecord() {
            env.outbox?.write(MatchIds.string(rm.id), rm.data, .held)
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
