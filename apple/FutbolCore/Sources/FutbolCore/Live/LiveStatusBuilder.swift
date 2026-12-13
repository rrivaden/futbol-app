import Foundation

/// Builds a `LiveStatus` from the read model and the `DataPageModel` inputs (design "Live match
/// view", Requirement 19.7). `playingMs` is the Match total Playing Time (0 outside a session);
/// `onPitch` is false only in the Sideline (paused); `distanceM` and `hr` come from the last
/// tick's metrics as on the Data Page, and a value outside the Live_Status limits becomes nil
/// ("--"), so the built status always passes `LiveStatusCodec`. `seq` comes from `LiveScheduler`.
/// Port of android/core/src/main/kotlin/futbol/core/live/LiveStatusBuilder.kt.
public enum LiveStatusBuilder {
    public static func build(_ c: MatchController, _ settings: SettingsModel, seq: Int64) -> LiveStatus {
        let s = c.snapshot()
        let scoreOn = c.scoreEnabled()
        let dist = s.distanceM.flatMap { $0.isFinite && $0 >= 0 && $0 <= LiveStatus.distanceMaxM ? $0 : nil }
        let hr = s.hr.flatMap { (LiveStatus.hrMin...LiveStatus.hrMax).contains($0) ? $0 : nil }
        return LiveStatus(
            seq, c.getState(), c.getPeriod(), c.clockMs(), c.clockRunning(), settings.clockDown(),
            c.periodLengthMs(), c.stoppageMs(),
            scoreOn ? c.homeScore() : nil, scoreOn ? c.awayScore() : nil,
            c.totalPlayingMs() ?? 0, c.getState() != .paused, dist, hr
        )
    }
}
