import Foundation

/// Core text formatting, ported from garmin/source/core/Format.mc (design "Core modules").
/// Pure functions. Times are `Int64` ms.
public enum Format {
    public static let noValue = "--"
    private static let tag = "Format"

    /// "--" for nil; otherwise floor(ms / 1000) seconds as "mm:ss" with at least two minute
    /// digits (6303000 -> "105:03"). Negative input clamps to "00:00" before dividing.
    public static func mmss(_ ms: Int64?) -> String {
        guard let ms else { return noValue }
        let totalS = ms < 0 ? 0 : ms / 1000
        return pad2(totalS / 60) + ":" + pad2(totalS % 60)
    }

    /// Match Clock value to display (Req 3.11), in ms for `mmss`. Count up (or countDown with
    /// halfMs <= 0): clockMs. Count down while clockMs < halfMs: the remaining time rounded up
    /// to the whole second. From Half Length on, the count-up value. Display only.
    public static func displayClockMs(_ clockMs: Int64, _ halfMs: Int64, _ countDown: Bool) -> Int64 {
        if !countDown || halfMs <= 0 || clockMs >= halfMs { return clockMs }
        let left = halfMs - (clockMs > 0 ? clockMs : 0)
        return ((left + 999) / 1000) * 1000
    }

    /// True when `displayClockMs` shows the remaining time (the "left" hint).
    public static func isCountingDown(_ clockMs: Int64, _ halfMs: Int64, _ countDown: Bool) -> Bool {
        countDown && halfMs > 0 && clockMs < halfMs
    }

    /// "+" + mmss(ms), used for the Stoppage display.
    public static func plusMmss(_ ms: Int64) -> String { "+" + mmss(ms) }

    /// "--" for nil; otherwise the value with `decimals` digits after the point, rounded as
    /// printf does (exact binary value, ties half to even). `decimals < 0` uses 0 (Garmin
    /// "%.0f"). NaN and infinity give "--" (logged at debug). A negative value that rounds to
    /// zero keeps its sign ("-0", "-0.0"), as printf.
    public static func metric(_ v: Double?, decimals: Int, log: Logger? = nil) -> String {
        guard let d = v else { return noValue }
        if d.isNaN || d.isInfinite {
            log?.d(tag, "metric: non-finite value \(d)")
            return noValue
        }
        let scale = decimals < 0 ? 0 : decimals
        return String(format: "%.*f", Int32(scale), d)
    }

    /// Integer overload: decimals <= 0 prints the value exactly.
    public static func metric(_ v: Int?, decimals: Int, log: Logger? = nil) -> String {
        guard let v else { return noValue }
        if decimals <= 0 { return v.description }
        return metric(Double(v), decimals: decimals, log: log)
    }

    /// `Int64` overload: decimals <= 0 prints the value exactly.
    public static func metric(_ v: Int64?, decimals: Int, log: Logger? = nil) -> String {
        guard let v else { return noValue }
        if decimals <= 0 { return v.description }
        return metric(Double(v), decimals: decimals, log: log)
    }

    /// Summary score line (Req 7.3, 7.4). home/away nil means score tracking off;
    /// penHome/penAway nil means no Shootout. A side counts only when both of its values are
    /// non-nil. ASCII "-" only.
    public static func scoreLine(_ home: Int?, _ away: Int?, _ penHome: Int?, _ penAway: Int?) -> String? {
        var pens: String?
        if let ph = penHome, let pa = penAway { pens = "\(ph)-\(pa)" }
        if let h = home, let a = away {
            let score = "\(h)-\(a)"
            guard let pens else { return score }
            return "\(score) (\(pens) pen)"
        }
        guard let pens else { return nil }
        return "Pens \(pens)"
    }

    private static func pad2(_ n: Int64) -> String { n < 10 ? "0\(n)" : "\(n)" }
}
