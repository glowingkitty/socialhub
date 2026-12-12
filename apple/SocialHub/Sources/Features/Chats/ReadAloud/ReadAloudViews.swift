// Native-only controls. The verified model pack is installed separately from the app.
import SocialHubKit
import SwiftUI

struct ReadAloudDownloadDialog: View {
    private let player = ReadAloudPlayer.shared

    var body: some View {
        ProfileConfirmDialog(
            title: L10n.Voice.speechDownloadAsk,
            message: L10n.Voice.speechDownloadNote(size: ReadAloudModel.size),
            confirm: L10n.Chats.downloadButton,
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
            Text(L10n.Voice.readAloud).font(.lexend(15.2, .bold)).foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
            Text(L10n.Voice.speechModelSize(size: ReadAloudModel.size))
                .font(.lexend(12.8)).foregroundStyle(theme.muted)
            switch player.state {
            case .missing:
                ProfileButton(title: L10n.Voice.speechDownloadAction, kind: .outline, identifier: "read-aloud-download") {
                    player.askToDownload()
                }
            case .downloading(let progress):
                ProgressView(value: progress) { Text(L10n.Voice.speechDownloading) }
                    .accessibilityIdentifier("read-aloud-progress")
                ProfileButton(title: L10n.Voice.speechDownloadCancel, kind: .outline, identifier: "read-aloud-download-cancel") {
                    player.cancelDownload()
                }
            case .ready:
                ProfileButton(title: L10n.Voice.speechRemoveAction, kind: .outline, identifier: "read-aloud-remove") {
                    removing = true
                }
            case .removing:
                Text(L10n.Voice.speechRemoving).font(.lexend(12.8)).foregroundStyle(theme.muted)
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
            ProfileConfirmDialog(title: L10n.Voice.speechRemoveAsk,
                                 message: L10n.Voice.speechRemoveNote(size: ReadAloudModel.size),
                                 confirm: L10n.Common.remove, danger: true,
                                 onConfirm: { removing = false; Task { await player.remove() } },
                                 onCancel: { removing = false })
        }
    }
}

extension AppModel {
    func speak(startingAt id: String, in chat: String) {
        guard let conversation = conversation(chat) else { return }
        let ids = ReadAloud.messageIDs(in: conversation, startingAt: id)
        ReadAloudPlayer.shared.request(.init(chat: chat, ids: ids, message: { [weak self] id in
            self?.conversation(chat)?.messages.first { $0.id == id }
        }, failed: { [weak self] in
            self?.notify(L10n.Voice.speakMessageFailed)
        }))
    }
}
