// A post (or the posts at one map spot) over the map on iPhone, in the shared BottomSheet: the map
// stays where it was behind it. iPad and Mac keep the centred card (PostsDialog).
//
// Web counterparts: frontend/src/lib/components/PostSheet.tsx, PostSheet.css,
// frontend/tests/flows/post-sheet.spec.ts
import SwiftUI
import SocialHubKit

struct PostSheet<Content: View>: View {
    @Environment(\.theme) private var theme
    var label: String
    var closeLabel: String
    var identifier: String
    var titleIdentifier = "bottom-sheet-title"
    let close: () -> Void
    var next: (() -> Void)? = nil
    @ViewBuilder var content: () -> Content

    var body: some View {
        BottomSheet(title: label, closeIdentifier: "\(identifier)-close", closeLabel: closeLabel,
                    identifier: identifier, titleIdentifier: titleIdentifier, accessory: next.map { AnyView(nextButton($0)) }, swipeUp: next,
                    close: close, content: content)
            .presentationBackground(.clear)
            .modifier(PostActionsHost())
    }

    private func nextButton(_ next: @escaping () -> Void) -> some View {
        Button(action: next) {
            Image(systemName: "chevron.down")
                .font(.system(size: 16, weight: .semibold)).foregroundStyle(theme.ink)
                .frame(width: 44, height: 44)
                .background(Circle().fill(theme.surfaceStrong))
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(L10n.Posts.a11yNextMedia)
        .accessibilityIdentifier("latest-next")
    }
}
