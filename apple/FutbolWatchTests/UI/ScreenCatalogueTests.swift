import FutbolCore
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import XCTest
@testable import FutbolWatch

/// The Screen_Catalogue and the fit test (watch-ui-redesign design "Screen_Catalogue"): every
/// screen state rendered from fixture models with `ImageRenderer` inside `MatchScaffold`, with a
/// simulated top inset and a placeholder system time, attached as `cat-<state>-<size>-<type>`
/// PNGs (`scripts/apple.sh watch-test` exports them as `watch-unit-<n>.png`). The fit test
/// measures each layout variant on its own against the Content_Area height.
final class ScreenCatalogueTests: XCTestCase {
    /// Screen sizes in points and their top safe-area insets. The 42 mm inset (48 pt) is measured
    /// on the Series 12 (42 mm) simulator (watch-ui-test 20261213-215021-69ff5259); the others are
    /// that inset scaled by the screen height (not measured). The app reads the inset at run time.
    struct WatchSize {
        var name: String
        var width: CGFloat
        var height: CGFloat
        var top: CGFloat
        var contentHeight: CGFloat { height - top - UIMetrics.barReserve }
    }

    static let mm40 = WatchSize(name: "40mm", width: 162, height: 197, top: 42)
    static let mm42 = WatchSize(name: "42mm", width: 187, height: 223, top: 48)
    static let mm46 = WatchSize(name: "46mm", width: 208, height: 248, top: 53)
    static let mm49 = WatchSize(name: "49mm", width: 205, height: 251, top: 54)

    static let types: [(String, DynamicTypeSize)] = [
        ("default", .large), ("xxxLarge", .xxxLarge), ("accessibility3", .accessibility3),
    ]

    // MARK: - Harness

    /// A whole screen: black frame of the watch size, the scaffold with the given parts and the
    /// placeholder system time "10:09" (catalogue only; the watch draws its own).
    @MainActor
    private func frame<V: View>(_ view: V, _ size: WatchSize, _ type: DynamicTypeSize) -> some View {
        ZStack(alignment: .topTrailing) {
            Color.black
            view
            Text("10:09")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(height: size.top)
                .padding(.trailing, 12)
        }
        .frame(width: size.width, height: size.height)
        .environment(\.scaffoldTopInset, size.top)
        .environment(\.dynamicTypeSize, type)
        .environment(\.colorScheme, .dark)
    }

    @MainActor
    private func attach<V: View>(_ name: String, _ view: V, size: WatchSize = ScreenCatalogueTests.mm42, type: (String, DynamicTypeSize) = ("default", .large)) {
        let full = "cat-\(name)-\(size.name)-\(type.0)"
        let r = ImageRenderer(content: frame(view, size, type.1))
        r.scale = 2
        guard let cg = r.cgImage, cg.width > 0, cg.height > 0 else {
            XCTFail("catalogue \(full): no image")
            return
        }
        if Self.isBlank(cg) { XCTFail("catalogue \(full): blank image (ImageRenderer drew nothing)") }
        guard let data = Self.png(cg) else {
            XCTFail("catalogue \(full): PNG encoding failed")
            return
        }
        let a = XCTAttachment(data: data, uniformTypeIdentifier: UTType.png.identifier)
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }

    private static func png(_ cg: CGImage) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data as CFMutableData, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(dest, cg, nil)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }

    /// True when no pixel is brighter than near-black.
    private static func isBlank(_ cg: CGImage) -> Bool {
        let w = cg.width
        let h = cg.height
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let drawn = px.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(
                data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        if !drawn { return false }
        var i = 0
        while i < px.count {
            if px[i] > 24 || px[i + 1] > 24 || px[i + 2] > 24 { return false }
            i += 4
        }
        return true
    }

    /// The height of `view` laid out at `width` with an unlimited height (its ideal height).
    @MainActor
    private func height<V: View>(_ view: V, width: CGFloat, type: DynamicTypeSize) -> CGFloat {
        let r = ImageRenderer(content: view.frame(width: width).environment(\.dynamicTypeSize, type))
        r.proposedSize = ProposedViewSize(width: width, height: nil)
        r.scale = 2
        guard let cg = r.cgImage else { return .infinity }
        return CGFloat(cg.height) / 2
    }

    // MARK: - Screens

    @MainActor
    private static func screen<H: View, C: View>(
        pages: PageInfo? = nil, bar: ActionBarModel?, locked: Bool = false, @ViewBuilder header: () -> H,
        @ViewBuilder content: () -> C
    ) -> some View {
        MatchScaffold(pages: pages, header: header, content: content) {
            if let bar { ActionBar(model: bar, locked: locked) {} }
        }
    }

    @MainActor
    private static func preMatch(_ m: PreMatchModel, recovering: Bool = false) -> some View {
        Self.screen(bar: CatalogueFixtures.bar("ActStart")) { Headers.preMatch(m) } content: {
            PreMatchScreen(model: m, debugHealth: nil, recovering: recovering)
        }
    }

    @MainActor
    private static func dataPage(_ m: DataPageModel, page: Int = 0, bar: String = "Sideline") -> some View {
        Self.screen(pages: PageInfo(count: 2, current: page), bar: CatalogueFixtures.bar(bar), locked: m.primary.locked) {
            Headers.dataPage(m.primary.periodLabel)
        } content: {
            DataPageScreen(model: m, page: page)
        }
    }

    @MainActor
    private static func sideline(_ m: SidelineModel) -> some View {
        Self.screen(bar: CatalogueFixtures.bar("ActOnPitch")) { Headers.sideline(m) } content: { SidelineScreen(model: m) }
    }

    @MainActor
    private static func breakScreen(_ m: BreakModel) -> some View {
        let bar = m.kind == .breakFullTime ? "ActOptions" : "Half2nd"
        return Self.screen(bar: CatalogueFixtures.bar(bar)) { Headers.breakScreen(m) } content: { BreakScreen(model: m) }
    }

    @MainActor
    private static func shootout(_ m: ShootoutModel) -> some View {
        Self.screen(bar: CatalogueFixtures.bar("EndShootout")) { Headers.shootout(m) } content: { ShootoutScreen(model: m) }
    }

    @MainActor
    private static func summary(_ m: SummaryModel, page: Int = 0) -> some View {
        Self.screen(pages: PageInfo(count: m.pages.count, current: page), bar: CatalogueFixtures.bar("ActOptions")) {
            Headers.summary(m, page: page)
        } content: {
            SummaryScreen(model: m, page: page)
        }
    }

    @MainActor
    private static func overlay(_ e: OverlayEvents.Event, under: some View) -> some View {
        ZStack {
            under
            EventOverlayView(event: e)
        }
    }

    // MARK: - Catalogue (42 mm, default text size)

    @MainActor
    func testCatalogue() {
        let f = CatalogueFixtures.self
        attach("prematch-ok", Self.preMatch(f.preMatch()))
        attach("prematch-weak-unsynced", Self.preMatch(f.preMatch(gps: .weak, unsynced: 2)))
        attach("prematch-none", Self.preMatch(f.preMatch(gps: .none, hrOk: false)))
        attach("prematch-recovering", Self.preMatch(f.preMatch(), recovering: true))

        attach("data0-playing", Self.dataPage(f.dataPage()))
        attach("data0-countdown", Self.dataPage(f.dataPage(f.primary(countDown: true))))
        attach("data0-stoppage-due", Self.dataPage(f.dataPage(f.primary(stoppage: true)), bar: "HalfPrompt"))
        attach("data0-locked", Self.dataPage(f.dataPage(f.primary(locked: true))))
        attach("data0-nogps", Self.dataPage(f.dataPage(f.primary(noGps: true))))
        attach("data0-scoreoff", Self.dataPage(f.dataPage(f.primary(score: false))))
        attach("data1-playing", Self.dataPage(f.dataPage(), page: 1))
        attach("data1-nogps", Self.dataPage(f.dataPage(f.primary(noGps: true), noGps: true), page: 1))

        attach("sideline-stoppage", Self.sideline(f.sideline()))
        attach("sideline-nostoppage", Self.sideline(f.sideline(stoppage: false)))

        attach("break-halftime", Self.breakScreen(f.halfTime()))
        attach("break-ethalftime", Self.breakScreen(f.halfTime(.breakEtHalfTime)))
        attach("break-fulltime-score", Self.breakScreen(f.fullTime(score: "2-2")))
        attach("break-fulltime-noscore", Self.breakScreen(f.fullTime(score: nil)))

        attach("shootout-start", Self.shootout(f.shootout(.start)))
        attach("shootout-hidden", Self.shootout(f.shootout(.hidden)))
        attach("shootout-decided", Self.shootout(f.shootout(.decided)))

        attach("summary-scoreboard", Self.summary(f.summary()))
        attach("summary-scoreline", Self.summary(f.summary(.scoreLine(text: "2-1 (4-3 pens)"))))
        attach("summary-period", Self.summary(f.summary(), page: 1))

        let behind = Self.dataPage(f.dataPage())
        let events: [(String, OverlayEvents.Event)] = [
            ("goal-home", .goalFlash(home: true, homeScore: 3, awayScore: 1, textId: "GoalFlash")),
            ("goal-away", .goalFlash(home: false, homeScore: 2, awayScore: 2, textId: "GoalFlash")),
            ("banner-halftime", .endOfHalfBanner(endKind: .endHalfTime, textId: "HalfTimeBanner", periodLengthMs: 2_700_000)),
            ("banner-fulltime", .endOfHalfBanner(endKind: .endFullTime, textId: "FullTimeBanner", periodLengthMs: 2_700_000)),
            ("banner-ethalftime", .endOfHalfBanner(endKind: .endEtHalfTime, textId: "EtHalfTimeBanner", periodLengthMs: 900_000)),
            ("banner-endofet", .endOfHalfBanner(endKind: .endOfEt, textId: "EndOfEtBanner", periodLengthMs: 900_000)),
            ("decided-home", .decidedBanner(homeWins: true, textId: "HomeWinsFormat", winnerScore: 4, loserScore: 3)),
            ("toast-ok", .toast(textId: "Saved", kind: .ok)),
            ("toast-info", .toast(textId: "NoGoals", kind: .info)),
            ("toast-error", .toast(textId: "SaveFailed", kind: .error)),
            ("toast-health", .toast(textId: "HealthAccessNeeded", kind: .error)),
            ("toast-recorderlost", .recorderLostToast(textId: "RecorderLost")),
        ]
        for (name, e) in events { attach("overlay-\(name)", Self.overlay(e, under: behind)) }

        attach("alwayson-playing", AlwaysOnScreen(
            model: f.alwaysOn(), snapshot: f.primary(), bar: f.bar("Sideline")
        ))
        attach("alwayson-sideline", AlwaysOnScreen(
            model: f.alwaysOn(), snapshot: nil, bar: f.bar("ActOnPitch")
        ))
        attach("alwayson-break", AlwaysOnScreen(
            model: f.alwaysOn(running: false), snapshot: nil, bar: f.bar("Half2nd")
        ))
    }

    // MARK: - Fit set

    /// One fit-set screen: the whole screen for the image and each variant alone for the fit test.
    private struct FitScreen {
        var name: String
        var count: Int
        /// The variant that must fit on 42 mm at the default text size (design "Fitting rule").
        var designed = 0
        var variant: @MainActor (Int) -> AnyView
        var full: @MainActor () -> AnyView
    }

    @MainActor
    private var fitSet: [FitScreen] {
        let f = CatalogueFixtures.self
        let dp = f.dataPage()
        let dpStop = f.dataPage(f.primary(stoppage: true))
        let side = f.sideline()
        let ht = f.halfTime()
        let ft = f.fullTime(score: "2-2")
        let so = f.shootout(.hidden)
        let sm = f.summary()
        return [
            FitScreen(name: "data0-playing", count: DataPage0View.variantCount,
                      variant: { AnyView(DataPage0View(face: DataPage0Face(dp.primary)).variant($0)) },
                      full: { AnyView(Self.dataPage(dp)) }),
            FitScreen(name: "data0-stoppage", count: DataPage0View.variantCount,
                      variant: { AnyView(DataPage0View(face: DataPage0Face(dpStop.primary)).variant($0)) },
                      full: { AnyView(Self.dataPage(dpStop, bar: "HalfPrompt")) }),
            FitScreen(name: "data1", count: DataPage1View.variantCount,
                      variant: { AnyView(DataPage1View(model: dp.secondary).variant($0)) },
                      full: { AnyView(Self.dataPage(dp, page: 1)) }),
            FitScreen(name: "sideline", count: SidelineScreen.variantCount,
                      variant: { AnyView(SidelineScreen(model: side).variant($0)) },
                      full: { AnyView(Self.sideline(side)) }),
            FitScreen(name: "halftime", count: BreakScreen.variantCount,
                      variant: { AnyView(BreakScreen(model: ht).variant($0)) },
                      full: { AnyView(Self.breakScreen(ht)) }),
            FitScreen(name: "fulltime", count: BreakScreen.variantCount,
                      variant: { AnyView(BreakScreen(model: ft).variant($0)) },
                      full: { AnyView(Self.breakScreen(ft)) }),
            FitScreen(name: "shootout", count: ShootoutScreen.variantCount,
                      variant: { AnyView(ShootoutScreen(model: so).variant($0)) },
                      full: { AnyView(Self.shootout(so)) }),
            FitScreen(name: "summary0", count: SummaryScreen.variantCount, designed: 2,
                      variant: { AnyView(SummaryScreen(model: sm, page: 0).variant($0)) },
                      full: { AnyView(Self.summary(sm)) }),
        ]
    }

    /// Sizes and text sizes of the fit set besides 42 mm default.
    private static let fitCases: [(WatchSize, (String, DynamicTypeSize))] = [
        (mm40, types[0]), (mm46, types[0]), (mm49, types[0]),
        (mm42, types[1]), (mm42, types[2]), (mm40, types[1]), (mm40, types[2]),
    ]

    /// The designed variant (A, or C1 for Summary page 0) fits on 42 mm at the default text size;
    /// some variant fits in every other case. Every height is printed as a `fit-height` line.
    @MainActor
    func testFit() {
        for s in fitSet {
            let size = Self.mm42
            let ch = size.contentHeight
            let all = (0..<s.count).map { height(s.variant($0), width: size.width, type: .large) }
            print("fit-height \(s.name) \(size.name) default: Content_Area \(ch) pt, variants \(all)")
            let a = all[s.designed]
            XCTAssertLessThanOrEqual(
                a, ch, "fit \(s.name) \(size.name) default: variant \(s.designed) is \(a) pt, Content_Area \(ch) pt"
            )
            for (sz, type) in Self.fitCases {
                let heights = (0..<s.count).map { height(s.variant($0), width: sz.width, type: type.1) }
                print("fit-height \(s.name) \(sz.name) \(type.0): Content_Area \(sz.contentHeight) pt, variants \(heights)")
                XCTAssertTrue(
                    heights.contains { $0 <= sz.contentHeight },
                    "fit \(s.name) \(sz.name) \(type.0): no variant fits the Content_Area \(sz.contentHeight) pt (heights \(heights))"
                )
            }
        }
    }

    /// The fit set as images at the other sizes and text sizes (Acceptance Criterion 3).
    @MainActor
    func testFitSetImages() {
        for s in fitSet {
            for (sz, type) in Self.fitCases { attach(s.name, s.full(), size: sz, type: type) }
        }
    }
}
