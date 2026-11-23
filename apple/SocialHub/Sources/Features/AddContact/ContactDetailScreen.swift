// A saved contact's profile (`.contact(id)`): breadcrumb, curved header with the photo (or
// initials), name and "Met at …", then the About me cards: "You can contact me via" (linked
// accounts and phone), Home cities, Home address, "We met here" (map, place, date added),
// notes, and Edit / Delete (with confirmation). Works full screen under the top bar and in the
// wide-screen context pane.
//
// Web counterparts: frontend/src/lib/components/SocialContactDetail.tsx,
// frontend/src/lib/pages/ProfilePage.tsx (contact profile), frontend/src/lib/components/ProfileCards.tsx,
// ProfileCards.css, frontend/src/lib/components/AppShell.tsx (contact panel, missing contact)
import SwiftUI
import SocialHubKit

struct ContactDetailScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    @Environment(\.shellMetrics) private var metrics
    @Environment(\.openURL) private var openURL
    let contactId: String

    @State private var revealed: String?
    @State private var confirmDelete = false

    var body: some View {
        GeometryReader { proxy in
            let inPane = proxy.frame(in: .global).minX > 200
            let top: CGFloat = inPane ? 20 : 70
            if let contact = model.savedContact(contactId) {
                page(contact, width: proxy.size.width, top: top, inPane: inPane)
            } else {
                missing(top: top)
            }
        }
        .background(theme.page)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("contact-detail")
    }

    private func back() {
        animate(reduced, Motion.page(reduced:)) { model.pop() }
    }

    // MARK: Page

    private func page(_ contact: SavedContact, width: CGFloat, top: CGFloat, inPane: Bool) -> some View {
        let name = ContactBook.displayName(contact)
        return ScrollView {
            VStack(spacing: 0) {
                header(contact, name: name, width: width, top: top)
                cards(contact, name: name)
                    .frame(width: max(0, min(width - 30, 400)))
                    .padding(.top, 8)
                    .padding(.bottom, inPane ? 30 : metrics.bottomInset)
            }
            .frame(width: width)
        }
        .scrollIndicators(.hidden)
        .overlay(alignment: .topLeading) {
            Breadcrumb(title: model.breadcrumbTitle, action: back)
                .padding(.leading, 15)
                .padding(.top, top)
        }
    }

    private func header(_ contact: SavedContact, name: String, width: CGFloat, top: CGFloat) -> some View {
        let metAt = contact.meetingPlace?.name
        return ZStack(alignment: .top) {
            Circle()
                .fill(theme.accentSoft)
                .frame(width: 587, height: 587)
                .offset(y: -587 + top + 140)
                .frame(width: width, height: top + 140, alignment: .top)
                .clipped()
                .accessibilityHidden(true)
            VStack(spacing: 8) {
                ContactPortrait(photoId: contact.photoId, name: name, size: 150)
                    .overlay(Circle().strokeBorder(theme.surface, lineWidth: 4))
                    .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
                Text(name)
                    .font(.lexend(24, .bold))
                    .foregroundStyle(theme.ink)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("contact-name-heading")
                if let metAt, !metAt.isEmpty {
                    Text("Met at \(metAt)")
                        .font(.lexend(14))
                        .foregroundStyle(theme.muted)
                }
            }
            .padding(.top, top + 56)
            .padding(.horizontal, 15)
        }
        .frame(width: width)
        .padding(.bottom, 16)
    }

    // MARK: Cards

    private struct Channel: Identifiable {
        var id: String
        var icon: ContactIconPlatform
        var label: String
        var href: String?
        var note: String?
        var app: String
    }

    private func channels(_ contact: SavedContact) -> [Channel] {
        var list = (contact.accounts ?? []).map { account in
            Channel(id: account.id, icon: .platform(account.platform), label: account.label, href: account.href,
                    note: account.note, app: account.platform.displayName)
        }
        let phone = contact.phone.trimmingCharacters(in: .whitespaces)
        if !phone.isEmpty {
            let digits = phone.filter { $0.isNumber || $0 == "+" }
            list.append(Channel(id: "phone", icon: .phone, label: phone, href: "tel:\(digits)", note: nil, app: "Phone"))
        }
        if !contact.email.isEmpty {
            list.append(Channel(id: "email", icon: .platform(.link), label: contact.email, href: "mailto:\(contact.email)", note: nil, app: "Email"))
        }
        return list
    }

    private func cards(_ contact: SavedContact, name: String) -> some View {
        VStack(spacing: 16) {
            box(title: "You can contact me via") { channelList(contact) }
            if let cities = contact.homeCities, !cities.isEmpty {
                box(title: "Home cities") {
                    ChipFlow(spacing: 8, lineSpacing: 6, centered: true) {
                        ForEach(cities, id: \.self) { city in
                            Text(city)
                                .font(.lexend(12.8))
                                .foregroundStyle(theme.ink)
                                .padding(.horizontal, 12).padding(.vertical, 5)
                                .background(Capsule().fill(theme.surfaceSoft))
                        }
                    }
                }
            }
            if let address = contact.homeAddress {
                box(title: "Home address") {
                    VStack(spacing: 12) {
                        if let point = address.point {
                            MapPreviewView(point: point, small: true, span: 1500)
                        }
                        Button { openMaps(label: address.label, point: address.point) } label: {
                            Text(address.label).font(.lexend(14.4)).underline().foregroundStyle(theme.ink)
                        }
                        .buttonStyle(.pressableFlat)
                        .accessibilityLabel("Open \(name)'s home address in Maps")
                    }
                }
            }
            box(title: "We met here") { metHere(contact) }
            if !contact.notes.isEmpty {
                Text(contact.notes)
                    .font(.lexend(13.6))
                    .foregroundStyle(theme.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14).padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.surfaceSoft))
            }
            actions(contact, name: name)
            Text("Saved only on this device.")
                .font(.lexend(10.4))
                .foregroundStyle(theme.muted)
        }
        .multilineTextAlignment(.center)
    }

    private func box<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 12) {
            Text(title)
                .font(.lexend(16, .semibold))
                .foregroundStyle(theme.muted)
                .accessibilityAddTraits(.isHeader)
            content()
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 14).padding(.vertical, 16)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
        .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
    }

    @ViewBuilder
    private func channelList(_ contact: SavedContact) -> some View {
        let list = channels(contact)
        if list.isEmpty {
            Text("No accounts or phone number yet.").font(.lexend(13.6)).foregroundStyle(theme.muted)
        } else {
            ChipFlow(spacing: 14, lineSpacing: 12, centered: true) {
                ForEach(list) { channel in channelItem(channel) }
            }
            if let shown = list.first(where: { $0.id == revealed }) {
                Text(shown.label + (shown.note.map { " · \($0)" } ?? ""))
                    .font(.lexend(12))
                    .foregroundStyle(theme.accent)
                    .accessibilityAddTraits(.updatesFrequently)
            }
        }
    }

    private func channelItem(_ channel: Channel) -> some View {
        let label: String
        switch channel.icon {
        case .phone: label = "Call \(channel.label)"
        case .platform(.link): label = "Open \(channel.label)"
        case .platform: label = "Open \(channel.app) \(channel.label)"
        }
        return VStack(spacing: 4) {
            Button {
                if let href = channel.href, let url = URL(string: href) {
                    openURL(url)
                } else {
                    revealed = revealed == channel.id ? nil : channel.id
                }
            } label: {
                iconView(channel.icon)
            }
            .buttonStyle(.pressableFlat)
            .accessibilityLabel(channel.href == nil ? "Show \(channel.app) \(channel.label)" : label)
            Text(channel.label)
                .font(.lexend(10.4))
                .foregroundStyle(theme.muted)
                .lineLimit(1)
                .truncationMode(.tail)
                .accessibilityHidden(true)
        }
        .frame(width: 64)
    }

    @ViewBuilder
    private func iconView(_ icon: ContactIconPlatform) -> some View {
        switch icon {
        case .phone: PlatformIconView(phone: 46)
        case .platform(let platform): PlatformIconView(platform)
        }
    }

    @ViewBuilder
    private func metHere(_ contact: SavedContact) -> some View {
        if let place = contact.meetingPlace {
            if let point = place.point {
                Button { openMaps(label: [place.name, place.address, place.city].compactMap { $0 }.joined(separator: ", "), point: point) } label: {
                    MapPreviewView(point: point, label: place.name, span: 1500)
                }
                .buttonStyle(.pressableFlat)
                .accessibilityLabel("Open \(place.name) in Maps")
            } else {
                Text(place.name).font(.lexend(15.2, .semibold)).foregroundStyle(theme.ink)
            }
            let details = metDetails(place)
            let added = Self.formatDate(contact.addedAt)
            let lines = [details, added.isEmpty ? "" : "Added \(added)"].filter { !$0.isEmpty }
            if !lines.isEmpty {
                Text(lines.joined(separator: "\n"))
                    .font(.lexend(12.8))
                    .foregroundStyle(theme.muted)
                    .lineSpacing(4)
            }
        } else {
            let added = Self.formatDate(contact.addedAt)
            Text("Not recorded" + (added.isEmpty ? "" : " · added \(added)") + ".")
                .font(.lexend(13.6))
                .foregroundStyle(theme.muted)
        }
    }

    private func metDetails(_ place: MeetingPlace) -> String {
        var parts: [String] = []
        if let address = place.address, !address.isEmpty { parts.append(address) }
        if let city = place.city, !city.isEmpty {
            if let country = place.country, !country.isEmpty { parts.append("\(city), \(country)") } else { parts.append(city) }
        }
        return parts.joined(separator: " · ")
    }

    static func formatDate(_ iso: String?) -> String {
        guard let iso else { return "" }
        let parser = ISO8601DateFormatter()
        parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let date = parser.date(from: iso) ?? ISO8601DateFormatter().date(from: iso)
        guard let date else { return "" }
        return date.formatted(.dateTime.day().month(.wide).year())
    }

    private func openMaps(label: String, point: GeoPoint?) {
        var components = URLComponents(string: "https://maps.apple.com/")
        var items = [URLQueryItem(name: "q", value: label)]
        if let point {
            items.insert(URLQueryItem(name: "ll", value: String(format: "%.6f,%.6f", point.latitude, point.longitude)), at: 0)
        }
        components?.queryItems = items
        if let url = components?.url { openURL(url) }
    }

    // MARK: Actions

    private func actions(_ contact: SavedContact, name: String) -> some View {
        ChipFlow(spacing: 14, lineSpacing: 10, centered: true) {
            Button { model.editContact(contact.id, reduced: reduced) } label: {
                Text("Edit contact")
                    .font(.lexend(16, .bold))
                    .foregroundStyle(theme.inverse)
                    .padding(.horizontal, 18)
                    .frame(minWidth: 168, minHeight: 44)
                    .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(theme.accent))
            }
            .buttonStyle(.pressable)
            .accessibilityIdentifier("contact-edit")
            if confirmDelete {
                Button { delete(contact) } label: {
                    Text("Delete \(name)")
                        .font(.lexend(16, .bold))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 18)
                        .frame(minWidth: 168, minHeight: 44)
                        .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(Color.hex(0xa52a2a)))
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("contact-delete-confirm")
                TextLink(title: "Keep contact", color: theme.muted, size: 13.6) { confirmDelete = false }
            } else {
                TextLink(title: "Delete contact", color: theme.muted, size: 13.6) { confirmDelete = true }
                    .accessibilityIdentifier("contact-delete")
            }
        }
        .padding(.top, 8)
        .animation(Motion.fade, value: confirmDelete)
    }

    private func delete(_ contact: SavedContact) {
        Haptics.tap()
        animate(reduced, Motion.page(reduced:)) {
            model.pop()
            model.deleteContact(contact.id)
        }
        model.notify("Contact deleted from this device.")
    }

    private func missing(top: CGFloat) -> some View {
        VStack(spacing: 16) {
            Text("This contact isn’t saved on this device.")
                .font(.lexend(16))
                .foregroundStyle(theme.ink)
            Button(action: back) { PrimaryPill(title: "Close") }
                .buttonStyle(.pressable)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, top + 60)
        .frame(maxHeight: .infinity, alignment: .top)
    }
}
