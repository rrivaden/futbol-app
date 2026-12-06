// Spike S1 (throwaway). Shows the HealthKit workout sharing status and asks for
// authorization when the button is tapped, or at launch with the launch
// argument `-S1RequestAuth YES` (used by run-s1.sh so the sheet appears
// without a tap).
import HealthKit
import SwiftUI

@MainActor
final class AuthModel: ObservableObject {
    private let store = HKHealthStore()
    // Each change goes to stderr as "S1 STATUS <status>": run-s1.sh launches the app with
    // `simctl launch --stderr=<file>` and reads it to tell whether the sheet is still waiting.
    @Published var status = "unknown" {
        didSet { FileHandle.standardError.write(Data("S1 STATUS \(status)\n".utf8)) }
    }
    @Published var lastError = ""

    func refresh() {
        guard HKHealthStore.isHealthDataAvailable() else {
            status = "health data not available"
            return
        }
        switch store.authorizationStatus(for: HKObjectType.workoutType()) {
        case .notDetermined: status = "notDetermined"
        case .sharingDenied: status = "sharingDenied"
        case .sharingAuthorized: status = "sharingAuthorized"
        @unknown default: status = "other"
        }
    }

    func request() {
        guard HKHealthStore.isHealthDataAvailable(),
              let hr = HKObjectType.quantityType(forIdentifier: .heartRate) else {
            refresh()
            return
        }
        let share: Set<HKSampleType> = [HKObjectType.workoutType()]
        let read: Set<HKObjectType> = [HKObjectType.workoutType(), hr]
        store.requestAuthorization(toShare: share, read: read) { [weak self] _, error in
            let message = error.map { String(describing: $0) } ?? ""
            Task { @MainActor in
                self?.lastError = message
                self?.refresh()
            }
        }
    }
}

struct ContentView: View {
    @StateObject private var model = AuthModel()

    var body: some View {
        VStack(spacing: 8) {
            Text("S1 HealthKit")
            Text(model.status).font(.footnote)
            if !model.lastError.isEmpty {
                Text(model.lastError).font(.footnote).foregroundStyle(.red)
            }
            Button("Request") { model.request() }
        }
        .onAppear {
            model.refresh()
            if UserDefaults.standard.bool(forKey: "S1RequestAuth") {
                model.request()
            }
        }
    }
}

@main
struct S1WatchApp: App {
    var body: some Scene {
        WindowGroup { ContentView() }
    }
}
