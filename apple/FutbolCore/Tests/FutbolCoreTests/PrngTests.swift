// Port of garmin/test/PrngTest.mc: the LCG sequence is pinned so a seed gives the same values
// on every platform (values computed from s' = (s * 1103515245 + 12345) mod 2^31).
import XCTest
@testable import FutbolCore

final class PrngTests: XCTestCase {
    private func first(_ seed: Int, _ n: Int = 5) -> [Int] {
        let p = Prng(seed)
        return (0..<n).map { _ in p.next() }
    }

    func testFirstValuesPinned() {
        XCTAssertEqual(first(0), [12345, 1_406_932_606, 654_583_775, 1_449_466_924, 229_283_573])
        XCTAssertEqual(first(1), [1_103_527_590, 377_401_575, 662_824_084, 1_147_902_781, 2_035_015_474])
        XCTAssertEqual(first(12345), [1_406_932_606, 654_583_775, 1_449_466_924, 229_283_573, 1_109_335_178])
        XCTAssertEqual(first(42), [1_250_496_027, 1_116_302_264, 1_000_676_753, 1_668_674_806, 908_095_735])
    }

    func testSeedMaskedTo31Bits() {
        XCTAssertEqual(first(-1), first(Int(Int32.max)))
        XCTAssertEqual(first(Int(Int32.min)), first(0))
    }

    func testBoundedHelpersPinned() {
        let dice = Prng(7)
        XCTAssertEqual((0..<10).map { _ in dice.intIn(1, 6) }, [1, 4, 5, 4, 1, 2, 1, 4, 1, 4])
        let sym = Prng(1000)
        XCTAssertEqual((0..<10).map { _ in sym.intIn(-5, 5) }, [-2, -1, -3, 5, 5, -1, 4, -1, -4, 5])
        let b = Prng(99)
        XCTAssertEqual((0..<10).map { _ in b.bool() }, (0..<10).map { $0 % 2 == 0 })
    }

    func testIntInWrapsAt32BitsAsMonkeyC() {
        // hi - lo + 1 = 2^31 + 1 wraps to -2147483647; truncated % keeps the dividend's sign.
        let p = Prng(3)
        XCTAssertEqual((0..<4).map { _ in p.intIn(-1, Int(Int32.max)) }, [1_163_074_431, 465_823_160, 679_304_701, 544_774_494])
    }

    func testSameSeedSameSequenceAndSeedsDiffer() {
        XCTAssertEqual(first(42, 200), first(42, 200))
        XCTAssertNotEqual(first(1, 10), first(2, 10))
    }

    func testNextNonNegativeAndIntInWithinBounds() {
        for seed in [0, 1, -1, Int(Int32.min), Int(Int32.max), 12345] {
            let p = Prng(seed)
            for i in 0..<200 {
                let v = p.next()
                XCTAssertTrue(v >= 0 && v < 2_147_483_648, "seed=\(seed) step=\(i) gave \(v)")
            }
        }
        for (lo, hi) in [(0, 0), (0, 1), (-5, 5), (1, 40), (-100, -90), (0, 1_000_000)] {
            for seed in 1000..<1020 {
                let p = Prng(seed)
                for i in 0..<50 {
                    let v = p.intIn(lo, hi)
                    XCTAssertTrue(v >= lo && v <= hi, "intIn(\(lo),\(hi)) seed=\(seed) step=\(i) gave \(v)")
                }
            }
        }
    }

    func testIntInHitsBothEndsBoolAndPick() {
        let p = Prng(7)
        let seen = Set((0..<500).map { _ in p.intIn(1, 6) })
        XCTAssertTrue(seen.contains(1) && seen.contains(6), "seen=\(seen)")
        let q = Prng(99)
        let trues = (0..<200).filter { _ in q.bool() }.count
        XCTAssertTrue(trues >= 1 && trues <= 199, "trues=\(trues)")
        let items = ["a", "b", "c"]
        for _ in 0..<100 { XCTAssertTrue(items.contains(q.pick(items))) }
    }
}
