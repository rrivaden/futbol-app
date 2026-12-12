import Foundation

/// Label helpers moved from the Garmin UI into the presenters (design "Core modules" row "UI
/// label helpers"; garmin/source/ui/Renderer.mc `periodName` 194-213, `endText` 218-235,
/// `breakTitle` 238-254, `endHalfLabel` 266-269). Texts come from `Strings` list (a).
public enum Labels {
    /// String id of the long Period name: Half1st, Half2nd, EtHalf1st, EtHalf2nd, or PeriodFormat.
    public static func periodNameId(_ period: Int, _ numPeriods: Int) -> String {
        switch Periods.kind(period, numPeriods) {
        case .half1: return "Half1st"
        case .half2: return "Half2nd"
        case .et1: return "EtHalf1st"
        case .et2: return "EtHalf2nd"
        case .periodN: return "PeriodFormat"
        }
    }

    /// "1st half", "2nd half", "Period 3", "1st ET half", "2nd ET half" (Renderer.periodName).
    public static func periodName(_ period: Int, _ numPeriods: Int) -> String {
        let id = periodNameId(period, numPeriods)
        return id == "PeriodFormat" ? Strings.format(id, period) : Strings.text(id)
    }

    /// Banner id (`prompt` false) or prompt id (`prompt` true) for `kind` (Renderer.endText).
    public static func endTextId(_ kind: Periods.EndKind, prompt: Bool) -> String {
        switch kind {
        case .endHalfTime: return prompt ? "HalfPrompt" : "HalfTimeBanner"
        case .endFullTime: return prompt ? "FullPrompt" : "FullTimeBanner"
        case .endEtHalfTime: return prompt ? "EtHalfPrompt" : "EtHalfTimeBanner"
        case .endOfEt: return prompt ? "EndOfEtPrompt" : "EndOfEtBanner"
        }
    }

    /// Break screen title id (Renderer.breakTitle).
    public static func breakTitleId(_ kind: Periods.BreakKind) -> String {
        switch kind {
        case .breakHalfTime: return "HalfTimeBanner"
        case .breakEt: return "ExtraTimeTitle"
        case .breakEtHalfTime: return "EtHalfTimeBanner"
        case .breakFullTime: return "FullTimeBanner"
        }
    }

    /// "End 1st half", or with `confirm` "End 1st half?" (Renderer.endHalfLabel).
    public static func endHalfLabel(_ period: Int, _ numPeriods: Int, confirm: Bool) -> String {
        Strings.format(confirm ? "EndHalfConfirmFormat" : "EndHalfFormat", periodName(period, numPeriods))
    }

    /// "km" / "mi" (DpKm / DpMi).
    public static func distanceUnit(_ units: UnitSystem) -> String { Strings.text(units == .statute ? "DpMi" : "DpKm") }

    /// "km/h" / "mph" (DpKmh / DpMph).
    public static func speedUnit(_ units: UnitSystem) -> String { Strings.text(units == .statute ? "DpMph" : "DpKmh") }

    /// "3.21 km" / "1.99 mi", "--" (no unit) when missing (HalftimeView._distanceText, SummaryView._distance).
    public static func distanceText(_ m: Double?, _ units: UnitSystem) -> String {
        guard let v = Units.distance(m, units) else { return Format.noValue }
        return Format.metric(v, decimals: 2) + " " + distanceUnit(units)
    }

    /// "25.3 km/h" / "15.7 mph", "--" (no unit) when missing (SummaryView._speed).
    public static func speedText(_ mps: Double?, _ units: UnitSystem) -> String {
        guard let v = Units.speed(mps, units) else { return Format.noValue }
        return Format.metric(v, decimals: 1) + " " + speedUnit(units)
    }

    /// "avg/max", each side "--" when missing (SummaryView._hr).
    public static func hrText(_ avg: Int?, _ max: Int?) -> String {
        Format.metric(avg, decimals: 0) + "/" + Format.metric(max, decimals: 0)
    }

    /// "<home>-<away>" or nil when either side is nil.
    public static func scorePair(_ home: Int?, _ away: Int?) -> String? {
        guard let h = home, let a = away else { return nil }
        return "\(h)-\(a)"
    }
}
