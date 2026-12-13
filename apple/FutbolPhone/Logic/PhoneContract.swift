import Foundation

/// The wire constants the phone repeats from the watch (phase 9 plan, D3). There is no shared
/// source between the targets; `ContractTests` checks the watch's literals against these.
enum PhoneContract {
    static let ack = "ack"
    static let reject = "reject"
    static let reason = "reason"
    /// The only key of the watch's file metadata (`transferFile(url, metadata: ["id": id])`).
    static let fileId = "id"
    static let settingsPush = "settingsPush"
    static let settingsReport = "settingsReport"
    static let live = "live"
    static let maxRecordBytes = 4 * 1024 * 1024
    static let maxReasonChars = 200
    static let maxPayloadBytes = 1024
    static let maxLiveBytes = 4096
    static let maxFitBytes = 8 * 1024 * 1024
}
