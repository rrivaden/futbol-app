import Dispatch
import Foundation

/// Debug check that a Core entry point runs on the main thread (design "Threading and the
/// tick"). Release builds do not check.
enum MainThread {
    static func check(_ what: StaticString = #function) {
        #if DEBUG
        dispatchPrecondition(condition: .onQueue(.main))
        #endif
    }
}
