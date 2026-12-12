import XCTest
@testable import FutbolWatch

/// Placeholder: the adapter tests (fake HealthKit and location wrappers) and the
/// HKWorkout read-back test arrive in task 8. Hosted in the Watch_App
/// (TEST_HOST), so it reaches the app module and, through it, FutbolCore.
final class FutbolWatchTests: XCTestCase {
    func testHostAppModuleLoads() {
        XCTAssertEqual(String(describing: FutbolWatchApp.self), "FutbolWatchApp")
    }
}
