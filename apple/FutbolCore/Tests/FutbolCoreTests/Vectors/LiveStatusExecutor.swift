import Foundation
@testable import FutbolCore

/// Executor for `liveStatus` table vectors (task 9.22; schema `case-liveStatus`, `liveStep`).
/// Port of android/core/src/test/kotlin/futbol/core/vectors/LiveStatusExecutor.kt. Per case: a
/// new match rig and `LiveScheduler`. Each step runs as a match step (time, metrics, `do`,
/// `expect`), then applies `lease` at `t`, then calls `poll(Snapshot.of(ctl), t)`. The result is
/// checked against `expectSend`. A send builds the status with `LiveStatusBuilder`, which must
/// pass the `LiveStatusCodec` round trip; `expectStatus` compares the listed fields and
/// `expectAbsent` checks that `home`/`away` are absent.
enum LiveStatusExecutor {
    private static let caseKeys: Set<String> = ["note", "store", "steps"]
    private static let liveKeys: Set<String> = ["lease", "expectSend", "expectStatus", "expectAbsent"]
    private static let fields: Set<String> = [
        "schema", "seq", "state", "period", "clockMs", "clockRunning", "countDown", "periodLengthMs",
        "stoppageMs", "home", "away", "playingMs", "onPitch", "distanceM", "hr",
    ]

    private struct Live {
        var lease: Bool?
        var expectSend: Bool?
        var status: [(String, VectorNode)]
        var absent: [String]
    }

    static func prepare(_ v: VectorLoader.Loaded) throws -> () -> [String] {
        let cases = try v.top["cases"].arr(nonEmpty: true).map { c -> ([(String, Stored)], [MatchExecutor.Step], [Live]) in
            let o = try c.obj(caseKeys, ["steps"])
            let seed = try MatchExecutor.seed(o.opt("store"))
            let steps = try MatchExecutor.steps(try o["steps"], extraKeys: liveKeys)
            let live = try o["steps"].arr().map(parseLive)
            return (seed, steps, live)
        }
        return {
            var out: [String] = []
            for (i, (seed, steps, live)) in cases.enumerated() {
                runCase("\(v.id) case \(i)", seed, steps, live, &out)
            }
            return out
        }
    }

    private static func parseLive(_ n: VectorNode) throws -> Live {
        let o = try n.anyObj()
        let lease = try o.opt("lease").map { try $0.enumName(["open", "close"]) == "open" }
        let send = try o.opt("expectSend")?.bool()
        let status = try o.opt("expectStatus")?.obj(fields).entries() ?? []
        if let es = o.opt("expectStatus"), status.isEmpty { throw es.fail("expectStatus has no keys") }
        let absent = try o.opt("expectAbsent")?.arr(nonEmpty: true).map { try $0.enumName(["home", "away"]) } ?? []
        if (!status.isEmpty || !absent.isEmpty) && send != true {
            throw n.fail("expectStatus and expectAbsent need expectSend: true")
        }
        for (k, x) in status { try checkField(k, x) }
        return Live(lease: lease, expectSend: send, status: status, absent: absent)
    }

    /// Parses each expected field once, so a mistyped value is reported as malformed.
    private static func checkField(_ k: String, _ x: VectorNode) throws {
        switch k {
        case "state": _ = try x.enumName(MatchState.Id.names)
        case "clockRunning", "countDown", "onPitch": _ = try x.bool()
        case "distanceM": _ = try x.doubleOrNull()
        case "hr": _ = try x.intOrNull()
        default: _ = try x.long()
        }
    }

    private static func runCase(
        _ place: String, _ seed: [(String, Stored)], _ steps: [MatchExecutor.Step], _ live: [Live], _ out: inout [String]
    ) {
        let sched = LiveScheduler()
        let rig = VectorRig(seed)
        _ = MatchExecutor.runSteps(rig, steps, place, &out) { i, rig, chk in
            let l = live[i]
            let t = rig.time.nowMs()
            if let lease = l.lease { sched.onLease(lease, t) }
            let seq = sched.poll(LiveScheduler.Snapshot.of(rig.ctl), t)
            if let want = l.expectSend { chk.eq("send", want, seq != nil) }
            guard let seq else { return }
            let s = LiveStatusBuilder.build(rig.ctl, rig.settings, seq: seq)
            let bytes = LiveStatusCodec.encode(s)
            chk.eq("round trip", LiveStatusCodec.Decoded.ok(s), LiveStatusCodec.decode(bytes))
            for (k, x) in l.status { compare(chk, k, x, s) }
            let text = String(decoding: bytes, as: UTF8.self)
            for k in l.absent {
                chk.eq("\(k) absent", nil as Int?, k == "home" ? s.home : s.away)
                chk.eq("\(k) absent in JSON", false, text.contains("\"\(k)\":"))
            }
        }
    }

    // Values were type checked in parseLive; `try?` cannot fail here.
    private static func compare(_ chk: Check, _ k: String, _ x: VectorNode, _ s: LiveStatus) {
        let what = "status.\(k)"
        switch k {
        case "schema": chk.eq(what, try? x.long(), LiveStatus.schema)
        case "seq": chk.eq(what, try? x.long(), s.seq)
        case "state": chk.eq(what, try? x.str(), s.state.garminName)
        case "period": chk.eq(what, try? x.long(), Int64(s.period))
        case "clockMs": chk.eq(what, try? x.long(), s.clockMs)
        case "clockRunning": chk.eq(what, try? x.bool(), s.clockRunning)
        case "countDown": chk.eq(what, try? x.bool(), s.countDown)
        case "periodLengthMs": chk.eq(what, try? x.long(), s.periodLengthMs)
        case "stoppageMs": chk.eq(what, try? x.long(), s.stoppageMs)
        case "home": chk.eq(what, try? x.long(), s.home.map(Int64.init))
        case "away": chk.eq(what, try? x.long(), s.away.map(Int64.init))
        case "playingMs": chk.eq(what, try? x.long(), s.playingMs)
        case "onPitch": chk.eq(what, try? x.bool(), s.onPitch)
        case "distanceM": chk.near(what, (try? x.doubleOrNull()) ?? nil, s.distanceM, TableExecutors.defaultTol)
        case "hr": chk.eq(what, ((try? x.intOrNull()) ?? nil).map(Int64.init), s.hr.map(Int64.init))
        default: chk.add("\(chk.place) \(what): unknown field")
        }
    }
}
