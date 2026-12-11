// The one audience icon language, drawn from the web's SVG paths (SocialHubKit `AudienceKind`):
// GLOBE = Public / Everyone · PEOPLE = Met · STAR = Close friends; the heart is for likes only.
// Used by the post composer (trigger and picker), the author's post icons, the change-audience
// dialog, profiles (Met / Close friend), events and projects and the People and Posts filters.
//
// Web counterparts: frontend/src/lib/components/AudienceIcon.tsx, frontend/src/lib/styles.css
// (.audience-icon), frontend/src/lib/components/PostCard.tsx (LinkIcon)
import SwiftUI
import SocialHubKit

struct AudienceIconView: View {
    let kind: AudienceKind
    var size: CGFloat = 18

    var body: some View {
        StrokedGlyph(paths: kind.paths, lineWidth: AudienceGlyph.lineWidth, size: size)
    }
}

/// The share-link glyph of the author's link icon (web PostCard `LinkIcon`).
struct PostLinkIconView: View {
    var size: CGFloat = 18

    var body: some View {
        StrokedGlyph(paths: PostOwnIcons.linkPaths, lineWidth: PostOwnIcons.linkLineWidth, size: size)
    }
}

/// Outline SVG paths in the 18×18 view box, stroked in the foreground colour.
private struct StrokedGlyph: View {
    let paths: [String]
    let lineWidth: Double
    let size: CGFloat

    var body: some View {
        let box = CGSize(width: AudienceGlyph.viewBox, height: AudienceGlyph.viewBox)
        let width = CGFloat(lineWidth) * size / CGFloat(AudienceGlyph.viewBox)
        ZStack {
            ForEach(Array(paths.enumerated()), id: \.offset) { _, data in
                SVGShape(data, viewBox: box)
                    .stroke(style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

extension View {
    /// UI tests only (`-SHUITest`): the glyph a control shows, as its accessibility value
    /// ("glyph:people"), so tests can check one icon language (web `data-audience-icon`).
    @ViewBuilder
    func audienceGlyphHook(_ kind: AudienceKind?) -> some View {
        if let kind, AudienceGlyphHook.enabled {
            accessibilityValue("glyph:\(kind.glyph)") // i18n-ignore: test-only protocol
        } else {
            self
        }
    }
}

enum AudienceGlyphHook {
    static let enabled = ProcessInfo.processInfo.arguments.contains("-SHUITest")
}
