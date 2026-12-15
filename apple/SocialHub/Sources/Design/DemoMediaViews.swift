// Web counterpart: frontend/src/lib/media.ts. Drawing geometry is documented in
// docs/specs/media-placeholders.md.
import SwiftUI
import SocialHubKit

enum DemoMediaMode {
    static let catalogPhotosOff: Bool = {
        let process = ProcessInfo.processInfo
        var choice = process.environment["SOCIALHUB_MEDIA"]
        if let flag = process.arguments.firstIndex(of: "-SHMedia"), process.arguments.indices.contains(flag + 1),
           ["none", "full"].contains(process.arguments[flag + 1]) {
            choice = process.arguments[flag + 1]
        }
        return choice == "none"
    }()

    static let off = catalogPhotosOff || !PlatformImage.hasAsset("photo-marco")

    static func replaces(_ path: String?) -> Bool {
        guard let path else { return false }
        return path.hasPrefix("media:")
            || (off && ["/images/", "/stickers/", "/media/"].contains(where: { path.hasPrefix($0) }))
    }

    static func stickerID(_ path: String) -> String? {
        if path.hasPrefix("media:sticker/") { return String(path.dropFirst("media:sticker/".count)) }
        guard path.hasPrefix("/stickers/") else { return nil }
        return String(path.dropFirst("/stickers/".count).dropLast(".svg".count))
    }
}

struct DemoAvatar: View {
    let id: String
    let name: String

    var body: some View {
        let (first, second) = DemoMedia.avatarColors(id)
        GeometryReader { proxy in
            LinearGradient(colors: [.hex(first), .hex(second)], startPoint: .topLeading, endPoint: .bottomTrailing)
                .overlay {
                    Text(DemoMedia.initials(name))
                        .font(.system(size: min(proxy.size.width, proxy.size.height) * 0.4, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                }
        }
        .accessibilityHidden(true)
    }
}

enum DemoPictureShape {
    case landscape, portrait, square

    var size: CGSize {
        switch self {
        case .landscape: CGSize(width: 600, height: 400)
        case .portrait: CGSize(width: 300, height: 400)
        case .square: CGSize(width: 400, height: 400)
        }
    }
}

struct DemoPicture: View {
    let key: String
    var shape: DemoPictureShape = .landscape
    var contentMode: ContentMode = .fill
    var video = false

    var body: some View {
        let size = shape.size
        let hash = DemoMedia.hash(key)
        Canvas { context, canvas in
            var ink = context
            ink.scaleBy(x: canvas.width / size.width, y: canvas.height / size.height)
            let bounds = CGRect(origin: .zero, size: size)
            ink.fill(Path(bounds), with: .color(.hex(DemoMedia.palette[Int(hash % 8)])))
            drawPattern(ink, in: bounds, index: (hash >> 16) % 4)
            if video { drawPlaySymbol(ink, in: bounds) }
        }
        .aspectRatio(size, contentMode: contentMode)
        .clipped()
        .accessibilityHidden(true)
    }

    private func drawPattern(_ context: GraphicsContext, in bounds: CGRect, index: UInt32) {
        let width = bounds.width
        let height = bounds.height
        let paint = GraphicsContext.Shading.color(.white.opacity(0.22))
        var pattern = Path()
        switch index {
        case 0:
            for x in stride(from: CGFloat(20), to: width, by: 40) {
                for y in stride(from: CGFloat(20), to: height, by: 40) {
                    pattern.addEllipse(in: CGRect(x: x - 6, y: y - 6, width: 12, height: 12))
                }
            }
            context.fill(pattern, with: paint)
        case 1:
            for x in stride(from: CGFloat(0), through: ceil((width + height) / 40) * 40, by: 40) {
                pattern.move(to: CGPoint(x: x, y: 0))
                pattern.addLine(to: CGPoint(x: x - height, y: height))
            }
            context.stroke(pattern, with: paint, lineWidth: 8)
        case 2:
            for radius in stride(from: CGFloat(40), through: ceil(hypot(width, height) / 80) * 40, by: 40) {
                pattern.addEllipse(in: CGRect(x: bounds.midX - radius, y: bounds.midY - radius,
                                             width: 2 * radius, height: 2 * radius))
            }
            context.stroke(pattern, with: paint, lineWidth: 8)
        default:
            for x in stride(from: CGFloat(20), to: width, by: 40) {
                pattern.move(to: CGPoint(x: x, y: 0))
                pattern.addLine(to: CGPoint(x: x, y: height))
            }
            for y in stride(from: CGFloat(20), to: height, by: 40) {
                pattern.move(to: CGPoint(x: 0, y: y))
                pattern.addLine(to: CGPoint(x: width, y: y))
            }
            context.stroke(pattern, with: paint, lineWidth: 3)
        }
    }

    private func drawPlaySymbol(_ context: GraphicsContext, in bounds: CGRect) {
        let x = bounds.midX
        let y = bounds.midY
        let radius = min(bounds.width, bounds.height) * 0.14
        let circle = CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)
        context.fill(Path(ellipseIn: circle), with: .color(.black.opacity(0.35)))
        var triangle = Path()
        triangle.move(to: CGPoint(x: x - 0.35 * radius, y: y - 0.5 * radius))
        triangle.addLine(to: CGPoint(x: x - 0.35 * radius, y: y + 0.5 * radius))
        triangle.addLine(to: CGPoint(x: x + 0.55 * radius, y: y))
        triangle.closeSubpath()
        context.fill(triangle, with: .color(.white))
    }
}

struct DemoSticker: View {
    let id: String

    var body: some View {
        let hash = DemoMedia.hash("sticker/\(id)") // i18n-ignore: hash input
        Canvas { context, size in
            var ink = context
            ink.scaleBy(x: size.width / 160, y: size.height / 160)
            let tile = Path(roundedRect: CGRect(x: 8, y: 8, width: 144, height: 144), cornerRadius: 32)
            ink.fill(tile, with: .color(.hex(DemoMedia.palette[Int(hash % 8)])))

            let paint = GraphicsContext.Shading.color(.white.opacity(0.9))
            switch (hash >> 16) % 4 {
            case 0:
                ink.fill(Path(ellipseIn: CGRect(x: 44, y: 44, width: 72, height: 72)), with: paint)
            case 1, 2:
                let points = (hash >> 16) % 4 == 1
                    ? [CGPoint(x: 80, y: 42), CGPoint(x: 118, y: 110), CGPoint(x: 42, y: 110)]
                    : [CGPoint(x: 80, y: 40), CGPoint(x: 120, y: 80), CGPoint(x: 80, y: 120), CGPoint(x: 40, y: 80)]
                var glyph = Path()
                glyph.addLines(points)
                glyph.closeSubpath()
                ink.fill(glyph, with: paint)
            default:
                ink.stroke(Path(ellipseIn: CGRect(x: 46, y: 46, width: 68, height: 68)), with: paint, lineWidth: 14)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}
