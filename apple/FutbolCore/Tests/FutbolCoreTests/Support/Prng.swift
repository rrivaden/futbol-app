import Foundation

/// Seeded pseudo-random generator for property tests, ported from garmin/test/Prng.mc so a seed
/// gives the same sequence on every platform.
///
/// A class, so a generator passed to a helper advances for the caller too (as in Monkey C).
/// LCG: s' = (s * 1103515245 + 12345) mod 2^31 on an Int64 state (no overflow: s < 2^31, the
/// product < 2^62). The seed is masked to 31 bits. `next()` is in 0...2^31 - 1.
final class Prng {
    private var s: Int64

    init(_ seed: Int) {
        s = Int64(truncatingIfNeeded: seed) & 0x7FFF_FFFF
    }

    /// Next raw value in 0...2^31 - 1.
    func next() -> Int {
        s = (s &* 1_103_515_245 &+ 12345) % 2_147_483_648
        return Int(s)
    }

    /// Integer in lo...hi inclusive. Requires lo <= hi.
    /// Integer in lo...hi inclusive, in 32-bit wrapping arithmetic as the Monkey C Number:
    /// `lo + next() % (hi - lo + 1)`. Requires lo <= hi.
    func intIn(_ lo: Int, _ hi: Int) -> Int {
        let l = Int32(truncatingIfNeeded: lo)
        let span = Int32(truncatingIfNeeded: hi) &- l &+ 1
        return Int(l &+ Int32(truncatingIfNeeded: next()) % span)
    }

    func bool() -> Bool { next() % 2 == 0 }

    /// Random element of a non-empty array.
    func pick<T>(_ a: [T]) -> T { a[intIn(0, a.count - 1)] }
}
