import Foundation
import HealthKit

/// `HKLiveWorkoutBuilderDelegate` that copies the builder statistics into `HKMetrics` (design
/// `HKMetrics` row): latest HR with its date, HR average and maximum, active and basal energy
/// sums, the `distanceWalkingRunning` sum and the builder's `elapsedTime`. The callback runs on
/// a HealthKit queue; the values are posted to the main actor.
final class HKBuilderDelegateShim: NSObject, HKLiveWorkoutBuilderDelegate, @unchecked Sendable {
    private let metrics: HKMetrics

    init(metrics: HKMetrics) {
        self.metrics = metrics
    }

    struct Values: Sendable {
        var hr: Double?
        var hrEpochMs: Int64?
        var avgHr: Double?
        var maxHr: Double?
        var activeKcal: Double?
        var basalKcal: Double?
        var distanceM: Double?
        var elapsedS: Double
    }

    func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        let bpm = HKUnit.count().unitDivided(by: .minute())
        var v = Values(elapsedS: workoutBuilder.elapsedTime)
        for type in collectedTypes {
            guard let q = type as? HKQuantityType, let st = workoutBuilder.statistics(for: q) else { continue }
            switch q {
            case HKQuantityType(.heartRate):
                v.hr = st.mostRecentQuantity()?.doubleValue(for: bpm)
                if let end = st.mostRecentQuantityDateInterval()?.end {
                    v.hrEpochMs = Int64((end.timeIntervalSince1970 * 1000).rounded())
                }
                v.avgHr = st.averageQuantity()?.doubleValue(for: bpm)
                v.maxHr = st.maximumQuantity()?.doubleValue(for: bpm)
            case HKQuantityType(.activeEnergyBurned):
                v.activeKcal = st.sumQuantity()?.doubleValue(for: .kilocalorie())
            case HKQuantityType(.basalEnergyBurned):
                v.basalKcal = st.sumQuantity()?.doubleValue(for: .kilocalorie())
            case HKQuantityType(.distanceWalkingRunning):
                v.distanceM = st.sumQuantity()?.doubleValue(for: .meter())
            default:
                break
            }
        }
        let values = v
        DispatchQueue.main.async { [metrics] in
            MainActor.assumeIsolated {
                if let hr = values.hr { metrics.heartRate(hr, epochMs: values.hrEpochMs ?? 0) }
                if values.avgHr != nil || values.maxHr != nil {
                    metrics.heartRateStats(average: values.avgHr, maximum: values.maxHr)
                }
                if let a = values.activeKcal { metrics.activeEnergy(a) }
                if let b = values.basalKcal { metrics.basalEnergy(b) }
                if let d = values.distanceM { metrics.distance(d) }
                metrics.builderElapsed(values.elapsedS)
            }
        }
    }

    func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}
}
