// Demo filler on screen: which posts, events and spaces are the marked sample content of the
// live app (guests and signed-in accounts alike), the lists that put it after every real group,
// and the small hint where an action on it would be. Nothing about filler reaches the core.
//
// Web counterparts: frontend/src/lib/demo-filler.ts, frontend/src/lib/components/DummyLabel.tsx
// (DummyHint), frontend/src/lib/pages/PostsPage.tsx, EventsPage.tsx, SpacesPage.tsx
import SwiftUI
import SocialHubKit

extension AppModel {
    /// A sample post shown as filler (never one from the core).
    func isFiller(post: Post) -> Bool {
        GuestPreviewLabel.enabled && post.live != true && fixtures.posts.contains { $0.id == post.id }
    }

    func isFiller(event: EventItem) -> Bool {
        GuestPreviewLabel.enabled && event.live != true && fixtures.events.contains { $0.id == event.id }
    }

    /// A sample or example person shown as filler (never a live account, never you).
    func isFiller(person: Person) -> Bool {
        GuestPreviewLabel.enabled && person.id != "me" && !person.id.hasPrefix(LiveMirror.personPrefix)
            && (DemoFiller.isDemoFiller(person) || fixtures.people.contains { $0.id == person.id })
    }

    func isFiller(space: SpaceItem) -> Bool {
        GuestPreviewLabel.enabled && fixtures.spaces.contains { $0.id == space.id }
    }
}

/// Web `DummyHint`: a muted line where a filler item's action would be (`DemoFiller.Hint`).
struct DummyHint: View {
    @Environment(\.theme) private var theme
    let text: String
    var alignment: TextAlignment = .center
    init(_ text: String, alignment: TextAlignment = .center) { self.text = text; self.alignment = alignment }

    var body: some View {
        Text(text)
            .font(.lexend(13))
            .foregroundStyle(theme.muted)
            .multilineTextAlignment(alignment)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("dummy-hint")
    }
}
