import SocialHubKit
import SwiftUI

// Web counterpart: frontend/src/lib/components/ConnectionScanSheet.tsx.
// Speed after a scan (Marco, 23 Dec 2026): "Connecting…" with a haptic at once, About me from the
// code's one-time key as soon as the redemption answers, everything else after the profile opened.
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
                        PlacePicker(value: $place, autoLocate: true,
                                    socialHub: MetSource(events: model.catalogEvents, spaces: model.catalogSpaces, fixtures: model.fixtures),
                                    previousPlaces: model.state.contacts.compactMap(\.meetingPlace))
                        HStack {
                            Spacer()
                            ProfileButton(title: L10n.AddContact.skip, kind: .outline, identifier: "connection-skip-place", action: close)
                                .disabled(busy)
                            ProfileButton(title: L10n.AddContact.saveAndShare, kind: .primary, identifier: "connection-save-place") {
                                Task { await savePlace() }
                            }
                            .disabled(place == nil || contact == nil || busy)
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
                        // At once after the scan, before anything answers (within 0.3 s, with a haptic).
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text(L10n.AddContact.connecting).font(.lexend(13.6)).foregroundStyle(theme.muted)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(L10n.AddContact.openingProfileA11y)
                        .accessibilityIdentifier("connection-connecting")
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
    }

    /// Speed after a scan (Marco, 23 Dec 2026): the connecting state and a haptic at once, then
    /// only what the profile needs: the preview and the redemption, which with the code's one-time
    /// key brings their sealed profile (About me opens at once). Saving the contact, this device's
    /// card to them and where you met (which may wait on GPS) run after the profile opened.
    private func connect() async {
        guard let live = model.guest.live else { return }
        if scan == nil, !connected { Haptics.tap() }
        busy = true
        error = ""
        defer { busy = false }
        do {
            if scan == nil { scan = try await live.previewConnection(code) }
            guard let scan else { return }
            if !connected {
                try await live.redeemConnection(scan)
                connected = true
            }
            guard !Task.isCancelled, model.connectionScan == code else { return }
            model.mirrorLive()
            model.openScannedProfile(scan.personId)
            openedProfile = true
            // Not cancelled with the sheet: the contact is kept even if it closes now.
            Task { await finishInBackground(live, scan) }
        } catch {
            if error as? CoreError == .profileRequired { close() }
            else { self.error = CoreErrors.message(error, fallback: L10n.AddContact.connectionOpenFailedApple) }
        }
    }

    /// After the profile opened: the contact on this device, the card to them, the connections
    /// list, then where you probably met (checked in, an event on now, what their code names, a
    /// saved space you are near; docs/specs/met-default.md). You can change or remove it.
    private func finishInBackground(_ live: LiveSession, _ scan: ScannedConnection) async {
        if contact == nil {
            let account = live.status?.accountId
            if let saved = try? await live.saveScannedContact(scan),
               model.guest.live === live, account == nil || live.status?.accountId == account {
                if let index = model.state.contacts.firstIndex(where: { $0.id == saved.id }) {
                    model.state.contacts[index] = saved
                } else {
                    model.state.contacts.insert(saved, at: 0)
                    if let photo = saved.photoId, let data = scan.prefill.photo { ContactPhotoStore.shared.put(id: photo, data: data) }
                }
                model.recordLiveContactForSpotlight(saved, account: account)
                contact = saved
            }
        }
        await live.finishScannedConnection(scan)
        model.mirrorLive()
        if place == nil { place = await model.defaultMetPlace(hint: MetDefault.parseHint(code.met)) }
    }

    private func savePlace() async {
        guard let live = model.guest.live, let scan, let contact, var place else { return }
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
