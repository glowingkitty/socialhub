import SwiftUI
import SocialHubKit

/// The "@" suggestions under a text field (spaces, events, your projects), shared by composers
/// that mention things (docs/specs/chat-mentions.md). The logic is SocialHubKit `ChatMentions`;
/// the rows are the shared `MentionPicker`. Picking writes "@Name " into the text and remembers
/// the snapshot. Web counterpart: `MentionPicker` with `chat-mentions.ts`.
struct MentionSuggestions: View {
    @Environment(AppModel.self) private var model
    @Binding var text: String
    @Binding var picked: [ChatMention]
    /// Only while the field has focus.
    let active: Bool

    var body: some View {
        if active, let match = ChatMentions.query(in: text, picked: picked.map(\.name)) {
            let rows = ChatMentions.candidates(match.query, spaces: model.catalogSpaces, events: model.catalogEvents,
                                               projects: model.projects(of: "me"), meId: model.state.me.id)
            MentionPicker(query: match.query, spaces: rows.spaces, events: rows.events, active: 0) { candidate in
                picked.append(candidate.mention)
                text = ChatMentions.insert(candidate.mention.name, prefix: match.prefix)
            }
        }
    }
}

/// Text people wrote with its "@" mentions highlighted and tappable (chat bubbles use the same
/// `ChatMentions.parts`; web `.mention-inline`). Links in the text stay links.
struct MentionText: View {
    @Environment(\.theme) private var theme
    let text: String
    let mentions: [ChatMention]
    var onOpen: ((ChatMention) -> Void)? = nil

    private static let scheme = "socialhub-mention"

    private static func url(_ mention: ChatMention) -> URL? {
        var components = URLComponents()
        components.scheme = scheme
        components.host = mention.kind.rawValue
        components.path = "/" + mention.id
        return components.url
    }

    var body: some View {
        let named = ChatMentions.inText(text, mentions)
        Text(attributed(named))
            .environment(\.openURL, OpenURLAction { url in
                guard url.scheme == Self.scheme else { return .systemAction }
                if let mention = named.first(where: { Self.url($0) == url }) { onOpen?(mention) }
                return .handled
            })
    }

    private func attributed(_ named: [ChatMention]) -> AttributedString {
        ChatMentions.parts(text, named).reduce(into: AttributedString()) { out, run in
            if let mention = run.mention {
                var segment = AttributedString(run.text)
                segment.font = .lexend(16, .semibold)
                segment.backgroundColor = theme.accent.opacity(0.14)
                if onOpen != nil { segment.link = Self.url(mention) }
                out += segment
                return
            }
            for part in ChatMessages.textParts(run.text) {
                var segment = AttributedString(part.text)
                if let url = part.url { segment.link = url; segment.underlineStyle = .single }
                out += segment
            }
        }
    }
}
