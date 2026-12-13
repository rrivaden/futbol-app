import FutbolCore
import SwiftUI

/// Fixed sizes of the Watch_App UI (watch-ui-redesign design "Layout system").
enum UIMetrics {
    static let actionBarHeight: CGFloat = 40
    static let actionBarSideInset: CGFloat = 8
    static let actionBarBottomInset: CGFloat = 4
    /// Gap between the Content_Area and the Action_Bar.
    static let actionBarGap: CGFloat = 4
    /// Height below the Content_Area: gap, Action_Bar and bottom inset (48 pt).
    static let barReserve: CGFloat = actionBarGap + actionBarHeight + actionBarBottomInset
    /// Content_Area inner padding; paged screens leave 12 pt at the trailing edge for the dots.
    static let contentPadding: CGFloat = 8
    static let pagedTrailingPadding: CGFloat = 12
    static let headerLeading: CGFloat = 12
    /// The header never reaches the system time.
    static let headerMaxWidthFraction: CGFloat = 0.55
    /// Inset of the Sideline panels and region from their quadrant edges.
    static let regionInset: CGFloat = 4
    static let regionRadius: CGFloat = 14
    static let lockedFillRgb = 0x333333
}

// MARK: - Type scale (design "Type scale")

/// Hero and Hero small: rounded semibold digits scaled with Dynamic Type (`@ScaledMetric`
/// relative to `.largeTitle`). The frame is a tight line box for digits (1.05 × size), so the
/// clock does not carry the font's full ascender and descender space.
private struct HeroFont: ViewModifier {
    @ScaledMetric private var size: CGFloat

    init(_ base: CGFloat) {
        _size = ScaledMetric(wrappedValue: base, relativeTo: .largeTitle)
    }

    func body(content: Content) -> some View {
        content
            .font(.system(size: size, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(height: (size * 1.05).rounded(.up))
    }
}

extension View {
    /// Hero (50: Match Clock, Shootout scores) or Hero small (40, 34, 30).
    func heroFont(_ base: CGFloat = 50) -> some View { modifier(HeroFont(base)) }

    /// Score pills and score texts.
    func scoreFont() -> some View {
        font(.system(.title2, design: .rounded, weight: .bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
    }

    /// Metrics and Data Page 1 values.
    func valueFont() -> some View {
        font(.system(.title3, design: .rounded, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
    }

    /// Tile values (Break, Summary).
    func tileValueFont() -> some View {
        font(.system(.headline, design: .rounded, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
    }

    /// Units and tile labels, MUTED.
    func labelFont(_ color: Color = Theme.Role.muted.color) -> some View {
        font(.footnote).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.8)
    }

    /// The last layout variant of a screen limits Hero, Hero small and Score to `xxxLarge`
    /// (design "Fitting rule"); other text keeps full scaling.
    func heroCap(_ on: Bool) -> some View {
        dynamicTypeSize(on ? DynamicTypeSize.xSmall...DynamicTypeSize.xxxLarge : DynamicTypeSize.xSmall...DynamicTypeSize.accessibility5)
    }

    /// Content_Area inner padding (8 pt, 12 pt at the trailing edge on paged screens).
    func contentPadding(paged: Bool) -> some View {
        padding(.leading, UIMetrics.contentPadding)
            .padding(.trailing, paged ? UIMetrics.pagedTrailingPadding : UIMetrics.contentPadding)
    }
}

// MARK: - Scaffold

/// The catalogue sets the top safe-area inset (an `ImageRenderer` has no safe area); nil reads
/// it from the layout at run time.
private struct ScaffoldTopInsetKey: EnvironmentKey {
    static let defaultValue: CGFloat? = nil
}

extension EnvironmentValues {
    var scaffoldTopInset: CGFloat? {
        get { self[ScaffoldTopInsetKey.self] }
        set { self[ScaffoldTopInsetKey.self] = newValue }
    }
}

/// Page count and current page for `PageIndicator`.
struct PageInfo: Equatable {
    var count: Int
    var current: Int
}

/// Every match screen (design "Layout system"): the header in the top safe area beside the
/// system time, the Content_Area, and the Action_Bar (40 pt capsule in the bottom corners, the
/// bottom safe area ignored). `content` is the frame the input layer covers and that carries the
/// screen identifier; the page indicator is drawn over its trailing edge as decoration.
struct MatchScaffold<Header: View, Content: View, Bar: View>: View {
    var pages: PageInfo?
    let header: Header
    let content: Content
    let bar: Bar
    @Environment(\.scaffoldTopInset) private var topOverride

    init(
        pages: PageInfo? = nil, @ViewBuilder header: () -> Header, @ViewBuilder content: () -> Content,
        @ViewBuilder bar: () -> Bar
    ) {
        self.pages = pages
        self.header = header()
        self.content = content()
        self.bar = bar()
    }

    /// The outer reader respects the safe area, so it sees the real top inset; the inner one
    /// ignores it and lays out the whole screen (a reader inside `ignoresSafeArea` reads 0).
    var body: some View {
        GeometryReader { outer in
            let top = topOverride ?? outer.safeAreaInsets.top
            GeometryReader { g in
                layout(g, top: top)
            }
            .ignoresSafeArea()
        }
    }

    private func layout(_ g: GeometryProxy, top: CGFloat) -> some View {
        VStack(spacing: 0) {
            content
                .frame(width: g.size.width)
                .frame(maxHeight: .infinity)
                .overlay(alignment: .trailing) {
                    if let p = pages { PageIndicator(count: p.count, current: p.current) }
                }
            Color.clear
                .frame(height: UIMetrics.actionBarHeight)
                .overlay { bar }
                .padding(.horizontal, UIMetrics.actionBarSideInset)
                .padding(.top, UIMetrics.actionBarGap)
                .padding(.bottom, UIMetrics.actionBarBottomInset)
        }
        .padding(.top, top)
        .frame(width: g.size.width, height: g.size.height)
        .overlay(alignment: .topLeading) {
            header
                .frame(maxWidth: g.size.width * UIMetrics.headerMaxWidthFraction, alignment: .leading)
                .frame(height: top)
                .padding(.leading, UIMetrics.headerLeading)
                .allowsHitTesting(false)
        }
    }
}

/// The header title: an optional glyph and one line of `.headline` text, decoration only.
struct HeaderTitle: View {
    var glyph: Glyph?
    var glyphColor: Color = Theme.Role.text.color
    let text: Text
    var color: Color = Theme.Role.text.color

    init(_ text: Text, color: Color = Theme.Role.text.color, glyph: Glyph? = nil, glyphColor: Color? = nil) {
        self.text = text
        self.color = color
        self.glyph = glyph
        self.glyphColor = glyphColor ?? color
    }

    init(_ string: String, color: Color = Theme.Role.text.color, glyph: Glyph? = nil, glyphColor: Color? = nil) {
        self.init(Text(string), color: color, glyph: glyph, glyphColor: glyphColor)
    }

    var body: some View {
        HStack(spacing: 4) {
            if let glyph { GlyphImage(glyph: glyph, base: 15).foregroundStyle(glyphColor) }
            text.foregroundStyle(color)
        }
        .font(.headline)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Headers per screen (design "Layout system" item 1).
@MainActor
enum Headers {
    static func preMatch(_ m: PreMatchModel) -> HeaderTitle {
        HeaderTitle(m.title, glyph: .symbol("soccerball"), glyphColor: Theme.Role.accent.color)
    }

    static func dataPage(_ periodLabel: String, dimmed: Bool = false) -> HeaderTitle {
        HeaderTitle(periodLabel, color: dimmed ? Theme.Role.muted.color : Theme.Role.text.color)
    }

    static func sideline(_ m: SidelineModel) -> HeaderTitle {
        HeaderTitle(m.title, glyph: .symbol("pause.fill"))
    }

    static func breakScreen(_ m: BreakModel) -> HeaderTitle {
        HeaderTitle(m.title, color: (m.kind == .breakFullTime ? Theme.Role.text : Theme.Role.stoppage).color)
    }

    static func shootout(_ m: ShootoutModel) -> HeaderTitle { HeaderTitle(m.title) }

    static func summary(_ m: SummaryModel, page: Int) -> HeaderTitle {
        switch SummaryScreen.page(m, page) {
        case .totals(let header, _):
            switch header {
            case .scoreboard(let home, let away):
                return HeaderTitle(
                    Text(home).foregroundStyle(Theme.Role.home.color) + Text("-")
                        + Text(away).foregroundStyle(Theme.Role.away.color),
                    glyph: .symbol("flag.checkered")
                )
            case .fullTime(let t), .scoreLine(let t):
                return HeaderTitle(t, glyph: .symbol("flag.checkered"))
            }
        case .period(let p):
            return HeaderTitle(p.title)
        case nil:
            return HeaderTitle("")
        }
    }
}

/// Page dots at the trailing edge of the Content_Area (design "Page indicator"): the current
/// page a 7 pt TEXT dot, the others 5 pt MUTED dots. Drawn only for more than one page.
struct PageIndicator: View {
    let count: Int
    let current: Int

    var body: some View {
        if count > 1 {
            let cur = min(max(current, 0), count - 1)
            VStack(spacing: 5) {
                ForEach(0..<count, id: \.self) { i in
                    Circle()
                        .fill(i == cur ? Theme.Role.text.color : Theme.Role.muted.color)
                        .frame(width: i == cur ? 7 : 5, height: i == cur ? 7 : 5)
                }
            }
            .padding(.trailing, 3)
            .accessibilityHidden(true)
            .allowsHitTesting(false)
        }
    }
}

// MARK: - Action_Bar

/// The Action_Bar (design "Action_Bar"): the Primary_Action label on a full-width capsule.
/// Ignores taps while locked (the hidden Double Tap button does not). In Always On it is an
/// outline and takes no action.
struct ActionBar: View {
    let model: ActionBarModel
    let locked: Bool
    var alwaysOn = false
    let action: () -> Void

    /// Action_Bar labels of a due half prompt (STOPPAGE fill).
    static let promptIds: Set<String> = ["HalfPrompt", "FullPrompt", "EtHalfPrompt", "EndOfEtPrompt"]

    var body: some View {
        Button {
            if !locked && !alwaysOn { action() }
        } label: {
            HStack(spacing: 4) {
                if locked && !alwaysOn {
                    Image(systemName: "lock.fill").accessibilityIdentifier("futbol.locked")
                }
                Text(model.label)
            }
            .font(.headline)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .buttonStyle(ActionBarStyle(fill: fill, foreground: foreground))
        .disabled(!model.enabled || alwaysOn)
        .accessibilityValue(locked ? Strings.text("Lock") : "")
        .accessibilityIdentifier("futbol.action")
    }

    /// Nil draws the Always On outline.
    private var fill: Color? {
        if alwaysOn { return nil }
        if locked || !model.enabled { return .lockedFill }
        return (Self.promptIds.contains(model.labelId) ? Theme.Role.stoppage : Theme.Role.accent).color
    }

    private var foreground: Color {
        if alwaysOn || locked || !model.enabled { return Theme.Role.muted.color }
        return (Self.promptIds.contains(model.labelId) ? Theme.Role.stoppage : Theme.Role.accent).textOnColor
    }
}

private struct ActionBarStyle: ButtonStyle {
    let fill: Color?
    let foreground: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(foreground)
            .background {
                if let fill {
                    Capsule().fill(fill)
                } else {
                    Capsule().strokeBorder(Theme.Role.muted.color, lineWidth: 2)
                }
            }
            .contentShape(Capsule())
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
    }
}

// MARK: - Split layout

/// Two subviews in exactly equal halves along `axis`, as `InputPolicy.onTap` splits the
/// Content_Area (Sideline, Shootout). With an unspecified length its ideal length is twice the
/// larger child, so `ViewThatFits` and the fit test see what each half needs.
struct SplitLayout: Layout {
    var axis: Axis

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let half: ProposedViewSize
        switch axis {
        case .vertical: half = ProposedViewSize(width: proposal.width, height: proposal.height.map { $0 / 2 })
        case .horizontal: half = ProposedViewSize(width: proposal.width.map { $0 / 2 }, height: proposal.height)
        }
        let sizes = subviews.map { $0.sizeThatFits(half) }
        let maxW = sizes.map(\.width).max() ?? 0
        let maxH = sizes.map(\.height).max() ?? 0
        switch axis {
        case .vertical: return CGSize(width: proposal.width ?? maxW, height: proposal.height ?? 2 * maxH)
        case .horizontal: return CGSize(width: proposal.width ?? 2 * maxW, height: proposal.height ?? maxH)
        }
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (i, s) in subviews.prefix(2).enumerated() {
            switch axis {
            case .vertical:
                let h = (bounds.height / 2).rounded(.down)
                let y = i == 0 ? bounds.minY : bounds.minY + h
                let len = i == 0 ? h : bounds.height - h
                s.place(
                    at: CGPoint(x: bounds.minX, y: y), anchor: .topLeading,
                    proposal: ProposedViewSize(width: bounds.width, height: len)
                )
            case .horizontal:
                let w = (bounds.width / 2).rounded(.down)
                let x = i == 0 ? bounds.minX : bounds.minX + w
                let len = i == 0 ? w : bounds.width - w
                s.place(
                    at: CGPoint(x: x, y: bounds.minY), anchor: .topLeading,
                    proposal: ProposedViewSize(width: len, height: bounds.height)
                )
            }
        }
    }
}
