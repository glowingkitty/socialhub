// Web counterpart for the text bubble control: ReadAloudApp.tsx.
import SocialHubKit
import SwiftUI

struct ReadAloudDownloadDialog: View {
    private let player = ReadAloudPlayer.shared

    var body: some View {
        ProfileConfirmDialog(
            title: L10n.Voice.speechDownloadAsk,
            message: L10n.NativeSpeech.speechDownloadNote(size: ReadAloudModel.size),
            confirm: L10n.Chats.downloadButton,
            onConfirm: player.confirmDownload,
            onCancel: player.dismissDownload
        )
    }
}

struct ReadAloudMessageButton: View {
    @Environment(\.theme) private var theme
    let speaking: Bool
    let progress: ReadAloudPlayer.Download?
    let blocked: Bool
    let error: String?
    var compact = false
    let action: () -> Void

    static let minimumTapSize: CGFloat = 44
    /// Space between the leading control and the sent time (web: 1rem).
    static let timeGap: CGFloat = 16

    private var label: String {
        if let progress { return L10n.Voice.speechDownloadProgress(percent: Int((progress.fraction * 100).rounded())) }
        return speaking ? L10n.Voice.stopSpeaking : L10n.Voice.speakMessage
    }

    var body: some View {
        HStack(spacing: 5) {
            Button(action: action) {
                Image(systemName: speaking ? "stop.fill" : "play.fill")
                    .font(.system(size: compact ? 11 : 12, weight: .semibold))
                    .foregroundStyle(theme.ink)
                    .frame(width: compact ? 28 : 32, height: compact ? 28 : 32)
                    .background(theme.surfaceStrong, in: Circle())
                    .overlay {
                        if let progress {
                            Circle().strokeBorder(theme.ink.opacity(0.18), lineWidth: 2.5)
                            Circle().inset(by: 1.25)
                                .trim(from: 0, to: progress.fraction)
                                .stroke(theme.accent, lineWidth: 2.5)
                                .rotationEffect(.degrees(-90))
                        }
                    }
                    .shadow(color: theme.ink.opacity(0.12), radius: 2, y: 1)
                    .frame(width: compact ? Self.minimumTapSize : 32, height: compact ? Self.minimumTapSize : 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.pressableFlat)
            .disabled(blocked && progress == nil)
            .opacity(blocked && progress == nil ? 0.38 : 1)
            .accessibilityLabel(label)
            .accessibilityIdentifier(progress == nil ? "read-aloud-message" : "read-aloud-download-ring")
            if let error {
                Text(error).font(.lexend(11.2)).foregroundStyle(theme.ink)
            }
        }
    }
}

struct ReadAloudDownloadDetails: View {
    @Environment(\.theme) private var theme
    let progress: ReadAloudPlayer.Download
    let close: () -> Void
    let cancel: () -> Void

    private func megabytes(_ bytes: Double) -> String {
        (bytes / 1_000_000).formatted(.number.precision(.fractionLength(0...1)).locale(L10n.locale))
    }

    var body: some View {
        ProfileDialog(label: L10n.Voice.speechDownloadDetails, maxWidth: 352, onClose: close) {
            Text(L10n.Voice.speechDownloadDetails).font(.lexend(18.4, .bold)).foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
            Text(L10n.Voice.speechDownloadAmount(received: megabytes(Double(progress.bytes)),
                                               total: megabytes(Double(progress.total))))
                .font(.lexend(14.4)).foregroundStyle(theme.muted)
                .accessibilityIdentifier("read-aloud-download-amount")
            ProgressView(value: progress.fraction)
                .tint(theme.accent)
                .accessibilityLabel(L10n.Voice.speechDownloading)
                .accessibilityIdentifier("read-aloud-progress")
            Text(progress.waiting ? L10n.Voice.speechWaitingForWifi : L10n.Voice.speechDownloadSpeed(speed: megabytes(progress.speed)))
                .font(.lexend(14.4)).foregroundStyle(theme.muted)
                .accessibilityIdentifier("read-aloud-download-speed")
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                ProfileButton(title: L10n.Common.close, kind: .outline, identifier: "read-aloud-details-close", action: close)
                ProfileButton(title: L10n.Voice.speechDownloadCancel, kind: .outline,
                              identifier: "read-aloud-download-cancel", action: cancel)
            }
        }
    }
}

struct ReadAloudStorage: View {
    @Environment(\.theme) private var theme
    @State private var removing = false
    @State private var details = false
    private let player = ReadAloudPlayer.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.Voice.readAloud).font(.lexend(15.2, .bold)).foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
            Text(L10n.NativeSpeech.speechModelSize(size: ReadAloudModel.size))
                .font(.lexend(12.8)).foregroundStyle(theme.muted)
            switch player.state {
            case .missing:
                ProfileButton(title: L10n.Voice.speechDownloadAction, kind: .outline, identifier: "read-aloud-download") {
                    player.askToDownload()
                }
            case .downloading(let progress):
                ProgressView(value: progress.fraction) { Text(L10n.Voice.speechDownloading) }
                    .accessibilityIdentifier("read-aloud-progress")
                ProfileButton(title: L10n.Voice.speechDownloadDetails, kind: .outline, identifier: "read-aloud-details") {
                    details = true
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
        .coverPresentation(isPresented: Binding(get: { details && player.download != nil }, set: { details = $0 })) {
            if let progress = player.download {
                ReadAloudDownloadDetails(progress: progress, close: { details = false }, cancel: {
                    details = false
                    player.cancelDownload()
                })
            }
        }
        .onChange(of: player.download == nil) { _, ended in if ended { details = false } }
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
        guard let first = conversation.messages.first(where: { $0.id == id }), ReadAloud.canStart(first) else { return }
        let ids = [id]
        let live = guest.live
        let account = live?.status?.accountId
        ReadAloudPlayer.shared.request(.init(chat: chat, ids: ids, messages: { [weak self] in
            guard live?.status?.accountId == account else { return [] }
            return self?.conversation(chat)?.messages ?? []
        }, confirmMessage: { [weak self] id in
            if let live {
                guard live.status?.accountId == account else { return nil }
                let page = try? await live.playbackPage(chat, around: id, limit: 1)
                return page?.first { $0.id == id }
            }
            return self?.conversation(chat)?.messages.first { $0.id == id }
        }, following: { [weak self] cursor in
            if let live {
                guard live.status?.accountId == account else { return [] }
                return try await live.playbackPage(chat, after: cursor)
            }
            guard let rows = self?.conversation(chat)?.messages,
                  let at = rows.firstIndex(where: { $0.id == cursor }) else { return [] }
            return Array(rows.dropFirst(at + 1).prefix(40))
        }, sender: { [weak self] message in
            if !GroupChats.isGroup(conversation), message.authorId != "me" { return conversation.title }
            return self?.person(message.authorId)?.name ?? L10n.Chats.someone
        }, voices: { [weak self] in
            let current = self?.conversation(chat) ?? conversation
            let participants = Set(current.personIds).union(current.messages.map(\.authorId))
            return ReadAloud.Voice.assign(chatID: chat, participants: participants) { id in
                guard let self, let person = self.person(id) else { return nil }
                // Use the displayable public profile. The private filter profile is never consulted.
                return self.withPublicDetails(person).filterProfile?.gender?.kind
            }
        }, voiceData: { [weak self] message, index in
            guard let self, let current = self.conversation(chat) else { throw URLError(.resourceUnavailable) }
            return try await self.chatMediaData(current, message, index: index, part: .full)
        }, failed: { [weak self] in
            self?.notify(L10n.Voice.speakMessageFailed)
        }))
    }
}
