// Web counterpart: frontend/src/lib/components/CommunityListingSource.tsx.
import SocialHubKit
import SwiftUI

struct CommunityListingSource: View {
    @Environment(\.theme) private var theme
    let source: ListingSource

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Community listing")
                .font(.lexend(13.6)).foregroundStyle(theme.muted)
            if let url = URL(string: source.url) {
                Link(destination: url) {
                    Text("\(source.name) ↗")
                        .font(.lexend(15, .medium)).foregroundStyle(theme.ink)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 11)
                        .background(Capsule().fill(theme.surface))
                        .overlay(Capsule().strokeBorder(theme.line, lineWidth: 1))
                        .shadow(color: theme.shadow, radius: 4, x: 0, y: 2)
                }
                .buttonStyle(.pressable)
                .accessibilityLabel("Source \(source.name)")
                .accessibilityIdentifier("community-listing-source")
            }
        }
    }
}
