// Web counterparts: frontend/src/lib/components/DownloadedModels.tsx, ChatFiles.tsx.
import SocialHubKit
import SwiftUI

extension TranscriptionModelState {
    var isDownloading: Bool {
        if case .downloading = self { return true }
        return false
    }
}

private extension TranscriptionLanguage.Engine {
    var modelName: String {
        switch self {
        case .voz: L10n.Voice.modelVoz
        case .whisper: L10n.Voice.modelWhisper
        }
    }
}

struct TranscriptionModelDownload: View {
    @Environment(\.theme) private var theme
    @State private var confirming = false
    private let store = SpeechModelStore.shared
    let title: String

    var body: some View {
        if case .downloading(let share) = store.state {
            HStack(spacing: 8) {
                ZStack {
                    Circle().strokeBorder(theme.ink.opacity(0.18), lineWidth: 2)
                    Circle().inset(by: 1)
                        .trim(from: 0, to: share)
                        .stroke(theme.accent, lineWidth: 2)
                        .rotationEffect(.degrees(-90))
                }
                .frame(width: 20, height: 20)
                .accessibilityHidden(true)
                Text(store.waitingForWifi ? L10n.Voice.speechWaitingForWifi
                     : L10n.Voice.modelDownloading(size: store.sizeText, percent: Int((share * 100).rounded())))
                    .font(.lexend(12)).foregroundStyle(theme.muted)
                ProfileButton(title: L10n.Common.cancel, kind: .outline,
                              identifier: "transcription-download-cancel", action: store.cancelDownload)
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("speech-model-progress")
        } else if store.needsDownload {
            VStack(alignment: .leading, spacing: 4) {
                ProfileButton(title: title, kind: .outline, identifier: "transcription-model-download") {
                    if store.hasConsent { store.requestDownload() }
                    else { confirming = true }
                }
                if case .unavailable(let reason) = store.state, reason == L10n.Voice.speechDownloadFailed {
                    Text(reason).font(.lexend(12)).foregroundStyle(theme.muted)
                }
            }
            .coverPresentation(isPresented: $confirming) {
                ProfileConfirmDialog(title: L10n.Voice.transcriptionDownloadAsk,
                                     message: L10n.Voice.transcriptionDownloadNote(model: store.engine.modelName, size: store.sizeText),
                                     confirm: L10n.Chats.downloadButton,
                                     onConfirm: { confirming = false; store.confirmDownload() },
                                     onCancel: { confirming = false })
            }
        }
    }
}

struct DownloadedModelsView: View {
    @Environment(\.theme) private var theme
    @State private var photoModels: [PrivatePhotoChecks.Installed] = []
    @State private var removing = false
    @State private var failed = false
    private let speech = SpeechModelStore.shared
    private let summaries = SummaryModelStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.Settings.downloadedModels).font(.lexend(12, .semibold)).foregroundStyle(theme.muted)
                .accessibilityAddTraits(.isHeader)
            ForEach(speech.installed) { model in
                row(name: model.id.modelName, bytes: model.bytes, id: model.id.rawValue) { try await speech.remove(model.id) }
            }
            ForEach(photoModels) { model in
                row(name: model.id.name, bytes: model.bytes, id: model.id.rawValue) {
                    try await PrivatePhotoChecks.shared.remove(model.id)
                }
            }
            ForEach(summaries.candidates.filter { summaries.installed.contains($0.id) }) { candidate in
                row(name: candidate.name, bytes: UInt64(candidate.asset.sizeBytes), id: candidate.id) {
                    summaries.remove(candidate)
                    if summaries.installed.contains(candidate.id) { failed = true }
                }
            }
            TranscriptionModelDownload(title: L10n.Voice.speechDownloadAction)
            ReadAloudStorage()
            if failed {
                Text(L10n.Settings.deleteModelFailed).font(.lexend(12)).foregroundStyle(theme.ink)
            }
        }
        .task {
            let changes = NotificationCenter.default.notifications(named: PrivatePhotoChecks.modelsChanged)
            photoModels = await PrivatePhotoChecks.shared.installed()
            for await _ in changes { photoModels = await PrivatePhotoChecks.shared.installed() }
        }
    }

    private func row(name: String, bytes: UInt64, id: String, remove: @escaping @MainActor () async throws -> Void) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.lexend(13.6, .semibold)).foregroundStyle(theme.ink)
                let size = (Double(bytes) / 1_000_000).formatted(.number.precision(.fractionLength(0...2)).locale(L10n.locale))
                Text(L10n.Settings.downloadedModelSize(size: size)).font(.lexend(11.2)).foregroundStyle(theme.muted)
            }
            Spacer(minLength: 6)
            ProfileButton(title: L10n.Common.delete, kind: .outline, identifier: "storage-delete-model-\(id)") {
                failed = false
                removing = true
                Task {
                    defer { removing = false }
                    do { try await remove() }
                    catch { failed = true }
                }
            }
            .disabled(removing)
            .accessibilityLabel(L10n.Settings.deleteModelNamed(model: name))
        }
        .frame(minHeight: 48)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(theme.surfaceSoft, in: RoundedRectangle(cornerRadius: 12))
    }
}
