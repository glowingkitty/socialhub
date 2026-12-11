// SwiftUI side of the UI language (docs/i18n.md; kit: SocialHubKit/L10n). Web counterparts:
// frontend/src/lib/i18n/index.ts (`T`, `tRich`), frontend/src/main.tsx (LanguageRoot).
import SwiftUI
import SocialHubKit

/// Rebuilds the app in the new language when it changes (Settings → Appearance → Language) and
/// gives formatters, `Text(date, style:)` and the layout direction the UI language.
struct LanguageRoot<Content: View>: View {
    @State private var language = L10n.language
    @ViewBuilder var content: Content

    var body: some View {
        content
            .id(language)
            .environment(\.locale, L10n.locale)
            .environment(\.layoutDirection, L10n.isRightToLeft ? .rightToLeft : .leftToRight)
            .onReceive(NotificationCenter.default.publisher(for: L10n.didChange)) { _ in
                language = L10n.language
            }
    }
}

/// A message with tags as one `Text`: `<b>…</b>` bold, `<i>…</i>` italic, any other tag
/// (`<link>`, `<terms>`) a link that opens `links[tag]` (an in-app `socialhub:` URL or a web page).
func RichText(_ message: String, links: [String: URL] = [:]) -> Text {
    var attributed = AttributedString()
    for segment in L10n.segments(message) {
        var part = AttributedString(segment.text)
        switch segment.tag {
        case "b"?: part.inlinePresentationIntent = .stronglyEmphasized
        case "i"?: part.inlinePresentationIntent = .emphasized
        case let tag?: if let url = links[tag] { part.link = url }
        case nil: break
        }
        attributed += part
    }
    return Text(attributed)
}
