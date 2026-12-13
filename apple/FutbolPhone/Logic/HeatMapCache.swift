import Foundation
import FutbolCore
/// One Heat_Map selector entry (task 9.30; Android `heatmap/HeatMapSelector.kt`): `key` 0 is the
/// whole Match, otherwise the Period number; `label` is the text shown on the segment.
struct HeatMapOption: Equatable, Sendable {
    let key: Int
    let label: String
    var selection: HeatMap.Selection { key == 0 ? .whole : .period(key) }
}
enum HeatMapOptions {
    /// "Whole match" and the record's Periods in order, named by `Labels.periodName` (Requirement 20.3).
    static func of(_ record: MatchRecord) -> [HeatMapOption] {
        [HeatMapOption(key: 0, label: PhoneText.wholeMatch)]
            + record.periods.map(\.period).sorted()
            .map { HeatMapOption(key: $0, label: Labels.periodName($0, record.settings.numPeriods)) }
    }
    /// `selected` when the record has that option, otherwise 0 (the whole Match).
    static func valid(_ selected: Int, in options: [HeatMapOption]) -> Int {
        options.contains { $0.key == selected } ? selected : 0
    }
}
/// Computes `HeatMap.compute` off the main actor, once per record and selection (task 9.30;
/// Android `heatmap/HeatMapCache.kt`). The key holds the record itself, so a re-imported Match
/// with the same id but other data is computed again. Concurrent requests for one key share
/// one computation. At most `capacity` models are kept, least recently used first out.
@MainActor
final class HeatMapCache {
    private struct Key: Equatable {
        let id: String
        let selection: HeatMap.Selection
        let record: MatchRecord
    }
    typealias Compute = @Sendable (MatchRecord, HeatMap.Selection) -> HeatMapModel
    static let shared = HeatMapCache()
    private let capacity: Int
    private let compute: Compute
    /// Most recently used last.
    private var models: [(key: Key, model: HeatMapModel)] = []
    private var inFlight: [(key: Key, task: Task<HeatMapModel, Never>)] = []
    /// Number of `compute` calls so far (tests).
    private(set) var computed = 0
    init(capacity: Int = 32, compute: @escaping Compute = { HeatMap.compute($0, $1) }) {
        self.capacity = max(1, capacity)
        self.compute = compute
    }
    /// The cached model, or nil when it was not computed yet.
    func peek(_ record: MatchRecord, _ selection: HeatMap.Selection) -> HeatMapModel? {
        let key = Key(id: record.id, selection: selection, record: record)
        guard let i = models.firstIndex(where: { $0.key == key }) else { return nil }
        let entry = models.remove(at: i)
        models.append(entry)
        return entry.model
    }
    func get(_ record: MatchRecord, _ selection: HeatMap.Selection) async -> HeatMapModel {
        if let m = peek(record, selection) { return m }
        let key = Key(id: record.id, selection: selection, record: record)
        if let running = inFlight.first(where: { $0.key == key })?.task { return await running.value }
        let compute = self.compute
        computed += 1
        let task = Task.detached(priority: .userInitiated) { compute(record, selection) }
        inFlight.append((key, task))
        let model = await task.value
        inFlight.removeAll { $0.key == key }
        if !models.contains(where: { $0.key == key }) {
            models.append((key, model))
            if models.count > capacity { models.removeFirst(models.count - capacity) }
        }
        return model
    }
}
