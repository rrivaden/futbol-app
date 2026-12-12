import Foundation

/// Seeded pseudo-random generator for property tests, ported from garmin/test/Prng.mc so a seed
/// gives the same sequence on every platform.
///
/// LCG: s' = (s * 1103515245 + 12345) mod 2^31 on an Int64 state (no overflow: s < 2^31, the
/// product < 2^62). The seed is masked to 31 bits. `next()` is in 0...2^31 - 1.
struct Prng {
    private var s: Int64

    init(_ seed: Int) {
        s = Int64(truncatingIfNeeded: seed) & 0x7FFF_FFFF
    }

    /// Next raw value in 0...2^31 - 1.
    mutating func next() -> Int {
        s = (s &* 1_103_515_245 &+ 12345) % 2_147_483_648
        return Int(s)
    }

    /// Integer in lo...hi inclusive. Requires lo <= hi.
    mutating func intIn(_ lo: Int, _ hi: Int) -> Int { lo + next() % (hi - lo + 1) }

    mutating func bool() -> Bool { next() % 2 == 0 }

    /// Random element of a non-empty array.
    mutating func pick<T>(_ a: [T]) -> T { a[intIn(0, a.count - 1)] }
}
