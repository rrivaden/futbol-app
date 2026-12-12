package futbol.core

import futbol.core.journal.InertAlerts
import futbol.core.journal.InertGps
import futbol.core.journal.InertJournal
import futbol.core.journal.InertRecorder
import futbol.core.journal.JournalEntry
import futbol.core.journal.ReplayMetrics
import futbol.core.journal.ReplayTime
import futbol.core.journal.SwitchableTimeSource
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject

/**
 * Match controller (port of `garmin/source/core/MatchController.mc`). The single owner of match
 * state and the only caller of the ports. Screen updates and view switching reach the UI through
 * the two callbacks [setOnUpdate] and [setOnStateChange].
 *
 * Every intent follows the Garmin pattern:
 *   1. [MatchState.allows] is checked first; a disallowed intent is a no-op (logged at debug level).
 *   2. Port side effects run in the order of the state diagram.
 *   3. The state changes last, then the callbacks fire.
 *
 * Recorder fields: the Garmin `setLapFields`, `refreshLive`, `setSessionFields` and
 * `setKnockoutFields` calls each update their part of one [MatchFacts] buffer (the values the
 * Garmin FIT fields hold) and then call [RecorderPort.updateFacts] once, at the same moments, so
 * the facts at save equal the Garmin FIT field values. Knockout facts are pushed only when the
 * Session has the knockout fields, as on Garmin.
 *
 * The constructor takes every Core port (design "Ports"); [journal] is used from task 4.9 on.
 * The read model also holds the Match_Record builder inputs (design "Read model for the
 * Match_Record builder"): [periodTimes], [summaryEntryNowMs], [kickoffSettings],
 * [kickoffNowMs]/[kickoffEpochMs] with [epochAt], [shootoutKicks] and [lastMetrics].
 */
class MatchController(
    rec: RecorderPort,
    met: MetricsPort,
    gps: GpsPort,
    alr: AlertPort,
    time: TimeSource,
    private val settings: SettingsModel,
    journal: JournalPort,
    private val log: Logger,
) {
    // Live ports. While restore() replays the journal the active ports below point at the inert
    // replay ports and [src] at a ReplayTime (design "Match_Journal and recovery", "Replay").
    private val liveRec = rec
    private val liveMet = met
    private val liveGps = gps
    private val liveAlr = alr
    private val liveTime = time
    private val liveJournal = journal
    private var rec: RecorderPort = rec
    private var met: MetricsPort = met
    private var gps: GpsPort = gps
    private var alr: AlertPort = alr
    private var jrn: JournalPort = journal
    /** The only TimeSource the Core and its clocks use. */
    private val src = SwitchableTimeSource(time)

    // Journal state: appends run from a successful kickoff until Save, Discard, endRecovered or
    // the first failed append (then the journal is cleared and recovery is off for the Match).
    private var journalOn = false
    private var restoredLost = false // the restored journal holds a recorderLost entry

    /** Kickoff and end `nowMs` of one Period (end null while open or never ended). */
    data class PeriodTimes(val period: Int, val kickoffNowMs: Long, val endNowMs: Long?)

    /** Settings at the first kickoff (docs/match-record.md `settings`). */
    data class KickoffSettings(
        val halfLen: Int,
        val numPeriods: Int,
        val etLen: Int,
        val knockoutAtKickoff: Boolean,
        val scoreOn: Boolean,
        val position: Int,
    )

    private companion object {
        const val TAG = "MatchController"
        val KICKOFF_KEYS = listOf("halfLen", "numPeriods", "etLen", "knockout", "scoreOn", "position", "clockDown", "maxHr")
    }

    // Controller state (Garmin "Controller state").
    private var state = MatchState.Id.PRE_MATCH
    private var period = 0 // 0 in PreMatch
    private var endReason: MatchState.EndReason? = null // set on entering Summary
    private val clock = MatchClock(src)
    private var alertFired = false // per Period
    private var alertCount = 0 // end-of-half alerts fired, never reset
    private var halftimeStartMs: Long? = null // set while in Halftime
    // Halftime duration frozen at End Match; a Resume continues the halftime timer from it.
    private var halftimeHeldMs = 0L
    // Session elapsed time frozen when Summary is entered. Cleared on Resume and on reset.
    private var elapsedFrozen = false
    private var frozenElapsedMs: Long? = null
    private var locked = false // cleared on Summary and PreMatch
    private var stats = PeriodStatsAccumulator(src)
    private var score: ScoreTracker? = null // null if score off at match start
    // Which fields exist in this Session; non-null from a successful create() until Save/Discard/exit.
    private var fieldSpec: FieldSpec? = null
    // Metrics read on the last tick (snapshot()).
    private var snapshot = MetricsSnapshot()

    // Knockout state.
    private var koFields = false // Knockout At Kickoff: the Session has etLen/pen facts
    private var etPlayed = false // Extra time was chosen
    private var shootout: Shootout? = null // non-null once a Shootout was started
    private var gpsOff = false // GPS turned off in the Match (End half) and not yet back on
    private var decidedCount = 0 // undecided-to-decided Shootout changes, never reset
    private var lostCount = 0 // onRecorderLost() calls that set end reason LOST, never reset

    private var startFailed = false

    private var onUpdate: (() -> Unit)? = null
    private var onStateChange: (() -> Unit)? = null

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
    private var fHome: Int? = null
    private var fAway: Int? = null
    private var fEtLen: Int? = null
    private var fPenHome: Int? = null
    private var fPenAway: Int? = null

    // Match_Record builder inputs.
    private val periodTimes = ArrayList<PeriodTimes>()
    private var summaryEntryNowMs: Long? = null
    private var kickoffSettings: KickoffSettings? = null
    private var kickoffNowMs: Long? = null
    private var kickoffEpochMs: Long? = null
    private var lastMetrics = MetricsSnapshot()

    /** Called after every accepted intent and every tick. */
    fun setOnUpdate(cb: (() -> Unit)?) {
        onUpdate = cb
    }

    /** Called after every state change. */
    fun setOnStateChange(cb: (() -> Unit)?) {
        onStateChange = cb
    }

    // ---- Intents -----------------------------------------------------------

    /** Physical Button: dispatch by state. */
    fun onButton() {
        if (!allowed(MatchState.Intent.BUTTON)) return
        when (state) {
            MatchState.Id.PRE_MATCH -> startMatch() // journals the kickoff entry itself
            MatchState.Id.PLAYING -> { pause(); jot("button") }
            MatchState.Id.PAUSED -> { resume(); jot("button") }
            MatchState.Id.HALFTIME -> { nextPeriod(); jot("button") }
            MatchState.Id.SUMMARY -> { leaveSummary(); jot("button") }
            else -> {}
        }
    }

    /** Paused Screen top half. Ignored while locked. */
    fun onResumeTapped() {
        if (locked || !allowed(MatchState.Intent.RESUME_TAP)) return
        resume()
        jot("resumeTap")
    }

    /** Paused Screen top-right quadrant: Summary(STOPPED); the Period is not ended. */
    fun onStopTapped() {
        if (locked || !allowed(MatchState.Intent.STOP_TAP)) return
        freezeElapsed(read())
        enterSummary(MatchState.EndReason.STOPPED)
        jot("stopTap")
    }

    /** Back on the Summary Screen. */
    fun onSummaryDone() {
        if (!allowed(MatchState.Intent.SUMMARY_DONE)) return
        leaveSummary()
        jot("summaryDone")
    }

    /**
     * End Half confirmed. FullTime: the 2nd ET Half, or the last regulation half with Knockout
     * on now. Last: clock stop, lap fields, stats endPeriod, Summary(FINISHED). Otherwise
     * (Halftime, ET Break): lap fields, clock stop, GPS off, halftime start, stats endPeriod.
     */
    fun onEndHalfConfirmed() {
        if (!allowed(MatchState.Intent.END_HALF)) return
        val halfLen = periodLengthMin()
        val p = period
        val n = settings.numPeriods()
        if (Periods.isLastEt(p, n) || (Periods.isLastRegulation(p, n) && settings.knockout())) {
            endToFullTime()
        } else if (Periods.isLastRegulation(p, n)) {
            clock.stop()
            setLapFields()
            val m = read()
            stats.endPeriod(m, clock.valueMs(), halfLen)
            markPeriodEnd()
            freezeElapsed(m)
            enterSummary(MatchState.EndReason.FINISHED)
        } else {
            setLapFields()
            clock.stop()
            gpsDisable()
            halftimeStartMs = src.nowMs()
            stats.endPeriod(read(), clock.valueMs(), halfLen)
            markPeriodEnd()
            setState(MatchState.Id.HALFTIME)
        }
        // The Period-close entry carries the closed record and its HR/speed accumulators
        // (restored exactly on replay; a later resume continues them as live).
        val closed = stats.records().lastOrNull()?.copy()
        jot("endHalfConfirmed", stats = closed, samples = if (closed != null) stats.samples() else null)
    }

    /** End match in the Full-Time Decision: freeze Elapsed, Summary(FINISHED). */
    fun onFullTimeEndMatch() {
        if (state != MatchState.Id.FULL_TIME || !allowed(MatchState.Intent.END_MATCH)) return
        freezeElapsed(read())
        enterSummary(MatchState.EndReason.FINISHED)
        jot("fullTimeEndMatch")
    }

    /** "Extra time" in the Full-Time Decision; only after the last regulation half. */
    fun onExtraTimeChosen() {
        if (!allowed(MatchState.Intent.EXTRA_TIME) ||
            !Periods.isLastRegulation(period, settings.numPeriods())
        ) return
        etPlayed = true
        halftimeStartMs = src.nowMs()
        halftimeHeldMs = 0L
        pushKnockoutFields()
        setState(MatchState.Id.HALFTIME)
        jot("extraTime")
    }

    /** "Penalties" in the Full-Time Decision: an empty Shootout. No recorder or GPS call. */
    fun onPenaltiesChosen() {
        if (!allowed(MatchState.Intent.PENALTIES)) return
        shootout = Shootout()
        setState(MatchState.Id.SHOOTOUT)
        jot("penalties")
    }

    /** Shootout tap. Ignored while locked and when the team already has 30 Kicks. */
    fun onKick(home: Boolean, scored: Boolean) {
        val sh = shootout
        if (sh == null || locked || !allowed(MatchState.Intent.KICK)) return
        val wasDecided = sh.isDecided()
        if (!sh.add(home, scored)) return
        alr.goalTick()
        afterKickChange(sh, wasDecided)
        jot("kick", args("home" to home, "scored" to scored))
    }

    /** "Undo kick": removes the most recent Kick; false when there is none. Not gated by the lock. */
    fun onUndoKick(): Boolean {
        val sh = shootout
        if (sh == null || !allowed(MatchState.Intent.UNDO_KICK)) return false
        val wasDecided = sh.isDecided()
        if (!sh.undo()) return false
        afterKickChange(sh, wasDecided)
        jot("undoKick")
        return true
    }

    /** "End shootout?" confirmed: freeze Elapsed, final Shootout Score, Summary(ENDED_AT_SHOOTOUT). */
    fun onEndShootoutConfirmed() {
        if (!allowed(MatchState.Intent.END_SHOOTOUT)) return
        freezeElapsed(read())
        pushKnockoutFields()
        enterSummary(MatchState.EndReason.ENDED_AT_SHOOTOUT)
        jot("endShootoutConfirmed")
    }

    /** End Match confirmed in Halftime (Summary(ENDED_AT_HALFTIME)); in FULL_TIME dispatches to [onFullTimeEndMatch]. */
    fun onEndMatchConfirmed() {
        if (!allowed(MatchState.Intent.END_MATCH)) return
        if (state == MatchState.Id.FULL_TIME) {
            onFullTimeEndMatch()
            return
        }
        halftimeHeldMs = halftimeMs()
        halftimeStartMs = null
        freezeElapsed(read())
        enterSummary(MatchState.EndReason.ENDED_AT_HALFTIME)
        jot("endMatchConfirmed")
    }

    /**
     * Resume from the Save menu.
     *   ENDED_AT_HALFTIME: back to Halftime; halftime timer continues; Number of Periods raised
     *     to k + 1 if it was lowered to k (not after Extra time).
     *   ENDED_AT_SHOOTOUT: back to the Shootout with every Kick kept.
     *   FINISHED: clock start without reset, stats reopen, GPS back on if it was off.
     *   STOPPED: the Period never ended; start().
     */
    fun onResumeChosen() {
        if (!allowed(MatchState.Intent.RESUME)) return
        clearFrozenElapsed()
        if (endReason == MatchState.EndReason.ENDED_AT_HALFTIME) {
            halftimeStartMs = src.nowMs() - halftimeHeldMs
            halftimeHeldMs = 0L
            endReason = null
            if (!etPlayed && settings.numPeriods() <= period) {
                settings.setNumPeriods(period + 1, period + 1)
                pushSessionFields()
            }
            rec.start()
            setState(MatchState.Id.HALFTIME)
            jot("resume")
            return
        }
        if (endReason == MatchState.EndReason.ENDED_AT_SHOOTOUT) {
            endReason = null
            rec.start()
            setState(MatchState.Id.SHOOTOUT)
            jot("resume")
            return
        }
        if (endReason == MatchState.EndReason.FINISHED) {
            clock.start()
            stats.reopen()
            reopenPeriodTimes()
            if (gpsOff) gpsEnable()
        }
        rec.start()
        endReason = null
        setState(MatchState.Id.PLAYING)
        jot("resume")
    }

    /** Save: final lap and session fields, save(). On success GPS off and PreMatch; false on failure. */
    fun onSaveChosen(): Boolean {
        if (!allowed(MatchState.Intent.SAVE)) return false
        setLapFields()
        pushSessionFields()
        pushKnockoutFields()
        if (!rec.save()) {
            logError("save failed")
            notifyUpdate()
            return false
        }
        gps.disable()
        jrn.clear() // the Core owns journal clearing
        resetMatch()
        setState(MatchState.Id.PRE_MATCH)
        return true
    }

    /** Discard confirmed: same success/failure pattern as Save. */
    fun onDiscardConfirmed(): Boolean {
        if (!allowed(MatchState.Intent.DISCARD)) return false
        if (!rec.discard()) {
            logError("discard failed")
            notifyUpdate()
            return false
        }
        gps.disable()
        jrn.clear()
        resetMatch()
        setState(MatchState.Id.PRE_MATCH)
        return true
    }

    /**
     * The platform ended the workout (design "Match_Journal and recovery", `onRecorderLost()`;
     * Requirement 4.9). PRE_MATCH: no-op. PLAYING, PAUSED, HALFTIME, FULL_TIME, SHOOTOUT: the
     * Summary entry path with [MatchState.EndReason.LOST], Elapsed frozen from the last metrics
     * read; no recorder stop() (the session is gone) and no GPS call. SUMMARY, SAVE_MENU: end
     * reason becomes LOST, state and frozen Elapsed are kept. Each change to LOST increments
     * [lostCount]; a repeat while the end reason is already LOST is ignored. While LOST, Resume is
     * rejected ([MatchState.allows]); Save and Discard still run.
     */
    fun onRecorderLost() {
        when (state) {
            MatchState.Id.PRE_MATCH -> return
            MatchState.Id.SUMMARY, MatchState.Id.SAVE_MENU -> {
                if (endReason == MatchState.EndReason.LOST) return
                log.w(TAG, "recorder lost in $state")
                endReason = MatchState.EndReason.LOST
                lostCount++
                notifyUpdate()
                jot("recorderLost")
            }
            else -> {
                log.w(TAG, "recorder lost in $state")
                if (state == MatchState.Id.HALFTIME) {
                    halftimeHeldMs = halftimeMs()
                    halftimeStartMs = null
                }
                freezeElapsed(lastMetrics)
                lostCount++
                enterSummary(MatchState.EndReason.LOST, stopRecorder = false)
                // The entry's m is the read taken on the Summary entry path, after the freeze;
                // the frozen Elapsed goes in args so replay freezes the same value.
                jot("recorderLost", args("elapsedMs" to frozenElapsedMs))
            }
        }
    }

    /**
     * 1 Hz tick, every state: read metrics; end-of-half alert once per crossing while the clock
     * runs; live facts in a Session; stats sample only On pitch; update callback.
     */
    fun tick() {
        val m = read()
        snapshot = m
        if (clock.isRunning() && !alertFired && clock.valueMs() >= periodLengthMs()) {
            alertFired = true
            alertCount++
            alr.endOfHalf()
        }
        refreshLive()
        stats.sample(m, state == MatchState.Id.PLAYING)
        notifyUpdate()
    }

    /** Lock: on only in Playing, Paused, Halftime and Shootout; unlocking is always allowed. */
    fun setLocked(on: Boolean) {
        if (on && state != MatchState.Id.PLAYING && state != MatchState.Id.PAUSED &&
            state != MatchState.Id.HALFTIME && state != MatchState.Id.SHOOTOUT
        ) return
        locked = on
        notifyUpdate()
        jot("lock", args("on" to on))
    }

    /** Goal tap: in a Period, with score tracking on at kickoff, unlocked. */
    fun onGoal(home: Boolean) {
        val sc = score
        if (sc == null || locked || !allowed(MatchState.Intent.GOAL)) return
        sc.addGoal(home)
        alr.goalTick()
        pushSessionFields()
        notifyUpdate()
        jot("goal", args("home" to home))
    }

    /** "Undo Goal": false when there is nothing to undo. Not gated by the lock. */
    fun onUndoGoal(): Boolean {
        val sc = score
        if (sc == null || !allowed(MatchState.Intent.UNDO)) return false
        if (!sc.undo()) return false
        pushSessionFields()
        notifyUpdate()
        jot("undoGoal")
        return true
    }

    /** App stopped by the system: if a Session exists, final fields, stop(), save(). Then GPS off. No callbacks. */
    fun onAppExit() {
        if (inSession()) {
            log.w(TAG, "app exit mid-match, saving")
            setLapFields()
            pushSessionFields()
            pushKnockoutFields()
            rec.stop()
            if (rec.save()) jrn.clear() else logError("save on exit failed")
            resetMatch()
            state = MatchState.Id.PRE_MATCH
        }
        gps.disable()
    }

    // ---- Settings during a Match ----------------------------------------------

    /** Half Length; re-arms the alert in a Regulation Period when above the clock; may lower the ET Length. */
    fun applyHalfLength(v: Any?): Boolean {
        val et = settings.etLength()
        if (!settings.setHalfLength(v)) return false
        if (!Periods.isEt(period, settings.numPeriods()) && settings.halfLength() * 60000L > clock.valueMs()) {
            alertFired = false
        }
        if (settings.etLength() != et) {
            if (inEtHalf() && settings.etLength() * 60000L > clock.valueMs()) alertFired = false
            pushKnockoutFields()
        }
        afterSettingChange()
        jotSetting("halfLen", v)
        return true
    }

    /** ET Length; re-arms the alert in an ET Half when above the clock. */
    fun applyEtLength(v: Any?): Boolean {
        if (!settings.setEtLength(v)) return false
        if (inEtHalf() && settings.etLength() * 60000L > clock.valueMs()) alertFired = false
        pushKnockoutFields()
        notifyUpdate()
        jotSetting("etLen", v)
        return true
    }

    /** Knockout toggle; the field set was fixed at kickoff, so nothing is pushed. */
    fun applyKnockout(v: Any?): Boolean {
        val ok = settings.setKnockout(v)
        notifyUpdate()
        if (ok) jotSetting("knockout", v)
        return ok
    }

    /** Number of Periods, never below [minNumPeriods]; frozen after Extra time and in FULL_TIME / SHOOTOUT. */
    fun applyNumPeriods(v: Any?): Boolean {
        if (etPlayed || state == MatchState.Id.FULL_TIME || state == MatchState.Id.SHOOTOUT) return false
        if (!settings.setNumPeriods(v, minNumPeriods())) return false
        afterSettingChange()
        jotSetting("numPeriods", v)
        return true
    }

    /** Position: during a Match only the position fact is rewritten. */
    fun applyPosition(v: Any?): Boolean {
        if (!settings.setPosition(v)) return false
        afterSettingChange()
        jotSetting("position", v)
        return true
    }

    /** Max HR (null = auto); display only for the Core, journaled so recovery keeps it. */
    fun applyMaxHr(v: Any?): Boolean {
        val ok = settings.setMaxHr(v)
        notifyUpdate()
        if (ok) jotSetting("maxHr", v)
        return ok
    }

    /** Score tracking toggle; takes effect at the next Match. */
    fun applyScoreEnabled(v: Any?): Boolean {
        val ok = settings.setScoreEnabled(v)
        notifyUpdate()
        if (ok) jotSetting("scoreOn", v)
        return ok
    }

    /** Count-down Match Clock display; display only. */
    fun applyClockDown(v: Any?): Boolean {
        val ok = settings.setClockDown(v)
        notifyUpdate()
        if (ok) jotSetting("clockDown", v)
        return ok
    }

    // ---- Match_Journal recovery ------------------------------------------------

    /**
     * Rebuilds the Match from the journal [entries] (design "Match_Journal and recovery",
     * "Replay"). Call on a fresh controller in PreMatch, with [now] the live `nowMs`. Every entry
     * is fed through the same intent method on inert recorder, GPS, alert and journal ports, with
     * time and metrics taken from the entry. Then: `_alertFired` is re-derived as
     * `clockMs() >= periodLengthMs()`, closed PeriodStats come from the entries, the last metrics
     * snapshot is the last entry's `m`, and the live adapters are reconciled (no create or start,
     * one updateFacts, GPS on unless it is off for a Break, as the live Match leaves it).
     * Appending resumes on the live journal. Returns false, with nothing changed, when not in
     * PreMatch or when the journal does not start with the kickoff entry.
     */
    fun restore(entries: List<JournalEntry>, now: Long): Boolean {
        if (state != MatchState.Id.PRE_MATCH || entries.isEmpty() ||
            entries[0].op != "button" || entries[0].settings == null
        ) {
            log.w(TAG, "restore: no Match in the journal")
            return false
        }
        val rt = ReplayTime()
        val rm = ReplayMetrics()
        val cbUpdate = onUpdate
        val cbState = onStateChange
        onUpdate = null
        onStateChange = null
        rec = InertRecorder
        gps = InertGps
        alr = InertAlerts
        jrn = InertJournal
        met = rm
        src.delegate = rt
        // Overlay counters: replayed kicks and recorderLost entries must not raise the decided
        // banner or the recorder-lost toast a second time (OverlayEvents polls count changes).
        val keptDecided = decidedCount
        val keptLost = lostCount
        var lost = false
        for (e in entries) {
            rt.now = e.t
            e.epochMs?.let { rt.anchor(e.t, it) }
            val m = e.m ?: MetricsSnapshot()
            rm.m = m
            lastMetrics = m
            if (e.op == "recorderLost") lost = true
            replay(e)
        }
        // Tick-derived values, at the recovery time.
        rt.now = if (now > rt.now) now else rt.now
        alertFired = clock.valueMs() >= periodLengthMs()
        snapshot = lastMetrics
        decidedCount = keptDecided
        lostCount = keptLost
        // Back to the live ports; MatchClock and the accumulator keep [src].
        rec = liveRec
        gps = liveGps
        alr = liveAlr
        jrn = liveJournal
        met = liveMet
        src.delegate = liveTime
        restoredLost = lost
        journalOn = inSession()
        onUpdate = cbUpdate
        onStateChange = cbState
        // Reconcile the live adapters: no create/start, one updateFacts, GPS as the live Match
        // left it. Live, GPS is on from kickoff and goes off only for a Break (gpsOff); Summary
        // and the Save menu keep it on, and Resume from STOPPED or FINISHED-without-a-Break does
        // not turn it on again, so reconciling by "Period open" would resume without GPS.
        if (inSession()) emitLiveFacts()
        if (inSession() && !gpsOff) gps.enable() else gps.disable()
        log.i(TAG, "restored ${entries.size} entries: $state period $period")
        onStateChange?.invoke()
        notifyUpdate()
        return true
    }

    /**
     * Ends a restored Match that has no platform workout (Requirement 4.6): Summary with end
     * reason STOPPED, or LOST if the journal held a `recorderLost` entry; Elapsed is frozen from
     * the last metrics; no recorder stop() and no GPS call. Already in Summary or the Save menu, the state
     * is kept (end reason LOST if the journal held a `recorderLost` entry). The journal is
     * cleared and appending stops. False in PreMatch. With [clearJournal] false the journal is
     * kept (appending still stops) so the caller can persist the record first and clear it after.
     */
    fun endRecovered(clearJournal: Boolean = true): Boolean {
        if (state == MatchState.Id.PRE_MATCH) return false
        val reason = if (restoredLost) MatchState.EndReason.LOST else MatchState.EndReason.STOPPED
        if (state == MatchState.Id.SUMMARY || state == MatchState.Id.SAVE_MENU) {
            if (restoredLost) endReason = MatchState.EndReason.LOST
            notifyUpdate()
        } else {
            if (state == MatchState.Id.HALFTIME) {
                halftimeHeldMs = halftimeMs()
                halftimeStartMs = null
            }
            freezeElapsed(lastMetrics)
            enterSummary(reason, stopRecorder = false)
        }
        if (clearJournal) jrn.clear()
        journalOn = false
        return true
    }

    /** True once restore() replayed a journal holding a `recorderLost` entry. */
    fun restoredLost(): Boolean = restoredLost

    /** One journal entry through its intent method (replay). */
    private fun replay(e: JournalEntry) {
        when (e.op) {
            "button" -> {
                if (state == MatchState.Id.PRE_MATCH) e.settings?.let { applyKickoffSettings(it) }
                onButton()
            }
            "resumeTap" -> onResumeTapped()
            "stopTap" -> onStopTapped()
            "endHalfConfirmed" -> {
                onEndHalfConfirmed()
                e.stats?.let { stats.restoreLastRecord(it, e.samples) }
            }
            "endMatchConfirmed" -> onEndMatchConfirmed()
            "fullTimeEndMatch" -> onFullTimeEndMatch()
            "extraTime" -> onExtraTimeChosen()
            "penalties" -> onPenaltiesChosen()
            "kick" -> onKick(e.argBool("home"), e.argBool("scored"))
            "undoKick" -> onUndoKick()
            "endShootoutConfirmed" -> onEndShootoutConfirmed()
            "summaryDone" -> onSummaryDone()
            "resume" -> onResumeChosen()
            "goal" -> onGoal(e.argBool("home"))
            "undoGoal" -> onUndoGoal()
            "lock" -> setLocked(e.argBool("on"))
            "setting" -> applySetting(e.argString("key"), JournalEntry.valueFromJson(e.args["value"]))
            "recorderLost" -> {
                // Live froze Elapsed from the read before the intent, not from the entry's m.
                if (e.args.containsKey("elapsedMs")) {
                    val v = JournalEntry.valueFromJson(e.args["elapsedMs"]) as? Number
                    lastMetrics = lastMetrics.copy(elapsedTimeMs = v?.toLong())
                }
                onRecorderLost()
            }
            else -> log.e(TAG, "restore: unknown journal entry ${e.op}")
        }
    }

    /** Settings at kickoff, in an order where each value is valid (Half Length before ET Length). */
    private fun applyKickoffSettings(o: JsonObject) {
        for (k in KICKOFF_KEYS) {
            if (o.containsKey(k)) applySetting(k, JournalEntry.valueFromJson(o[k]))
        }
    }

    private fun applySetting(key: String?, v: Any?): Boolean = when (key) {
        "halfLen" -> applyHalfLength(v)
        "numPeriods" -> applyNumPeriods(v)
        "etLen" -> applyEtLength(v)
        "knockout" -> applyKnockout(v)
        "scoreOn" -> applyScoreEnabled(v)
        "position" -> applyPosition(v)
        "clockDown" -> applyClockDown(v)
        "maxHr" -> applyMaxHr(v)
        else -> {
            log.e(TAG, "restore: unknown setting $key")
            false
        }
    }

    private fun kickoffSettingsJson(): JsonObject = JsonObject(
        linkedMapOf(
            "halfLen" to JournalEntry.valueToJson(settings.halfLength()),
            "numPeriods" to JournalEntry.valueToJson(settings.numPeriods()),
            "etLen" to JournalEntry.valueToJson(settings.etLength()),
            "knockout" to JournalEntry.valueToJson(settings.knockout()),
            "scoreOn" to JournalEntry.valueToJson(settings.scoreEnabled()),
            "position" to JournalEntry.valueToJson(settings.position()),
            "clockDown" to JournalEntry.valueToJson(settings.clockDown()),
            "maxHr" to JournalEntry.valueToJson(settings.maxHr()),
        ),
    )

    private fun args(vararg kv: Pair<String, Any?>): JsonObject {
        val m = LinkedHashMap<String, JsonElement>()
        for ((k, v) in kv) m[k] = JournalEntry.valueToJson(v)
        return JsonObject(m)
    }

    private fun jotSetting(key: String, v: Any?) {
        jot("setting", args("key" to key, "value" to v))
    }

    /**
     * Appends one entry while the journal is on (from kickoff to Save/Discard). The first failed
     * append logs E once, clears the journal and stops appending until the next kickoff (a
     * journal with a gap would replay to a wrong state); the Match goes on.
     */
    private fun jot(
        op: String,
        args: JsonObject = JournalEntry.EMPTY_ARGS,
        stats: PeriodStats? = null,
        settings: JsonObject? = null,
        epochMs: Long? = null,
        samples: PeriodStatsAccumulator.Samples? = null,
    ) {
        if (!journalOn) return
        val e = JournalEntry(src.nowMs(), op, args, lastMetrics, stats, settings, epochMs, samples)
        if (!jrn.append(e)) {
            logError("journal append failed; recovery is off for this Match")
            jrn.clear()
            journalOn = false
        }
    }

    // ---- Read model ----------------------------------------------------------

    fun getState(): MatchState.Id = state

    fun numPeriods(): Int = settings.numPeriods()

    fun getPeriod(): Int = period

    fun isLastPeriod(): Boolean = MatchState.isLastPeriod(period, settings.numPeriods())

    fun endReason(): MatchState.EndReason? = endReason

    /** End-of-half alerts fired since construction; never reset. */
    fun alertCount(): Int = alertCount

    fun clockMs(): Long = clock.valueMs()
    /** True while the Match Clock runs (Playing and Sideline, until end of half); Live_Status `clockRunning`. */
    fun clockRunning(): Boolean = clock.isRunning()

    /** ET Length in an ET Half, Half Length otherwise. */
    fun periodLengthMin(): Int =
        Periods.lengthMin(period, settings.numPeriods(), settings.halfLength(), settings.etLength())

    fun periodLengthMs(): Long = periodLengthMin() * 60000L

    /** True in Playing once the Match Clock has reached the Period Length. */
    fun endHalfDue(): Boolean = state == MatchState.Id.PLAYING && clock.valueMs() >= periodLengthMs()

    fun stoppageMs(): Long = clock.stoppageMs(periodLengthMin())

    fun periodPlayingMs(): Long = stats.current(read(), clock.valueMs()).playingMs

    /** Sum of the per-Period playingMs; null in PreMatch. */
    fun totalPlayingMs(): Long? {
        if (!inSession()) return null
        return periodStats().sumOf { it.playingMs }
    }

    fun periodSidelineMs(): Long = stats.current(read(), clock.valueMs()).sidelineMs

    /** Sum of the per-Period sidelineMs; null in PreMatch. */
    fun totalSidelineMs(): Long? {
        if (!inSession()) return null
        return periodStats().sumOf { it.sidelineMs }
    }

    /** Halftime duration; 0 outside Halftime. */
    fun halftimeMs(): Long {
        val t = halftimeStartMs
        return if (state == MatchState.Id.HALFTIME && t != null) src.nowMs() - t else 0L
    }

    /** Frozen elapsed in Summary / SaveMenu after an end path, else the last tick's elapsedTimeMs. */
    fun summaryElapsedMs(): Long? {
        if (elapsedFrozen && (state == MatchState.Id.SUMMARY || state == MatchState.Id.SAVE_MENU)) {
            return frozenElapsedMs
        }
        return snapshot.elapsedTimeMs
    }

    /** Metrics read on the last tick (all null before the first tick). */
    fun snapshot(): MetricsSnapshot = snapshot

    /** Every Period played, oldest first, with the open Period's live stats. */
    fun periodStats(): List<PeriodStats> = allStats(if (stats.isOpen()) read() else snapshot)

    fun isLocked(): Boolean = locked

    fun score(): ScoreTracker? = score

    fun scoreEnabled(): Boolean = score != null

    fun homeScore(): Int? = score?.home()

    fun awayScore(): Int? = score?.away()

    fun startFailed(): Boolean = startFailed

    fun etPlayed(): Boolean = etPlayed

    fun shootout(): Shootout? = shootout

    /** Undecided-to-decided Shootout changes since construction; never reset. */
    fun decidedCount(): Int = decidedCount

    /** Recorder-lost events (end reason changed to LOST) since construction; never reset. */
    fun lostCount(): Int = lostCount

    /** True in FULL_TIME after the last regulation half. */
    fun offersExtraTime(): Boolean =
        state == MatchState.Id.FULL_TIME && Periods.isLastRegulation(period, settings.numPeriods())

    fun breakKind(): Periods.BreakKind {
        if (state == MatchState.Id.FULL_TIME) return Periods.BreakKind.BREAK_FULL_TIME
        return Periods.breakKind(period, settings.numPeriods())
    }

    /** Lowest Number of Periods the Settings menu may offer. */
    fun minNumPeriods(): Int = when (state) {
        MatchState.Id.PLAYING, MatchState.Id.PAUSED, MatchState.Id.FULL_TIME, MatchState.Id.SHOOTOUT,
        MatchState.Id.SUMMARY, MatchState.Id.SAVE_MENU -> period
        MatchState.Id.HALFTIME -> period + 1
        else -> 1
    }

    // ---- Match_Record builder inputs -------------------------------------------

    /** Kickoff and end nowMs per Period, oldest first (at most [PeriodStatsAccumulator.MAX_RECORDS]). */
    fun periodTimes(): List<PeriodTimes> = periodTimes.toList()

    /** nowMs of the last entry into Summary; null before any, cleared on reset. */
    fun summaryEntryNowMs(): Long? = summaryEntryNowMs

    /** Settings at the first kickoff of this Match; null in PreMatch. */
    fun kickoffSettings(): KickoffSettings? = kickoffSettings

    fun kickoffNowMs(): Long? = kickoffNowMs

    fun kickoffEpochMs(): Long? = kickoffEpochMs

    /** Wall clock for monotonic [nowMs]: kickoffEpochMs + (nowMs - kickoffNowMs); null without a Match. */
    fun epochAt(nowMs: Long): Long? {
        val e = kickoffEpochMs ?: return null
        val k = kickoffNowMs ?: return null
        return e + (nowMs - k)
    }

    /** Shootout Kicks in the order taken; empty without a Shootout. */
    fun shootoutKicks(): List<Shootout.Kick> = shootout?.kicksInOrder() ?: emptyList()

    /** The most recent metrics read by the controller (totals elapsedMs and calories). */
    fun lastMetrics(): MetricsSnapshot = lastMetrics

    // ---- Transitions ---------------------------------------------------------

    /**
     * PreMatch -> Playing: create, session facts, knockout facts, start, Period 1, clock
     * reset+start, GPS on, stats beginPeriod. If create() fails nothing else runs.
     */
    private fun startMatch() {
        val scoreOn = settings.scoreEnabled()
        val koOn = settings.knockout()
        val spec = FieldSpec(scoreOn, koOn)
        if (!rec.create(spec)) {
            startFailed = true
            logError("create failed")
            notifyUpdate()
            return
        }
        startFailed = false
        // A new Match starts a new journal; a failed append last Match is forgotten.
        jrn.clear()
        journalOn = true
        restoredLost = false
        fieldSpec = spec
        resetFactsBuffer(spec)
        score = if (scoreOn) ScoreTracker() else null
        endReason = null
        locked = false
        halftimeStartMs = null
        halftimeHeldMs = 0L
        koFields = koOn
        etPlayed = false
        shootout = null
        kickoffNowMs = src.nowMs()
        kickoffEpochMs = src.epochMs()
        kickoffSettings = KickoffSettings(
            halfLen = settings.halfLength(),
            numPeriods = settings.numPeriods(),
            etLen = settings.etLength(),
            knockoutAtKickoff = koOn,
            scoreOn = scoreOn,
            position = settings.position(),
        )
        periodTimes.clear()
        summaryEntryNowMs = null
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
        setState(MatchState.Id.PLAYING)
        jot("button", settings = kickoffSettingsJson(), epochMs = kickoffEpochMs)
    }

    /** Playing -> Paused (Sideline switch): Sideline cue; clock and Session timer keep running. */
    private fun pause() {
        alr.sideline(true)
        setState(MatchState.Id.PAUSED)
    }

    /** Paused -> Playing: Sideline-off cue. */
    private fun resume() {
        alr.sideline(false)
        setState(MatchState.Id.PLAYING)
    }

    /** Halftime -> Playing: close Period k's lap first (facts, addLap), then Period + 1. */
    private fun nextPeriod() {
        setLapFields() // reads period and stoppageMs() before the increment/reset
        rec.addLap()
        period += 1
        clock.reset()
        clock.start()
        alertFired = false
        halftimeStartMs = null
        gpsEnable()
        stats.beginPeriod(period, read())
        markPeriodKickoff()
        setState(MatchState.Id.PLAYING)
    }

    /** Every Summary entry: stop both stopwatches, final live facts, stop the Session timer. */
    private fun enterSummary(reason: MatchState.EndReason, stopRecorder: Boolean = true) {
        endReason = reason
        locked = false
        summaryEntryNowMs = src.nowMs()
        track(MatchState.Id.SUMMARY)
        refreshLive()
        if (stopRecorder) rec.stop()
        setState(MatchState.Id.SUMMARY)
    }

    /** Live lap and session values (Garmin `refreshLive`) while a Session exists. */
    private fun refreshLive() {
        if (!inSession()) return
        val all = allStats(snapshot)
        val n = all.size
        var totPlay = 0L
        var totSide = 0L
        for (s in all) {
            totPlay += s.playingMs
            totSide += s.sidelineMs
        }
        val lapPlay = if (n > 0) all[n - 1].playingMs else 0L
        val lapSide = if (n > 0) all[n - 1].sidelineMs else 0L
        fPeriod = period
        fStoppageSec = MatchFacts.secU16(stoppageMs())
        fLapPlaySec = MatchFacts.secU16(lapPlay)
        fLapSideSec = MatchFacts.secU16(lapSide)
        fTotPlaySec = MatchFacts.secU16(totPlay)
        fTotSideSec = MatchFacts.secU16(totSide)
        emitFacts()
    }

    private fun emitLiveFacts() = refreshLive()

    /** Summary -> SaveMenu. No port calls. */
    private fun leaveSummary() {
        setState(MatchState.Id.SAVE_MENU)
    }

    // ---- Helpers -------------------------------------------------------------

    private fun inSession(): Boolean = fieldSpec != null

    private fun inEtHalf(): Boolean =
        (state == MatchState.Id.PLAYING || state == MatchState.Id.PAUSED) && Periods.isEt(period, settings.numPeriods())

    /** Lap facts (Garmin `setLapFields`: period and stoppage), then the live values. */
    private fun setLapFields() {
        fPeriod = period
        fStoppageSec = MatchFacts.secU16(stoppageMs())
        if (inSession()) refreshLive() else emitFacts()
    }

    /** Back to the PreMatch values (state is set by the caller). */
    private fun resetMatch() {
        journalOn = false
        restoredLost = false
        fieldSpec = null
        score = null
        period = 0
        endReason = null
        locked = false
        halftimeStartMs = null
        halftimeHeldMs = 0L
        clearFrozenElapsed()
        alertFired = false
        clock.reset()
        stats = PeriodStatsAccumulator(src)
        koFields = false
        etPlayed = false
        shootout = null
        gpsOff = false
        periodTimes.clear()
        summaryEntryNowMs = null
        kickoffSettings = null
        kickoffNowMs = null
        kickoffEpochMs = null
    }

    /** Last regulation half with Knockout on, or the 2nd ET Half: clock stop, lap facts, stats, GPS off -> FULL_TIME. */
    private fun endToFullTime() {
        clock.stop()
        setLapFields()
        stats.endPeriod(read(), clock.valueMs(), periodLengthMin())
        markPeriodEnd()
        gpsDisable()
        setState(MatchState.Id.FULL_TIME)
    }

    private fun gpsEnable() {
        gps.enable()
        gpsOff = false
    }

    private fun gpsDisable() {
        gps.disable()
        gpsOff = true
    }

    /** Knockout facts (etLen, penHome, penAway), only when this Session has them. */
    private fun pushKnockoutFields() {
        if (!koFields) return
        val sh = shootout
        fEtLen = if (etPlayed) settings.etLength() else MatchFacts.ET_NOT_PLAYED
        fPenHome = sh?.score(true) ?: MatchFacts.PEN_NOT_PLAYED
        fPenAway = sh?.score(false) ?: MatchFacts.PEN_NOT_PLAYED
        emitFacts()
    }

    private fun afterKickChange(sh: Shootout, wasDecided: Boolean) {
        if (!wasDecided && sh.isDecided()) {
            decidedCount++
            alr.shootoutDecided()
        }
        pushKnockoutFields()
        notifyUpdate()
    }

    private fun freezeElapsed(m: MetricsSnapshot) {
        elapsedFrozen = true
        frozenElapsedMs = m.elapsedTimeMs
    }

    private fun clearFrozenElapsed() {
        elapsedFrozen = false
        frozenElapsedMs = null
    }

    private fun afterSettingChange() {
        if (inSession()) pushSessionFields()
        notifyUpdate()
    }

    /** Session facts: half length, number of periods, position, and the score when score facts exist. */
    private fun pushSessionFields() {
        val sc = score
        fHalfLen = settings.halfLength()
        fNumPeriods = settings.numPeriods()
        fPosition = settings.position()
        fHome = sc?.home()
        fAway = sc?.away()
        emitFacts()
    }

    private fun resetFactsBuffer(spec: FieldSpec) {
        fPeriod = 0
        fStoppageSec = 0
        fLapPlaySec = 0
        fLapSideSec = 0
        fTotPlaySec = 0
        fTotSideSec = 0
        fHalfLen = 0
        fNumPeriods = 0
        fPosition = 0
        fHome = if (spec.scoreFields) 0 else null
        fAway = if (spec.scoreFields) 0 else null
        fEtLen = if (spec.knockoutFields) MatchFacts.ET_NOT_PLAYED else null
        fPenHome = if (spec.knockoutFields) MatchFacts.PEN_NOT_PLAYED else null
        fPenAway = if (spec.knockoutFields) MatchFacts.PEN_NOT_PLAYED else null
    }

    private fun emitFacts() {
        rec.updateFacts(
            MatchFacts(
                period = fPeriod,
                stoppageSec = fStoppageSec,
                lapPlayingSec = fLapPlaySec,
                lapSidelineSec = fLapSideSec,
                totalPlayingSec = fTotPlaySec,
                totalSidelineSec = fTotSideSec,
                halfLen = fHalfLen,
                numPeriods = fNumPeriods,
                position = fPosition,
                home = fHome,
                away = fAway,
                etLen = fEtLen,
                penHome = fPenHome,
                penAway = fPenAway,
            ),
        )
    }

    /** periodStats() with snapshot [m] for the open Period's live record. */
    private fun allStats(m: MetricsSnapshot): List<PeriodStats> {
        val recs = stats.records()
        var n = recs.size
        var live: PeriodStats? = null
        if (stats.isOpen()) {
            val cur = stats.current(m, clock.valueMs())
            cur.stoppageMs = stoppageMs()
            if (n > 0 && recs[n - 1].period == cur.period) n -= 1 // reopened record
            live = cur
        }
        val out = ArrayList<PeriodStats>(n + 1)
        for (i in 0 until n) out.add(recs[i])
        if (live != null) out.add(live)
        return out
    }

    private fun markPeriodKickoff() {
        if (stats.isOpen()) periodTimes.add(PeriodTimes(period, src.nowMs(), null))
    }

    private fun markPeriodEnd() {
        val i = periodTimes.size - 1
        if (i >= 0 && periodTimes[i].period == period && periodTimes[i].endNowMs == null) {
            periodTimes[i] = periodTimes[i].copy(endNowMs = src.nowMs())
        }
    }

    private fun reopenPeriodTimes() {
        val i = periodTimes.size - 1
        if (stats.isOpen() && i >= 0 && periodTimes[i].period == period) {
            periodTimes[i] = periodTimes[i].copy(endNowMs = null)
        }
    }

    private fun read(): MetricsSnapshot {
        val m = met.read()
        lastMetrics = m
        return m
    }

    private fun allowed(i: MatchState.Intent): Boolean {
        if (MatchState.allows(state, i, endReason)) return true
        log.d(TAG, "intent $i ignored in state $state")
        return false
    }

    /** State changes last; then the router and update callbacks; in a Session the live facts follow. */
    private fun setState(s: MatchState.Id) {
        track(s)
        val changed = s != state
        state = s
        if (changed) onStateChange?.invoke()
        notifyUpdate()
        refreshLive()
    }

    /** Pitch and sideline stopwatches follow the state; metrics are read only on an On pitch edge. */
    private fun track(s: MatchState.Id) {
        val onPitch = s == MatchState.Id.PLAYING
        val m = if (onPitch != stats.onPitch()) read() else snapshot
        stats.setPhase(onPitch, s == MatchState.Id.PAUSED, m)
    }

    private fun notifyUpdate() {
        onUpdate?.invoke()
    }

    private fun logError(msg: String) {
        log.e(TAG, msg)
    }
}
