import SocialHubKit
import SwiftUI

struct ConnectionScanSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reducedMotion

    let code: ConnectionQR.Code
    @State private var scan: ScannedConnection?
    @State private var contact: SavedContact?
    @State private var place: MeetingPlace?
    @State private var connected = false
    @State private var openedChat = false
    @State private var busy = true
    @State private var error = ""

    var body: some View {
        Group {
            if model.guest.prompt == nil {
                CompactSheet(label: openedChat ? "Where did you meet?" : "Connect", connection: true, onClose: close) {
                    Text(openedChat ? "Where did you meet?" : "Connect")
                        .font(.lexend(20, .bold)).foregroundStyle(theme.ink)
                        .accessibilityAddTraits(.isHeader)
                    if openedChat {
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
                        ProgressView().accessibilityLabel("Opening the connection")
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
                if !model.state.contacts.contains(where: { $0.id == saved.id }) { model.state.contacts.insert(saved, at: 0) }
                if let photo = saved.photoId, let data = scan.prefill.photo { ContactPhotoStore.shared.put(id: photo, data: data) }
                contact = saved
            }
            if !connected {
                try await live.redeemConnection(scan)
                connected = true
            }
            let chat = try await live.createChat(with: scan.personId)
            guard !Task.isCancelled, model.connectionScan == code else { return }
            model.mirrorLive()
            model.push(.chat(chat))
            openedChat = true
        } catch {
            if error as? CoreError == .profileRequired { close() }
            else { self.error = CoreErrors.message(error, fallback: "Couldn’t open this connection. Try again or scan a fresh code.") }
        }
    }

    private func savePlace() async {
        guard let live = model.guest.live, let scan, let contact, let place else { return }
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
        animate(reducedMotion, Motion.fade) { model.connectionScan = nil }
    }
}
