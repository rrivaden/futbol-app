import XCTest
@testable import FutbolPhone

/// Placeholder: the `PhoneSync` and storage tests arrive in task 9. Hosted in
/// the iOS_Companion (TEST_HOST).
final class FutbolPhoneTests: XCTestCase {
    func testHostAppModuleLoads() {
        XCTAssertEqual(String(describing: FutbolPhoneApp.self), "FutbolPhoneApp")
    }
}
