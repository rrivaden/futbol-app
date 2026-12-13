import Foundation

/// Kickoff and end `nowMs` of one Period (end nil while open or never ended).
public struct PeriodTimes: Equatable, Sendable {
    public var period: Int
    public var kickoffNowMs: Int64
    public var endNowMs: Int64?

    public init(period: Int, kickoffNowMs: Int64, endNowMs: Int64?) {
        self.period = period
        self.kickoffNowMs = kickoffNowMs
        self.endNowMs = endNowMs
    }
}

/// Settings at the first kickoff (`docs/match-record.md` `settings`). The builder read model;
/// not written to the journal.
public struct KickoffSettings: Equatable, Sendable {
    public var halfLen: Int
    public var numPeriods: Int
    public var etLen: Int
    public var knockoutAtKickoff: Bool
    public var scoreOn: Bool
    public var position: Int

    public init(halfLen: Int, numPeriods: Int, etLen: Int, knockoutAtKickoff: Bool, scoreOn: Bool, position: Int) {
        self.halfLen = halfLen
        self.numPeriods = numPeriods
        self.etLen = etLen
        self.knockoutAtKickoff = knockoutAtKickoff
        self.scoreOn = scoreOn
        self.position = position
    }
}

/// Match controller (port of `garmin/source/core/MatchController.mc`). The single owner of match
/// state and the only caller of the ports. Screen updates and view switching reach the UI through
/// the two callbacks `setOnUpdate` and `setOnStateChange`.
///
/// Every intent follows the Garmin pattern:
///   1. `MatchState.allows` is checked first; a disallowed intent is a no-op (logged at debug).
///   2. Port side effects run in the order of the state diagram.
///   3. The state changes last, then the callbacks fire.
///
/// Recorder fields: the Garmin `setLapFields`, `refreshLive`, `setSessionFields` and
/// `setKnockoutFields` calls each update their part of one `MatchFacts` buffer and then call
/// `RecorderPort.updateFacts` once, at the same moments, so the facts at save equal the Garmin
/// FIT field values.
///
/// The read model also holds the Match_Record builder inputs (design "Read model for the
/// Match_Record builder"). Accepted intents are journaled from kickoff to Save or Discard
/// (design "Match_Journal and recovery"); `restore` replays a journal on a fresh controller.
public final class MatchController {
    private static let tag = "MatchController"

    // Live ports. While restore() replays the journal the active ports point at the inert
    // replay ports and `src` at a ReplayTime.
    private let liveRec: RecorderPort
    private let liveMet: MetricsPort
    private let liveGps: GpsPort
    private let liveAlr: AlertPort
    private let liveTime: TimeSource
    private let liveJournal: JournalPort
    private var rec: RecorderPort
    private var met: MetricsPort
    private var gps: GpsPort
    private var alr: AlertPort
    private var jrn: JournalPort
    /// The only TimeSource the Core and its clocks use.
    private let src: SwitchableTimeSource
    private let settings: SettingsModel
    private let log: Logger

    // Journal state: appends run from a successful kickoff until Save, Discard, endRecovered or
    // the first failed append.
    private var journalOn = false
    private var restoredLostFlag = false

    // Controller state (Garmin "Controller state").
    private var state: MatchState.Id = .preMatch
    private var period = 0 // 0 in PreMatch
    private var endReasonValue: MatchState.EndReason? // set on entering Summary
    private let clock: MatchClock
    private var alertFired = false // per Period
    private var alertCountValue = 0 // end-of-half alerts fired, never reset
    private var halftimeStartMs: Int64? // set while in Halftime
    // Halftime duration frozen at End Match; a Resume continues the halftime timer from it.
    private var halftimeHeldMs: Int64 = 0
    // Session elapsed time frozen when Summary is entered. Cleared on Resume and on reset.
    private var elapsedFrozen = false
    private var frozenElapsedMs: Int64?
    private var locked = false
    private var stats: PeriodStatsAccumulator
    private var scoreTracker: ScoreTracker? // nil if score off at match start
    // Which fields exist in this Session; non-nil from a successful create() until Save/Discard/exit.
    private var fieldSpec: FieldSpec?
    // Metrics read on the last tick (snapshot()).
    private var snapshotValue = MetricsSnapshot()

    // Knockout state.
    private var koFields = false
    private var etPlayedFlag = false
    private var shootoutValue: Shootout?
    private var gpsOff = false // GPS turned off for a Break and not yet back on
    private var decidedCountValue = 0
    private var lostCountValue = 0

    private var startFailedFlag = false

    private var onUpdate: (() -> Void)?
    private var onStateChange: (() -> Void)?

    // Facts buffer: the last value written to each Garmin FIT field.
    private var fPeriod = 0
    private var fStoppageSec = 0
    private var fLapPlaySec = 0
    private var fLapSideSec = 0
    private var fTotPlaySec = 0
    private var fTotSideSec = 0
    private var fHalfLen = 0
    private var fNumPeriods = 0
    private var fPosition = 0
    private var fHome: Int?
    private var fAway: Int?
    private var fEtLen: Int?
    private var fPenHome: Int?
    private var fPenAway: Int?

    // Match_Record builder inputs.
    private var periodTimesList: [PeriodTimes] = []
    private var summaryEntryNow: Int64?
    private var kickoffSettingsValue: KickoffSettings?
    private var kickoffNow: Int64?
    private var kickoffEpoch: Int64?
    private var lastMetricsValue = MetricsSnapshot()

    public init(
        recorder: RecorderPort, metrics: MetricsPort, gps: GpsPort, alerts: AlertPort,
        time: TimeSource, settings: SettingsModel, journal: JournalPort, logger: Logger
    ) {
        liveRec = recorder
        liveMet = metrics
        liveGps = gps
        liveAlr = alerts
        liveTime = time
        liveJournal = journal
        rec = recorder
        met = metrics
        self.gps = gps
        alr = alerts
        jrn = journal
        src = SwitchableTimeSource(time)
        self.settings = settings
        log = logger
        clock = MatchClock(src)
        stats = PeriodStatsAccumulator(src)
    }

    /// Called after every accepted intent and every tick.
    public func setOnUpdate(_ cb: (() -> Void)?) { onUpdate = cb }

    /// Called after every state change.
    public func setOnStateChange(_ cb: (() -> Void)?) { onStateChange = cb }

    // MARK: - Intents

    /// Physical Button: dispatch by state.
    public func onButton() {
        if !allowed(.button) { return }
        switch state {
        case .preMatch: startMatch() // journals the kickoff entry itself
        case .playing: pause(); jot("button")
        case .paused: resume(); jot("button")
        case .halftime: nextPeriod(); jot("button")
        case .summary: leaveSummary(); jot("button")
        default: break
        }
    }

    /// Paused Screen top half. Ignored while locked.
    public func onResumeTapped() {
        if locked || !allowed(.resumeTap) { return }
        resume()
        jot("resumeTap")
    }

    /// Paused Screen top-right quadrant: Summary(stopped); the Period is not ended.
    public func onStopTapped() {
        if locked || !allowed(.stopTap) { return }
        freezeElapsed(read())
        enterSummary(.stopped)
        jot("stopTap")
    }

    /// Back on the Summary Screen.
    public func onSummaryDone() {
        if !allowed(.summaryDone) { return }
        leaveSummary()
        jot("summaryDone")
    }

    /// End Half confirmed. FullTime: the 2nd ET Half, or the last regulation half with Knockout
    /// on now. Last: clock stop, lap fields, stats endPeriod, Summary(finished). Otherwise
    /// (Halftime, ET Break): lap fields, clock stop, GPS off, halftime start, stats endPeriod.
    public func onEndHalfConfirmed() {
        if !allowed(.endHalf) { return }
        let halfLen = periodLengthMin()
        let p = period
        let n = settings.numPeriods()
        if Periods.isLastEt(p, n) || (Periods.isLastRegulation(p, n) && settings.knockout()) {
            endToFullTime()
        } else if Periods.isLastRegulation(p, n) {
            clock.stop()
            setLapFields()
            let m = read()
            stats.endPeriod(m, clock.valueMs(), halfLen)
            markPeriodEnd()
            freezeElapsed(m)
            enterSummary(.finished)
        } else {
            setLapFields()
            clock.stop()
            gpsDisable()
            halftimeStartMs = src.nowMs()
            stats.endPeriod(read(), clock.valueMs(), halfLen)
            markPeriodEnd()
            setState(.halftime)
        }
        // The Period-close entry carries the closed record and its HR/speed accumulators.
        let closed = stats.records().last
        jot("endHalfConfirmed", stats: closed, samples: closed != nil ? stats.samples() : nil)
    }

    /// End match in the Full-Time Decision: freeze Elapsed, Summary(finished).
    public func onFullTimeEndMatch() {
        if state != .fullTime || !allowed(.endMatch) { return }
        freezeElapsed(read())
        enterSummary(.finished)
        jot("fullTimeEndMatch")
    }

    /// "Extra time" in the Full-Time Decision; only after the last regulation half.
    public func onExtraTimeChosen() {
        if !allowed(.extraTime) || !Periods.isLastRegulation(period, settings.numPeriods()) { return }
        etPlayedFlag = true
        halftimeStartMs = src.nowMs()
        halftimeHeldMs = 0
        pushKnockoutFields()
        setState(.halftime)
        jot("extraTime")
    }

    /// "Penalties" in the Full-Time Decision: an empty Shootout. No recorder or GPS call.
    public func onPenaltiesChosen() {
        if !allowed(.penalties) { return }
        shootoutValue = Shootout()
        setState(.shootout)
        jot("penalties")
    }

    /// Shootout tap. Ignored while locked and when the team already has 30 Kicks.
    public func onKick(_ home: Bool, _ scored: Bool) {
        guard let sh = shootoutValue, !locked, allowed(.kick) else { return }
        let wasDecided = sh.isDecided()
        if !sh.add(home, scored) { return }
        alr.goalTick()
        afterKickChange(sh, wasDecided)
        jot("kick", JournalArgs(home: home, scored: scored))
    }

    /// "Undo kick": removes the most recent Kick; false when there is none. Not gated by the lock.
    @discardableResult
    public func onUndoKick() -> Bool {
        guard let sh = shootoutValue, allowed(.undoKick) else { return false }
        let wasDecided = sh.isDecided()
        if !sh.undo() { return false }
        afterKickChange(sh, wasDecided)
        jot("undoKick")
        return true
    }

    /// "End shootout?" confirmed: freeze Elapsed, final Shootout Score, Summary(endedAtShootout).
    public func onEndShootoutConfirmed() {
        if !allowed(.endShootout) { return }
        freezeElapsed(read())
        pushKnockoutFields()
        enterSummary(.endedAtShootout)
        jot("endShootoutConfirmed")
    }

    /// End Match confirmed in Halftime (Summary(endedAtHalftime)); in FULL_TIME dispatches to
    /// `onFullTimeEndMatch`.
    public func onEndMatchConfirmed() {
        if !allowed(.endMatch) { return }
        if state == .fullTime {
            onFullTimeEndMatch()
            return
        }
        halftimeHeldMs = halftimeMs()
        halftimeStartMs = nil
        freezeElapsed(read())
        enterSummary(.endedAtHalftime)
        jot("endMatchConfirmed")
    }

    /// Resume from the Save menu.
    ///   endedAtHalftime: back to Halftime; halftime timer continues; Number of Periods raised
    ///     to k + 1 if it was lowered to k (not after Extra time).
    ///   endedAtShootout: back to the Shootout with every Kick kept.
    ///   finished: clock start without reset, stats reopen, GPS back on if it was off.
    ///   stopped: the Period never ended; start().
    public func onResumeChosen() {
        if !allowed(.resume) { return }
        clearFrozenElapsed()
        if endReasonValue == .endedAtHalftime {
            halftimeStartMs = src.nowMs() - halftimeHeldMs
            halftimeHeldMs = 0
            endReasonValue = nil
            if !etPlayedFlag && settings.numPeriods() <= period {
                settings.setNumPeriods(.int(Int32(period + 1)), period + 1)
                pushSessionFields()
            }
            rec.start()
            setState(.halftime)
            jot("resume")
            return
        }
        if endReasonValue == .endedAtShootout {
            endReasonValue = nil
            rec.start()
            setState(.shootout)
            jot("resume")
            return
        }
        if endReasonValue == .finished {
            clock.start()
            stats.reopen()
            reopenPeriodTimes()
            if gpsOff { gpsEnable() }
        }
        rec.start()
        endReasonValue = nil
        setState(.playing)
        jot("resume")
    }

    /// Save: final lap and session fields, save(). On success GPS off and PreMatch; false on failure.
    @discardableResult
    public func onSaveChosen() -> Bool {
        if !allowed(.save) { return false }
        setLapFields()
        pushSessionFields()
        pushKnockoutFields()
        if !rec.save() {
            logError("save failed")
            notifyUpdate()
            return false
        }
        gps.disable()
        jrn.clear() // the Core owns journal clearing
        resetMatch()
        setState(.preMatch)
        return true
    }

    /// Discard confirmed: same success/failure pattern as Save.
    @discardableResult
    public func onDiscardConfirmed() -> Bool {
        if !allowed(.discard) { return false }
        if !rec.discard() {
            logError("discard failed")
            notifyUpdate()
            return false
        }
        gps.disable()
        jrn.clear()
        resetMatch()
        setState(.preMatch)
        return true
    }

    /// The platform ended the workout (design "Match_Journal and recovery", `onRecorderLost()`;
    /// Requirement 4.9). PRE_MATCH: no-op. PLAYING, PAUSED, HALFTIME, FULL_TIME, SHOOTOUT: the
    /// Summary entry path with `.lost`, Elapsed frozen from the last metrics read; no recorder
    /// stop() and no GPS call. SUMMARY, SAVE_MENU: end reason becomes `.lost`, state and frozen
    /// Elapsed are kept. Each change to `.lost` increments `lostCount`; a repeat while the end
    /// reason is already `.lost` is ignored. While `.lost`, Resume is rejected.
    public func onRecorderLost() {
        switch state {
        case .preMatch:
            return
        case .summary, .saveMenu:
            if endReasonValue == .lost { return }
            log.w(Self.tag, "recorder lost in \(state.garminName)")
            endReasonValue = .lost
            lostCountValue += 1
            notifyUpdate()
            jot("recorderLost")
        default:
            log.w(Self.tag, "recorder lost in \(state.garminName)")
            if state == .halftime {
                halftimeHeldMs = halftimeMs()
                halftimeStartMs = nil
            }
            freezeElapsed(lastMetricsValue)
            lostCountValue += 1
            enterSummary(.lost, stopRecorder: false)
            // The entry's m is the read taken on the Summary entry path, after the freeze;
            // the frozen Elapsed goes in args so replay freezes the same value.
            jot("recorderLost", JournalArgs(elapsedMs: frozenElapsedMs))
        }
    }

    /// 1 Hz tick, every state: read metrics; end-of-half alert once per crossing while the clock
    /// runs; live facts in a Session; stats sample only On pitch; update callback.
    public func tick() {
        let m = read()
        snapshotValue = m
        if clock.isRunning() && !alertFired && clock.valueMs() >= periodLengthMs() {
            alertFired = true
            alertCountValue += 1
            alr.endOfHalf()
        }
        refreshLive()
        stats.sample(m, state == .playing)
        notifyUpdate()
    }

    /// Lock: on only in Playing, Paused, Halftime and Shootout; unlocking is always allowed.
    public func setLocked(_ on: Bool) {
        if on && state != .playing && state != .paused && state != .halftime && state != .shootout { return }
        locked = on
        notifyUpdate()
        jot("lock", JournalArgs(on: on))
    }

    /// Goal tap: in a Period, with score tracking on at kickoff, unlocked.
    public func onGoal(_ home: Bool) {
        guard let sc = scoreTracker, !locked, allowed(.goal) else { return }
        sc.addGoal(home)
        alr.goalTick()
        pushSessionFields()
        notifyUpdate()
        jot("goal", JournalArgs(home: home))
    }

    /// "Undo Goal": false when there is nothing to undo. Not gated by the lock.
    @discardableResult
    public func onUndoGoal() -> Bool {
        guard let sc = scoreTracker, allowed(.undo) else { return false }
        if !sc.undo() { return false }
        pushSessionFields()
        notifyUpdate()
        jot("undoGoal")
        return true
    }

    /// App stopped by the system: if a Session exists, final fields, stop(), save(). Then GPS
    /// off. No callbacks.
    public func onAppExit() {
        if inSession() {
            log.w(Self.tag, "app exit mid-match, saving")
            setLapFields()
            pushSessionFields()
            pushKnockoutFields()
            rec.stop()
            if rec.save() { jrn.clear() } else { logError("save on exit failed") }
            resetMatch()
            state = .preMatch
        }
        gps.disable()
    }

    // MARK: - Settings during a Match

    /// Half Length; re-arms the alert in a Regulation Period when above the clock; may lower
    /// the ET Length.
    @discardableResult
    public func applyHalfLength(_ v: Stored?) -> Bool {
        let et = settings.etLength()
        if !settings.setHalfLength(v) { return false }
        if !Periods.isEt(period, settings.numPeriods()) && Int64(settings.halfLength()) * 60000 > clock.valueMs() {
            alertFired = false
        }
        if settings.etLength() != et {
            if inEtHalf() && Int64(settings.etLength()) * 60000 > clock.valueMs() { alertFired = false }
            pushKnockoutFields()
        }
        afterSettingChange()
        jotSetting("halfLen", v)
        return true
    }

    /// ET Length; re-arms the alert in an ET Half when above the clock.
    @discardableResult
    public func applyEtLength(_ v: Stored?) -> Bool {
        if !settings.setEtLength(v) { return false }
        if inEtHalf() && Int64(settings.etLength()) * 60000 > clock.valueMs() { alertFired = false }
        pushKnockoutFields()
        notifyUpdate()
        jotSetting("etLen", v)
        return true
    }

    /// Knockout toggle; the field set was fixed at kickoff, so nothing is pushed.
    @discardableResult
    public func applyKnockout(_ v: Stored?) -> Bool {
        let ok = settings.setKnockout(v)
        notifyUpdate()
        if ok { jotSetting("knockout", v) }
        return ok
    }

    /// Number of Periods, never below `minNumPeriods`; frozen after Extra time and in
    /// FULL_TIME / SHOOTOUT.
    @discardableResult
    public func applyNumPeriods(_ v: Stored?) -> Bool {
        if etPlayedFlag || state == .fullTime || state == .shootout { return false }
        if !settings.setNumPeriods(v, minNumPeriods()) { return false }
        afterSettingChange()
        jotSetting("numPeriods", v)
        return true
    }

    /// Position: during a Match only the position fact is rewritten.
    @discardableResult
    public func applyPosition(_ v: Stored?) -> Bool {
        if !settings.setPosition(v) { return false }
        afterSettingChange()
        jotSetting("position", v)
        return true
    }

    /// Max HR (nil = Off); display only for the Core, journaled so recovery keeps it.
    @discardableResult
    public func applyMaxHr(_ v: Stored?) -> Bool {
        let ok = settings.setMaxHr(v)
        notifyUpdate()
        if ok { jotSetting("maxHr", v) }
        return ok
    }

    /// Score tracking toggle; takes effect at the next Match.
    @discardableResult
    public func applyScoreEnabled(_ v: Stored?) -> Bool {
        let ok = settings.setScoreEnabled(v)
        notifyUpdate()
        if ok { jotSetting("scoreOn", v) }
        return ok
    }

    /// Count-down Match Clock display; display only.
    @discardableResult
    public func applyClockDown(_ v: Stored?) -> Bool {
        let ok = settings.setClockDown(v)
        notifyUpdate()
        if ok { jotSetting("clockDown", v) }
        return ok
    }

    // MARK: - Match_Journal recovery

    /// Rebuilds the Match from the journal `entries` (design "Match_Journal and recovery",
    /// "Replay"). Call on a fresh controller in PreMatch, with `now` the live `nowMs`. Every
    /// entry goes through the same intent method on inert recorder, GPS, alert and journal
    /// ports, with time and metrics taken from the entry. Then the alert latch is re-derived,
    /// the last metrics are the last entry's `m`, and the live adapters are reconciled (no
    /// create or start, one updateFacts, GPS on unless it is off for a Break). Returns false,
    /// with nothing changed and a W log line, when not in PreMatch, when `entries` is empty, when
    /// the first entry is not the kickoff entry (`button` with `settings`), or when a `t`
    /// decreases (design "Validation rules").
    @discardableResult
    public func restore(_ entries: [JournalEntry], now: Int64) -> Bool {
        guard state == .preMatch, let first = entries.first, first.op == "button", first.settings != nil else {
            log.w(Self.tag, "restore: no Match in the journal")
            return false
        }
        for i in 1..<max(1, entries.count) where entries[i].t < entries[i - 1].t {
            log.w(Self.tag, "restore: t decreases at entry \(i)")
            return false
        }
        let rt = ReplayTime()
        let rm = ReplayMetrics()
        let cbUpdate = onUpdate
        let cbState = onStateChange
        onUpdate = nil
        onStateChange = nil
        rec = InertRecorder()
        gps = InertGps()
        alr = InertAlerts()
        jrn = InertJournal()
        met = rm
        src.delegate = rt
        // Overlay counters: replayed kicks and recorderLost entries must not raise the decided
        // banner or the recorder-lost toast a second time.
        let keptDecided = decidedCountValue
        let keptLost = lostCountValue
        var lost = false
        for e in entries {
            rt.now = e.t
            if let ep = e.epochMs { rt.anchor(e.t, ep) }
            let m = e.m ?? MetricsSnapshot()
            rm.m = m
            lastMetricsValue = m
            if e.op == "recorderLost" { lost = true }
            replay(e)
        }
        // Tick-derived values, at the recovery time.
        rt.now = now > rt.now ? now : rt.now
        alertFired = clock.valueMs() >= periodLengthMs()
        snapshotValue = lastMetricsValue
        decidedCountValue = keptDecided
        lostCountValue = keptLost
        // Back to the live ports; MatchClock and the accumulator keep `src`.
        rec = liveRec
        gps = liveGps
        alr = liveAlr
        jrn = liveJournal
        met = liveMet
        src.delegate = liveTime
        restoredLostFlag = lost
        journalOn = inSession()
        onUpdate = cbUpdate
        onStateChange = cbState
        // Reconcile the live adapters: GPS is on from kickoff and goes off only for a Break, so
        // Summary and the Save menu keep it on.
        if inSession() { refreshLive() }
        if inSession() && !gpsOff { gps.enable() } else { gps.disable() }
        log.i(Self.tag, "restored \(entries.count) entries: \(state.garminName) period \(period)")
        onStateChange?()
        notifyUpdate()
        return true
    }

    /// Ends a restored Match that has no platform workout (Requirement 4.6): Summary with end
    /// reason stopped, or lost if the journal held a `recorderLost` entry; Elapsed is frozen
    /// from the last metrics; no recorder stop() and no GPS call. Already in Summary or the Save
    /// menu, the state is kept. Appending stops; the journal is cleared unless `clearJournal` is
    /// false (the Watch_App writes the recovered Match_Record first and clears it then, so a kill
    /// in between replays the same journal; the Android_Core has the same parameter). False in
    /// PreMatch.
    @discardableResult
    public func endRecovered(clearJournal: Bool = true) -> Bool {
        if state == .preMatch { return false }
        let reason: MatchState.EndReason = restoredLostFlag ? .lost : .stopped
        if state == .summary || state == .saveMenu {
            if restoredLostFlag { endReasonValue = .lost }
            notifyUpdate()
        } else {
            if state == .halftime {
                halftimeHeldMs = halftimeMs()
                halftimeStartMs = nil
            }
            freezeElapsed(lastMetricsValue)
            enterSummary(reason, stopRecorder: false)
        }
        if clearJournal { jrn.clear() }
        journalOn = false
        return true
    }

    /// True once restore() replayed a journal holding a `recorderLost` entry.
    public func restoredLost() -> Bool { restoredLostFlag }

    /// One journal entry through its intent method (replay).
    private func replay(_ e: JournalEntry) {
        let a = e.args
        switch e.op {
        case "button":
            if state == .preMatch, let s = e.settings { applyKickoffSettings(s) }
            onButton()
        case "resumeTap": onResumeTapped()
        case "stopTap": onStopTapped()
        case "endHalfConfirmed":
            onEndHalfConfirmed()
            if let s = e.stats { stats.restoreLastRecord(s, samples: e.samples) }
        case "endMatchConfirmed": onEndMatchConfirmed()
        case "fullTimeEndMatch": onFullTimeEndMatch()
        case "extraTime": onExtraTimeChosen()
        case "penalties": onPenaltiesChosen()
        case "kick": onKick(a.home ?? false, a.scored ?? false)
        case "undoKick": onUndoKick()
        case "endShootoutConfirmed": onEndShootoutConfirmed()
        case "summaryDone": onSummaryDone()
        case "resume": onResumeChosen()
        case "goal": onGoal(a.home ?? false)
        case "undoGoal": onUndoGoal()
        case "lock": setLocked(a.on ?? false)
        case "setting": applySetting(a.key, a.value)
        case "recorderLost":
            // Live froze Elapsed from the read before the intent, not from the entry's m.
            if let el = a.elapsedMs { lastMetricsValue.elapsedTimeMs = el }
            onRecorderLost()
        default:
            log.e(Self.tag, "restore: unknown journal entry \(e.op)")
        }
    }

    /// Settings at kickoff, in an order where each value is valid (Half Length before ET Length).
    private func applyKickoffSettings(_ s: JournalSettings) {
        if let v = s.halfLen { applySetting("halfLen", .integer(Int64(v))) }
        if let v = s.numPeriods { applySetting("numPeriods", .integer(Int64(v))) }
        if let v = s.etLen { applySetting("etLen", .integer(Int64(v))) }
        if let v = s.knockout { applySetting("knockout", .bool(v)) }
        if let v = s.scoreOn { applySetting("scoreOn", .bool(v)) }
        if let v = s.position { applySetting("position", .integer(Int64(v))) }
        if let v = s.clockDown { applySetting("clockDown", .bool(v)) }
        if let mh = s.maxHr { applySetting("maxHr", mh.map { .integer(Int64($0)) }) }
    }

    @discardableResult
    private func applySetting(_ key: String?, _ v: Stored?) -> Bool {
        switch key {
        case "halfLen": return applyHalfLength(v)
        case "numPeriods": return applyNumPeriods(v)
        case "etLen": return applyEtLength(v)
        case "knockout": return applyKnockout(v)
        case "scoreOn": return applyScoreEnabled(v)
        case "position": return applyPosition(v)
        case "clockDown": return applyClockDown(v)
        case "maxHr": return applyMaxHr(v)
        default:
            log.e(Self.tag, "restore: unknown setting \(key ?? "nil")")
            return false
        }
    }

    private func kickoffJournalSettings() -> JournalSettings {
        JournalSettings(
            halfLen: settings.halfLength(), numPeriods: settings.numPeriods(), position: settings.position(),
            etLen: settings.etLength(), scoreOn: settings.scoreEnabled(), clockDown: settings.clockDown(),
            knockout: settings.knockout(), maxHr: .some(settings.maxHr())
        )
    }

    private func jotSetting(_ key: String, _ v: Stored?) {
        jot("setting", JournalArgs(key: key, value: v))
    }

    /// Appends one entry while the journal is on (from kickoff to Save/Discard). The first failed
    /// append logs E once, clears the journal and stops appending until the next kickoff; the
    /// Match goes on.
    private func jot(
        _ op: String, _ args: JournalArgs = JournalArgs(), stats: PeriodStats? = nil,
        samples: PeriodSamples? = nil, settings: JournalSettings? = nil, epochMs: Int64? = nil
    ) {
        if !journalOn { return }
        let e = JournalEntry(
            t: src.nowMs(), op: op, args: args, m: lastMetricsValue, stats: stats, samples: samples,
            settings: settings, epochMs: epochMs
        )
        if !jrn.append(e) {
            logError("journal append failed; recovery is off for this Match")
            jrn.clear()
            journalOn = false
        }
    }

    // MARK: - Read model

    public func getState() -> MatchState.Id { state }

    public func numPeriods() -> Int { settings.numPeriods() }

    public func getPeriod() -> Int { period }

    public func isLastPeriod() -> Bool { MatchState.isLastPeriod(period, settings.numPeriods()) }

    public func endReason() -> MatchState.EndReason? { endReasonValue }

    /// End-of-half alerts fired since construction; never reset.
    public func alertCount() -> Int { alertCountValue }

    public func clockMs() -> Int64 { clock.valueMs() }
    /// True while the Match Clock runs (Playing and Sideline, until end of half); Live_Status `clockRunning`.
    public func clockRunning() -> Bool { clock.isRunning() }

    /// ET Length in an ET Half, Half Length otherwise.
    public func periodLengthMin() -> Int {
        Periods.lengthMin(period, settings.numPeriods(), settings.halfLength(), settings.etLength())
    }

    public func periodLengthMs() -> Int64 { Int64(periodLengthMin()) * 60000 }

    /// True in Playing once the Match Clock has reached the Period Length.
    public func endHalfDue() -> Bool { state == .playing && clock.valueMs() >= periodLengthMs() }

    public func stoppageMs() -> Int64 { clock.stoppageMs(periodLengthMin()) }

    public func periodPlayingMs() -> Int64 { stats.current(read(), clock.valueMs()).playingMs }

    /// Sum of the per-Period playingMs; nil in PreMatch.
    public func totalPlayingMs() -> Int64? {
        if !inSession() { return nil }
        return periodStats().reduce(0) { $0 + $1.playingMs }
    }

    public func periodSidelineMs() -> Int64 { stats.current(read(), clock.valueMs()).sidelineMs }

    /// Sum of the per-Period sidelineMs; nil in PreMatch.
    public func totalSidelineMs() -> Int64? {
        if !inSession() { return nil }
        return periodStats().reduce(0) { $0 + $1.sidelineMs }
    }

    /// Halftime duration; 0 outside Halftime.
    public func halftimeMs() -> Int64 {
        if state == .halftime, let t = halftimeStartMs { return src.nowMs() - t }
        return 0
    }

    /// Frozen elapsed in Summary / SaveMenu after an end path, else the last tick's elapsedTimeMs.
    public func summaryElapsedMs() -> Int64? {
        if elapsedFrozen && (state == .summary || state == .saveMenu) { return frozenElapsedMs }
        return snapshotValue.elapsedTimeMs
    }

    /// Metrics read on the last tick (all nil before the first tick).
    public func snapshot() -> MetricsSnapshot { snapshotValue }

    /// Every Period played, oldest first, with the open Period's live stats.
    public func periodStats() -> [PeriodStats] { allStats(stats.isOpen() ? read() : snapshotValue) }

    public func isLocked() -> Bool { locked }

    public func score() -> ScoreTracker? { scoreTracker }

    public func scoreEnabled() -> Bool { scoreTracker != nil }

    public func homeScore() -> Int? { scoreTracker?.home() }

    public func awayScore() -> Int? { scoreTracker?.away() }

    public func startFailed() -> Bool { startFailedFlag }

    public func etPlayed() -> Bool { etPlayedFlag }

    public func shootout() -> Shootout? { shootoutValue }

    /// Undecided-to-decided Shootout changes since construction; never reset.
    public func decidedCount() -> Int { decidedCountValue }

    /// Recorder-lost events (end reason changed to lost) since construction; never reset.
    public func lostCount() -> Int { lostCountValue }

    /// True in FULL_TIME after the last regulation half.
    public func offersExtraTime() -> Bool {
        state == .fullTime && Periods.isLastRegulation(period, settings.numPeriods())
    }

    public func breakKind() -> Periods.BreakKind {
        if state == .fullTime { return .breakFullTime }
        return Periods.breakKind(period, settings.numPeriods())
    }

    /// Lowest Number of Periods the Settings menu may offer.
    public func minNumPeriods() -> Int {
        switch state {
        case .playing, .paused, .fullTime, .shootout, .summary, .saveMenu: return period
        case .halftime: return period + 1
        default: return 1
        }
    }

    // MARK: - Match_Record builder inputs

    /// Kickoff and end nowMs per Period, oldest first.
    public func periodTimes() -> [PeriodTimes] { periodTimesList }

    /// nowMs of the last entry into Summary; nil before any, cleared on reset.
    public func summaryEntryNowMs() -> Int64? { summaryEntryNow }

    /// Settings at the first kickoff of this Match; nil in PreMatch.
    public func kickoffSettings() -> KickoffSettings? { kickoffSettingsValue }

    public func kickoffNowMs() -> Int64? { kickoffNow }

    public func kickoffEpochMs() -> Int64? { kickoffEpoch }

    /// Wall clock for monotonic `nowMs`: kickoffEpochMs + (nowMs - kickoffNowMs); nil without a Match.
    public func epochAt(_ nowMs: Int64) -> Int64? {
        guard let e = kickoffEpoch, let k = kickoffNow else { return nil }
        return e + (nowMs - k)
    }

    /// Shootout Kicks in the order taken; empty without a Shootout.
    public func shootoutKicks() -> [Shootout.Kick] { shootoutValue?.kicksInOrder() ?? [] }

    /// The most recent metrics read by the controller (totals elapsedMs and calories).
    public func lastMetrics() -> MetricsSnapshot { lastMetricsValue }

    // MARK: - Transitions

    /// PreMatch -> Playing: create, session facts, knockout facts, start, Period 1, clock
    /// reset+start, GPS on, stats beginPeriod. If create() fails nothing else runs.
    private func startMatch() {
        let scoreOn = settings.scoreEnabled()
        let koOn = settings.knockout()
        let spec = FieldSpec(scoreFields: scoreOn, knockoutFields: koOn)
        if !rec.create(spec) {
            startFailedFlag = true
            logError("create failed")
            notifyUpdate()
            return
        }
        startFailedFlag = false
        // A new Match starts a new journal; a failed append last Match is forgotten.
        jrn.clear()
        journalOn = true
        restoredLostFlag = false
        fieldSpec = spec
        resetFactsBuffer(spec)
        scoreTracker = scoreOn ? ScoreTracker() : nil
        endReasonValue = nil
        locked = false
        halftimeStartMs = nil
        halftimeHeldMs = 0
        koFields = koOn
        etPlayedFlag = false
        shootoutValue = nil
        kickoffNow = src.nowMs()
        kickoffEpoch = src.epochMs()
        kickoffSettingsValue = KickoffSettings(
            halfLen: settings.halfLength(), numPeriods: settings.numPeriods(), etLen: settings.etLength(),
            knockoutAtKickoff: koOn, scoreOn: scoreOn, position: settings.position()
        )
        periodTimesList.removeAll()
        summaryEntryNow = nil
        pushSessionFields()
        pushKnockoutFields() // (0, 255, 255); no call with Knockout off
        rec.start()
        period = 1
        clock.reset()
        clock.start()
        alertFired = false
        gpsEnable()
        stats.beginPeriod(period, read())
        markPeriodKickoff()
        setState(.playing)
        jot("button", settings: kickoffJournalSettings(), epochMs: kickoffEpoch)
    }

    /// Playing -> Paused (Sideline switch): Sideline cue; clock and Session timer keep running.
    private func pause() {
        alr.sideline(true)
        setState(.paused)
    }

    /// Paused -> Playing: Sideline-off cue.
    private func resume() {
        alr.sideline(false)
        setState(.playing)
    }

    /// Halftime -> Playing: close Period k's lap first (facts, addLap), then Period + 1.
    private func nextPeriod() {
        setLapFields() // reads period and stoppageMs() before the increment/reset
        rec.addLap()
        period += 1
        clock.reset()
        clock.start()
        alertFired = false
        halftimeStartMs = nil
        gpsEnable()
        stats.beginPeriod(period, read())
        markPeriodKickoff()
        setState(.playing)
    }

    /// Every Summary entry: stop both stopwatches, final live facts, stop the Session timer.
    private func enterSummary(_ reason: MatchState.EndReason, stopRecorder: Bool = true) {
        endReasonValue = reason
        locked = false
        summaryEntryNow = src.nowMs()
        track(.summary)
        refreshLive()
        if stopRecorder { rec.stop() }
        setState(.summary)
    }

    /// Live lap and session values (Garmin `refreshLive`) while a Session exists.
    private func refreshLive() {
        if !inSession() { return }
        let all = allStats(snapshotValue)
        var totPlay: Int64 = 0
        var totSide: Int64 = 0
        for s in all {
            totPlay += s.playingMs
            totSide += s.sidelineMs
        }
        let lapPlay = all.last?.playingMs ?? 0
        let lapSide = all.last?.sidelineMs ?? 0
        fPeriod = period
        fStoppageSec = MatchFacts.secU16(stoppageMs())
        fLapPlaySec = MatchFacts.secU16(lapPlay)
        fLapSideSec = MatchFacts.secU16(lapSide)
        fTotPlaySec = MatchFacts.secU16(totPlay)
        fTotSideSec = MatchFacts.secU16(totSide)
        emitFacts()
    }

    /// Summary -> SaveMenu. No port calls.
    private func leaveSummary() {
        setState(.saveMenu)
    }

    // MARK: - Helpers

    private func inSession() -> Bool { fieldSpec != nil }

    private func inEtHalf() -> Bool {
        (state == .playing || state == .paused) && Periods.isEt(period, settings.numPeriods())
    }

    /// Lap facts (Garmin `setLapFields`: period and stoppage), then the live values.
    private func setLapFields() {
        fPeriod = period
        fStoppageSec = MatchFacts.secU16(stoppageMs())
        if inSession() { refreshLive() } else { emitFacts() }
    }

    /// Back to the PreMatch values (state is set by the caller).
    private func resetMatch() {
        journalOn = false
        restoredLostFlag = false
        fieldSpec = nil
        scoreTracker = nil
        period = 0
        endReasonValue = nil
        locked = false
        halftimeStartMs = nil
        halftimeHeldMs = 0
        clearFrozenElapsed()
        alertFired = false
        clock.reset()
        stats = PeriodStatsAccumulator(src)
        koFields = false
        etPlayedFlag = false
        shootoutValue = nil
        gpsOff = false
        periodTimesList.removeAll()
        summaryEntryNow = nil
        kickoffSettingsValue = nil
        kickoffNow = nil
        kickoffEpoch = nil
    }

    /// Last regulation half with Knockout on, or the 2nd ET Half: clock stop, lap facts, stats,
    /// GPS off -> FULL_TIME.
    private func endToFullTime() {
        clock.stop()
        setLapFields()
        stats.endPeriod(read(), clock.valueMs(), periodLengthMin())
        markPeriodEnd()
        gpsDisable()
        setState(.fullTime)
    }

    private func gpsEnable() {
        gps.enable()
        gpsOff = false
    }

    private func gpsDisable() {
        gps.disable()
        gpsOff = true
    }

    /// Knockout facts (etLen, penHome, penAway), only when this Session has them.
    private func pushKnockoutFields() {
        if !koFields { return }
        fEtLen = etPlayedFlag ? settings.etLength() : MatchFacts.etNotPlayed
        fPenHome = shootoutValue?.score(true) ?? MatchFacts.penNotPlayed
        fPenAway = shootoutValue?.score(false) ?? MatchFacts.penNotPlayed
        emitFacts()
    }

    private func afterKickChange(_ sh: Shootout, _ wasDecided: Bool) {
        if !wasDecided && sh.isDecided() {
            decidedCountValue += 1
            alr.shootoutDecided()
        }
        pushKnockoutFields()
        notifyUpdate()
    }

    private func freezeElapsed(_ m: MetricsSnapshot) {
        elapsedFrozen = true
        frozenElapsedMs = m.elapsedTimeMs
    }

    private func clearFrozenElapsed() {
        elapsedFrozen = false
        frozenElapsedMs = nil
    }

    private func afterSettingChange() {
        if inSession() { pushSessionFields() }
        notifyUpdate()
    }

    /// Session facts: half length, number of periods, position, and the score when score facts exist.
    private func pushSessionFields() {
        fHalfLen = settings.halfLength()
        fNumPeriods = settings.numPeriods()
        fPosition = settings.position()
        fHome = scoreTracker?.home()
        fAway = scoreTracker?.away()
        emitFacts()
    }

    private func resetFactsBuffer(_ spec: FieldSpec) {
        fPeriod = 0
        fStoppageSec = 0
        fLapPlaySec = 0
        fLapSideSec = 0
        fTotPlaySec = 0
        fTotSideSec = 0
        fHalfLen = 0
        fNumPeriods = 0
        fPosition = 0
        fHome = spec.scoreFields ? 0 : nil
        fAway = spec.scoreFields ? 0 : nil
        fEtLen = spec.knockoutFields ? MatchFacts.etNotPlayed : nil
        fPenHome = spec.knockoutFields ? MatchFacts.penNotPlayed : nil
        fPenAway = spec.knockoutFields ? MatchFacts.penNotPlayed : nil
    }

    private func emitFacts() {
        rec.updateFacts(MatchFacts(
            period: fPeriod, stoppageSec: fStoppageSec, lapPlayingSec: fLapPlaySec,
            lapSidelineSec: fLapSideSec, totalPlayingSec: fTotPlaySec, totalSidelineSec: fTotSideSec,
            halfLen: fHalfLen, numPeriods: fNumPeriods, position: fPosition, home: fHome, away: fAway,
            etLen: fEtLen, penHome: fPenHome, penAway: fPenAway
        ))
    }

    /// periodStats() with snapshot `m` for the open Period's live record.
    private func allStats(_ m: MetricsSnapshot) -> [PeriodStats] {
        let recs = stats.records()
        var n = recs.count
        var live: PeriodStats?
        if stats.isOpen() {
            var cur = stats.current(m, clock.valueMs())
            cur.stoppageMs = stoppageMs()
            if n > 0 && recs[n - 1].period == cur.period { n -= 1 } // reopened record
            live = cur
        }
        var out = Array(recs.prefix(n))
        if let live { out.append(live) }
        return out
    }

    private func markPeriodKickoff() {
        if stats.isOpen() { periodTimesList.append(PeriodTimes(period: period, kickoffNowMs: src.nowMs(), endNowMs: nil)) }
    }

    private func markPeriodEnd() {
        let i = periodTimesList.count - 1
        if i >= 0 && periodTimesList[i].period == period && periodTimesList[i].endNowMs == nil {
            periodTimesList[i].endNowMs = src.nowMs()
        }
    }

    private func reopenPeriodTimes() {
        let i = periodTimesList.count - 1
        if stats.isOpen() && i >= 0 && periodTimesList[i].period == period {
            periodTimesList[i].endNowMs = nil
        }
    }

    private func read() -> MetricsSnapshot {
        let m = met.read()
        lastMetricsValue = m
        return m
    }

    private func allowed(_ i: MatchState.Intent) -> Bool {
        if MatchState.allows(state, i, endReason: endReasonValue) { return true }
        log.d(Self.tag, "intent \(i.garminName) ignored in state \(state.garminName)")
        return false
    }

    /// State changes last; then the router and update callbacks; in a Session the live facts follow.
    private func setState(_ s: MatchState.Id) {
        track(s)
        let changed = s != state
        state = s
        if changed { onStateChange?() }
        notifyUpdate()
        refreshLive()
    }

    /// Pitch and sideline stopwatches follow the state; metrics are read only on an On pitch edge.
    private func track(_ s: MatchState.Id) {
        let onPitch = s == .playing
        let m = onPitch != stats.onPitch() ? read() : snapshotValue
        stats.setPhase(onPitch, s == .paused, m)
    }

    private func notifyUpdate() {
        onUpdate?()
    }

    private func logError(_ msg: String) {
        log.e(Self.tag, msg)
    }
}
