import FutbolCore
import SwiftUI
/// The route section (task 9.2, plan D10; Android `RouteCanvas.kt`): a north-up polyline with a
/// scale bar, or `Strings.text("NoRoute")` when the record has no route samples. The geometry is
/// `RouteProjection` (Logic, Linux-tested); this view only strokes it.
struct RouteCanvasView: View {
    let route: [RoutePoint]
    private let pad: CGFloat = 16

    var body: some View {
        GeometryReader { geo in
            let w = Double(geo.size.width)
            let h = Double(geo.size.height)
            if let p = RouteProjection.project(route, w: w, h: h, pad: Double(pad)) {
                let bar = RouteProjection.scaleBar(p, w: w)
                ZStack(alignment: .bottomLeading) {
                    Canvas { ctx, size in
                        var path = Path()
                        for (i, q) in p.points.enumerated() {
                            let pt = CGPoint(x: q.x, y: q.y)
                            if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
                        }
                        ctx.stroke(path, with: .color(PhoneTheme.accent), lineWidth: 3)
                        let y = size.height - pad / 2
                        var scale = Path()
                        scale.move(to: CGPoint(x: pad, y: y))
                        scale.addLine(to: CGPoint(x: pad + CGFloat(bar.px), y: y))
                        ctx.stroke(scale, with: .color(PhoneTheme.text), lineWidth: 2)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(bar.text)
                    .accessibilityIdentifier("futbol.detail.route")
                    Text(bar.text)
                        .font(.caption2).foregroundStyle(PhoneTheme.text)
                        .padding(.leading, pad).padding(.bottom, 12)
                        .accessibilityIdentifier("futbol.detail.route.scale")
                }
            } else {
                Text(Strings.text("NoRoute"))
                    .foregroundStyle(PhoneTheme.muted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityIdentifier("futbol.detail.noroute")
            }
        }
        .aspectRatio(1.4, contentMode: .fit)
    }
}
