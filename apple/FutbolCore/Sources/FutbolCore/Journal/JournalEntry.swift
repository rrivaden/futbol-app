import Foundation

/// Arguments of a journal entry, with the vector argument names (schema `$defs/journalEntry.args`).
/// `elapsedMs` is only on `recorderLost` (design "Match_Journal and recovery"; the schema lists
/// only the first five keys, see the phase 7 progress file, design question 2).
public struct JournalArgs: Equatable, Sendable {
    public var home: Bool?
    public var scored: Bool?
    public var on: Bool?
    public var key: String?
    public var value: Stored?
    public var elapsedMs: Int64?

    public init(
        home: Bool? = nil, scored: Bool? = nil, on: Bool? = nil, key: String? = nil,
        value: Stored? = nil, elapsedMs: Int64? = nil
    ) {
        self.home = home
        self.scored = scored
        self.on = on
        self.key = key
        self.value = value
        self.elapsedMs = elapsedMs
    }

    /// True when no argument is set (the `args` object is then omitted).
    public var isEmpty: Bool {
        home == nil && scored == nil && on == nil && key == nil && value == nil && elapsedMs == nil
    }
}

/// The settings of the kickoff entry, the 8 `settingsValues` keys the new Cores use. `maxHr` is
/// `nil` when absent, `.some(nil)` for Off (JSON `null`) and `.some(v)` for a value.
public struct JournalSettings: Equatable, Sendable {
    public var halfLen: Int?
    public var numPeriods: Int?
    public var position: Int?
    public var etLen: Int?
    public var scoreOn: Bool?
    public var clockDown: Bool?
    public var knockout: Bool?
    public var maxHr: Int??

    public init(
        halfLen: Int? = nil, numPeriods: Int? = nil, position: Int? = nil, etLen: Int? = nil,
        scoreOn: Bool? = nil, clockDown: Bool? = nil, knockout: Bool? = nil, maxHr: Int?? = nil
    ) {
        self.halfLen = halfLen
        self.numPeriods = numPeriods
        self.position = position
        self.etLen = etLen
        self.scoreOn = scoreOn
        self.clockDown = clockDown
        self.knockout = knockout
        self.maxHr = maxHr
    }
}

/// One Match_Journal entry (design "Match_Journal and recovery"): the intent `op` (the vector
/// `do` name) at monotonic time `t`, its arguments, and the metrics `m` the Core held after the
/// intent. The Period-close entry (`endHalfConfirmed`) adds `stats`, the closed record, and
/// `samples` (JSON `stats.samples`). The kickoff entry adds `settings` and `epochMs`.
public struct JournalEntry: Equatable, Sendable {
    public var t: Int64
    public var op: String
    public var args: JournalArgs
    public var m: MetricsSnapshot?
    public var stats: PeriodStats?
    public var samples: PeriodSamples?
    public var settings: JournalSettings?
    public var epochMs: Int64?

    public init(
        t: Int64, op: String, args: JournalArgs = JournalArgs(), m: MetricsSnapshot? = nil,
        stats: PeriodStats? = nil, samples: PeriodSamples? = nil, settings: JournalSettings? = nil,
        epochMs: Int64? = nil
    ) {
        self.t = t
        self.op = op
        self.args = args
        self.m = m
        self.stats = stats
        self.samples = samples
        self.settings = settings
        self.epochMs = epochMs
    }
}
