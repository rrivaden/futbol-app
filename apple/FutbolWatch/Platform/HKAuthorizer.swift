import HealthKit

/// HealthKit types of the Watch_App (S6): share and read workout, workout route, heart rate,
/// active energy, basal energy, distance walking/running.
enum HealthTypes {
    static var share: Set<HKSampleType> {
        [
            HKObjectType.workoutType(), HKSeriesType.workoutRoute(), HKQuantityType(.heartRate),
            HKQuantityType(.activeEnergyBurned), HKQuantityType(.basalEnergyBurned),
            HKQuantityType(.distanceWalkingRunning),
        ]
    }

    static var read: Set<HKObjectType> { Set(share.map { $0 as HKObjectType }) }
}

/// `HealthAuthorizing` on `HKHealthStore` (design "Start gate").
@MainActor
final class HKAuthorizer: HealthAuthorizing {
    private let store: HKHealthStore
    private let log: WatchLog

    init(store: HKHealthStore, log: WatchLog) {
        self.store = store
        self.log = log
    }

    func workoutStatus() -> HealthAuthStatus {
        switch store.authorizationStatus(for: HKObjectType.workoutType()) {
        case .sharingAuthorized: return .sharingAuthorized
        case .sharingDenied: return .sharingDenied
        case .notDetermined: return .notDetermined
        @unknown default: return .notDetermined
        }
    }

    func requestAuthorization() {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let log = self.log
        store.requestAuthorization(toShare: HealthTypes.share, read: HealthTypes.read) { ok, error in
            if !ok { log.w("HKAuthorizer", "authorization request failed: \(String(describing: error))") }
        }
    }
}
