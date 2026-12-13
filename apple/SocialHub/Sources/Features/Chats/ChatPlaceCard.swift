// Web counterpart: frontend/src/lib/components/ChatPlaceCard.tsx.
import SocialHubKit
import SwiftUI
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

struct ChatPlaceCard: View {
    @Environment(\.theme) private var theme
    @Environment(\.openURL) private var openURL

    let place: ChatPlace
    let width: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 3.2) {
            Text(place.name).font(.lexend(15.2, .semibold)).foregroundStyle(theme.ink)
            if let category = place.category {
                Text(category.prefix(1).uppercased() + category.dropFirst())
                    .font(.lexend(13.1)).foregroundStyle(theme.muted)
            }
            if let street = place.streetAddress {
                Text(street).font(.lexend(13.1)).foregroundStyle(theme.muted)
            }
            if !place.locality.isEmpty {
                Text(place.locality).font(.lexend(13.1)).foregroundStyle(theme.muted)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) { actions }.fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading, spacing: 6) { actions }
            }
            .padding(.top, 5.6)
        }
        .padding(9.6)
        .frame(width: width, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 9.6).fill(theme.surfaceSoft)
                .overlay(alignment: .leading) { Rectangle().fill(theme.accent).frame(width: 3) }
                .clipShape(RoundedRectangle(cornerRadius: 9.6))
                .overlay(RoundedRectangle(cornerRadius: 9.6).strokeBorder(theme.line))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chat-place-card")
    }

    @ViewBuilder private var actions: some View {
        Button(action: openGoogle) {
            label(L10n.Chats.placeGoogleMaps, icon: "map-googlemaps")
        }
        .buttonStyle(.pressable)
        .accessibilityIdentifier("chat-place-google-maps")
        if let url = place.appleMaps {
            Link(destination: url) {
                label(L10n.Chats.placeAppleMaps, icon: "map-apple")
            }
            .buttonStyle(.pressable)
            .accessibilityIdentifier("chat-place-apple-maps")
        }
    }

    private func label(_ title: String, icon: String) -> some View {
        HStack(spacing: 5.1) {
            Image(icon).resizable().scaledToFit().frame(width: 14.4, height: 14.4)
                .accessibilityHidden(true)
            Text(title).font(.lexend(12.8, .semibold))
        }
        .foregroundStyle(theme.ink)
        .padding(.horizontal, 7.7)
        .frame(minHeight: 44)
        .background(RoundedRectangle(cornerRadius: 8).fill(theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(theme.line))
        .contentShape(Rectangle())
    }

    private func openGoogle() {
        guard let fallback = place.googleMaps else { return }
        if let app = place.googleMapsApp {
            #if os(iOS)
            if UIApplication.shared.canOpenURL(app) {
                UIApplication.shared.open(app) { opened in
                    if !opened { openURL(fallback) }
                }
                return
            }
            #elseif os(macOS)
            if NSWorkspace.shared.urlForApplication(toOpen: app) != nil, NSWorkspace.shared.open(app) { return }
            #endif
        }
        openURL(fallback)
    }
}
