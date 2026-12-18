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
            CatchUpNeverRow(key: CatchUp.contactKey(contact.id))
            AboutRows {
                if let cities = contact.homeCities, !cities.isEmpty {
                    AboutRow(label: L10n.People.homeCities, value: cities.joined(separator: " · "))
                        .accessibilityIdentifier("profile-home-cities")
                }
                if let address = contact.homeAddress {
                    AboutRow(label: L10n.People.homeAddress, value: address.label,
                             action: { open(MapsLink.url(label: address.label, point: address.point)) },
                             actionLabel: L10n.People.a11yOpenHomeAddress(name: name))
                        .accessibilityIdentifier("profile-home-address")
                }
                Group {
                    if let place = contact.meetingPlace {
                        MeetingPlaceDetails(place: place)
                    } else {
                        AboutRow(label: L10n.People.weMetHere, value: L10n.People.notRecorded, empty: true)
                    }
                }
                .metHereScrollTarget()
                .accessibilityIdentifier("profile-met-here")
            }
            if !contact.notes.isEmpty {
                Text(Self.localizedNotes(contact.notes))
                    .font(.lexend(13.6))
                    .foregroundStyle(theme.ink)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14).padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.surfaceSoft))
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
    @Environment(\.theme) private var theme
    let firstName: String
    let tab: ProfileTab

    var body: some View {
        VStack(spacing: 16) {
            Text(L10n.People.inviteToSee(name: firstName))
                .font(.lexend(16))
                .foregroundStyle(theme.ink)
                .multilineTextAlignment(.center)
                .lineSpacing(5)
                .frame(maxWidth: 300)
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
    @Environment(\.openURL) private var openURL
    @Environment(\.theme) private var theme
    let place: MeetingPlace

    var body: some View {
        VStack(spacing: 8) {
            AboutRow(label: L10n.People.weMetHere, value: MapsLink.placeLine(place), action: open,
                     actionLabel: L10n.People.a11yOpenInMaps(place: place.name))
            if let date = MeetingDate.detail(place.date) {
                Text(date).font(.lexend(13)).foregroundStyle(theme.ink)
                    .accessibilityIdentifier("profile-meeting-date")
            }
            if let point = place.point {
                Button(action: open) { MapPreviewView(point: point, small: true, span: 2_500) }
                    .buttonStyle(.pressableFlat)
                    .accessibilityLabel(L10n.People.a11yOpenMapOf(place: place.name))
                    .accessibilityIdentifier("profile-meeting-map")
            }
        }
    }

    private func open() {
        if let url = MapsLink.url(label: MapsLink.placeLabel(place), point: place.point) { openURL(url) }
    }
}

/// Pencil and trash line icons for the contact's bottom actions (same shapes as the web).
struct ActionGlyph: View {
    let path: String
    let color: Color
    static let pencil = "M4 20h4L19 9a2.8 2.8 0 0 0-4-4L4 16v4ZM13.5 6.5l4 4"
    static let trash = "M4 7h16M9 7V4h6v3M6 7l1 13h10l1-13M10 11v6M14 11v6"
    var body: some View {
        SVGShape(path, viewBox: CGSize(width: 24, height: 24))
            .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            .frame(width: 22, height: 22)
    }
}
