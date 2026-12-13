// Web counterparts: the BottomSheet content in MessageComposer.tsx and PostComposer.tsx.
import SocialHubKit
import SwiftUI

struct ComposerPlaceShareSheet: View {
    @State private var place: MeetingPlace?
    let close: () -> Void
    let share: (String) -> Void

    var body: some View {
        BottomSheet(title: L10n.Chats.sharePlace, detents: true, footer: AnyView(shareButton), close: close) {
            PlacePicker(value: $place, purpose: .chat, startLocating: true, inSheet: true)
        }
        .accessibilityIdentifier("chat-location-sheet")
    }

    private var shareButton: some View {
        ItemButton(title: L10n.Common.share, kind: .primary, identifier: "chat-place-share") {
            guard let place else { return }
            var lines = [place.name]
            if let latitude = place.latitude, let longitude = place.longitude {
                lines.append("https://www.openstreetmap.org/?mlat=\(latitude)&mlon=\(longitude)") // i18n-ignore: map URL
            }
            share(lines.joined(separator: "\n"))
        }
        .disabled(place == nil)
    }
}

struct ComposerPollSheet: View {
    @State private var poll: PostPollDefinition
    let requiresPublic: Bool
    let action: String
    let close: () -> Void
    let save: (PostPollDefinition?) -> Void

    init(initial: PostPollDefinition, requiresPublic: Bool, action: String,
         close: @escaping () -> Void, save: @escaping (PostPollDefinition?) -> Void) {
        _poll = State(initialValue: initial)
        self.requiresPublic = requiresPublic
        self.action = action
        self.close = close
        self.save = save
    }

    var body: some View {
        BottomSheet(title: L10n.Posts.pollPoll, detents: true, close: close) {
            VStack(alignment: .leading, spacing: 12) {
                PostPollEditor(definition: poll, requiresPublic: requiresPublic) { updated in
                    if let updated { poll = updated } else { save(nil) }
                }
                ItemButton(title: action, kind: .primary, identifier: "composer-poll-save") { save(poll) }
                    .disabled(!poll.normalized.complete)
            }
        }
        .accessibilityIdentifier("composer-poll-sheet")
    }
}
