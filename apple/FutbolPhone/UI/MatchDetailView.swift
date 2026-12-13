import FutbolCore
import SwiftUI
/// One stored Match (task 9.2, plan D10; Android `MatchDetailScreen.kt`): score and date, the
/// Summary pages of `SummaryModel.fromRecord` (task 9.2a), the route section and the Heat_Map
/// slot (task 9.30). No delete here (list only) and no Health row (iOS has no HealthKit access).
struct MatchDetailView: View {
    let store: MatchStore
    let id: String

    var body: some View {
        let units = DetailModel.units(regionCode: Locale.current.region?.identifier)
        if let record = store.get(id) {
            let model = DetailModel.of(record, units: units)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(model.scoreText).font(.title2).foregroundStyle(PhoneTheme.text)
                    Text(model.dateText).font(.caption).foregroundStyle(PhoneTheme.muted)
                    if model.imported {
                        Text(Strings.text("ImportedFromGarmin")).font(.caption2).foregroundStyle(PhoneTheme.muted)
                    }
                    Divider()
                    ForEach(Array(model.summary.pages.enumerated()), id: \.offset) { _, page in
                        SummaryPageView(page: page)
                    }
                    RouteCanvasView(route: model.route)
                    HeatMapSection(record: record)
                }
                .padding()
            }
            .accessibilityIdentifier("futbol.detail")
            .navigationTitle(model.scoreText)
            .navigationBarTitleDisplayMode(.inline)
        } else {
            Text(PhoneText.noMatches).foregroundStyle(PhoneTheme.muted)
        }
    }
}

private struct SummaryPageView: View {
    let page: SummaryModel.Page
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            switch page {
            case .totals(let header, let rows):
                Text(headerText(header)).font(.headline).foregroundStyle(PhoneTheme.text)
                rowsView(rows)
            case .period(let p):
                Text([p.title, p.durationText, p.stoppageText].compactMap { $0 }.joined(separator: "  "))
                    .font(.subheadline).foregroundStyle(PhoneTheme.text).padding(.top, 8)
                rowsView(p.rows)
            }
        }
    }
    private func headerText(_ h: SummaryModel.Header) -> String {
        switch h {
        case .scoreboard(let home, let away): return "\(home) - \(away)"
        case .fullTime(let t), .scoreLine(let t): return t
        }
    }
    private func rowsView(_ rows: [SummaryModel.Row]) -> some View {
        ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
            HStack {
                Text(r.label).foregroundStyle(PhoneTheme.muted)
                Spacer()
                Text(r.value).foregroundStyle(PhoneTheme.text)
            }
        }
    }
}
