// Port of the Garmin test, translated to Swift from the Android_Core port (android/core/src/test/kotlin/futbol/core/MatchClockSanityTest.kt).
import Foundation
import XCTest
@testable import FutbolCore



// Port of garmin/test/MatchClockSanityTest.mc (task 4.1).
final class MatchClockSanityTests: XCTestCase {
        func testMatchClockSanityTest() {
        var t = FakeTime(1000)
        var c = MatchClock(t)
        assertFalse(c.isRunning())
        assertEquals(Int64(0), c.valueMs())
        assertEquals(Int64(0), c.stoppageMs(1))
        c.start()
        t.advance(30000)
        assertTrue(c.isRunning())
        assertEquals(Int64(30000), c.valueMs())
        c.start() // repeated start keeps the running value
        t.advance(30000)
        assertEquals(Int64(60000), c.valueMs())
        assertEquals(Int64(0), c.stoppageMs(1))
        t.advance(5000)
        assertEquals(Int64(5000), c.stoppageMs(1))
        c.stop()
        t.advance(10000)
        assertFalse(c.isRunning())
        assertEquals(Int64(65000), c.valueMs())
        c.stop() // repeated stop changes nothing
        assertEquals(Int64(65000), c.valueMs())
        c.start() // continues from the frozen value (Req 6.8)
        assertEquals(Int64(65000), c.valueMs())
        t.advance(1000)
        assertEquals(Int64(66000), c.valueMs())
        assertEquals(Int64(6000), c.stoppageMs(1))
        assertEquals(Int64(0), c.stoppageMs(60))
        c.reset()
        assertFalse(c.isRunning())
        assertEquals(Int64(0), c.valueMs())
    }

    // Int64 ms: a value past the Garmin 32-bit Number range (about 24.8 days) does not wrap.
        func testMatchClockLongRange() {
        var t = FakeTime(Int64(3_000_000_000))
        var c = MatchClock(t)
        c.start()
        t.advance(Int64(2_500_000_000))
        assertEquals(Int64(2_500_000_000), c.valueMs())
        assertEquals(Int64(2_500_000_000) - 60 * Int64(60000), c.stoppageMs(60))
    }
}
