// The end of the public People directory (docs/specs/message-requests.md "Public profiles in
// People"): three square placeholder cards of the final card size (so nothing jumps when the page
// arrives), gently pulsing unless motion is reduced. The next page loads as soon as this row is
// laid out near the screen (the list is lazy, like the web's 600px IntersectionObserver margin).
// A failed load shows "Public profiles couldn’t load." (or "More public profiles…") and Try again.
//
// Web counterparts: frontend/src/lib/components/DirectoryMore.tsx, DirectoryMore.css
import SwiftUI
import SocialHubKit

struct DirectoryMoreView: View {
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    let loading: Bool
    let failed: Bool
    /// Nothing loaded yet (the first page failed).
    let empty: Bool
    /// The People grid's columns, so the placeholders match the cards.
    let columns: [GridItem]
    let onMore: () -> Void

    @State private var dim = true

    var body: some View {
        if failed {
            VStack(spacing: 10) {
                Text(empty ? MessageRequestCopy.directoryFailed : MessageRequestCopy.directoryMoreFailed)
                    .font(.lexend(14.4))
                    .foregroundStyle(theme.muted)
                    .multilineTextAlignment(.center)
                ProfileButton(title: L10n.Common.retry, kind: .outline, identifier: "directory-more-retry", action: onMore)
            }
            .frame(maxWidth: .infinity)
            .padding(.bottom, 24)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("directory-more-failed")
        } else {
            LazyVGrid(columns: Array(columns.prefix(3)), alignment: .leading, spacing: CollectionLayout.gap) {
                ForEach(0..<min(3, max(1, columns.count)), id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(theme.surfaceSoft)
                        .aspectRatio(1, contentMode: .fit)
                        .opacity(reduced ? 1 : (dim ? 0.55 : 1))
                }
            }
            .padding(.bottom, 24)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(loading ? MessageRequestCopy.directoryLoading : "")
            .accessibilityIdentifier("directory-more")
            .onAppear {
                guard !reduced else { return }
                withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) { dim = false }
            }
            // Laid out near the screen: the next page (again after each page while still here).
            .task(id: loading) {
                if !loading { onMore() }
            }
        }
    }
}
