// Settings → Backups, refined: a backup file, the cloud backup, getting chats back, and new devices that
// ask for this one's history. Keys, files and restores use the dialogs in Features/Settings and
// Features/Chats, as today.
//
// Web counterpart: frontend/src/lib/components/refined-settings/ChatHistorySettings.tsx
import SwiftUI
import SocialHubKit

struct RefinedChatHistorySettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var status: HistoryBackupStatus?
    @State private var requests: [HistoryTransferRequest] = []
    @State private var dialog: HistoryDialog?
    @State private var busy = false
    @State private var message = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            if let history = model.history {
                content(history)
            } else {
                RefinedNotice(text: HistoryCopy.guestNote)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chat-history-settings")
        .coverPresentation(item: $dialog) { dialog in
            dialogView(dialog)
                .environment(model)
                .environment(\.theme, theme)
                .presentationBackground(.clear)
        }
    }

    @ViewBuilder private func content(_ history: any HistoryService) -> some View {
        fileSection(history)
        cloudSection(history)
        restoreSection
        devicesSection(history)
        Text(busy ? HistoryCopy.working : message)
            .font(RefinedText.small).foregroundStyle(theme.muted)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("history-status")
            .padding(.horizontal, 4)
            .task(id: ObjectIdentifier(history)) { await watch(history) }
    }

    /// Chat history: this device keeps it; a backup file (recommended).
    private func fileSection(_ history: any HistoryService) -> some View {
        RefinedSettingsBlock(title: HistoryCopy.title, more: [
            RefinedSettingsMore(label: HistoryCopy.title, text: HistoryCopy.note),
            RefinedSettingsMore(label: L10n.Settings.psHistoryLoss, text: HistoryCopy.lossNote),
        ], identifier: "history-browser") {
            RefinedSettingsStatus(text: HistoryCopy.deviceKept, identifier: "history-device-kept")
            RefinedSettingsRow(.file, HistoryCopy.fileMake, detail: HistoryCopy.recommended, arrow: false, identifier: "history-file-make") {
                run { try await withKey(history, then: .file) }
            }
            .disabled(busy || status == nil)
            RefinedSettingsStatus(text: HistoryCopy.fileLine(status), identifier: "history-file-line")
        }
    }

    /// Cloud backup (opt-in).
    private func cloudSection(_ history: any HistoryService) -> some View {
        RefinedSettingsBlock(title: HistoryCopy.cloudTitle, more: [
            RefinedSettingsMore(label: HistoryCopy.cloudTitle, text: HistoryCopy.cloudNote),
            RefinedSettingsMore(label: HistoryCopy.mediaSwitch, text: HistoryCopy.mediaNote),
            RefinedSettingsMore(label: HistoryCopy.fileTitle, text: HistoryCopy.fileNote),
        ], identifier: "history-cloud") {
            RefinedSettingsSwitch(.cloud, L10n.Settings.psCloudBackup, isOn: status?.cloudOn == true, disabled: busy || status == nil,
                              identifier: "history-cloud-switch", name: HistoryCopy.cloudSwitch) { on in
                if on { run { try await withKey(history, then: .cloud) } } else { dialog = .cloudOff }
            }
            // Photos and files: opt-in, newest first up to 1 GB in all (docs/specs/chat-history.md).
            RefinedSettingsSwitch(.photo, HistoryCopy.mediaSwitch, isOn: status?.withMedia == true, disabled: busy || status?.cloudOn != true,
                              identifier: "history-media-switch") { on in
                run { try await backUpCloud(history, withMedia: on) }
            }
            if let status, let cloud = status.cloud {
                RefinedSettingsStatus(text: HistoryCopy.cloudLine(cloud, limit: status.activeLimit), identifier: "history-cloud-line")
                if status.withMedia, cloud.mediaCount > 0 {
                    RefinedSettingsStatus(text: HistoryCopy.mediaLine(count: cloud.mediaCount, bytes: cloud.mediaBytes), identifier: "history-media-line")
                }
                RefinedSettingsRow(.send, HistoryCopy.cloudNow, arrow: false, identifier: "history-cloud-now") {
                    run { try await backUpCloud(history) }
                }
                .disabled(busy)
            }
        }
    }

    private var restoreSection: some View {
        RefinedSettingsBlock(title: HistoryCopy.restoreTitle, identifier: "history-restore") {
            RefinedSettingsRow(.file, HistoryCopy.restoreFile, identifier: "history-restore-file") { dialog = .restore(.file) }
                .disabled(busy)
            if status?.cloud != nil {
                RefinedSettingsRow(.cloud, HistoryCopy.restoreCloud, identifier: "history-restore-cloud") { dialog = .restore(.cloud) }
                    .disabled(busy)
            }
            RefinedSettingsRow(.device, L10n.Settings.psBringHere, identifier: "history-bring-here") { dialog = .setup }
                .disabled(busy)
        }
    }

    /// New devices asking for this device's history (shown right on the page).
    private func devicesSection(_ history: any HistoryService) -> some View {
        RefinedSettingsBlock(title: HistoryCopy.devicesTitle, more: [
            RefinedSettingsMore(label: HistoryCopy.devicesTitle, text: HistoryCopy.devicesNote),
        ], identifier: "history-devices") {
            if requests.isEmpty {
                RefinedSettingsStatus(text: HistoryCopy.devicesNone, identifier: "history-devices-none")
            } else {
                VStack(spacing: 0) {
                    ForEach(requests) { request in requestRow(request, history) }
                }
                .padding(.horizontal, 14)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(HistoryCopy.devicesList)
                .accessibilityIdentifier("history-requests")
            }
        }
    }

    private func requestRow(_ request: HistoryTransferRequest, _ history: any HistoryService) -> some View {
        let name = HistoryCopy.platformName(request.platform)
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(RefinedText.caption).foregroundStyle(theme.ink)
                (Text(L10n.History.codeLabel + " ") + Text(request.code).bold().foregroundColor(theme.ink))
                    .font(RefinedText.small).foregroundStyle(theme.muted).monospacedDigit()
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 6)
            RefinedSmallButton(title: HistoryCopy.decline, identifier: "history-decline-\(request.id)") {
                run { try await answer(request, approve: false, history) }
            }
            RefinedSmallButton(title: HistoryCopy.approve, kind: .primary, name: HistoryCopy.approveLabel(request), identifier: "history-approve-\(request.id)") {
                run { try await answer(request, approve: true, history) }
            }
        }
        .disabled(busy)
        .padding(.vertical, 8)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("history-request-\(request.id)")
    }

    // MARK: Actions

    /// The status once, then new devices asking every 5 s while the screen shows.
    private func watch(_ history: any HistoryService) async {
        do { status = try await history.status() } catch { message = HistoryCopy.error(CoreError("offline")) }
        while !Task.isCancelled {
            if let list = try? await history.transferRequests() { requests = list }
            try? await Task.sleep(for: HistoryLogic.requestsPoll)
        }
    }

    private func run(_ step: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true
        message = ""
        Task {
            do { try await step() } catch { message = HistoryCopy.error(error) }
            busy = false
        }
    }

    /// Needs a key first: a new one is shown once.
    private func withKey(_ history: any HistoryService, then: HistoryDialog.Then) async throws {
        let key = try await history.backupKey(create: true)
        if key.created {
            dialog = .key(key.key, then: then)
        } else if then == .file {
            try await saveFile(history)
        } else {
            try await backUpCloud(history)
        }
    }

    private func saveFile(_ history: any HistoryService) async throws {
        let data = try await history.backupFile()
        try model.saveHistoryBackupFile(data)
        dialog = .fileSaved
    }

    private func backUpCloud(_ history: any HistoryService, withMedia: Bool? = nil) async throws {
        status = try await history.cloudUpload(withMedia: withMedia)
        model.notify(HistoryCopy.cloudSaved)
    }

    private func answer(_ request: HistoryTransferRequest, approve: Bool, _ history: any HistoryService) async throws {
        if approve { try await history.approveTransfer(request.id) } else { try await history.declineTransfer(request.id) }
        requests.removeAll { $0.id == request.id }
        if approve { Haptics.success() }
        model.notify(approve ? HistoryCopy.sent(to: request.platform) : HistoryCopy.declined)
    }

    // MARK: Dialogs

    @ViewBuilder private func dialogView(_ current: HistoryDialog) -> some View {
        if let history = model.history {
            switch current {
            case .key(let key, let then):
                BackupKeySheet(key: key, close: { dialog = nil }) {
                    dialog = nil
                    run {
                        if then == .file { try await saveFile(history) } else { try await backUpCloud(history) }
                    }
                }
            case .fileSaved:
                ChatDialogCard(label: HistoryCopy.fileSavedQuestion, close: { dialog = nil }) {
                    ChatDialogTitle(text: HistoryCopy.fileSavedQuestion)
                    Text(HistoryCopy.fileSavedNote).font(RefinedText.value).foregroundStyle(theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        Spacer(minLength: 0)
                        ChatDialogButton(title: HistoryCopy.notYet, identifier: "history-saved-not-yet") { dialog = nil }
                        ChatDialogButton(title: HistoryCopy.fileSavedYes, kind: .primary, identifier: "history-saved-yes") {
                            dialog = nil
                            run { status = try await history.backupSaved() }
                        }
                    }
                }
                .presentationBackground(.clear)
                .accessibilityIdentifier("history-saved-dialog")
            case .cloudOff:
                ChatDialogCard(label: HistoryCopy.cloudOffQuestion, close: { dialog = nil }) {
                    ChatDialogTitle(text: HistoryCopy.cloudOffQuestion)
                    Text(HistoryCopy.cloudOffNote).font(RefinedText.value).foregroundStyle(theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        Spacer(minLength: 0)
                        ChatDialogButton(title: HistoryCopy.cancel, identifier: "history-off-cancel") { dialog = nil }
                        ChatDialogButton(title: HistoryCopy.cloudOff, kind: .danger, identifier: "history-off-confirm") {
                            dialog = nil
                            run { status = try await history.cloudOff() }
                        }
                    }
                }
                .presentationBackground(.clear)
                .accessibilityIdentifier("history-off-dialog")
            case .restore(let from):
                RestoreHistorySheet(history: history, from: from, close: { dialog = nil })
            case .setup:
                HistorySetupView(history: history, close: { dialog = nil })
            }
        }
    }
}
