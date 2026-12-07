import XCTest
@testable import FutbolCore

final class FutbolCoreTests: XCTestCase {
    func testVersionIsSemantic() {
        let parts = FutbolCore.version.split(separator: ".")
        XCTAssertEqual(parts.count, 3)
        XCTAssertTrue(parts.allSatisfy { Int($0) != nil })
    }
}
