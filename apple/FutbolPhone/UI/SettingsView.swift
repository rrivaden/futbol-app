import FutbolCore
import SwiftUI

/// The one view state over `SettingsSync` (an observer is registered once per process).
@MainActor
final class SettingsState: ObservableObject {
    static let shared = SettingsState(sync: AppServices.shared.settings)
    @Published private(set) var state: SettingsSync.State
    let sync: SettingsSync

    init(sync: SettingsSync) {
        self.sync = sync
        state = sync.state()
        sync.observe { [weak self] in
            guard let self else { return }
            self.state = self.sync.state()
        }
    }

    func refresh() { state = sync.refresh() }

    func edit(_ key: String, _ value: Stored?) {
        sync.edit(key, value)
        state = sync.state()
    }
}

/// Settings pushed to the watch (task 9.29, plan D6, D8; Android `SettingsScreen.kt`): the last
/// report with the pending push on top, "Watch not connected" when no report has arrived and the
/// watch is not reachable. Edits stay possible; each one goes out as the application context.
/// Refreshes from the watch's context on open and every 5 s while the app is active.
struct SettingsView: View {
    @ObservedObject var model: SettingsState = .shared
    @Environment(\.scenePhase) private var scenePhase
    private static let refreshNs: UInt64 = 5_000_000_000

    var body: some View {
        let values = model.state.values
        List {
            if model.state.notConnected {
                Text(Strings.text("WatchNotConnected"))
                    .foregroundStyle(PhoneTheme.bad)
                    .accessibilityIdentifier("futbol.settings.notConnected")
            }
            ForEach(SettingsUiModel.rows(values), id: \.key) { row in
                if let on = row.toggle {
                    Toggle(row.label, isOn: Binding(get: { on }, set: { model.edit(row.key, .bool($0)) }))
                        .accessibilityIdentifier("futbol.settings.\(row.key)")
                } else {
                    PickerRow(row: row, choices: SettingsUiModel.choices(row.key, values)) { model.edit(row.key, $0) }
                }
            }
        }
        .accessibilityIdentifier("futbol.settings")
        .navigationTitle(Strings.text("Settings"))
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                model.refresh()
                try? await Task.sleep(nanoseconds: Self.refreshNs)
            }
        }
    }
}

/// A picker row: the shown value's label, choices from `SettingsUiModel.choices`.
private struct PickerRow: View {
    let row: SettingsUiModel.Row
    let choices: [SettingsUiModel.Choice]
    let pick: (Stored?) -> Void

    var body: some View {
        let selected = choices.firstIndex { $0.label == row.value } ?? 0
        Picker(row.label, selection: Binding(get: { selected }, set: { i in
            if choices.indices.contains(i) { pick(choices[i].value) }
        })) {
            ForEach(choices.indices, id: \.self) { i in Text(choices[i].label).tag(i) }
        }
        .pickerStyle(.navigationLink)
        .accessibilityIdentifier("futbol.settings.\(row.key)")
    }
}
