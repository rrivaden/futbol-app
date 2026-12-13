import FutbolCore
import SwiftUI
/// Heat_Map section of the detail (task 9.30, Requirement 20; Android `ui/HeatMapSection.kt`):
/// a segmented selector "Whole match" plus the Period names, the grid on a plain pitch outline,
/// or "No route" when the selection has no points. Same section for synced and imported
/// Matches. The model is computed off the main actor once per record and selection
/// (`HeatMapCache`); geometry and colours come from `PitchGeometry` and `HeatColor` (Logic).
struct HeatMapSection: View {
    let record: MatchRecord
    var cache: HeatMapCache = .shared
    @State private var selected = 0
    @State private var model: HeatMapModel?
    var body: some View {
        let options = HeatMapOptions.of(record)
        let key = HeatMapOptions.valid(selected, in: options)
        let option = options.first { $0.key == key } ?? options[0]
        VStack(alignment: .leading, spacing: 8) {
            Picker(PhoneText.wholeMatch, selection: $selected) {
                ForEach(options, id: \.key) { o in
                    Text(o.label).tag(o.key)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("futbol.heat.selector")
            switch model {
            case .grid(let grid):
                HeatMapCanvas(grid: grid)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(option.label)
                    .accessibilityIdentifier("futbol.heat.canvas")
            case .noRoute:
                Text(Strings.text("NoRoute"))
                    .foregroundStyle(PhoneTheme.muted)
                    .frame(maxWidth: .infinity)
                    .aspectRatio(1.4, contentMode: .fit)
                    .accessibilityIdentifier("futbol.heat.noroute")
            case nil:
                Color.clear
                    .aspectRatio(1.4, contentMode: .fit)
                    .accessibilityIdentifier("futbol.heat.loading")
            }
        }
        .padding(.vertical, 8)
        .task(id: key) {
            let selection = option.selection
            model = cache.peek(record, selection)
            model = await cache.get(record, selection)
        }
    }
}
/// The grid on a pitch outline (Android `HeatMapCanvas`): `bg` grass, cells coloured by
/// intensity, `dim` lines. The canvas has the frame's proportions (u across, v up).
private struct HeatMapCanvas: View {
    let grid: HeatMapModel.Grid
    var body: some View {
        Canvas { ctx, size in
            let w = Double(size.width)
            let h = Double(size.height)
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Theme.Role.bg.color))
            for cell in PitchGeometry.cells(grid, w: w, h: h) {
                let c = HeatColor.of(cell.intensity)
                ctx.fill(Path(cgRect(cell.rect)), with: .color(Color(.sRGB, red: c.r, green: c.g, blue: c.b, opacity: c.a)))
            }
            let p = PitchGeometry.pitch(w: w, h: h)
            var lines = Path()
            lines.addRect(cgRect(p.outline))
            lines.move(to: CGPoint(x: p.halfway.x1, y: p.halfway.y1))
            lines.addLine(to: CGPoint(x: p.halfway.x2, y: p.halfway.y2))
            lines.addEllipse(in: CGRect(x: p.centreX - p.circleRadius, y: p.centreY - p.circleRadius,
                                        width: 2 * p.circleRadius, height: 2 * p.circleRadius))
            lines.addRect(cgRect(p.leftBox))
            lines.addRect(cgRect(p.rightBox))
            ctx.stroke(lines, with: .color(Theme.Role.dim.color), lineWidth: 1.5)
        }
        .aspectRatio(PitchGeometry.aspectRatio(grid), contentMode: .fit)
        .frame(maxWidth: .infinity)
    }
    private func cgRect(_ r: PitchGeometry.Rect) -> CGRect {
        CGRect(x: r.x, y: r.y, width: r.w, height: r.h)
    }
}
