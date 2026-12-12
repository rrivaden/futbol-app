import FutbolCore
import XCTest
@testable import FutbolWatch

final class WatchLogTests: XCTestCase {
    func testLinesReachTheSinkWithTheirLevel() {
        let lines = LogLines()
        let log = lines.logger()
        log.e("T", "one")
        log.w("T", "two")
        log.i("T", "three")
        log.d("T", "four")
        XCTAssertEqual(lines.all, ["E/T: one", "W/T: two", "I/T: three", "D/T: four"])
    }
}
