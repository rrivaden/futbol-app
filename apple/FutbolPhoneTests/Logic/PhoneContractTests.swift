import XCTest
@testable import FutbolPhone

final class PhoneContractTests: XCTestCase {
    func testReplyKeysAndLimitsMatchTheDesign() {
        XCTAssertEqual([PhoneContract.ack, PhoneContract.reject, PhoneContract.reason], ["ack", "reject", "reason"])
        XCTAssertEqual(PhoneContract.maxRecordBytes, 4_194_304)
        XCTAssertEqual(PhoneContract.maxFitBytes, 8_388_608)
    }
}
