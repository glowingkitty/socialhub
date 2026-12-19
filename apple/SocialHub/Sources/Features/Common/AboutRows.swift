// About me rows: home cities, home address and where you met as plain label + value rows
// between thin lines (no map cards). Addresses and places open in Maps.
//
// Web counterparts: frontend/src/lib/components/ProfileCards.tsx (".about-rows"),
// frontend/src/lib/components/ProfileCards.css, frontend/src/lib/places.ts (mapsHref)
import SwiftUI
import SocialHubKit

/// The rows' container: a line above, each row ends with a line.
struct AboutRows<Content: View>: View {
    @Environment(\.theme) private var theme
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(theme.line).frame(height: 1).accessibilityHidden(true)
            content
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("about-rows")
    }
}

struct AboutRow: View {
    @Environment(\.theme) private var theme
    let label: String
    let value: String
    /// "Not recorded": shown muted.
    var empty = false
    /// Tappable value (opens Maps) and its accessibility label.
    var action: (() -> Void)? = nil
    var actionLabel: String? = nil
    /// Section icon (24-box stroke path) shown with the heading in the accent colour.
    var icon: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let icon {
                SectionHeader(glyph: icon, title: label)
            } else {
                Text(label)
                    .font(.lexend(12, .semibold))
                    .foregroundStyle(theme.muted)
                    .accessibilityAddTraits(.isHeader)
            }
            if let action {
                Button(action: action) {
                    Text(value)
                        .underline(true, color: theme.ink.opacity(0.35))
                        .font(.lexend(16))
                        .foregroundStyle(theme.ink)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.pressableFlat)
                .accessibilityLabel(actionLabel ?? value)
            } else {
                Text(value)
                    .font(.lexend(16))
                    .foregroundStyle(empty ? theme.muted : theme.ink)
                    .multilineTextAlignment(.leading)
            }
        }
        .padding(.vertical, 12).padding(.horizontal, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) { Rectangle().fill(theme.line).frame(height: 1).accessibilityHidden(true) }
        .accessibilityElement(children: .contain)
    }
}

enum MapsLink {
    /// An Apple Maps link for a label and optional coordinates (web `mapsHref`).
    static func url(label: String, point: GeoPoint?) -> URL? {
        var components = URLComponents(string: "https://maps.apple.com/")
        var items = [URLQueryItem(name: "q", value: label)]
        if let point {
            items.insert(URLQueryItem(name: "ll", value: String(format: "%.6f,%.6f", point.latitude, point.longitude)), at: 0)
        }
        components?.queryItems = items
        return components?.url
    }

    /// "Name · Address · City, Country" (web ProfileCards `placeLine`).
    static func placeLine(_ place: MeetingPlace) -> String {
        var parts = [place.name]
        if let address = place.address, !address.isEmpty { parts.append(address) }
        if let city = place.city, !city.isEmpty {
            if let country = place.country, !country.isEmpty { parts.append("\(city), \(country)") } else { parts.append(city) } // i18n-ignore: place data joined with a comma
        }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    static func placeLabel(_ place: MeetingPlace) -> String {
        [place.name, place.address ?? "", place.city ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
    }
}
