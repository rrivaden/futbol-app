// Port of the Garmin test, translated to Swift from the Android_Core port (android/core/src/test/kotlin/futbol/core/UnitsTest.kt).
import Foundation
import XCTest
@testable import FutbolCore



// Port of garmin/test/UnitsTest.mc (task 3.4 sanity checks).
final class UnitsTests: XCTestCase {
    private func near(_ a: Double?, _ b: Double) -> Bool { return a != nil && abs(a! - b) <= 1e-4 * abs(b) + 1e-6 }

        func testUnitsSanityTest() {
        assertTrue(near(Units.distance(1500.0, UnitSystem.metric), 1.5))
        assertTrue(near(Units.distance(1609.344, UnitSystem.statute), 1.0))
        assertTrue(near(Units.speed(10.0, UnitSystem.metric), 36.0))
        assertTrue(near(Units.speed(1.0, UnitSystem.statute), 2.2369363))
        assertTrue(near(Units.distance(0.0, UnitSystem.metric), 0.0))
        assertNull(Units.distance(nil, UnitSystem.metric))
        assertNull(Units.distance(nil, UnitSystem.statute))
        assertNull(Units.speed(nil, UnitSystem.metric))
        assertNull(Units.speed(nil, UnitSystem.statute))
    }
}
