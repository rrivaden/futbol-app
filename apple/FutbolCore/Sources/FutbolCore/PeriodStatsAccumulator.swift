import Foundation

/// The HR and speed accumulators of a Period (journaled with its close as `stats.samples`, so a
/// Period reopened after recovery merges its earlier samples as live). Maxima are the raw
/// sample maxima, which can be non-nil where the record's are nil (playingMs 0).
public struct PeriodSamples: Equatable, Sendable {
    public var hrSum: Int64
    public var hrCount: Int
    public var maxHr: Int?
    public var maxSpeedMps: Double?

    public init(hrSum: Int64 = 0, hrCount: Int = 0, maxHr: Int? = nil, maxSpeedMps: Double? = nil) {
        self.hrSum = hrSum
        self.hrCount = hrCount
        self.maxHr = maxHr
        self.maxSpeedMps = maxSpeedMps
    }
}

/// Per-Period stats accumulator (port of Garmin `PeriodStatsAccumulator.mc`). The only producer
/// of `PeriodStats`, and where "Playing Time <= Match Clock" and "nil, not zero" are enforced.
///
/// Lifecycle per Period: beginPeriod -> sample* -> endPeriod. reopen() after the last endPeriod
/// continues the same record: baselines and HR/speed accumulators are kept and the next
/// endPeriod replaces that record.
///
/// Playing Time and Sideline time come from a pitch and a sideline stopwatch (two `MatchClock`s,
/// one Match long) that follow the state through setPhase(). The on-pitch odometer sums device
/// distance over On pitch stretches only.
// shortcut: Double instead of Float, vectors compare within 0.001
public final class PeriodStatsAccumulator {
    public static let maxRecords = 4

    private var recordList: [PeriodStats] = []
    private var open = false
    private var reopened = false // open Period is the last record
    private var period = 0
    private let pitch: MatchClock // runs exactly while On pitch (PLAYING)
    private let side: MatchClock // runs exactly while on the Sideline (PAUSED)
    private var distAcc = 0.0 // distance over closed On pitch stretches
    private var distFrom: Double? // device distance at the last On pitch start
    private var basePlay: Int64 = 0
    private var baseSide: Int64 = 0
    private var baseDist = 0.0
    private var hrSum: Int64 = 0
    private var hrCount = 0
    private var maxHr: Int?
    private var maxSpeedMps: Double?

    public init(_ time: TimeSource) {
        pitch = MatchClock(time)
        side = MatchClock(time)
    }

    /// Follows the Match state (idempotent): onPitch = PLAYING, sideline = PAUSED.
    public func setPhase(_ onPitch: Bool, _ sideline: Bool, _ m: MetricsSnapshot) {
        if onPitch && !pitch.isRunning() {
            pitch.start()
            distFrom = m.distanceM
        } else if !onPitch && pitch.isRunning() {
            if let d = m.distanceM, let f = distFrom {
                distAcc += d - f
            }
            distFrom = nil
            pitch.stop()
        }
        if sideline { side.start() } else { side.stop() }
    }

    /// True while the pitch stopwatch runs.
    public func onPitch() -> Bool { pitch.isRunning() }

    /// Starts Period n and takes the baselines. At most maxRecords records; later calls are ignored.
    public func beginPeriod(_ n: Int, _ m: MetricsSnapshot) {
        if recordList.count >= Self.maxRecords {
            open = false
            return
        }
        period = n
        basePlay = pitch.valueMs()
        baseSide = side.valueMs()
        baseDist = pitchDist(m)
        hrSum = 0
        hrCount = 0
        maxHr = nil
        maxSpeedMps = nil
        open = true
        reopened = false
    }

    /// Accumulates HR and speed. Ignored while not On pitch, while no Period is open, and per nil value.
    public func sample(_ m: MetricsSnapshot, _ timerRunning: Bool) {
        if !open || !timerRunning { return }
        if let hr = m.hr {
            hrSum += Int64(hr)
            hrCount += 1
            if maxHr == nil || hr > (maxHr ?? hr) { maxHr = hr }
        }
        if let sp = m.speedMps {
            if maxSpeedMps == nil || sp > (maxSpeedMps ?? sp) { maxSpeedMps = sp }
        }
    }

    /// Continue the last record. No-op if a Period is open or none exists.
    public func reopen() {
        if !open && !recordList.isEmpty {
            open = true
            reopened = true
        }
    }

    /// Closes the open Period and stores its record (replacing it after reopen()).
    @discardableResult
    public func endPeriod(_ m: MetricsSnapshot, _ clockMs: Int64, _ halfLenMin: Int) -> PeriodStats {
        if !open { return lastOrEmpty() }
        var s = build(m, clockMs)
        let stop = clockMs - Int64(halfLenMin) * 60000
        s.stoppageMs = stop > 0 ? stop : 0
        if reopened {
            recordList[recordList.count - 1] = s
        } else {
            recordList.append(s)
        }
        open = false
        reopened = false
        return s
    }

    /// Live stats of the open Period (stoppageMs 0); otherwise the last closed record or an empty one.
    public func current(_ m: MetricsSnapshot, _ clockMs: Int64) -> PeriodStats {
        if !open { return lastOrEmpty() }
        return build(m, clockMs)
    }

    /// The current HR and speed accumulators (those of the last Period while none is open).
    public func samples() -> PeriodSamples {
        PeriodSamples(hrSum: hrSum, hrCount: hrCount, maxHr: maxHr, maxSpeedMps: maxSpeedMps)
    }

    /// Journal replay: replaces the last closed record with `s` when it is for the same Period
    /// and no Period is open. With `samples` the HR and speed accumulators are set too, so
    /// reopen() continues them as live. Returns false otherwise.
    @discardableResult
    public func restoreLastRecord(_ s: PeriodStats, samples: PeriodSamples? = nil) -> Bool {
        let n = recordList.count
        if open || n == 0 || recordList[n - 1].period != s.period { return false }
        recordList[n - 1] = s
        if let samples {
            hrSum = samples.hrSum
            hrCount = samples.hrCount
            maxHr = samples.maxHr
            maxSpeedMps = samples.maxSpeedMps
        }
        return true
    }

    /// Closed records, oldest first, count <= maxRecords.
    public func records() -> [PeriodStats] { recordList }

    public func isOpen() -> Bool { open }

    private func lastOrEmpty() -> PeriodStats {
        recordList.last ?? PeriodStats(period: period)
    }

    private func pitchDist(_ m: MetricsSnapshot) -> Double {
        if pitch.isRunning(), let d = m.distanceM, let f = distFrom { return distAcc + (d - f) }
        return distAcc
    }

    private func build(_ m: MetricsSnapshot, _ clockMs: Int64) -> PeriodStats {
        var s = PeriodStats(period: period)
        let clock = clockMs > 0 ? clockMs : 0
        s.durationMs = clock
        var played = pitch.valueMs() - basePlay
        if played < 0 { played = 0 }
        if played > clock { played = clock }
        s.playingMs = played
        let sd = side.valueMs() - baseSide
        s.sidelineMs = sd > 0 ? sd : 0
        // All physical stats are nil when nothing was played (Req 5.6).
        if played == 0 { return s }
        if m.distanceM != nil { s.distanceM = pitchDist(m) - baseDist }
        if hrCount > 0 {
            // round(hrSum / hrCount) in integer arithmetic (HR values are positive).
            s.avgHr = Int((2 * hrSum + Int64(hrCount)) / (2 * Int64(hrCount)))
        }
        s.maxHr = maxHr
        s.maxSpeedMps = maxSpeedMps
        return s
    }
}
