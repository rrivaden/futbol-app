import Foundation

/// A failed property check, thrown so the run stops at the first failure as the Garmin and
/// Kotlin `fail` do. Test methods are `throws`; XCTest reports the message as the failure.
struct PropertyFailure: Error, CustomStringConvertible {
    let description: String
    init(_ message: String) { description = message }
}
