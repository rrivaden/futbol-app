import Foundation
@testable import FutbolCore

/// The fakes and controller of one `match` run. `restart()` models a process restart for
/// `do: restore`: the time, the store and the FakeJournal (on disk) survive; recorder, metrics
/// (with the live metric values copied), GPS, alerts, logger, settings and controller are new.
final class VectorRig {
    let time = FakeTime(0)
    let store = MemoryStore()
    let journal = FakeJournal()
    var rec: FakeRecorder
    var met: FakeMetrics
    var gps = FakeGps()
    var alr = FakeAlerts()
    var settings: SettingsModel
    var logger = FakeLogger()
    var ctl: MatchController

    init(_ seed: [(String, Stored)]) {
        for (k, v) in seed { store.data[k] = v }
        rec = FakeRecorder(time)
        met = FakeMetrics(rec)
        settings = SettingsModel(store)
        settings.load()
        ctl = MatchController(
            recorder: rec, metrics: met, gps: gps, alerts: alr, time: time, settings: settings,
            journal: journal, logger: logger
        )
    }

    /// New process, then `restore(journal entries, now)`; returns its result.
    func restart() -> Bool {
        let old = met
        rec = FakeRecorder(time)
        met = FakeMetrics(rec)
        met.copyValues(from: old)
        gps = FakeGps()
        alr = FakeAlerts()
        settings = SettingsModel(store)
        settings.load()
        logger = FakeLogger()
        ctl = MatchController(
            recorder: rec, metrics: met, gps: gps, alerts: alr, time: time, settings: settings,
            journal: journal, logger: logger
        )
        let entries = journal.readAll() ?? []
        // The recorder adapter restores startedAtMs from the kickoff entry (design Ports).
        rec.createdAtMs = entries.first?.t
        return ctl.restore(entries, now: time.nowMs())
    }
}

/// Executor for `match` vectors. Mirrors `tools/vectorgen/gen.mjs` `emitMatch` / `emitStep` /
/// `emitExpect`: FakeTime(0), fakes, `store` seeded (null = absent), settings loaded, then per
/// step: set t, apply metrics, run `do`, check `expect`; then `final`. The run stops at the
/// first step whose checks fail and reports every mismatch of that step.
///
/// Swift mapping of Garmin reads: `rec.<fact>` → `rec.facts?.<fact>`, `life(rec)` →
/// `rec.calls` (lifecycle calls only), `gpsQuality` (Position.QUALITY_*) → `GpsQuality` by the
/// `PreMatchView.gpsStatus` rule (nil or < 2 none, 2 weak, else ok).
enum MatchExecutor {
    typealias Action = (VectorRig) -> Bool?
    typealias CheckFn = (VectorRig, Bool?, Check) -> Void

    static let top: Set<String> = ["id", "kind", "title", "targets", "store", "journal", "steps", "final"]
    static let stepKeys: Set<String> = ["t", "note", "metrics", "do", "home", "scored", "on", "key", "value", "expect"]
    static let metricKeys: Set<String> = ["nullInfo", "distanceM", "hr", "avgHr", "maxHr", "speedMps", "maxSpeedMps", "calories", "gpsQuality", "hrSensorOk"]
    static let expectKeys: Set<String> = [
        "state", "period", "endReason", "clockMs", "stoppageMs", "periodPlayingMs", "totalPlayingMs",
        "periodSidelineMs", "totalSidelineMs", "halftimeMs", "summaryElapsedMs", "alertCount", "decidedCount",
        "home", "away", "pens", "locked", "endHalfDue", "isLastPeriod", "offersExtraTime", "breakKind",
        "returns", "gps", "alerts", "recorder", "facts", "periodStats", "journal",
    ]
    static let alertKeys: Set<String> = ["endOfHalf", "goalTick", "shootoutDecided", "sidelineOn", "sidelineOff"]
    static let factKeys: Set<String> = ["halfLen", "numPeriods", "position", "home", "away", "etLen", "penHome", "penAway"]
    static let psInt: Set<String> = ["period", "durationMs", "stoppageMs", "playingMs", "sidelineMs", "avgHr", "maxHr"]
    static let psFloat: Set<String> = ["distanceM", "maxSpeedMps"]
    static let recorderCalls: Set<String> = ["create", "start", "stop", "addLap", "save", "discard"]
    static let settingKeys: Set<String> = ["halfLen", "etLen", "knockout", "numPeriods", "position", "scoreOn", "clockDown"]
    static let boolSettings: Set<String> = ["knockout", "scoreOn", "clockDown"]
    /// do names; true marks the calls that return a Boolean (gen.mjs DO_CALLS plus the new Cores).
    static let doNames: [String: Bool] = [
        "button": false, "resumeTap": false, "stopTap": false, "endHalfConfirmed": false,
        "endMatchConfirmed": false, "fullTimeEndMatch": false, "extraTime": false, "penalties": false,
        "kick": false, "undoKick": true, "endShootoutConfirmed": false, "summaryDone": false,
        "save": true, "discardConfirmed": true, "resume": false, "goal": false, "undoGoal": true,
        "lock": false, "setting": true, "tick": false, "appExit": false,
        "recorderLost": false, "recorderFails": false, "restore": true, "endRecovered": true, "journalFails": false,
    ]

    struct Step {
        var index: Int
        var t: Int64
        var metrics: [(FakeMetrics) -> Void]
        var action: Action?
        var checks: [CheckFn]?
    }

    /// `gpsQuality` number (Position.QUALITY_*) to the Core value, as `PreMatchView.gpsStatus`.
    static func gpsQuality(_ q: Int?) -> GpsQuality {
        guard let q, q >= 2 else { return .none }
        return q == 2 ? .weak : .ok
    }

    static func seed(_ store: VectorNode?) throws -> [(String, Stored)] {
        var out: [(String, Stored)] = []
        if let s = store {
            for (k, n) in try s.anyObj().entries() {
                if let v = try n.stored() { out.append((k, v)) }
            }
        }
        return out
    }

    /// `extraKeys` are step keys of another kind (the `liveStatus` lease keys), allowed and read
    /// by that kind's executor; a step with only extra keys is valid.
    static func steps(_ node: VectorNode?, extraKeys: Set<String> = []) throws -> [Step] {
        guard let node else { return [] }
        var lastT: Int64 = -1
        return try node.arr(nonEmpty: true).enumerated().map { i, n in
            let st = try parseStep(i, n, extraKeys)
            if st.t < lastT { throw try n.obj(stepKeys.union(extraKeys))["t"].fail("t goes backwards (\(st.t) after \(lastT))") }
            lastT = max(lastT, st.t)
            return st
        }
    }

    /// Runs the steps on a new rig. Returns false after the first step with a mismatch (added to
    /// `out`). `after` runs after each step's checks with the step index, the rig and the step's
    /// Check (the `liveStatus` executor's lease and scheduler checks).
    static func runSteps(
        _ rig: VectorRig, _ steps: [Step], _ place: String, _ out: inout [String],
        after: ((Int, VectorRig, Check) -> Void)? = nil
    ) -> Bool {
        for s in steps {
            let chk = Check("\(place) step \(s.index)")
            rig.time.now = s.t
            s.metrics.forEach { $0(rig.met) }
            let r = s.action?(rig)
            s.checks?.forEach { $0(rig, r, chk) }
            after?(s.index, rig, chk)
            out += chk.out
            if !chk.out.isEmpty { return false }
        }
        return true
    }

    static func prepare(_ v: VectorLoader.Loaded) throws -> () -> [String] {
        _ = try v.top.node.obj(top, ["id", "kind", "steps"])
        let journalSeed = try v.top.opt("journal").map(parseJournal) ?? []
        let storeSeed = try seed(v.top.opt("store"))
        let st = try steps(v.top["steps"])
        let final = try v.top.opt("final").map { try parseExpect($0, nil) }
        return {
            var out: [String] = []
            let rig = VectorRig(storeSeed)
            rig.journal.entries = journalSeed
            if runSteps(rig, st, v.id, &out), let final {
                let chk = Check("\(v.id) final")
                final.forEach { $0(rig, nil, chk) }
                out += chk.out
            }
            return out
        }
    }

    /// The vector-level `journal`: each item is written with JSONValue's writer (number literals
    /// kept) and read with `JournalCodec.decode`, so the vector form and the line form are read
    /// by the same code. `t` must not decrease.
    static func parseJournal(_ n: VectorNode) throws -> [JournalEntry] {
        var out: [JournalEntry] = []
        for item in try n.arr(nonEmpty: true) {
            let e: JournalEntry
            do {
                e = try JournalCodec.decode(item.value.serialized())
            } catch let err as JournalCodecError {
                throw VectorFormatError(file: item.file, pointer: item.pointer + err.pointer, msg: err.msg)
            }
            if let prev = out.last, e.t < prev.t {
                throw item.fail("journal entry: t goes backwards (\(e.t) after \(prev.t))")
            }
            out.append(e)
        }
        return out
    }

    private static func parseStep(_ i: Int, _ n: VectorNode, _ extraKeys: Set<String> = []) throws -> Step {
        let o = try n.obj(stepKeys.union(extraKeys), ["t"])
        let t = try o["t"].long()
        if t < 0 { throw try o["t"].fail("t must be >= 0") }
        let metrics = try o.opt("metrics").map(parseMetrics) ?? []
        var doName: String?
        if let d = o.opt("do") {
            let name = try d.str()
            if doNames[name] == nil { throw d.fail("unknown do \"\(name)\"") }
            doName = name
        }
        // Arguments are required by, and only allowed with, their do.
        func arg(_ key: String, _ needed: Bool) throws {
            if needed && !o.has(key) { throw n.fail("do \"\(doName ?? "")\" needs \"\(key)\"") }
            if !needed && o.has(key) {
                throw try o[key].fail("\"\(key)\" is not allowed with do \(doName.map { "\"\($0)\"" } ?? "(none)")")
            }
        }
        try arg("home", doName == "goal" || doName == "kick")
        try arg("scored", doName == "kick")
        try arg("on", doName == "lock")
        try arg("key", doName == "setting")
        try arg("value", doName == "setting")
        var action: Action?
        switch doName {
        case nil: action = nil
        case "button": action = { $0.ctl.onButton(); return nil }
        case "resumeTap": action = { $0.ctl.onResumeTapped(); return nil }
        case "stopTap": action = { $0.ctl.onStopTapped(); return nil }
        case "endHalfConfirmed": action = { $0.ctl.onEndHalfConfirmed(); return nil }
        case "endMatchConfirmed": action = { $0.ctl.onEndMatchConfirmed(); return nil }
        case "fullTimeEndMatch": action = { $0.ctl.onFullTimeEndMatch(); return nil }
        case "extraTime": action = { $0.ctl.onExtraTimeChosen(); return nil }
        case "penalties": action = { $0.ctl.onPenaltiesChosen(); return nil }
        case "kick":
            let h = try o["home"].bool(), s = try o["scored"].bool()
            action = { $0.ctl.onKick(h, s); return nil }
        case "undoKick": action = { $0.ctl.onUndoKick() }
        case "endShootoutConfirmed": action = { $0.ctl.onEndShootoutConfirmed(); return nil }
        case "summaryDone": action = { $0.ctl.onSummaryDone(); return nil }
        case "save": action = { $0.ctl.onSaveChosen() }
        case "discardConfirmed": action = { $0.ctl.onDiscardConfirmed() }
        case "resume": action = { $0.ctl.onResumeChosen(); return nil }
        case "goal":
            let h = try o["home"].bool()
            action = { $0.ctl.onGoal(h); return nil }
        case "undoGoal": action = { $0.ctl.onUndoGoal() }
        case "lock":
            let on = try o["on"].bool()
            action = { $0.ctl.setLocked(on); return nil }
        case "tick": action = { $0.ctl.tick(); return nil }
        case "appExit": action = { $0.ctl.onAppExit(); return nil }
        case "recorderLost": action = { $0.ctl.onRecorderLost(); return nil }
        case "recorderFails": action = { $0.rec.failNext = true; return nil }
        case "restore": action = { $0.restart() }
        case "endRecovered": action = { $0.ctl.endRecovered() }
        case "journalFails": action = { $0.journal.failNext = true; return nil }
        case "setting": action = try settingAction(try o["key"].enumName(settingKeys), try o["value"])
        default: throw n.fail("unknown do \"\(doName ?? "")\"")
        }
        let checks = try o.opt("expect").map { try parseExpect($0, doName) }
        if !o.keys.contains(where: { $0 == "metrics" || $0 == "do" || $0 == "expect" || extraKeys.contains($0) }) {
            throw n.fail(extraKeys.isEmpty ? "a step needs metrics, do or expect"
                : "a step needs one of metrics, do, expect, \(extraKeys.sorted().joined(separator: ", "))")
        }
        return Step(index: i, t: t, metrics: metrics, action: action, checks: checks)
    }

    private static func settingAction(_ key: String, _ value: VectorNode) throws -> Action {
        if boolSettings.contains(key) && !value.isBool {
            throw value.fail("the \(key) setting takes a Boolean on Garmin, got \(value.describe())")
        }
        let a = try value.stored()
        switch key {
        case "halfLen": return { $0.ctl.applyHalfLength(a) }
        case "etLen": return { $0.ctl.applyEtLength(a) }
        case "numPeriods": return { $0.ctl.applyNumPeriods(a) }
        case "position": return { $0.ctl.applyPosition(a) }
        case "knockout": return { $0.ctl.applyKnockout(a) }
        case "scoreOn": return { $0.ctl.applyScoreEnabled(a) }
        default: return { $0.ctl.applyClockDown(a) }
        }
    }

    private static func parseMetrics(_ n: VectorNode) throws -> [(FakeMetrics) -> Void] {
        let o = try n.obj(metricKeys)
        if o.keys.isEmpty { throw n.fail("metrics has no keys") }
        return try o.entries().map { k, v -> (FakeMetrics) -> Void in
            switch k {
            case "nullInfo": let b = try v.bool(); return { $0.nullInfo = b }
            case "distanceM": let d = try v.doubleOrNull(); return { $0.distanceM = d }
            case "speedMps": let d = try v.doubleOrNull(); return { $0.speedMps = d }
            case "maxSpeedMps": let d = try v.doubleOrNull(); return { $0.maxSpeedMps = d }
            case "hr": let x = try v.intOrNull(); return { $0.hr = x }
            case "avgHr": let x = try v.intOrNull(); return { $0.avgHr = x }
            case "maxHr": let x = try v.intOrNull(); return { $0.maxHr = x }
            case "calories": let x = try v.intOrNull(); return { $0.calories = x }
            case "gpsQuality":
                let q = try v.intOrNull()
                if let q, q < 0 || q > 4 { throw v.fail("gpsQuality is 0..4 (Position.QUALITY_*), got \(q)") }
                let g = gpsQuality(q)
                return { $0.gps = g }
            default:
                let b: Bool? = v.isNull ? nil : try v.bool()
                return { $0.hrSensorOk = b }
            }
        }
    }

    private static func eqN(_ what: String, _ want: Int64?, _ get: @escaping (VectorRig) -> Int64?) -> CheckFn {
        { r, _, c in c.eq(what, want, get(r)) }
    }

    static func parseExpect(_ n: VectorNode, _ doName: String?) throws -> [CheckFn] {
        let o = try n.obj(expectKeys)
        if o.keys.isEmpty { throw n.fail("expect has no keys") }
        var out: [CheckFn] = []
        for (k, v) in o.entries() {
            switch k {
            case "state":
                let w = try v.enumName(MatchState.Id.names)
                out.append { r, _, c in c.eq("state", w, r.ctl.getState().garminName) }
            case "endReason":
                let w: String? = v.isNull ? nil : try v.enumName(MatchState.EndReason.names)
                out.append { r, _, c in c.eq("endReason", w, r.ctl.endReason()?.garminName) }
            case "breakKind":
                let w = try v.enumName(Periods.BreakKind.names)
                out.append { r, _, c in c.eq("breakKind", w, r.ctl.breakKind().garminName) }
            case "period": out.append(eqN(k, try v.long()) { Int64($0.ctl.getPeriod()) })
            case "clockMs": out.append(eqN(k, try v.long()) { $0.ctl.clockMs() })
            case "stoppageMs": out.append(eqN(k, try v.long()) { $0.ctl.stoppageMs() })
            case "periodPlayingMs": out.append(eqN(k, try v.long()) { $0.ctl.periodPlayingMs() })
            case "totalPlayingMs": out.append(eqN(k, try v.longOrNull()) { $0.ctl.totalPlayingMs() })
            case "periodSidelineMs": out.append(eqN(k, try v.long()) { $0.ctl.periodSidelineMs() })
            case "totalSidelineMs": out.append(eqN(k, try v.longOrNull()) { $0.ctl.totalSidelineMs() })
            case "halftimeMs": out.append(eqN(k, try v.long()) { $0.ctl.halftimeMs() })
            case "summaryElapsedMs": out.append(eqN(k, try v.longOrNull()) { $0.ctl.summaryElapsedMs() })
            case "alertCount": out.append(eqN(k, try v.long()) { Int64($0.ctl.alertCount()) })
            case "decidedCount": out.append(eqN(k, try v.long()) { Int64($0.ctl.decidedCount()) })
            case "home": out.append(eqN(k, try v.longOrNull()) { $0.ctl.homeScore().map(Int64.init) })
            case "away": out.append(eqN(k, try v.longOrNull()) { $0.ctl.awayScore().map(Int64.init) })
            case "locked":
                let w = try v.bool()
                out.append { r, _, c in c.eq(k, w, r.ctl.isLocked()) }
            case "endHalfDue":
                let w = try v.bool()
                out.append { r, _, c in c.eq(k, w, r.ctl.endHalfDue()) }
            case "isLastPeriod":
                let w = try v.bool()
                out.append { r, _, c in c.eq(k, w, r.ctl.isLastPeriod()) }
            case "offersExtraTime":
                let w = try v.bool()
                out.append { r, _, c in c.eq(k, w, r.ctl.offersExtraTime()) }
            case "gps":
                let w = try v.enumName(["on", "off"]) == "on"
                out.append { r, _, c in c.eq("gps", w, r.gps.enabled) }
            case "returns":
                guard let d = doName else { throw v.fail("returns needs a do") }
                if doNames[d] != true { throw v.fail("do \"\(d)\" returns nothing") }
                let w = try v.bool()
                out.append { _, ret, c in c.eq("returns", w, ret) }
            case "alerts":
                let a = try v.obj(alertKeys)
                if a.keys.isEmpty { throw v.fail("alerts has no keys") }
                let list: [(String, Int64)] = try a.entries().map { ($0.0, try $0.1.long()) }
                out.append { r, _, c in
                    for (an, w) in list {
                        let got: Int
                        switch an {
                        case "endOfHalf": got = r.alr.endOfHalfCount
                        case "goalTick": got = r.alr.goalTickCount
                        case "shootoutDecided": got = r.alr.shootoutDecidedCount
                        case "sidelineOn": got = r.alr.sidelineOnCount
                        default: got = r.alr.sidelineOffCount
                        }
                        c.eq("alerts.\(an)", w, Int64(got))
                    }
                }
            case "recorder":
                let w = try v.arr().map { try $0.enumName(recorderCalls) }.joined(separator: ",")
                out.append { r, _, c in c.eq("recorder", w, r.rec.calls.filter { recorderCalls.contains($0) }.joined(separator: ",")) }
            case "facts":
                let f = try v.obj(factKeys)
                if f.keys.isEmpty { throw v.fail("facts has no keys") }
                let list: [(String, Int64?)] = try f.entries().map { ($0.0, try $0.1.longOrNull()) }
                out.append { r, _, c in
                    let facts = r.rec.facts
                    for (fn, w) in list {
                        let got: Int?
                        switch fn {
                        case "halfLen": got = facts?.halfLen
                        case "numPeriods": got = facts?.numPeriods
                        case "position": got = facts?.position
                        case "home": got = facts?.home
                        case "away": got = facts?.away
                        case "etLen": got = facts?.etLen
                        case "penHome": got = facts?.penHome
                        default: got = facts?.penAway
                        }
                        c.eq("facts.\(fn)", w, got.map(Int64.init))
                    }
                }
            case "pens":
                if v.isNull {
                    out.append { r, _, c in c.eq("pens", nil as String?, r.ctl.shootout().map { _ in "a Shootout" }) }
                } else {
                    let p = try v.obj(["home", "away", "homeKicks", "awayKicks"], ["home", "away"])
                    let h = try p["home"].long(), a = try p["away"].long()
                    let hk = try p.opt("homeKicks")?.long(), ak = try p.opt("awayKicks")?.long()
                    out.append { r, _, c in
                        guard let sh = r.ctl.shootout() else { return c.eq("pens", "a Shootout", nil) }
                        c.eq("pens.home", h, Int64(sh.score(true)))
                        c.eq("pens.away", a, Int64(sh.score(false)))
                        if let hk { c.eq("pens.homeKicks", hk, Int64(sh.kicks(true))) }
                        if let ak { c.eq("pens.awayKicks", ak, Int64(sh.kicks(false))) }
                    }
                }
            case "periodStats":
                out.append(try parsePeriodStats(v))
            case "journal":
                let w = try v.arr().map { try $0.enumName(JournalCodec.journalDo) }.joined(separator: ",")
                out.append { r, _, c in c.eq("journal", w, r.journal.entries.map(\.op).joined(separator: ",")) }
            default:
                throw v.fail("unknown expect key \(k)")
            }
        }
        return out
    }

    private static func parsePeriodStats(_ v: VectorNode) throws -> CheckFn {
        let items = try v.arr().map { try $0.obj(psInt.union(psFloat), ["period"]) }
        let parsed: [[(String, Int64?, Double?)]] = try items.map { o in
            try o.entries().map { f, x in
                psFloat.contains(f) ? (f, nil, try x.doubleOrNull()) : (f, try x.longOrNull(), nil)
            }
        }
        return { r, _, c in
            let ps = r.ctl.periodStats()
            c.eq("periodStats.size", parsed.count, ps.count)
            guard ps.count == parsed.count else { return }
            for (i, fields) in parsed.enumerated() {
                let s = ps[i]
                for (f, wl, wd) in fields {
                    let what = "periodStats[\(i)].\(f)"
                    switch f {
                    case "distanceM": c.near(what, wd, s.distanceM, TableExecutors.defaultTol)
                    case "maxSpeedMps": c.near(what, wd, s.maxSpeedMps, TableExecutors.defaultTol)
                    case "period": c.eq(what, wl, Int64(s.period))
                    case "durationMs": c.eq(what, wl, s.durationMs)
                    case "stoppageMs": c.eq(what, wl, s.stoppageMs)
                    case "playingMs": c.eq(what, wl, s.playingMs)
                    case "sidelineMs": c.eq(what, wl, s.sidelineMs)
                    case "avgHr": c.eq(what, wl, s.avgHr.map(Int64.init))
                    default: c.eq(what, wl, s.maxHr.map(Int64.init))
                    }
                }
            }
        }
    }
}
