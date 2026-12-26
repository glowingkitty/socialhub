// The drawn pictures on top of sheets: simple shapes made for this app, no photo and no foreign media.
//
// Web counterpart: frontend/src/lib/components/SheetArt.tsx
import SwiftUI
import SocialHubKit

enum RefinedSheetArt: String, CaseIterable {
    case sky, bars, stripes, map

    /// The sheet's height for it; a small screen gets less.
    var height: CGFloat { self == .sky ? 180 : 170 }
    /// The matching sheet colour (web `tint`).
    var tint: Color {
        switch self {
        case .sky: .hex(0x6b3a5e)
        case .bars: .hex(0x24508f)
        case .stripes: .hex(0x177a80)
        case .map: .hex(0x24707a)
        }
    }

    fileprivate var box: CGSize { self == .map ? CGSize(width: 48, height: 48) : CGSize(width: 640, height: 320) }

    fileprivate func draw(_ context: GraphicsContext) {
        switch self {
        case .sky: drawSky(context)
        case .bars: drawBars(context)
        case .stripes: drawStripes(context)
        case .map: drawMap(context)
        }
    }

    private func path(_ data: String) -> Path {
        SVGShape(data, viewBox: box).path(in: CGRect(origin: .zero, size: box))
    }

    private func circle(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
    }

    private func drawSky(_ context: GraphicsContext) {
        let colours = Gradient(stops: [.init(color: .hex(0x2b2a63), location: 0), .init(color: .hex(0xa3527c), location: 0.6),
                                       .init(color: .hex(0xe08a5b), location: 1)])
        context.fill(Path(CGRect(origin: .zero, size: box)),
                     with: .linearGradient(colours, startPoint: .zero, endPoint: CGPoint(x: 0, y: box.height)))
        context.fill(circle(320, 210, 62), with: .color(.hex(0xffd166)))
        let stars: [(CGFloat, CGFloat, CGFloat)] = [(120, 60, 4), (210, 96, 3), (470, 50, 4), (560, 110, 3), (60, 130, 3)]
        for star in stars { context.fill(circle(star.0, star.1, star.2), with: .color(.white)) }
        context.fill(path("M0 262C140 220 240 270 360 246S560 220 640 250V320H0Z"), with: .color(.hex(0x6b3a5e)))
    }

    private func drawBars(_ context: GraphicsContext) {
        context.fill(Path(CGRect(origin: .zero, size: box)), with: .color(.hex(0x24508f)))
        let bars: [(CGFloat, CGFloat, CGFloat, UInt32)] = [(150, 130, 210, 0x7fd6c2), (240, 70, 270, 0xffd166),
                                                           (330, 170, 170, 0xff8fa3), (420, 110, 230, 0xf6b18e)]
        for bar in bars {
            let rect = CGRect(x: bar.0, y: bar.1, width: 70, height: bar.2)
            context.fill(Path(roundedRect: rect, cornerRadius: 20), with: .color(.hex(bar.3)))
        }
    }

    private func drawStripes(_ context: GraphicsContext) {
        context.fill(Path(CGRect(origin: .zero, size: box)), with: .color(.hex(0x177a80)))
        var lines = Path()
        for index in 0..<12 {
            let x = CGFloat(index) * 90
            lines.move(to: CGPoint(x: x - 320, y: 340))
            lines.addLine(to: CGPoint(x: x + 20, y: -20))
        }
        context.stroke(lines, with: .color(.hex(0x2b979c)), lineWidth: 34)
    }

    private func drawMap(_ context: GraphicsContext) {
        context.fill(Path(CGRect(origin: .zero, size: box)), with: .color(.hex(0x24707a)))
        let road = GraphicsContext.Shading.color(.hex(0x4a9aa4))
        context.stroke(path("M-4 34C12 24 20 34 32 24S44 12 54 14"), with: road, lineWidth: 5)
        context.stroke(path("M12 -4L18 52M-4 12H52M36 -4L38 52"), with: road, lineWidth: 2.5)
        context.fill(path("M24 9c-6 0-10.5 4.5-10.5 10.3C13.5 27 24 36.5 24 36.5S34.5 27 34.5 19.3C34.5 13.5 30 9 24 9Z"), with: .color(.hex(0xf6b18e)))
        context.fill(circle(24, 19.5, 4), with: .color(.hex(0x3a1606)))
    }
}

/// Fills its frame like a photo: centred, the overhang cut off.
struct RefinedSheetArtView: View {
    let art: RefinedSheetArt

    var body: some View {
        Canvas { context, size in
            let box = art.box
            let scale = max(size.width / box.width, size.height / box.height)
            var drawing = context
            drawing.translateBy(x: (size.width - box.width * scale) / 2, y: (size.height - box.height * scale) / 2)
            drawing.scaleBy(x: scale, y: scale)
            art.draw(drawing)
        }
        .clipped()
        .accessibilityHidden(true)
    }
}
