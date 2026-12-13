import FutbolCore
import SwiftUI
/// Stored Matches, newest first (task 9.2, plan D10; Android `MatchListScreen.kt`): score line,
/// date, "Imported from Garmin" for imports. Delete only here, by swipe, after a confirmation
/// that says the workout in Health is not touched. No Health status on iOS.
struct MatchListView: View {
    @ObservedObject var state: MatchListState
    let open: (PhoneRoute) -> Void
    @State private var confirmId: String?

    var body: some View {
        List {
            Section { ImportEntry(onImported: { open(.detail($0)) }) }
            if state.rows.isEmpty {
                Text(PhoneText.noMatches)
                    .foregroundStyle(PhoneTheme.muted)
                    .accessibilityIdentifier("futbol.list.empty")
            }
            ForEach(state.rows) { row in
                Button { open(.detail(row.id)) } label: { MatchRowView(row: row) }
                    .accessibilityIdentifier(row.accessibilityId)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(PhoneText.delete, role: .destructive) { confirmId = row.id }
                            .accessibilityIdentifier("futbol.delete.\(row.id.prefix(8))")
                    }
            }
        }
        .accessibilityIdentifier("futbol.list")
        .navigationTitle(PhoneText.matches)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button(Strings.text("Settings")) { open(.settings) }.accessibilityIdentifier("futbol.toolbar.settings")
                Button(PhoneText.live) { open(.live) }.accessibilityIdentifier("futbol.toolbar.live")
                Button(PhoneText.privacy) { open(.privacy) }.accessibilityIdentifier("futbol.toolbar.privacy")
            }
        }
        .confirmationDialog(
            PhoneText.deleteConfirmTitle,
            isPresented: Binding(get: { confirmId != nil }, set: { if !$0 { confirmId = nil } }),
            titleVisibility: .visible
        ) {
            Button(PhoneText.delete, role: .destructive) {
                if let id = confirmId { state.delete(id) }
                confirmId = nil
            }
            .accessibilityIdentifier("futbol.delete.confirm")
            Button(PhoneText.cancel, role: .cancel) { confirmId = nil }
        } message: {
            Text(PhoneText.deleteConfirmText)
        }
    }
}

private struct MatchRowView: View {
    let row: ListModel.Row
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(row.scoreText).font(.headline).foregroundStyle(PhoneTheme.text)
            Text(row.dateText).font(.caption).foregroundStyle(PhoneTheme.muted)
            if row.imported {
                Text(Strings.text("ImportedFromGarmin")).font(.caption2).foregroundStyle(PhoneTheme.muted)
            }
        }
        .padding(.vertical, 4)
    }
}
