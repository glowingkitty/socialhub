// Search highlights for fixture text. Web counterpart: frontend/src/lib/search.tsx.
import SwiftUI
import SocialHubKit

private struct SearchHighlightKey: EnvironmentKey {
    static let defaultValue = ""
}

extension EnvironmentValues {
    var searchHighlight: String {
        get { self[SearchHighlightKey.self] }
        set { self[SearchHighlightKey.self] = newValue }
    }
}

enum SearchHighlight {
    static func text(_ value: String, query: String, theme: Theme) -> AttributedString {
        SearchText.chunks(value, query: query).reduce(into: AttributedString()) { combined, part in
            var run = AttributedString(part.text)
            if part.matched {
                run.backgroundColor = theme.accentSoft
                run.foregroundColor = theme.ink
            }
            combined.append(run)
        }
    }
}
