import Foundation
import FutbolCore
/// The match list and detail read models (task 9.2, phase 9 plan D10; Android
/// `MatchListScreen.kt` `scoreText`/`dateText` and `MatchDetailScreen.kt`). No Health status
/// on iOS: the phone app has no HealthKit access.
enum ListModel {
    struct Row: Equatable, Sendable, Identifiable {
        var id: String
        /// "2-1", "2-2 (4-3 pen)", "Pens 4-3", or "Full time" with the score off.
        var scoreText: String
        /// The row's first line, score line and Playing Time: "2-1 · Play 83:00" (Requirement 10.1).
        var rowText: String
        var dateText: String
        /// Shown as `Strings.text("ImportedFromGarmin")` under the score.
        var imported: Bool
        /// Accessibility identifier `futbol.row.<id>` (the full id: every fixture id starts with
        /// the same 8 characters, so a prefix is not unique when several records are seeded).
        var accessibilityId: String { "futbol.row.\(id)" }
    }

    /// Score line of a stored Match, exactly as Android `scoreText` (review finding 5).
    static func scoreText(_ r: MatchRecord) -> String {
        Format.scoreLine(r.score?.home, r.score?.away, r.shootout?.home, r.shootout?.away) ?? Strings.text("FullTime")
    }

    /// Playing Time of the whole Match as the Summary's Play row shows it: "Play 83:00"
    /// (Requirement 10.1), exactly as Android `playText`.
    static func playText(_ r: MatchRecord) -> String {
        Strings.text("SumPlay") + " " + Format.mmss(r.totals.playingMs)
    }

    /// The list row's first line, exactly as Android `rowText`: "2-1 · Play 83:00".
    static func rowText(_ r: MatchRecord) -> String {
        scoreText(r) + " \u{00B7} " + playText(r)
    }

    /// Medium date, short time of the kickoff epoch in `locale` and `timeZone`.
    static func dateText(_ epochMs: Int64, locale: Locale = .current, timeZone: TimeZone = .current) -> String {
        let f = DateFormatter()
        f.locale = locale
        f.timeZone = timeZone
        f.dateStyle = .medium
        f.timeStyle = .short
        return f.string(from: Date(timeIntervalSince1970: Double(epochMs) / 1000))
    }

    /// Rows newest first by `startEpochMs`; equal starts by id, so the order is stable.
    static func rows(_ records: [MatchRecord], date: (Int64) -> String = { dateText($0) }) -> [Row] {
        records
            .sorted { $0.startEpochMs != $1.startEpochMs ? $0.startEpochMs > $1.startEpochMs : $0.id < $1.id }
            .map {
                Row(id: $0.id, scoreText: scoreText($0), rowText: rowText($0), dateText: date($0.startEpochMs), imported: $0.importRef != nil)
            }
    }

    @MainActor static func rows(_ store: MatchStore, date: (Int64) -> String = { dateText($0) }) -> [Row] {
        rows(store.records(), date: date)
    }

    /// Delete from the list only (the detail has no delete): removes the one stored record.
    @MainActor @discardableResult static func delete(_ id: String, _ store: MatchStore) -> Bool {
        store.delete(id)
    }
}

/// One stored Match for the detail screen: score and date as in the list, the Summary pages of
/// `SummaryModel.fromRecord` (task 9.2a) and the route section (canvas or "No route").
struct DetailModel: Equatable, Sendable {
    var id: String
    var scoreText: String
    var dateText: String
    var imported: Bool
    var summary: SummaryModel
    var route: [RoutePoint]
    /// Nil when the record has a route; else the placeholder `Strings.text("NoRoute")`.
    var noRouteText: String? { route.isEmpty ? Strings.text("NoRoute") : nil }

    static func of(_ r: MatchRecord, units: UnitSystem = .metric, date: (Int64) -> String = { ListModel.dateText($0) }) -> DetailModel {
        DetailModel(
            id: r.id, scoreText: ListModel.scoreText(r), dateText: date(r.startEpochMs), imported: r.importRef != nil,
            summary: SummaryModel.fromRecord(r, distUnits: units, speedUnits: units), route: r.route
        )
    }

    /// Statute units where the region uses miles (US, Liberia, Myanmar), as Android `localeUnits`.
    static func units(regionCode: String?) -> UnitSystem {
        ["US", "LR", "MM"].contains(regionCode ?? "") ? .statute : .metric
    }
}
