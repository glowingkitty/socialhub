import SocialHubKit
import SwiftUI

// Web counterpart: frontend/src/lib/components/ConnectionScanSheet.tsx.
struct ConnectionScanSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    let code: ConnectionQR.Code
    @State private var scan: ScannedConnection?
    @State private var contact: SavedContact?
    @State private var place: MeetingPlace?
    @State private var connected = false
    @State private var openedProfile = false
    @State private var busy = true
    @State private var error = ""

    var body: some View {
        Group {
            if model.guest.prompt == nil {
                CompactSheet(label: openedProfile ? L10n.AddContact.whereDidYouMeet : scan.map { L10n.AddContact.connectWith(name: $0.prefill.name) } ?? L10n.AddContact.connect, onClose: close) {
                    if openedProfile {
                        Text(scan.map { L10n.AddContact.sharePlaceWith(name: $0.prefill.name) } ?? L10n.AddContact.sharePlaceWithConnection)
                            .font(.lexend(13.6)).foregroundStyle(theme.muted)
                        PlacePicker(value: $place, autoLocate: !code.picked,
                                    socialHub: MetSource(events: model.catalogEvents, spaces: model.catalogSpaces, fixtures: model.fixtures),
                                    previousPlaces: model.state.contacts.compactMap(\.meetingPlace))
                        HStack {
                            Spacer()
                            ProfileButton(title: L10n.AddContact.skip, kind: .outline, identifier: "connection-skip-place", action: close)
                                .disabled(busy)
                            ProfileButton(title: L10n.AddContact.saveAndShare, kind: .primary, identifier: "connection-save-place") {
                                Task { await savePlace() }
                            }
                            .disabled(place == nil || busy)
                        }
                    } else if busy, let scan {
                        // Progressive (Marco, 6 Dec 2026): who you scanned shows as soon as their QR
                        // profile opens; saving the contact and connecting run behind it.
                        // Web: ConnectionScanSheet.tsx `.connection-scan-person`.
                        HStack(spacing: 14) {
                            if let image = PlatformImage.image(scan.prefill.photo) {
                                image.resizable().aspectRatio(contentMode: .fill)
                                    .frame(width: 56, height: 56).clipShape(Circle())
                                    .accessibilityHidden(true)
                            } else {
                                Text(String(scan.prefill.name.prefix(1)).uppercased())
                                    .font(.lexend(22, .bold)).foregroundStyle(theme.ink)
                                    .frame(width: 56, height: 56)
                                    .background(theme.accentSoft, in: Circle())
                                    .accessibilityHidden(true)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(scan.prefill.name).font(.lexend(17, .bold)).foregroundStyle(theme.ink)
                                HStack(spacing: 6) {
                                    ProgressView().controlSize(.small)
                                    Text(L10n.AddContact.connecting).font(.lexend(13.6)).foregroundStyle(theme.muted)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("connection-scan-person")
                    } else if busy {
                        ProgressView().accessibilityLabel(L10n.AddContact.openingProfileA11y)
                    } else {
                        ProfileButton(title: L10n.Common.retry, kind: .primary, identifier: "connection-retry") {
                            Task { await connect() }
                        }
                    }
                    if !error.isEmpty {
                        Text(error).font(.lexend(13.6, .semibold)).foregroundStyle(theme.accent)
                            .accessibilityIdentifier("connection-error")
                    }
                }
            }
        }
        .task { await connect() }
        .onChange(of: theirs, initial: true) { _, next in if place == nil { place = next } }
        .onChange(of: openedProfile) { if place == nil { place = theirs } }
    }

    /// The place they chose arrives end to end encrypted, right after connecting.
    private var theirs: MeetingPlace? { code.picked ? scan.flatMap { model.person($0.personId)?.meetingPlace } : nil }

    private func connect() async {
        guard let live = model.guest.live else { return }
        busy = true
        error = ""
        defer { busy = false }
        do {
            if scan == nil { scan = try await live.previewConnection(code) }
            guard let scan else { return }
            if contact == nil {
                let account = live.status?.accountId
                let saved = try await live.saveScannedContact(scan)
                guard model.guest.live === live, account == nil || live.status?.accountId == account else { return }
                if let index = model.state.contacts.firstIndex(where: { $0.id == saved.id }) {
                    model.state.contacts[index] = saved
                } else {
                    model.state.contacts.insert(saved, at: 0)
                    if let photo = saved.photoId, let data = scan.prefill.photo { ContactPhotoStore.shared.put(id: photo, data: data) }
                }
                model.recordLiveContactForSpotlight(saved, account: account)
                contact = saved
            }
            if model.guest.active, !model.guest.hasProfile, let contact {
                // Nobody is asked anything yet (owner, 1 Jan 2027): the profile opens, and the first
                // message introduces them and connects (AppModel+ScanChats.swift).
                model.rememberScan(scan)
                if model.section != .people { model.select(.people) }
                model.show(.contact(contact.id))
                close()
                Task { await rememberPlace(on: contact) }
                return
            }
            if !connected {
                try await live.redeemConnection(scan)
                connected = true
            }
            guard !Task.isCancelled, model.connectionScan == code else { return }
            // Where you probably met: checked in, a joined event on now, what their code names, a saved
            // space you are near (docs/specs/met-default.md). You can change or remove it.
            if place == nil { place = await model.defaultMetPlace(hint: MetDefault.parseHint(code.met), picked: code.picked) }
            guard !Task.isCancelled, model.connectionScan == code else { return }
            model.mirrorLive()
            model.openScannedProfile(scan.personId)
            // Lockdown (docs/specs/lockdown.md LD-5): "Where did you meet?" isn't asked.
            if model.lockdownOn { close() } else { openedProfile = true }
        } catch {
            if error as? CoreError == .profileRequired {
                // No name given: who they scanned is saved already, so show them (as on the web).
                close()
                if let contact {
                    if model.section != .people { model.select(.people) }
                    model.show(.contact(contact.id))
                }
            }
            else { self.error = CoreErrors.message(error, fallback: L10n.AddContact.connectionOpenFailedApple) }
        }
    }

    /// Where they met, kept with the contact on this device only.
    private func rememberPlace(on contact: SavedContact) async {
        guard contact.meetingPlace == nil, let live = model.guest.live,
              var met = await model.defaultMetPlace(hint: MetDefault.parseHint(code.met), picked: code.picked) else { return }
        met = model.linkedMeetingPlace(met)
        met.date = SharedFormatters.isoSeconds(Date())
        var draft = ContactDraft(contact: contact)
        draft.meetingPlace = met
        _ = try? await live.saveContact(draft, id: contact.id, existing: contact, photo: nil, removePhoto: false)
        await model.loadLiveContacts()
    }

    private func savePlace() async {
        guard let live = model.guest.live, let scan, let contact, var place else { return }
        // Their own place stays as they sent it.
        if let theirs, MetSuggestions.same(theirs, place) { return close() }
        place = model.linkedMeetingPlace(place)
        place.date = contact.meetingPlace?.date ?? SharedFormatters.isoSeconds(Date())
        busy = true
        error = ""
        defer { busy = false }
        do {
            try await live.shareMeetingPlace(with: scan.personId, place: place, on: contact)
            await model.loadLiveContacts()
            close()
        } catch {
            self.error = CoreErrors.message(error, fallback: L10n.AddContact.sharePlaceFailedApple)
        }
    }

    private func close() {
        withAnimation(Motion.fade) { model.connectionScan = nil }
    }
}
