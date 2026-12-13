// Task 9.2: route geometry for the detail's route Canvas (phase 9 plan D10). Port of the
// projection checks of android/phone/src/test/kotlin/futbol/phone/ui/MatchScreensTest.kt
// (`projectionIsNorthUpAndFits`) plus aspect, one point and the scale bar.
import FutbolCore
import XCTest
@testable import FutbolPhone

final class RouteProjectionTests: XCTestCase {
    private func pt(_ lat: Double, _ lon: Double) -> RoutePoint {
        RoutePoint(epochMs: 0, lat: lat, lon: lon, accuracyM: nil, speedMps: nil)
    }
    // About 111 m north, then about 73 m east at 48.85 N.
    private lazy var route = [pt(48.8500, 2.3500), pt(48.8510, 2.3500), pt(48.8510, 2.3510)]

    func testNorthUpEastRightAndFits() throws {
        let p = try XCTUnwrap(RouteProjection.project(route, w: 300, h: 200, pad: 10))
        XCTAssertLessThan(p.points[1].y, p.points[0].y) // north is up
        XCTAssertGreaterThan(p.points[2].x, p.points[1].x) // east is right
        for q in p.points {
            XCTAssertTrue((9.9...290.1).contains(q.x) && (9.9...190.1).contains(q.y), "\(q)")
        }
    }

    func testAspectKept() throws {
        let p = try XCTUnwrap(RouteProjection.project(route, w: 300, h: 200, pad: 10))
        let dx = p.points[2].x - p.points[1].x
        let dy = p.points[0].y - p.points[1].y
        // Same metres per point on both axes: the drawn ratio equals the ground ratio.
        let groundX = 0.001 * Double.pi / 180 * RouteProjection.earthRadiusM * cos(48.85 * Double.pi / 180)
        let groundY = 0.001 * Double.pi / 180 * RouteProjection.earthRadiusM
        XCTAssertEqual(dx / dy, groundX / groundY, accuracy: 1e-3)
        XCTAssertEqual(dy * p.metresPerPx, groundY, accuracy: 0.01)
        // The longer side (north-south, 111 m) fills the 180-point height.
        XCTAssertEqual(dy, 180, accuracy: 1e-6)
    }

    func testOnePointIsCentred() throws {
        let p = try XCTUnwrap(RouteProjection.project([pt(40, -3)], w: 100, h: 80, pad: 8))
        XCTAssertEqual(p.points, [RouteProjection.Point(x: 50, y: 40)])
        XCTAssertGreaterThan(p.metresPerPx, 0)
    }

    func testEmptyRouteIsTheNoRouteState() {
        XCTAssertNil(RouteProjection.project([], w: 300, h: 200, pad: 10))
        XCTAssertNil(RouteProjection.project(route, w: 20, h: 200, pad: 10))
    }

    func testScaleBar() {
        XCTAssertEqual(RouteProjection.niceLength(73), 50)
        XCTAssertEqual(RouteProjection.niceLength(20), 20)
        XCTAssertEqual(RouteProjection.niceLength(29.9), 20)
        XCTAssertEqual(RouteProjection.niceLength(0.4), 1)
        XCTAssertEqual(RouteProjection.niceLength(1000), 1000)
        XCTAssertEqual(RouteProjection.lengthText(1000), "1 km")
        XCTAssertEqual(RouteProjection.lengthText(20), "20 m")
        // 0.25 m per point on a 320-point canvas: a quarter is 20 m, drawn 80 points long.
        let bar = RouteProjection.scaleBar(RouteProjection.Projected(points: [], metresPerPx: 0.25), w: 320)
        XCTAssertEqual(bar, RouteProjection.ScaleBar(lengthM: 20, px: 80, text: "20 m"))
    }
}
