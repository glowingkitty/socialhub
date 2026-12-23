// A saved contact's About me tab: the messenger circles (everything you saved about a contact
// is yours alone, so each has the lock; what they shared by QR has none; plus adds, Edit changes
// or removes), simple rows for Home cities, Home address and "We met here" (tappable to Maps;
// the "You met at …" scroll target), notes, Edit / Delete (with confirmation) and the storage
// note. Plus the invite state the other tabs show ("Invite Robin to SocialHub to see …").
//
// Web counterparts: frontend/src/lib/components/ProfileCards.tsx, ProfileCards.css,
// frontend/src/lib/components/PrivateMessengers.tsx,
// frontend/src/lib/pages/ProfilePage.tsx (invite-state), ProfilePage.css (.invite-state)
import SwiftUI
import SocialHubKit

struct ContactProfileCards: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    @Environment(\.openURL) private var openURL
    let contact: SavedContact

    @State private var confirmDelete = false

    private var name: String { ContactBook.displayName(contact) }

    var body: some View {
        VStack(spacing: 16) {
            PrivateMessengersView(contact: contact)
            AboutRows {
                if let cities = contact.homeCities, !cities.isEmpty {
                    AboutRow(label: L10n.People.homeCities, value: cities.joined(separator: " · "), icon: ActionGlyph.home)
                        .accessibilityIdentifier("profile-home-cities")
                }
                if let address = contact.homeAddress {
                    AboutRow(label: L10n.People.homeAddress, value: address.label,
                             action: { open(MapsLink.url(label: address.label, point: address.point)) },
                             actionLabel: L10n.People.a11yOpenHomeAddress(name: name), icon: ActionGlyph.home)
                        .accessibilityIdentifier("profile-home-address")
                }
                Group {
                    if let place = contact.meetingPlace {
                        MeetingPlaceDetails(place: place)
                    } else {
                        AboutRow(label: L10n.People.weMetHere, value: L10n.People.notRecorded, empty: true, icon: ActionGlyph.pin)
                            .accessibilityIdentifier("profile-met-here")
                    }
                }
                .metHereScrollTarget()
            }
            if !contact.notes.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    SectionHeader(glyph: ActionGlyph.notes, title: L10n.People.notes)
                    Text(Self.localizedNotes(contact.notes))
                        .font(.lexend(13.6))
                        .foregroundStyle(theme.ink)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 14).padding(.vertical, 12)
                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.surfaceSoft))
                }
                .padding(.horizontal, 4)
                .accessibilityIdentifier("profile-notes")
            }
            actions
            Text(model.guest.isLive ? L10n.People.encryptedBetweenDevices : L10n.People.savedOnlyDevice)
                .font(.lexend(10.4))
                .foregroundStyle(theme.muted)
        }
        .multilineTextAlignment(.center)
        .padding(.top, 8)
        .padding(.bottom, 96) // clear of the floating tab bar
    }

    /// "Last contact on Signal: 2026-11-17" (saved in canonical English) with the date in the UI locale.
    static func localizedNotes(_ notes: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"^Last contact on Signal: (\d{4})-(\d{2})-(\d{2})$"#, options: .anchorsMatchLines) else { return notes }
        var result = notes
        let range = NSRange(notes.startIndex..., in: notes)
        for match in regex.matches(in: notes, range: range).reversed() {
            guard let whole = Range(match.range, in: notes),
                  let y = Range(match.range(at: 1), in: notes).flatMap({ Int(notes[$0]) }),
                  let m = Range(match.range(at: 2), in: notes).flatMap({ Int(notes[$0]) }),
                  let d = Range(match.range(at: 3), in: notes).flatMap({ Int(notes[$0]) }),
                  let date = Calendar.current.date(from: DateComponents(year: y, month: m, day: d)) else { continue }
            result.replaceSubrange(whole, with: L10n.AddContact.importNote(date: date.formatted(date: .long, time: .omitted)))
        }
        return result
    }

    private func open(_ url: URL?) {
        if let url { openURL(url) }
    }

    // MARK: Edit / Delete

    private var actions: some View {
        ChipFlow(spacing: 14, lineSpacing: 10, centered: true) {
            Button { model.editContact(contact.id, reduced: reduced) } label: {
                ActionGlyph(path: ActionGlyph.pencil, color: theme.accent)
                    .frame(width: 48, height: 48)
                    .background(Circle().fill(theme.accentSoft))
            }
            .buttonStyle(.pressable)
            .accessibilityLabel(L10n.People.editContact)
            .accessibilityIdentifier("contact-edit")
            if confirmDelete {
                Button(action: delete) {
                    Text(L10n.People.deleteName(name: name))
                        .font(.lexend(16, .bold))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 18)
                        .frame(minWidth: 168, minHeight: 44)
                        .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(Color.hex(0xa52a2a)))
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("contact-delete-confirm")
                TextLink(title: L10n.People.keepContact, color: theme.muted, size: 13.6) { confirmDelete = false }
            } else {
                Button { confirmDelete = true } label: {
                    ActionGlyph(path: ActionGlyph.trash, color: Color.hex(0xc0392b))
                        .frame(width: 48, height: 48)
                        .background(Circle().fill(Color.hex(0xc0392b).opacity(0.14)))
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(L10n.People.deleteContact)
                .accessibilityIdentifier("contact-delete")
            }
        }
        .padding(.top, 8)
        .animation(Motion.fade, value: confirmDelete)
    }

    private func delete() {
        Haptics.tap()
        let id = contact.id
        animate(reduced, Motion.page(reduced:)) {
            model.pop()
            model.deleteContact(id)
        }
        model.notify(L10n.People.contactDeletedDevice)
    }
}

/// Posts, We both have met, Events and Projects of a saved contact: invite them instead.
struct ContactInviteState: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let contact: SavedContact
    let firstName: String
    let tab: ProfileTab

    private var icon: String {
        switch tab {
        case .posts, .aboutMe: ActionGlyph.posts
        case .events: ActionGlyph.events
        case .projects: ActionGlyph.projects
        case .bothMet: ActionGlyph.mutual
        }
    }

    var body: some View {
        VStack(spacing: 16) {
            SectionHeader(glyph: icon, title: tab.label)
            Text(L10n.People.inviteToSee(name: firstName))
                .font(.lexend(16))
                .foregroundStyle(theme.ink)
                .multilineTextAlignment(.center)
                .lineSpacing(5)
                .frame(maxWidth: 300)
            if model.canInviteContact(contact) {
                Button {
                    Haptics.tap()
                    Task { await model.inviteContact(contact) }
                } label: {
                    HStack(spacing: 8) {
                        ProfileGlyph(kind: .follow)
                        Text(L10n.People.inviteName(name: firstName)).font(.lexendFixed(16, .bold)).lineLimit(1)
                    }
                    .foregroundStyle(theme.inverse)
                    .padding(.horizontal, 20).frame(minHeight: 48)
                    .background(Capsule().fill(theme.accent))
                }
                .buttonStyle(.pressable)
                .accessibilityHint(L10n.People.a11yInviteName(name: firstName))
                .accessibilityIdentifier("contact-invite-cta")
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 23, style: .continuous).fill(theme.surfaceSoft))
        .overlay(RoundedRectangle(cornerRadius: 23, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.People.a11yInvitePanel(tab: tab.rawValue))
        .accessibilityIdentifier("contact-invite-panel")
    }
}

// Web counterpart: frontend/src/lib/components/ProfileCards.tsx.
struct MeetingPlaceDetails: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let place: MeetingPlace

    private var address: String { [place.address, place.city].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ") } // i18n-ignore: no words (a list separator)

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // The section's identifier sits on its heading only, so the date, card and place keep theirs.
            SectionHeader(glyph: ActionGlyph.pin, title: L10n.People.weMetHere)
                .accessibilityIdentifier("profile-met-here")
            if let date = MeetingDate.detail(place.date) {
                Text(date).font(.lexend(16)).foregroundStyle(theme.ink)
                    .accessibilityIdentifier("profile-meeting-date")
            }
            // A SocialHub event or space: the same card as in its tab, opening its page
            // (docs/specs/met-default.md). Anything else is the name once with a short address.
            if let target = model.metTarget(place), let card = card(for: target) {
                Button { model.openMetTarget(target) } label: { GatheringCard(card: card) }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(L10n.Places.metOpen(place: place.name))
                    .accessibilityIdentifier("profile-meeting-open")
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Text(place.name).font(.lexend(16, .semibold)).foregroundStyle(theme.ink)
                    if !address.isEmpty { Text(address).font(.lexend(13)).foregroundStyle(theme.muted) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("profile-meeting-place")
            }
        }
        .padding(.vertical, 12).padding(.horizontal, 4)
    }

    private func card(for target: MetTarget) -> GatheringCardModel? {
        switch target.kind {
        case .event: model.event(target.id).map { model.gatheringCard($0) }
        case .space: model.space(target.id).map { model.gatheringCard($0) }
        }
    }
}

/// Pencil and trash line icons for the contact's bottom actions (same shapes as the web).
struct ActionGlyph: View {
    let path: String
    let color: Color
    var size: CGFloat = 22
    static let home = "M3 11l9-7 9 7M5 10v10h5v-6h4v6h5V10"
    static let pin = "M12 21s-6.5-5.6-6.5-11a6.5 6.5 0 0 1 13 0c0 5.4-6.5 11-6.5 11ZM9.6 10a2.4 2.4 0 1 0 4.8 0a2.4 2.4 0 1 0-4.8 0"
    static let cake = "M4 20h16v-7H4ZM4 16c2.7 0 2.7-1.5 4-1.5s1.3 1.5 4 1.5 2.7-1.5 4-1.5 1.3 1.5 4 1.5M12 13V9M12 5.5c.8.9.8 1.7 0 2.5-.8-.8-.8-1.6 0-2.5Z"
    static let notes = "M6 3h9l4 4v14H6ZM14 3v5h5M9 12h7M9 16h7"
    static let posts = "M4 5h16v14H4ZM4 15l4-4 4 4 3-3 5 5M7.7 9.5a1.3 1.3 0 1 0 2.6 0a1.3 1.3 0 1 0-2.6 0"
    static let events = "M4 6h16v14H4ZM4 10h16M8 3v5M16 3v5"
    static let projects = "M3 8h18v12H3ZM9 8V5h6v3M3 13h18"
    static let mutual = "M6 8a3 3 0 1 0 6 0a3 3 0 1 0-6 0M14.6 9a2.4 2.4 0 1 0 4.8 0a2.4 2.4 0 1 0-4.8 0M3 19c.6-3 3-4.6 6-4.6s5.4 1.6 6 4.6M15.5 14.6c2.6-.3 4.8 1 5.5 4"
    static let bell = "M6 16v-5a6 6 0 0 1 12 0v5l1.5 2h-15ZM10 20a2 2 0 0 0 4 0"
    static let person = "M8 8a4 4 0 1 0 8 0a4 4 0 1 0-8 0M4 20c.8-4 4-6 8-6s7.2 2 8 6"
    static let chat = "M4 5h16v11H9l-5 4Z"
    static let camera = "M4 8h4l2-3h4l2 3h4v11H4ZM9 13.5a3 3 0 1 0 6 0a3 3 0 1 0-6 0"
    static let pencil = "M4 20h4L19 9a2.8 2.8 0 0 0-4-4L4 16v4ZM13.5 6.5l4 4"
    static let trash = "M4 7h16M9 7V4h6v3M6 7l1 13h10l1-13M10 11v6M14 11v6"
    var body: some View {
        SVGShape(path, viewBox: CGSize(width: 24, height: 24))
            .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            .frame(width: size, height: size)
    }
}
