// Task 9.30: pitch outline, cell placement and colour ramp of the Heat_Map canvas (Android
// `heatmap/HeatMapCanvas.kt`: `pitch`, the cell loop and `heatColor`).
import FutbolCore
import XCTest
@testable import FutbolPhone
final class PitchGeometryTests: XCTestCase {
    private func grid(_ cells: [(row: Int, col: Int, count: Int)], width: Int64 = 3000, height: Int64 = 2000) -> HeatMapModel.Grid {
        var counts = Array(repeating: Array(repeating: 0, count: HeatMap.cols), count: HeatMap.rows)
        for c in cells { counts[c.row][c.col] = c.count }
        let mx = counts.flatMap { $0 }.max() ?? 0
        let intensity = counts.map { $0.map { mx == 0 ? 0 : $0 * 255 / mx } }
        return HeatMapModel.Grid(cos: 1_000_000_000, sin: 0, uMin: 0, vMin: 0, width: width, height: height,
                                 counts: counts, max: mx, intensity: intensity)
    }
    func testPitchIsCentred105By68WithMargin() {
        // 400 x 300: margin 12, k = min(376/105, 276/68) = 3.5809..., width-limited.
        let p = PitchGeometry.pitch(w: 400, h: 300)
        let k = 376.0 / 105
        XCTAssertEqual(p.outline.w, 376, accuracy: 1e-9)
        XCTAssertEqual(p.outline.h, 68 * k, accuracy: 1e-9)
        XCTAssertEqual(p.outline.x, 12, accuracy: 1e-9)
        XCTAssertEqual(p.outline.y, (300 - 68 * k) / 2, accuracy: 1e-9)
        XCTAssertEqual(p.outline.w / p.outline.h, 105.0 / 68, accuracy: 1e-9)
        XCTAssertEqual(p.centreX, 200, accuracy: 1e-9)
        XCTAssertEqual(p.centreY, 150, accuracy: 1e-9)
        XCTAssertEqual(p.halfway, PitchGeometry.Line(x1: 200, y1: p.outline.y, x2: 200, y2: p.outline.y + p.outline.h))
        XCTAssertEqual(p.circleRadius, 9.15 * k, accuracy: 1e-9)
    }
    func testPenaltyAreasOnTheGoalLinesAndCentred() {
        // Height-limited: 600 x 200, margin 8, k = min(584/105, 184/68) = 184/68.
        let p = PitchGeometry.pitch(w: 600, h: 200)
        let k = 184.0 / 68
        XCTAssertEqual(p.outline.h, 184, accuracy: 1e-9)
        XCTAssertEqual(p.outline.y, 8, accuracy: 1e-9)
        XCTAssertEqual(p.leftBox.x, p.outline.x, accuracy: 1e-9)
        XCTAssertEqual(p.rightBox.x + p.rightBox.w, p.outline.x + p.outline.w, accuracy: 1e-9)
        for b in [p.leftBox, p.rightBox] {
            XCTAssertEqual(b.w, 16.5 * k, accuracy: 1e-9)
            XCTAssertEqual(b.h, 40.32 * k, accuracy: 1e-9)
            XCTAssertEqual(b.y + b.h / 2, 100, accuracy: 1e-9)
        }
    }
    func testCellsSkipZeroAndRowZeroIsAtTheBottom() {
        let g = grid([(0, 0, 4), (15, 23, 2), (7, 5, 1)])
        let cells = PitchGeometry.cells(g, w: 240, h: 160) // 10 x 10 cells
        XCTAssertEqual(cells.count, 3)
        XCTAssertEqual(cells[0], .init(rect: .init(x: 0, y: 150, w: 10, h: 10), intensity: 255))
        XCTAssertEqual(cells[1], .init(rect: .init(x: 50, y: 80, w: 10, h: 10), intensity: 63))
        XCTAssertEqual(cells[2], .init(rect: .init(x: 230, y: 0, w: 10, h: 10), intensity: 127))
        XCTAssertTrue(PitchGeometry.cells(grid([]), w: 240, h: 160).isEmpty)
    }
    func testAspectRatioFollowsTheFrameClamped() {
        XCTAssertEqual(PitchGeometry.aspectRatio(grid([], width: 3000, height: 2000)), 1.5, accuracy: 1e-9)
        XCTAssertEqual(PitchGeometry.aspectRatio(grid([], width: 1000, height: 4000)), 0.5)
        XCTAssertEqual(PitchGeometry.aspectRatio(grid([], width: 9000, height: 1000)), 3)
    }
    func testColourRampEndsAndAlpha() {
        func rgba(_ role: Theme.Role, _ a: Double) -> HeatColor.RGBA {
            let v = role.rgb
            return .init(r: Double((v >> 16) & 0xff) / 255, g: Double((v >> 8) & 0xff) / 255, b: Double(v & 0xff) / 255, a: a)
        }
        func near(_ x: HeatColor.RGBA, _ y: HeatColor.RGBA, line: UInt = #line) {
            for (p, q) in [(x.r, y.r), (x.g, y.g), (x.b, y.b), (x.a, y.a)] {
                XCTAssertEqual(p, q, accuracy: 1e-9, "\(x) vs \(y)", line: line)
            }
        }
        near(HeatColor.of(0), rgba(.zone2, 0.35))
        near(HeatColor.of(255), rgba(.zone5, 0.95))
        let mid = HeatColor.of(128) // t just above 0.5: zone4 side
        let z4 = rgba(.zone4, 0)
        XCTAssertEqual(mid.r, z4.r, accuracy: 0.01)
        XCTAssertEqual(mid.g, z4.g, accuracy: 0.01)
        XCTAssertEqual(mid.b, z4.b, accuracy: 0.01)
        XCTAssertEqual(HeatColor.of(300), HeatColor.of(255), "clamped")
        var lastA = 0.0
        for i in stride(from: 1, through: 255, by: 17) {
            let a = HeatColor.of(i).a
            XCTAssertGreaterThan(a, lastA)
            lastA = a
        }
    }
}
