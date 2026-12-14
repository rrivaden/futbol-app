import Foundation
import FutbolCore

/// Plain input rules of the watchOS UI (design "Input on watchOS"), so the SwiftUI gestures only
/// forward values: taps clamped into the content area, the 0.8 s hold, vertical drags over
/// 30 pt and Digital Crown detents (1 detent = 1 page).
enum InputMapper {
    /// `LongPressGesture(minimumDuration:)` of the hold (new-platform value).
    static let holdSeconds = 0.8
    /// A press that ended as a tap after `seconds` (touch-down to the tap callback) is the
    /// hold when it lasted the hold time: the long-press timer can fire after the release when
    /// the main thread is late, and SwiftUI then reports the press as a tap (Mac acceptance
    /// cycle 4 of watch-ui-redesign). nil (no touch-down seen) is a tap. A press that moved
    /// `pressMovePoints` or more is a drag or swipe, never the hold.
    static func tapIsHold(pressedFor seconds: Double?, movedPoints: Double = 0) -> Bool {
        guard let seconds, seconds.isFinite else { return false }
        guard movedPoints.isFinite, movedPoints < pressMovePoints else { return false }
        return seconds >= holdSeconds
    }
    /// Movement that makes a press a drag: the drag gesture's minimum distance and the
    /// long press's default maximum distance (10 pt).
    static let pressMovePoints = 10.0
    /// Vertical drag distance that changes the page.
    static let dragPoints = 30.0

    /// A tap point in integer content-area pixels inside 0..<w, 0..<h, for `InputPolicy.onTap`.
    static func clamp(x: Double, y: Double, w: Double, h: Double) -> (x: Int, y: Int, w: Int, h: Int) {
        let iw = max(1, Int(w.isFinite ? w : 1))
        let ih = max(1, Int(h.isFinite ? h : 1))
        func c(_ v: Double, _ n: Int) -> Int {
            guard v.isFinite else { return 0 }
            return min(max(Int(v), 0), n - 1)
        }
        return (c(x, iw), c(y, ih), iw, ih)
    }

    /// A finished vertical drag: up (negative dy) is the next page, down the previous; nil when
    /// shorter than `dragPoints` or mostly horizontal.
    static func dragDirection(dx: Double, dy: Double) -> Int? {
        guard abs(dy) > dragPoints, abs(dy) >= abs(dx) else { return nil }
        return dy < 0 ? InputPolicy.swipeUp : InputPolicy.swipeDown
    }

    /// Digital Crown: page steps between two detent values (`.digitalCrownRotation` with
    /// detents); forward is the next page. One step per detent.
    static func crownSteps(from old: Double, to new: Double) -> [Int] {
        let d = Int(new.rounded()) - Int(old.rounded())
        if d == 0 { return [] }
        return Array(repeating: d > 0 ? InputPolicy.swipeUp : InputPolicy.swipeDown, count: abs(d))
    }
}
