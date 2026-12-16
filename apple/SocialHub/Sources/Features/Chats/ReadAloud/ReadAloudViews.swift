// Web counterparts: ReadAloudApp.tsx and SpeakNewMessages.tsx.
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

struct SpeakNewMessagesButton: View {
    @Environment(\.theme) private var theme
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(L10n.Voice.speakNewMessages, systemImage: "play.fill")
                .font(.lexend(12, .semibold))
                .foregroundStyle(theme.accent)
                .padding(.horizontal, 12)
                .frame(minHeight: 32)
                .background(theme.accentSoft, in: Capsule())
                .overlay(Capsule().strokeBorder(theme.line))
                .shadow(color: theme.buttonShadow, radius: 2, y: 1)
                .contentShape(Capsule())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityIdentifier("read-aloud-new")
    }
}

struct ReadAloudDownloadButton: View {
    @Environment(\.theme) private var theme
    let progress: ReadAloudPlayer.Download
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "arrow.down")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(theme.accent)
                .frame(width: 28, height: 28)
                .background(theme.accentSoft, in: Circle())
                .overlay {
                    Circle().strokeBorder(theme.line, lineWidth: 2.5)
                    Circle().inset(by: 1.25)
                        .trim(from: 0, to: progress.fraction)
                        .stroke(theme.accent, lineWidth: 2.5)
                        .rotationEffect(.degrees(-90))
                }
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(L10n.Voice.speechDownloadProgress(percent: Int((progress.fraction * 100).rounded())))
        .accessibilityIdentifier("read-aloud-download-ring")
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
    func speak(startingAt id: String, in chat: String, unreadEnd: ReadAloud.UnreadEnd? = nil) {
        guard let conversation = conversation(chat) else { return }
        guard conversation.request == nil, let first = conversation.messages.first(where: { $0.id == id }),
              unreadEnd.map({ $0.includes(first) }) ?? ReadAloud.canStart(first) else { return }
        let live = guest.live
        let account = live?.status?.accountId
        let recordingsOnly = unreadEnd?.isRecordingsOnly(from: id, in: conversation.messages, paged: live != nil) ?? false
        ReadAloudPlayer.shared.request(.init(chat: chat, first: id, unreadEnd: unreadEnd, recordingsOnly: recordingsOnly, messages: { [weak self] in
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
