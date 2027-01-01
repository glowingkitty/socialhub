// Draws a chosen drawing (SocialHubKit `DrawnPicture`) from the shared shapes, and the patterned
// band behind it. Sharp at every size; the host clips it round, like a photo.
//
// Web counterparts: frontend/src/lib/drawn-pictures/drawn-picture.ts (drawnPictureSvg,
// drawnBannerSvg), frontend/src/lib/components/DrawnPictureTop.tsx
import SwiftUI
import SocialHubKit

enum DrawnShapes {
    /// "#rrggbb", or the short "#rgb".
    static func colour(_ hex: String) -> Color {
        let digits = hex.dropFirst()
        return Color.hex(UInt32(digits.count == 3 ? digits.map { "\($0)\($0)" }.joined() : String(digits), radix: 16) ?? 0)
    }

    private static func path(_ shape: DrawnShape) -> Path {
        var path = Path()
        if let data = shape.d {
            func point(_ p: SVGPoint) -> CGPoint { CGPoint(x: p.x, y: p.y) }
            for command in SVGPath.parse(data) {
                switch command {
                case .move(let to): path.move(to: point(to))
                case .line(let to): path.addLine(to: point(to))
                case .cubic(let a, let b, let to): path.addCurve(to: point(to), control1: point(a), control2: point(b))
                case .close: path.closeSubpath()
                }
            }
        } else if let c = shape.circle, c.count == 3 {
            path.addEllipse(in: CGRect(x: c[0] - c[2], y: c[1] - c[2], width: 2 * c[2], height: 2 * c[2]))
        } else if let e = shape.ellipse, e.count == 4 {
            path.addEllipse(in: CGRect(x: e[0] - e[2], y: e[1] - e[3], width: 2 * e[2], height: 2 * e[3]))
        } else if let r = shape.rect, r.count == 5 {
            let radius = min(r[4], r[2] / 2, r[3] / 2)
            path.addRoundedRect(in: CGRect(x: r[0], y: r[1], width: r[2], height: r[3]), cornerSize: CGSize(width: radius, height: radius), style: .circular)
        }
        guard let turn = shape.turn, turn.count == 3 else { return path }
        return path.applying(CGAffineTransform(translationX: turn[1], y: turn[2]).rotated(by: turn[0] * .pi / 180).translatedBy(x: -turn[1], y: -turn[2]))
    }

    static func draw(_ shapes: [DrawnShape], in context: GraphicsContext) {
        for shape in shapes {
            var context = context
            context.opacity = shape.opacity ?? 1
            let path = path(shape)
            if let fill = shape.fill {
                context.fill(path, with: .color(colour(fill).opacity(shape.fillOpacity ?? 1)), style: FillStyle(eoFill: shape.evenOdd == true))
            }
            if let stroke = shape.stroke {
                let round = shape.round == true
                context.stroke(path, with: .color(colour(stroke)), style: StrokeStyle(lineWidth: shape.width ?? 1, lineCap: round ? .round : .butt, lineJoin: round ? .round : .miter, miterLimit: 4))
            }
        }
    }
}

/// Fills its frame with the drawing. The control or name beside it speaks for it.
struct DrawnPictureFill: View {
    let picture: DrawnPicture

    var body: some View {
        if let art = DrawnArt.bundled {
            Canvas { context, size in
                let scale = max(size.width, size.height) / 100
                context.translateBy(x: (size.width - 100 * scale) / 2, y: (size.height - 100 * scale) / 2)
                context.scaleBy(x: scale, y: scale)
                let place = art.place(picture)
                context.translateBy(x: place[0], y: place[1])
                context.scaleBy(x: place[2], y: place[3])
                DrawnShapes.draw(art.shapes(picture), in: context)
            }
            .background(DrawnShapes.colour(art.tone(picture).plain))
            .accessibilityHidden(true)
        }
    }
}

/// The patterned band behind the picture.
struct DrawnBanner: View {
    let picture: DrawnPicture

    var body: some View {
        if let art = DrawnArt.bundled {
            Canvas { context, size in
                let tile = art.patternShapes(picture)
                for mark in art.marks(picture, width: size.width, height: size.height) {
                    var context = context
                    context.translateBy(x: mark.x, y: mark.y)
                    context.scaleBy(x: mark.scale, y: mark.scale)
                    DrawnShapes.draw(tile, in: context)
                }
            }
            .background(DrawnShapes.colour(art.tone(picture).deep))
            .accessibilityHidden(true)
        }
    }
}
