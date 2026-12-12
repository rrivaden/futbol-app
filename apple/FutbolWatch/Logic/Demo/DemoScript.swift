#if DEBUG
import Foundation
import FutbolCore

/// The `tour` Behaviour_Vector as a demo script (task 8.6): its `store` settings and its steps
/// (`t` ms after kickoff, optional `metrics`, optional `do` with `home`, `scored`, `key`,
/// `value`). Parsed with `JSONSerialization`; the Core's vector loader is test code.
struct DemoScript: Equatable, Sendable {
    struct Step: Equatable, Sendable {
        var t: Int64
        var metrics: [String: Double] = [:]
        var op: String?
        var home: Bool?
        var scored: Bool?
        var key: String?
        var value: Stored?
    }

    var store: [String: Stored]
    var steps: [Step]

    /// The first vector of a `tour.json` file; nil when it cannot be read.
    static func parse(_ data: Data) -> DemoScript? {
        guard let arr = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]], let v = arr.first,
              let rawSteps = v["steps"] as? [[String: Any]] else { return nil }
        var store: [String: Stored] = [:]
        for (k, raw) in v["store"] as? [String: Any] ?? [:] {
            if let s = stored(raw) { store[k] = s }
        }
        var steps: [Step] = []
        for s in rawSteps {
            guard let t = (s["t"] as? NSNumber)?.int64Value else { return nil }
            var step = Step(t: t)
            for (k, raw) in s["metrics"] as? [String: Any] ?? [:] {
                if let n = raw as? NSNumber { step.metrics[k] = n.doubleValue }
            }
            step.op = s["do"] as? String
            step.home = s["home"] as? Bool
            step.scored = s["scored"] as? Bool
            step.key = s["key"] as? String
            step.value = s["value"].flatMap(stored)
            steps.append(step)
        }
        return DemoScript(store: store, steps: steps)
    }

    private static func stored(_ raw: Any) -> Stored? {
        if let b = raw as? Bool { return .bool(b) }
        if let n = raw as? NSNumber {
            let d = n.doubleValue
            return d == d.rounded() ? .integer(n.int64Value) : .double(d)
        }
        if let s = raw as? String { return .text(s) }
        return nil
    }

    /// Applies the step's metrics to the scripted snapshot.
    static func applyMetrics(_ m: [String: Double], to s: inout MetricsSnapshot) {
        for (k, v) in m {
            switch k {
            case "distanceM": s.distanceM = v
            case "hr": s.hr = Int(v)
            case "speedMps": s.speedMps = v
            case "maxSpeedMps": s.maxSpeedMps = v
            case "avgHr": s.avgHr = Int(v)
            case "maxHr": s.maxHr = Int(v)
            case "calories": s.calories = Int(v)
            default: break
            }
        }
    }

    /// Runs one step's intent on `c`; `save` is left to the caller (two-phase Save).
    /// Returns false for `save`.
    @discardableResult
    static func perform(_ step: Step, _ c: MatchController) -> Bool {
        switch step.op {
        case "button": c.onButton()
        case "tick": c.tick()
        case "goal": c.onGoal(step.home ?? true)
        case "setting":
            switch step.key {
            case "halfLen": c.applyHalfLength(step.value)
            case "etLen": c.applyEtLength(step.value)
            case "knockout": c.applyKnockout(step.value)
            case "numPeriods": c.applyNumPeriods(step.value)
            case "position": c.applyPosition(step.value)
            case "scoreOn": c.applyScoreEnabled(step.value)
            case "clockDown": c.applyClockDown(step.value)
            case "maxHr": c.applyMaxHr(step.value)
            default: break
            }
        case "endHalfConfirmed": c.onEndHalfConfirmed()
        case "endMatchConfirmed": c.onEndMatchConfirmed()
        case "extraTime": c.onExtraTimeChosen()
        case "penalties": c.onPenaltiesChosen()
        case "kick": c.onKick(step.home ?? true, step.scored ?? true)
        case "endShootoutConfirmed": c.onEndShootoutConfirmed()
        case "summaryDone": c.onSummaryDone()
        case "save": return false
        default: break
        }
        return true
    }
}

/// Plays a `DemoScript` on a `MatchHost` in real time: one step every `stepMs`, with the demo
/// clock jumped to the step's `t` after kickoff, so the tour (about 18 minutes of Match time)
/// ends in under 2 minutes.
@MainActor
final class DemoDriver {
    static let stepMs: Int64 = 1200

    private let script: DemoScript
    private let time: DemoTime
    private let metrics: DemoMetrics
    private let scheduler: Scheduling
    private weak var host: MatchHost?
    private var index = 0
    private var kickoffNow: Int64?

    init(script: DemoScript, time: DemoTime, metrics: DemoMetrics, scheduler: Scheduling, host: MatchHost) {
        self.script = script
        self.time = time
        self.metrics = metrics
        self.scheduler = scheduler
        self.host = host
    }

    func start() { scheduleNext() }

    private func scheduleNext() {
        guard index < script.steps.count else { return }
        scheduler.after(Self.stepMs) { [weak self] in self?.runStep() }
    }

    private func runStep() {
        guard let host else { return }
        let step = script.steps[index]
        index += 1
        if let k = kickoffNow { time.advance(to: k + step.t) }
        if !step.metrics.isEmpty {
            var s = metrics.scripted ?? MetricsSnapshot()
            DemoScript.applyMetrics(step.metrics, to: &s)
            metrics.scripted = s
        }
        if step.op == "button" && host.controller.getState() == .preMatch {
            kickoffNow = time.nowMs() - step.t
        }
        if step.op == "save" {
            host.chooseSave()
        } else if step.op != nil {
            DemoScript.perform(step, host.controller)
        }
        scheduleNext()
    }
}
#endif
