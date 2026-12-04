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
                CompactSheet(label: openedProfile ? "Where did you meet?" : "Connect", connection: true, onClose: close) {
                    Text(openedProfile ? "Where did you meet?" : "Connect")
                        .font(.lexend(20, .bold)).foregroundStyle(theme.ink)
                        .accessibilityAddTraits(.isHeader)
                    if openedProfile {
                        Text("Save the place to share it privately with \(scan?.prefill.name ?? "your connection").")
                            .font(.lexend(13.6)).foregroundStyle(theme.muted)
                        PlacePicker(value: $place, autoLocate: true, previousPlaces: model.state.contacts.compactMap(\.meetingPlace))
                        HStack {
                            Spacer()
                            ProfileButton(title: "Skip", kind: .outline, identifier: "connection-skip-place", action: close)
                                .disabled(busy)
                            ProfileButton(title: "Save and share", kind: .primary, identifier: "connection-save-place") {
                                Task { await savePlace() }
                            }
                            .disabled(place == nil || busy)
                        }
                    } else if busy {
                        ProgressView().accessibilityLabel("Opening their profile")
                    } else {
                        ProfileButton(title: "Try again", kind: .primary, identifier: "connection-retry") {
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

    private func connect() async {
        guard let live = model.guest.live else { return }
        busy = true
        error = ""
        defer { busy = false }
        do {
            if scan == nil { scan = try await live.previewConnection(code) }
            guard let scan else { return }
            if contact == nil {
                let saved = try await live.saveScannedContact(scan)
                if let index = model.state.contacts.firstIndex(where: { $0.id == saved.id }) {
                    model.state.contacts[index] = saved
                } else {
                    model.state.contacts.insert(saved, at: 0)
                    if let photo = saved.photoId, let data = scan.prefill.photo { ContactPhotoStore.shared.put(id: photo, data: data) }
                }
                contact = saved
            }
            if !connected {
                try await live.redeemConnection(scan)
                connected = true
            }
            guard !Task.isCancelled, model.connectionScan == code else { return }
            model.mirrorLive()
            model.openScannedProfile(scan.personId)
            openedProfile = true
        } catch {
            if error as? CoreError == .profileRequired { close() }
            else { self.error = CoreErrors.message(error, fallback: "Couldn’t open this connection. Try again or scan a fresh code.") }
        }
    }

    private func savePlace() async {
        guard let live = model.guest.live, let scan, let contact, var place else { return }
        place.date = contact.meetingPlace?.date ?? ISO8601DateFormatter().string(from: Date())
        busy = true
        error = ""
        defer { busy = false }
        do {
            try await live.shareMeetingPlace(with: scan.personId, place: place, on: contact)
            await model.loadLiveContacts()
            close()
        } catch {
            self.error = CoreErrors.message(error, fallback: "Couldn’t share this place. Try again or skip.")
        }
    }

    private func close() {
        withAnimation(Motion.fade) { model.connectionScan = nil }
    }
}
