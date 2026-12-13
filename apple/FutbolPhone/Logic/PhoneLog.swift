import Foundation
import FutbolCore
/// Log level of a `PhoneLog` line.
enum LogLevel: String, Sendable {
    case e = "E", w = "W", i = "I", d = "D"
}
/// The Core `Logger` of the iOS_Companion: lines "<level>/<tag>: <msg>" go to an injected sink.
/// `Platform/OSLogger.swift` maps the sink to `os.Logger`; tests collect the lines. Callers log
/// the first 8 characters of an id, sizes and rule names only (Requirement 15.4).
final class PhoneLog: Logger, Sendable {
    typealias Sink = @Sendable (LogLevel, String, String) -> Void
    private let sink: Sink
    init(_ sink: @escaping Sink) {
        self.sink = sink
    }
    func e(_ tag: String, _ msg: String) { sink(.e, tag, msg) }
    func w(_ tag: String, _ msg: String) { sink(.w, tag, msg) }
    func i(_ tag: String, _ msg: String) { sink(.i, tag, msg) }
    func d(_ tag: String, _ msg: String) { sink(.d, tag, msg) }
    static func line(_ level: LogLevel, _ tag: String, _ msg: String) -> String {
        "\(level.rawValue)/\(tag): \(msg)"
    }
}
