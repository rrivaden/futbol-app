import Foundation

/// Settings (port of `garmin/source/core/SettingsModel.mc`; design "Core modules", "Settings
/// keys", "Validation rules"). The only path to storage for settings; the UI pre-filters values
/// but is not trusted.
///
/// - `load`: a missing, wrong-case or out-of-range stored value falls back to the key's
///   default. ET Length is then capped to the loaded Half Length; only when the cap lowers it,
///   load saves the capped value. That is the only write load can make.
/// - Setters take `Stored?` as the Garmin setters take `Object?`: only `.int` is a valid number
///   and only `.bool` a valid flag. `.long` is rejected, never truncated. On rejection a setter
///   returns false, keeps the previous value and writes nothing. Otherwise it updates memory,
///   then writes; if the write fails the value still applies, the setter returns true and
///   `lastWriteFailed` is true ("Not saved").
///
/// Differences from Garmin: `remindOff` is Garmin only and absent here. `maxHr` is new: Off
/// (nil, the default) or 100..230. Off is stored as `.int(0)` (`maxHrOffStored`), which is out
/// of range and so loads as Off.
public final class SettingsModel {
    public static let keyHalfLen = "halfLen"
    public static let keyNumPeriods = "numPeriods"
    public static let keyPosition = "position"
    public static let keyScoreOn = "scoreOn"
    public static let keyClockDown = "clockDown"
    public static let keyEtLen = "etLen"
    public static let keyKnockout = "knockout"
    public static let keyMaxHr = "maxHr"

    public static let defaultHalfLen = 45
    public static let defaultNumPeriods = 2
    public static let defaultPosition = 0 // 0 None, 1 GK, 2 DEF, 3 MID, 4 FWD
    public static let defaultScoreOn = true
    public static let defaultClockDown = true
    public static let defaultEtLen = 15
    public static let defaultKnockout = false
    public static let defaultMaxHr: Int? = nil
    public static let maxHrMin = 100
    public static let maxHrMax = 230
    /// Value written for Max HR Off; out of range, so it loads as Off.
    public static let maxHrOffStored = 0

    /// v is .int && 1 <= v <= 60
    public static func validHalfLength(_ v: Stored?) -> Bool {
        guard let n = v?.intValue else { return false }
        return n >= 1 && n <= 60
    }

    /// v is .int && max(1, min) <= v <= 4
    public static func validNumPeriods(_ v: Stored?, _ min: Int) -> Bool {
        guard let n = v?.intValue else { return false }
        let lo = min > 1 ? min : 1
        return n >= lo && n <= 4
    }

    /// v is .int && 0 <= v <= 4
    public static func validPosition(_ v: Stored?) -> Bool {
        guard let n = v?.intValue else { return false }
        return n >= 0 && n <= 4
    }

    /// v is .int && 1 <= v <= max (max is the Half Length)
    public static func validEtLength(_ v: Stored?, _ max: Int) -> Bool {
        guard let n = v?.intValue else { return false }
        return n >= 1 && n <= max
    }

    /// nil (Off) or v is .int && 100 <= v <= 230
    public static func validMaxHr(_ v: Stored?) -> Bool {
        guard let v else { return true }
        guard let n = v.intValue else { return false }
        return n >= maxHrMin && n <= maxHrMax
    }

    private let store: KeyValueStore
    private var halfLen = SettingsModel.defaultHalfLen
    private var numPeriodsValue = SettingsModel.defaultNumPeriods
    private var positionValue = SettingsModel.defaultPosition
    private var scoreOn = SettingsModel.defaultScoreOn
    private var clockDownValue = SettingsModel.defaultClockDown
    private var etLen = SettingsModel.defaultEtLen
    private var knockoutValue = SettingsModel.defaultKnockout
    private var maxHrValue: Int? = SettingsModel.defaultMaxHr
    // Result of the most recent store write; unchanged by rejected setter calls.
    private var writeFailed = false

    public init(_ store: KeyValueStore) {
        self.store = store
    }

    /// Reads every key; invalid or missing values give the default. Writes etLen only if the ET
    /// Length is above the Half Length (capped and saved); otherwise writes nothing.
    public func load() {
        halfLen = readInt(Self.keyHalfLen, Self.validHalfLength) ?? Self.defaultHalfLen
        numPeriodsValue = readInt(Self.keyNumPeriods, { Self.validNumPeriods($0, 1) }) ?? Self.defaultNumPeriods
        positionValue = readInt(Self.keyPosition, Self.validPosition) ?? Self.defaultPosition
        scoreOn = store.get(Self.keyScoreOn)?.boolValue ?? Self.defaultScoreOn
        clockDownValue = store.get(Self.keyClockDown)?.boolValue ?? Self.defaultClockDown
        etLen = readInt(Self.keyEtLen, { Self.validEtLength($0, 60) }) ?? Self.defaultEtLen
        if etLen > halfLen {
            etLen = halfLen
            write(Self.keyEtLen, .int(Int32(etLen)))
        }
        knockoutValue = store.get(Self.keyKnockout)?.boolValue ?? Self.defaultKnockout
        maxHrValue = readInt(Self.keyMaxHr, { v in
            guard let n = v?.intValue else { return false }
            return n >= Self.maxHrMin && n <= Self.maxHrMax
        }) ?? Self.defaultMaxHr
    }

    public func halfLength() -> Int { halfLen }

    /// Applies to the current and later Periods. ET Length never exceeds the Half Length: a new
    /// Half Length below it lowers ET Length too and saves it. `lastWriteFailed` is then true if
    /// either write failed.
    @discardableResult
    public func setHalfLength(_ v: Stored?) -> Bool {
        guard Self.validHalfLength(v), let n = v?.intValue else { return false }
        halfLen = n
        write(Self.keyHalfLen, .int(Int32(halfLen)))
        if etLen > halfLen {
            let failed = writeFailed
            etLen = halfLen
            write(Self.keyEtLen, .int(Int32(etLen)))
            writeFailed = failed || writeFailed
        }
        return true
    }

    public func numPeriods() -> Int { numPeriodsValue }

    /// `minAllowed` is the current Period number during a Match, or 1 before a Match.
    @discardableResult
    public func setNumPeriods(_ v: Stored?, _ minAllowed: Int) -> Bool {
        guard Self.validNumPeriods(v, minAllowed), let n = v?.intValue else { return false }
        numPeriodsValue = n
        write(Self.keyNumPeriods, .int(Int32(n)))
        return true
    }

    public func position() -> Int { positionValue }

    /// 0 None, 1 GK, 2 DEF, 3 MID, 4 FWD.
    @discardableResult
    public func setPosition(_ v: Stored?) -> Bool {
        guard Self.validPosition(v), let n = v?.intValue else { return false }
        positionValue = n
        write(Self.keyPosition, .int(Int32(n)))
        return true
    }

    public func scoreEnabled() -> Bool { scoreOn }

    /// Any Bool is valid; a change during a Match takes effect at the next Match (caller).
    @discardableResult
    public func setScoreEnabled(_ v: Stored?) -> Bool {
        guard let b = v?.boolValue else { return false }
        scoreOn = b
        write(Self.keyScoreOn, .bool(b))
        return true
    }

    /// Match Clock display mode: display only.
    public func clockDown() -> Bool { clockDownValue }

    @discardableResult
    public func setClockDown(_ v: Stored?) -> Bool {
        guard let b = v?.boolValue else { return false }
        clockDownValue = b
        write(Self.keyClockDown, .bool(b))
        return true
    }

    /// ET Length in minutes, 1..halfLength.
    public func etLength() -> Int { etLen }

    @discardableResult
    public func setEtLength(_ v: Stored?) -> Bool {
        guard Self.validEtLength(v, halfLen), let n = v?.intValue else { return false }
        etLen = n
        write(Self.keyEtLen, .int(Int32(n)))
        return true
    }

    /// Knockout match. Any Bool is valid.
    public func knockout() -> Bool { knockoutValue }

    @discardableResult
    public func setKnockout(_ v: Stored?) -> Bool {
        guard let b = v?.boolValue else { return false }
        knockoutValue = b
        write(Self.keyKnockout, .bool(b))
        return true
    }

    /// Max HR in bpm, or nil when Off (the zones are then not shown).
    public func maxHr() -> Int? { maxHrValue }

    /// nil sets Off; otherwise an .int in 100..230.
    @discardableResult
    public func setMaxHr(_ v: Stored?) -> Bool {
        guard Self.validMaxHr(v) else { return false }
        maxHrValue = v?.intValue
        write(Self.keyMaxHr, .int(Int32(maxHrValue ?? Self.maxHrOffStored)))
        return true
    }

    /// True if the most recent store write failed (for the "Not saved" toast).
    public func lastWriteFailed() -> Bool { writeFailed }

    private func readInt(_ k: String, _ valid: (Stored?) -> Bool) -> Int? {
        let v = store.get(k)
        guard valid(v) else { return nil }
        return v?.intValue
    }

    private func write(_ k: String, _ v: Stored) {
        writeFailed = !store.set(k, v)
    }
}
