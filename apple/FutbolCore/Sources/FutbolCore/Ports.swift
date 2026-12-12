import Foundation

// Core ports (design "Ports"; Garmin source/core/Ports.mc and Log.mc). The Watch_App adapters
// and the test fakes implement them. The Core calls them only on the main actor (design
// "Threading and the tick"). No platform types appear here.

/// Monotonic and wall clocks.
public protocol TimeSource: AnyObject {
    /// Monotonic ms, includes sleep, survives process death until reboot.
    func nowMs() -> Int64
    /// Wall clock ms, only for Match_Record timestamps.
    func epochMs() -> Int64
}

/// Activity metrics source (HealthKit and Core Location on watchOS).
public protocol MetricsPort: AnyObject {
    func read() -> MetricsSnapshot
}

/// Workout session recorder. `updateFacts` replaces the Garmin `setLapFields`, `refreshLive`,
/// `setSessionFields` and `setKnockoutFields`; the Core calls it at the same moments, so the
/// facts at save equal the Garmin FIT field values.
public protocol RecorderPort: AnyObject {
    /// Creates the session for this spec; false on failure.
    func create(_ spec: FieldSpec) -> Bool
    func start()
    func stop()
    func addLap()
    func updateFacts(_ facts: MatchFacts)
    /// False on failure.
    func save() -> Bool
    /// False on failure.
    func discard() -> Bool
    func isRecording() -> Bool
}

/// Route gate and location on/off.
public protocol GpsPort: AnyObject {
    func enable()
    func disable()
}

/// Haptic (and tone) cues.
public protocol AlertPort: AnyObject {
    func endOfHalf()
    func goalTick()
    /// The Shootout became decided.
    func shootoutDecided()
    /// Sideline switch: on = Playing to Sideline, off = Sideline back On pitch.
    func sideline(_ on: Bool)
}

/// Settings storage. A value of the wrong case loads as the default (the Core's rule, not the
/// store's). `get` does not throw: an adapter that cannot read returns nil (absent).
public protocol KeyValueStore: AnyObject {
    func get(_ key: String) -> Stored?
    /// False on failure.
    func set(_ key: String, _ value: Stored) -> Bool
}

/// Match_Journal storage (design "Match_Journal and recovery").
public protocol JournalPort: AnyObject {
    /// False on failure.
    func append(_ entry: JournalEntry) -> Bool
    /// All entries in order, or nil when the journal cannot be read.
    func readAll() -> [JournalEntry]?
    func clear()
}

/// Log lines "<level>/<tag>: <msg>"; the adapter maps them to os.Logger.
public protocol Logger: AnyObject {
    func e(_ tag: String, _ msg: String)
    func w(_ tag: String, _ msg: String)
    func i(_ tag: String, _ msg: String)
    func d(_ tag: String, _ msg: String)
}
