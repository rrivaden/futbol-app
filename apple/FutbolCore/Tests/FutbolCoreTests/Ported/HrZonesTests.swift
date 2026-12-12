// Port of the Garmin test, translated to Swift from the Android_Core port (android/core/src/test/kotlin/futbol/core/HrZonesTest.kt).
import Foundation
import XCTest
@testable import FutbolCore



// Port of garmin/test/HrZonesTest.mc (task 3.6), plus fromMaxHr examples pinned by the
// hr-zones-max-hr-01 vector in shared/vectors/periods-format.json (design Property 5).
final class HrZonesTests: XCTestCase {
        func testHrZonesExamples() {
        var zones = [100, 120, 140, 160, 180, 200]
        var hrs = [99, 100, 110, 120, 121, 140, 159, 160, 180, 181, 200, 230]
        var expected = [nil, 1, 1, 1, 2, 2, 3, 3, 4, 5, 5, 5]
        hrs.forEachIndexed { i, hr in assertEquals(expected[i], HrZones.zoneFor(hr, zones), "hr \(ks(hr))") }
    }

        func testHrZonesNullAndInvalid() {
        var zones = [100, 120, 140, 160, 180, 200]
        assertNull(HrZones.zoneFor(nil, zones))
        assertNull(HrZones.zoneFor(150, nil))
        assertNull(HrZones.zoneFor(150, [100, 120, 140, 160, 180]))
        assertNull(HrZones.zoneFor(150, [100, 120, 140, 160, 180, 200, 220]))
        assertNull(HrZones.zoneFor(150, [100, 140, 120, 160, 180, 200]))
        // Equal neighbours are accepted; a boundary hr takes the lowest zone.
        assertEquals(1, HrZones.zoneFor(120, [100, 120, 120, 160, 180, 200]))
    }

        func testFromMaxHrVectorBounds() {
        assertEquals([50, 60, 70, 80, 90, 100], HrZones.fromMaxHr(100))
        assertEquals([93, 111, 130, 148, 167, 185], HrZones.fromMaxHr(185))
        assertEquals([115, 138, 161, 184, 207, 230], HrZones.fromMaxHr(230))
        var z185 = HrZones.fromMaxHr(185)
        assertNull(HrZones.zoneFor(92, z185))
        assertEquals(1, HrZones.zoneFor(111, z185))
        assertEquals(2, HrZones.zoneFor(112, z185))
        assertEquals(5, HrZones.zoneFor(186, z185))
    }

        func testFromMaxHrOutsideSettingRange() {
        assertNull(HrZones.fromMaxHr(99))
        assertNull(HrZones.fromMaxHr(231))
        assertNull(HrZones.fromMaxHr(0))
    }
}
