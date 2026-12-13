import Foundation
import FutbolCore
/// One reply to the watch (phase 9 plan, D7). Its `payload` is exactly what `WatchSync` accepts:
/// `["ack": id]` or `["reject": id, "reason": text]`, String values only.
enum Reply: Equatable, Hashable, Sendable {
    case ack(String)
    case reject(String, reason: String)
    var id: String {
        switch self {
        case .ack(let id), .reject(let id, _): return id
        }
    }
    var payload: [String: String] {
        switch self {
        case .ack(let id): return [PhoneContract.ack: id]
        case .reject(let id, let reason): return [PhoneContract.reject: id, PhoneContract.reason: MatchIntake.reason(reason)]
        }
    }
    /// "ack" or "reject" and the id: one reply per key is queued or in flight at a time.
    var key: String {
        switch self {
        case .ack(let id): return "ack \(id)"
        case .reject(let id, _): return "reject \(id)"
        }
    }
    /// The key of a finished transfer's `userInfo`, or nil when it is not one of ours.
    static func key(of payload: [String: String]) -> String? {
        if Set(payload.keys) == [PhoneContract.ack], let id = payload[PhoneContract.ack] { return "ack \(id)" }
        if Set(payload.keys) == [PhoneContract.reject, PhoneContract.reason], let id = payload[PhoneContract.reject] {
            return "reject \(id)"
        }
        return nil
    }
}
/// The error of a finished `WCSessionUserInfoTransfer`, copied as plain values by the adapter.
struct TransferError: Equatable, Sendable {
    var domain: String
    var code: Int
    static let wcErrorDomain = "WCErrorDomain"
    /// `WCError.watchAppNotInstalled` (S7: seen while the paired state settles).
    static let watchAppNotInstalled = 7006
    var isWatchAppNotInstalled: Bool { domain == Self.wcErrorDomain && code == Self.watchAppNotInstalled }
}
/// The reply queue (phase 9 plan, D7; spike S7). Replies wait in memory until the session
/// `isActivated && isPaired && isWatchAppInstalled`, then go out with `transferUserInfo`. A
/// transfer that finishes with `WCErrorDomain` 7006 is queued again, at most `maxAttempts`
/// sends in all; when the watch state changed while it was in flight (so the flush of that
/// change has already passed), the queue flushes again after `retryMs`. The queue is not
/// persisted: a lost reply is recovered by the watch's own re-send, which takes the intake's
/// duplicate path.
@MainActor
final class PendingReplies {
    static let tag = "Replies"
    static let maxAttempts = 4
    static let retryMs: Int64 = 2000
    private struct Entry {
        var reply: Reply
        var attempts: Int
        var sentAtGeneration: Int
    }
    private let session: PhoneSessionLike
    private let scheduler: Scheduling
    private let log: Logger
    private var queued: [Entry] = []
    private var inFlight: [String: Entry] = [:]
    /// Counts `watchStateChanged()` calls.
    private var generation = 0
    private var retryScheduled = false
    init(session: PhoneSessionLike, scheduler: Scheduling, log: Logger) {
        self.session = session
        self.scheduler = scheduler
        self.log = log
    }
    /// Replies waiting for the session, in order.
    var waiting: [Reply] { queued.map(\.reply) }
    /// Replies sent and not finished yet.
    var outstanding: Int { inFlight.count }
    var ready: Bool { session.isActivated && session.isPaired && session.isWatchAppInstalled }
    /// Queues `reply` unless the same kind for the same id is already queued or in flight.
    func enqueue(_ reply: Reply) {
        let key = reply.key
        if inFlight[key] != nil || queued.contains(where: { $0.reply.key == key }) { return }
        queued.append(Entry(reply: reply, attempts: 0, sentAtGeneration: generation))
    }
    /// Sends every queued reply when the session is ready.
    func flush() {
        guard !queued.isEmpty else { return }
        guard ready else {
            log.d(Self.tag, "\(queued.count) reply(s) held: watch not ready")
            return
        }
        let batch = queued
        queued = []
        for var e in batch {
            e.attempts += 1
            e.sentAtGeneration = generation
            inFlight[e.reply.key] = e
            session.transferUserInfo(e.reply.payload)
        }
    }
    /// `sessionWatchStateDidChange`: flush now.
    func watchStateChanged() {
        generation += 1
        flush()
    }
    /// A finished `transferUserInfo`. 7006 queues the reply again (at most `maxAttempts` sends);
    /// any other error drops it (the watch re-sends the record).
    func transferFinished(_ payload: [String: String], error: TransferError?) {
        guard let key = Reply.key(of: payload), let e = inFlight.removeValue(forKey: key) else { return }
        guard let error else { return }
        let short = e.reply.id.prefix(8)
        guard error.isWatchAppNotInstalled else {
            log.w(Self.tag, "reply \(short) failed: \(error.domain) \(error.code)")
            return
        }
        guard e.attempts < Self.maxAttempts else {
            log.w(Self.tag, "reply \(short) dropped after \(e.attempts) attempts: 7006")
            return
        }
        log.i(Self.tag, "reply \(short) queued again: 7006")
        if !queued.contains(where: { $0.reply.key == key }) { queued.append(e) }
        if e.sentAtGeneration != generation { scheduleRetry() }
    }
    private func scheduleRetry() {
        if retryScheduled { return }
        retryScheduled = true
        scheduler.after(Self.retryMs) { [weak self] in
            guard let self else { return }
            self.retryScheduled = false
            self.flush()
        }
    }
}
