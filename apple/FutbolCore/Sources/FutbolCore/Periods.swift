import Foundation

/// Period rules, ported from garmin/source/core/Periods.mc. p is the Period (1-based) and n is
/// Number of Periods (Regulation Periods). Periods n + 1 and n + 2 are the ET Halves.
/// Enum order is the Garmin declaration order.
public enum Periods {
    /// Period kinds for names.
    public enum Kind: Int, CaseIterable, Sendable {
        case half1, half2, periodN, et1, et2
        static let names = ["HALF_1", "HALF_2", "PERIOD_N", "ET_1", "ET_2"]
        public var garminName: String { Self.names[rawValue] }
        public init?(garminName: String) {
            guard let i = Self.names.firstIndex(of: garminName) else { return nil }
            self.init(rawValue: i)
        }
    }

    /// Break kinds (HalftimeView title and hint).
    public enum BreakKind: Int, CaseIterable, Sendable {
        case breakHalfTime, breakEt, breakEtHalfTime, breakFullTime
        static let names = ["BREAK_HALF_TIME", "BREAK_ET", "BREAK_ET_HALF_TIME", "BREAK_FULL_TIME"]
        public var garminName: String { Self.names[rawValue] }
        /// The vector name, the Garmin name.
        public var vectorName: String { garminName }
        public init?(garminName: String) {
            guard let i = Self.names.firstIndex(of: garminName) else { return nil }
            self.init(rawValue: i)
        }
    }

    /// End-of-half text kinds (banner and button prompt).
    public enum EndKind: Int, CaseIterable, Sendable {
        case endHalfTime, endFullTime, endEtHalfTime, endOfEt
        static let names = ["END_HALF_TIME", "END_FULL_TIME", "END_ET_HALF_TIME", "END_OF_ET"]
        public var garminName: String { Self.names[rawValue] }
        public init?(garminName: String) {
            guard let i = Self.names.firstIndex(of: garminName) else { return nil }
            self.init(rawValue: i)
        }
    }

    /// True for an ET Half (p > n).
    public static func isEt(_ p: Int, _ n: Int) -> Bool { p > n }

    /// True for the last Regulation Period (p == n).
    public static func isLastRegulation(_ p: Int, _ n: Int) -> Bool { p == n }

    /// True for the 2nd ET Half (p == n + 2).
    public static func isLastEt(_ p: Int, _ n: Int) -> Bool { p == n + 2 }

    /// The one Period-naming function (Req 4.8).
    public static func kind(_ p: Int, _ n: Int) -> Kind {
        if p == n + 1 { return .et1 }
        if p == n + 2 { return .et2 }
        if n <= 2 && p == 1 { return .half1 }
        if n <= 2 && p == 2 { return .half2 }
        return .periodN
    }

    /// Compact label (Req 4.2): "1H"/"2H" (n <= 2), "P1".."P4" (n > 2), "ET1"/"ET2".
    public static func label(_ p: Int, _ n: Int) -> String {
        switch kind(p, n) {
        case .et1: return "ET1"
        case .et2: return "ET2"
        default: return n <= 2 ? "\(p)H" : "P\(p)"
        }
    }

    /// Period Length in minutes (Req 2.5): ET Length for an ET Half, Half Length otherwise.
    public static func lengthMin(_ p: Int, _ n: Int, _ halfMin: Int, _ etMin: Int) -> Int {
        isEt(p, n) ? etMin : halfMin
    }

    /// p < n -> breakHalfTime, p == n -> breakEt, p >= n + 1 -> breakEtHalfTime.
    public static func breakKind(_ p: Int, _ n: Int) -> BreakKind {
        if p < n { return .breakHalfTime }
        if p == n { return .breakEt }
        return .breakEtHalfTime
    }

    /// p < n -> endHalfTime; p == n -> endFullTime; p == n+1 -> endEtHalfTime; else endOfEt.
    public static func endKind(_ p: Int, _ n: Int) -> EndKind {
        if p < n { return .endHalfTime }
        if p == n { return .endFullTime }
        if p == n + 1 { return .endEtHalfTime }
        return .endOfEt
    }
}
