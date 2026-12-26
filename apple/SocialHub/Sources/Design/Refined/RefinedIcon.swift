// A Lucide line icon. Names and drawings are generated (SocialHubKit `LucideIcon`); which icon stands
// for which of the app's names is in `RefinedIcons`. The control around an icon carries the name for
// VoiceOver, never the icon itself.
//
// Web counterparts: frontend/src/lib/components/Lucide.tsx, frontend/src/lib/refined-icons.ts
import SwiftUI
import SocialHubKit

struct RefinedIcon: View {
    let icon: LucideIcon
    var size: CGFloat = 24
    /// In the icon's 24-unit box, like the web's `stroke-width`.
    var lineWidth: CGFloat = 2
    var filled = false

    init(_ icon: LucideIcon, size: CGFloat = 24, lineWidth: CGFloat = 2, filled: Bool = false) {
        self.icon = icon
        self.size = size
        self.lineWidth = lineWidth
        self.filled = filled
    }

    var body: some View {
        let shape = LucideShape(drawing: LucidePaths.path(icon.path))
        ZStack {
            if filled { shape.fill(.foreground) }
            if let dots = icon.dots { LucideShape(drawing: LucidePaths.path(dots)).fill(.foreground) }
            shape.stroke(.foreground, style: StrokeStyle(lineWidth: lineWidth * size / 24, lineCap: .round, lineJoin: .round))
        }
        .frame(width: size, height: size)
        .flipsForRightToLeftLayoutDirection(icon.isDirectional)
        .accessibilityHidden(true)
    }
}

private struct LucideShape: Shape {
    let drawing: Path

    func path(in rect: CGRect) -> Path {
        drawing.applying(CGAffineTransform(translationX: rect.minX, y: rect.minY).scaledBy(x: rect.width / 24, y: rect.height / 24))
    }
}

/// Every drawing is read once.
@MainActor
private enum LucidePaths {
    static var read: [String: Path] = [:]

    static func path(_ data: String) -> Path {
        if let path = read[data] { return path }
        let path = SVGShape(data, viewBox: CGSize(width: 24, height: 24)).path(in: CGRect(x: 0, y: 0, width: 24, height: 24))
        read[data] = path
        return path
    }
}
