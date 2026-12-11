// Native-only controls. The verified model pack is installed separately from the app.
import SocialHubKit
import SwiftUI

struct ReadAloudDownloadDialog: View {
    private let player = ReadAloudPlayer.shared

    var body: some View {
        ProfileConfirmDialog(
            title: "Download speech model?",
            message: "Supertonic 3 needs a one-time \(ReadAloudModel.size) download. Messages are spoken on this device. You can remove the model in Settings → Storage.",
            confirm: "Download",
            onConfirm: player.confirmDownload,
            onCancel: player.dismissDownload
        )
    }
}

struct ReadAloudStorage: View {
    @Environment(\.theme) private var theme
    @State private var removing = false
    private let player = ReadAloudPlayer.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Read aloud").font(.lexend(15.2, .bold)).foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
            Text("Supertonic 3 · \(ReadAloudModel.size)")
                .font(.lexend(12.8)).foregroundStyle(theme.muted)
            switch player.state {
            case .missing:
                ProfileButton(title: "Download speech model", kind: .outline, identifier: "read-aloud-download") {
                    player.askToDownload()
                }
            case .downloading(let progress):
                ProgressView(value: progress) { Text("Downloading speech model…") }
                    .accessibilityIdentifier("read-aloud-progress")
                ProfileButton(title: "Cancel download", kind: .outline, identifier: "read-aloud-download-cancel") {
                    player.cancelDownload()
                }
            case .ready:
                ProfileButton(title: "Remove speech model", kind: .outline, identifier: "read-aloud-remove") {
                    removing = true
                }
            case .removing:
                Text("Removing speech model…").font(.lexend(12.8)).foregroundStyle(theme.muted)
            }
            if let error = player.error {
                Text(error).font(.lexend(12.8)).foregroundStyle(theme.ink)
            }
        }
        .coverPresentation(isPresented: Binding(
            get: { player.confirmation && player.requestingChat == nil },
            set: { if !$0 { player.dismissDownload() } }
        )) {
            ReadAloudDownloadDialog()
        }
        .coverPresentation(isPresented: $removing) {
            ProfileConfirmDialog(title: "Remove speech model?",
                                 message: "This frees \(ReadAloudModel.size) on this device.",
                                 confirm: "Remove", danger: true,
                                 onConfirm: { removing = false; Task { await player.remove() } },
                                 onCancel: { removing = false })
        }
    }
}

extension AppModel {
    func speak(_ ids: [String], in chat: String) {
        ReadAloudPlayer.shared.request(.init(chat: chat, ids: ids, message: { [weak self] id in
            self?.conversation(chat)?.messages.first { $0.id == id }
        }, finished: { [weak self] id in
            self?.readAloudUnread[chat]?.removeAll { $0 == id }
        }, failed: { [weak self] in
            self?.notify("Couldn’t speak this message.")
        }))
    }
}
