// A community listing's source (no creator account): the source link, the official website when
// known, and the data credit its licences ask for ("© OpenStreetMap contributors (ODbL)", …).
//
// Web counterpart: frontend/src/lib/components/CommunityListingSource.tsx
import SocialHubKit
import SwiftUI

struct CommunityListingSource: View {
    @Environment(\.theme) private var theme
    let source: ListingSource
    var website: String? = nil
    var space = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !space {
                // One clear action for an event: its own page (or the listing it came from).
                if let url = URL(string: website ?? source.url) {
                    Link(destination: url) {
                        Label(L10n.Events.openWebsite, systemImage: "arrow.up.right.square")
                            .font(.lexend(15, .medium)).foregroundStyle(theme.ink)
                            .padding(.horizontal, 18).padding(.vertical, 11)
                            .background(Capsule().fill(theme.surface))
                            .overlay(Capsule().strokeBorder(theme.line, lineWidth: 1))
                            .shadow(color: theme.shadow, radius: 4, x: 0, y: 2)
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(L10n.Events.openWebsiteFor(name: source.name))
                    .accessibilityIdentifier("community-listing-website")
                }
                creditText
            } else {
            Text(space ? L10n.Places.spaceListing : L10n.Places.communityListing)
                .font(.lexend(13.6)).foregroundStyle(theme.muted)
            if let website, let url = URL(string: website) {
                linkButton("\(L10n.Places.website) ↗", url: url, label: L10n.Places.website, identifier: // i18n-ignore: arrow only
                            "community-listing-website")
            }
            if let url = URL(string: source.url) {
                linkButton("\(source.name) ↗", url: url, label: L10n.Places.sourceName(name: source.name), identifier: // i18n-ignore: source name
                            "community-listing-source")
            }
            creditText
            }
        }
    }

    @ViewBuilder private var creditText: some View {
        let credit = ListingAttribution.text(source)
        if !credit.isEmpty {
            Text(credit)
                .font(.lexend(13.6)).foregroundStyle(theme.muted)
                .accessibilityIdentifier("community-listing-attribution")
        }
    }

    private func linkButton(_ title: String, url: URL, label: String, identifier: String) -> some View {
        Link(destination: url) {
            Text(title)
                .font(.lexend(15, .medium)).foregroundStyle(theme.ink)
                .padding(.horizontal, 18)
                .padding(.vertical, 11)
                .background(Capsule().fill(theme.surface))
                .overlay(Capsule().strokeBorder(theme.line, lineWidth: 1))
                .shadow(color: theme.shadow, radius: 4, x: 0, y: 2)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }
}
