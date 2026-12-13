import FutbolCore
import SwiftUI

/// A menu (Match Menu, prompts, Save menu, Settings, value lists; design "Menus and prompts",
/// "Save menu"): the title as the section header, rows with an icon by item id, sublabels and
/// toggles; End match, End shootout and Discard are destructive; disabled rows do nothing. Each
/// row is `futbol.menu.<id>` (value lists: `futbol.menu.choice.<value>`).
struct MenuList: View {
    let model: MenuModel
    var busy = false
    let choose: (MenuModel.Item) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            List {
                if let t = model.title {
                    Section {
                        rows
                    } header: {
                        Text(t)
                            .font(.headline)
                            .foregroundStyle(Theme.Role.text.color)
                            .textCase(nil)
                            .accessibilityAddTraits(.isHeader)
                    }
                } else {
                    rows
                }
            }
            .onAppear { proxy.scrollTo(model.focus, anchor: .center) }
        }
    }

    private var rows: some View {
        ForEach(Array(model.items.enumerated()), id: \.offset) { i, item in
            row(item)
                .disabled(!item.enabled || busy)
                .id(i)
                .accessibilityIdentifier(Self.identifier(item))
        }
    }

    @ViewBuilder
    private func row(_ item: MenuModel.Item) -> some View {
        let destructive = Self.destructive(item.id)
        let isSave = item.id == .save
        Button(role: destructive ? .destructive : nil) { choose(item) } label: {
            HStack(spacing: 8) {
                if isSave && busy {
                    ProgressView().frame(width: 20, height: 20)
                } else if let g = Self.glyph(item.id) {
                    GlyphImage(glyph: g, base: 15).frame(minWidth: 20)
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text(item.label).lineLimit(2)
                    if let s = item.sublabel {
                        Text(s).labelFont(Self.valueSublabel(item.id) ? Theme.Role.accent.color : Theme.Role.muted.color)
                    }
                }
                Spacer(minLength: 0)
                if let on = item.toggle {
                    Image(systemName: on ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(on ? Theme.Role.accent.color : Theme.Role.muted.color)
                }
            }
            .foregroundStyle(isSave ? Theme.Role.accent.textOnColor : (destructive ? Color.badText : Theme.Role.text.color))
        }
        .listItemTint(isSave ? Theme.Role.accent.color : nil)
    }

    static func identifier(_ item: MenuModel.Item) -> String {
        if item.id == .choice, let v = item.value { return "futbol.menu.choice.\(v)" }
        return "futbol.menu.\(item.id.accessibilitySuffix)"
    }

    /// Rows that end or discard something.
    static func destructive(_ id: MenuModel.Item.Id) -> Bool {
        id == .endMatch || id == .endShootout || id == .discard
    }

    /// Settings rows whose sublabel is the current value (ACCENT).
    static func valueSublabel(_ id: MenuModel.Item.Id) -> Bool {
        id == .halfLength || id == .etLength || id == .position || id == .maxHr
    }

    /// The row icon by item id; Settings items and value lists have none.
    static func glyph(_ id: MenuModel.Item.Id) -> Glyph? {
        switch id {
        case .endHalf: return .whistle
        case .endMatch, .endShootout: return .symbol("flag.checkered")
        case .undoGoal, .undoKick: return .symbol("arrow.uturn.backward")
        case .settings: return .symbol("gearshape.fill")
        case .lock: return .symbol("lock.fill")
        case .pause: return .symbol("pause.fill")
        case .extraTime: return .symbol("timer")
        case .penalties: return .symbol("soccerball")
        case .save: return .symbol("square.and.arrow.down")
        case .discard: return .symbol("trash")
        case .resume: return .symbol("play.fill")
        case .halfLength, .etLength, .position, .scoreTracking, .countDown, .knockout, .maxHr, .choice: return nil
        }
    }
}
