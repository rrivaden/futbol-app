import FutbolCore
import SwiftUI
/// Screens of the iOS_Companion (phase 9 plan D10): one `NavigationStack` over the match list.
enum PhoneRoute: Hashable {
    case detail(String)
    case settings
    case live
    case privacy
}

/// Re-reads the store after every change (a synced Match arriving, a delete).
@MainActor
final class MatchListState: ObservableObject {
    @Published private(set) var rows: [ListModel.Row] = []
    let store: MatchStore
    init(store: MatchStore) {
        self.store = store
        store.observe { [weak self] in self?.reload() }
        reload()
    }
    func reload() { rows = ListModel.rows(store) }
    func delete(_ id: String) { ListModel.delete(id, store) }
}

struct RootView: View {
    @StateObject private var list: MatchListState
    @State private var path: [PhoneRoute] = []
    init(store: MatchStore) {
        _list = StateObject(wrappedValue: MatchListState(store: store))
    }
    var body: some View {
        NavigationStack(path: $path) {
            MatchListView(state: list, open: { path.append($0) })
                .navigationDestination(for: PhoneRoute.self) { route in
                    switch route {
                    case .detail(let id): MatchDetailView(store: list.store, id: id)
                    case .settings: SettingsView()
                    case .live: LiveScreenView()
                    case .privacy: PrivacyView()
                    }
                }
        }
        .phoneTheme()
    }
}
