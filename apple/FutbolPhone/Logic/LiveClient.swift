import Foundation
import FutbolCore

/// iOS_Companion live client (phase 9 plan 9.29, D6, D8; Requirement 19). Port of Android
/// `live/LiveClient.kt`. Main actor only.
///
/// `start` (live screen shown with `scenePhase == .active`) resets the view and `lastSeq` and
/// sends `["live": "open"]`; `tick` (every second) sends `open` again every `leaseMs`; `stop`
/// (screen left or app no longer active) sends `["live": "close"]`. Messages go out only while
/// `isReachable` (`sendMessage` needs it). A status arrives as message data through
/// `PhoneSync.dispatch` and is decoded with `LiveStatusCodec`: `.rejected` is ignored with a W
/// log naming the rule, a `seq` not above `lastSeq` is ignored. After `LiveView.timeoutMs`
/// without a status the view is not connected and `lastSeq` goes back to 0, so a restarted
/// watch app (seq from 1 again) is shown. `time.nowMs()` is the monotonic clock. Logs carry
/// sizes and `seq` only, never status content (Requirement 15.4).
@MainActor
final class LiveClient {
    static let tag = "LiveClient"
    static let leaseMs: Int64 = 10_000
    static let open = "open"
    static let close = "close"

    private let session: PhoneSessionLike
    private let time: TimeSource
    private let log: Logger
    var units: UnitSystem
    /// Runs after every shown status.
    var onChange: (@MainActor () -> Void)?
    private(set) var isOpen = false
    private var nextOpenAt: Int64 = 0
    private(set) var lastSeq: Int64 = 0
    private var status: LiveStatus?
    private var receivedAt: Int64 = 0

    init(session: PhoneSessionLike, time: TimeSource, log: Logger, units: UnitSystem = .metric) {
        self.session = session
        self.time = time
        self.log = log
        self.units = units
    }

    func start() {
        if isOpen { return }
        isOpen = true
        if lastSeq != 0 { log.i(Self.tag, "lastSeq reset on open: \(lastSeq)") }
        lastSeq = 0
        status = nil
        send(Self.open)
        nextOpenAt = time.nowMs() + Self.leaseMs
    }

    func tick() {
        guard isOpen else { return }
        let now = time.nowMs()
        if now >= nextOpenAt {
            send(Self.open)
            nextOpenAt = now + Self.leaseMs
        }
        checkTimeout(now)
    }

    /// Logged by `stop` (live screen left or app no longer active), for the sync-e2e stream-stop
    /// check (task 9.33).
    static let closedLine = "Futbol.Live closed"
    func stop() {
        guard isOpen else { return }
        isOpen = false
        log.i(Self.tag, Self.closedLine)
        send(Self.close)
    }

    /// `PhoneSync` extension: takes all message data (Live_Status is the only message data the
    /// watch sends); a status while the screen is closed is dropped.
    func handle(_ m: WCIncoming) -> Bool {
        guard case .messageData(let bytes) = m else { return false }
        onStatus(bytes)
        return true
    }

    func onStatus(_ bytes: Data) {
        guard isOpen else { return }
        let s: LiveStatus
        switch LiveStatusCodec.decode(bytes) {
        case .rejected(let rule):
            log.w(Self.tag, "status ignored: \(rule), size \(bytes.count)")
            return
        case .ok(let st):
            s = st
        }
        let now = time.nowMs()
        checkTimeout(now)
        if s.seq <= lastSeq {
            log.d(Self.tag, "status ignored: seq \(s.seq) not above \(lastSeq)")
            return
        }
        status = s
        receivedAt = now
        lastSeq = s.seq
        onChange?()
    }

    func view() -> LiveViewModel {
        guard let s = status else { return LiveView.present(nil, 0, units) }
        return LiveView.present(s, time.nowMs() - receivedAt, units)
    }

    private func send(_ word: String) {
        guard session.isReachable else {
            log.i(Self.tag, "Futbol.Live \(word) skipped: not reachable")
            return
        }
        log.i(Self.tag, "Futbol.Live \(word) sent reachable=true")
        session.sendMessage([PhoneContract.live: word])
    }

    private func checkTimeout(_ now: Int64) {
        if status != nil && lastSeq != 0 && now - receivedAt >= LiveView.timeoutMs {
            log.i(Self.tag, "lastSeq reset after timeout: \(lastSeq)")
            lastSeq = 0
        }
    }
}
