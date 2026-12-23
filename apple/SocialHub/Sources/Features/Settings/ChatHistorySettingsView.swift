// Settings → Backups (docs/specs/chat-history.md): messages live on your
// devices; the server only passes them on. A backup file (recommended) or an opt-in cloud backup,
// both sealed with a backup key that never leaves this device and is shown once, restores, and
// new-device transfers approved here when the code matches. Native devices keep history for good,
// so the web's "Keep history in this browser" (persistent storage) has no counterpart here.
//
// Web counterparts: frontend/src/lib/components/ChatHistorySettings.tsx (+ .css),
// frontend/src/lib/components/StorageAndData.tsx
import SwiftUI
import SocialHubKit
import UniformTypeIdentifiers

/// The dialogs of the chat history settings.
enum HistoryDialog: Identifiable, Equatable {
    case key(String, then: Then)
    case fileSaved
    case cloudOff
    case restore(HistoryRestoreSource)
    case setup

    enum Then: Equatable { case file, cloud }

    var id: String {
        switch self {
        case .key: "key"
        case .fileSaved: "file-saved"
        case .cloudOff: "cloud-off"
        case .restore(let from): "restore-\(from.rawValue)"
        case .setup: "setup"
        }
    }
}

enum HistoryRestoreSource: String, Equatable { case file, cloud }

struct ChatHistorySettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var status: HistoryBackupStatus?
    @State private var requests: [HistoryTransferRequest] = []
    @State private var dialog: HistoryDialog?
    @State private var busy = false
    @State private var message = ""

    var body: some View {
        // Owner, 23 Dec 2026 (docs/specs/settings-design.md): sections of rows with their state,
        // explanations under "Learn more" (web ChatHistorySettings.tsx).
        VStack(alignment: .leading, spacing: 18) {
            if let history = model.history {
                content(history)
            } else {
                SettingsNotice(text: HistoryCopy.guestNote)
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
            .font(.lexend(12.8, .semibold)).foregroundStyle(theme.accent)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("history-status")
            .task(id: ObjectIdentifier(history)) { await watch(history) }
    }

    /// Chat history: this device keeps it; a backup file (recommended).
    private func fileSection(_ history: any HistoryService) -> some View {
        SettingsSection(icon: .backup, title: HistoryCopy.title, more: [
            SettingsMore(label: HistoryCopy.title, text: HistoryCopy.note),
            SettingsMore(label: L10n.Settings.psHistoryLoss, text: HistoryCopy.lossNote),
        ], identifier: "history-browser") {
            SettingsRowStatus(text: HistoryCopy.deviceKept, identifier: "history-device-kept").padding(.top, 10)
            SettingsRow(.file, HistoryCopy.fileMake, value: HistoryCopy.recommended, arrow: false, identifier: "history-file-make") {
                run { try await withKey(history, then: .file) }
            }
            .disabled(busy || status == nil)
            SettingsRowStatus(text: HistoryCopy.fileLine(status), identifier: "history-file-line").padding(.top, 10)
        }
    }

    /// Cloud backup (opt-in).
    private func cloudSection(_ history: any HistoryService) -> some View {
        SettingsSection(icon: .cloud, title: HistoryCopy.cloudTitle, more: [
            SettingsMore(label: HistoryCopy.cloudTitle, text: HistoryCopy.cloudNote),
            SettingsMore(label: HistoryCopy.mediaSwitch, text: HistoryCopy.mediaNote),
            SettingsMore(label: HistoryCopy.fileTitle, text: HistoryCopy.fileNote),
        ], identifier: "history-cloud") {
            SettingsSwitchRow(.cloud, L10n.Settings.psCloudBackup, isOn: status?.cloudOn == true, disabled: busy || status == nil,
                              identifier: "history-cloud-switch", name: HistoryCopy.cloudSwitch) { on in
                if on { run { try await withKey(history, then: .cloud) } } else { dialog = .cloudOff }
            }
            // Photos and files: opt-in, newest first up to 1 GB in all (docs/specs/chat-history.md).
            SettingsSwitchRow(.photo, HistoryCopy.mediaSwitch, isOn: status?.withMedia == true, disabled: busy || status?.cloudOn != true,
                              identifier: "history-media-switch") { on in
                run { try await backUpCloud(history, withMedia: on) }
            }
            if let status, let cloud = status.cloud {
                SettingsRowStatus(text: HistoryCopy.cloudLine(cloud, limit: status.activeLimit), identifier: "history-cloud-line").padding(.top, 10)
                if status.withMedia, cloud.mediaCount > 0 {
                    SettingsRowStatus(text: HistoryCopy.mediaLine(count: cloud.mediaCount, bytes: cloud.mediaBytes), identifier: "history-media-line")
                        .padding(.top, 10)
                }
                SettingsRow(.send, HistoryCopy.cloudNow, arrow: false, identifier: "history-cloud-now") {
                    run { try await backUpCloud(history) }
                }
                .disabled(busy)
            }
        }
    }

    private var restoreSection: some View {
        SettingsSection(icon: .download, title: HistoryCopy.restoreTitle, identifier: "history-restore") {
            SettingsRow(.file, HistoryCopy.restoreFile, identifier: "history-restore-file") { dialog = .restore(.file) }
                .disabled(busy)
            if status?.cloud != nil {
                SettingsRow(.cloud, HistoryCopy.restoreCloud, identifier: "history-restore-cloud") { dialog = .restore(.cloud) }
                    .disabled(busy)
            }
            SettingsRow(.device, L10n.Settings.psBringHere, identifier: "history-bring-here") { dialog = .setup }
                .disabled(busy)
        }
    }

    /// New devices asking for this device's history (shown right on the page).
    private func devicesSection(_ history: any HistoryService) -> some View {
        SettingsSection(icon: .device, title: HistoryCopy.devicesTitle, more: [
            SettingsMore(label: HistoryCopy.devicesTitle, text: HistoryCopy.devicesNote),
        ], identifier: "history-devices") {
            if requests.isEmpty {
                SettingsRowStatus(text: HistoryCopy.devicesNone, identifier: "history-devices-none").padding(.top, 10)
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
                Text(name).font(.lexend(14.4, .semibold)).foregroundStyle(theme.ink)
                (Text(L10n.History.codeLabel + " ") + Text(request.code).bold().foregroundColor(theme.ink))
                    .font(.lexend(12.8)).foregroundStyle(theme.muted).monospacedDigit()
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 6)
            ProfileButton(title: HistoryCopy.decline, kind: .outline, identifier: "history-decline-\(request.id)") {
                run { try await answer(request, approve: false, history) }
            }
            ProfileButton(title: HistoryCopy.approve, kind: .primary, identifier: "history-approve-\(request.id)") {
                run { try await answer(request, approve: true, history) }
            }
            .accessibilityLabel(HistoryCopy.approveLabel(request))
        }
        .disabled(busy)
        .padding(.vertical, 8)
        .overlay(alignment: .bottom) { Rectangle().fill(theme.line).frame(height: 1) }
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
                    Text(HistoryCopy.fileSavedNote).font(.lexend(14)).foregroundStyle(theme.muted)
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
                    Text(HistoryCopy.cloudOffNote).font(.lexend(14)).foregroundStyle(theme.muted)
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

/// A new backup key, shown once with copy and save, until the person typed its end (web
/// `BackupKeySave`). "Save" hands a text file to the system (share sheet or Finder) where the web
/// downloads it.
struct BackupKeySheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let key: String
    let close: () -> Void
    let done: () -> Void
    @State private var typed = ""

    private var confirmed: Bool { HistoryCopy.keyConfirmed(key, typed: typed) }

    var body: some View {
        CompactSheet(label: HistoryCopy.keyTitle, maxWidth: 480, onClose: close) {
            Text(HistoryCopy.keyNote).font(.lexend(14.4)).foregroundStyle(theme.ink).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            Text(key)
                .font(.system(size: 15, design: .monospaced)).foregroundStyle(theme.ink)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 12).padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.surfaceSoft))
                .accessibilityLabel(HistoryCopy.restoreKey)
                .accessibilityValue(key)
                .accessibilityIdentifier("history-key")
            HStack(spacing: 8) {
                ProfileButton(title: L10n.Common.copy, kind: .outline, identifier: "history-key-copy") {
                    if Pasteboard.copy(key) { model.notify(HistoryCopy.copied) }
                }
                ProfileButton(title: L10n.Common.save, kind: .outline, identifier: "history-key-save") { saveKey() }
            }
            HistoryKeyField(title: HistoryCopy.keyConfirm, text: $typed, identifier: "history-key-confirm", maxLength: 4)
            HStack(spacing: 10) {
                Spacer(minLength: 0)
                ProfileButton(title: HistoryCopy.cancel, kind: .outline, identifier: "history-key-cancel", action: close)
                ProfileButton(title: HistoryCopy.keyDone, kind: .primary, identifier: "history-key-done") { if confirmed { done() } }
                    .disabled(!confirmed)
                    .opacity(confirmed ? 1 : 0.5)
            }
            .padding(.top, 4)
        }
        .accessibilityIdentifier("history-key-sheet")
    }

    private func saveKey() {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("SocialHubKey-\(UUID().uuidString)", isDirectory: true)
        let url = folder.appendingPathComponent("SocialHub backup key.txt")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            // The recovery key: complete file protection, removed when the share sheet closes.
            try PrivateTemporaryFiles.write(Data(L10n.History.exportedKey(key: key).utf8), to: url)
            PrivacyShare.present(url, removing: folder)
        } catch {
            model.notify(HistoryCopy.error(error))
        }
        Task.detached(priority: .utility) {
            try? await Task.sleep(for: .seconds(300))
            try? FileManager.default.removeItem(at: folder)
        }
    }
}

/// A text field for backup keys: no capitals, corrections or suggestions (keys are case-sensitive).
struct HistoryKeyField: View {
    @Environment(\.theme) private var theme
    let title: String
    @Binding var text: String
    let identifier: String
    var maxLength: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.lexend(13.6, .semibold)).foregroundStyle(theme.ink)
            TextField("", text: $text)
                .autocorrectionDisabled(true)
                #if os(iOS)
                .textInputAutocapitalization(.never)
                .textContentType(.oneTimeCode)
                #endif
                .font(.system(size: 16, design: .monospaced)).textFieldStyle(.plain)
                .padding(.vertical, 11).padding(.horizontal, 12)
                .background(RoundedRectangle(cornerRadius: 12).fill(theme.surface))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme.line, lineWidth: 1))
                .onChange(of: text) { _, value in
                    if let maxLength, value.count > maxLength { text = String(value.prefix(maxLength)) }
                }
                .accessibilityLabel(title)
                .accessibilityIdentifier(identifier)
        }
    }
}

/// Restore from a backup file or the cloud backup with the backup key (web `RestoreDialog`). The
/// file comes from the system's file picker (an allowed native difference).
struct RestoreHistorySheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let history: any HistoryService
    let from: HistoryRestoreSource
    let close: () -> Void
    @State private var file: Data?
    @State private var fileName = ""
    @State private var picking = false
    @State private var key = ""
    @State private var busy = false
    @State private var error = ""

    private var title: String { from == .file ? HistoryCopy.restoreFile : HistoryCopy.restoreCloud }
    private var ready: Bool { !busy && HistoryCopy.keyLooksComplete(key) && (from == .cloud || file != nil) }

    var body: some View {
        CompactSheet(label: title, maxWidth: 480, onClose: { if !busy { close() } }) {
            Text(HistoryCopy.restoreNote).font(.lexend(14.4)).foregroundStyle(theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            if from == .file {
                VStack(alignment: .leading, spacing: 4) {
                    Text(HistoryCopy.fileTitle).font(.lexend(13.6, .semibold)).foregroundStyle(theme.ink)
                    HStack(spacing: 10) {
                        ProfileButton(title: HistoryCopy.restoreChoose, kind: .outline, identifier: "history-restore-choose") { picking = true }
                        if !fileName.isEmpty {
                            Text(fileName).font(.lexend(12.8)).foregroundStyle(theme.muted).lineLimit(1).truncationMode(.middle)
                                .accessibilityIdentifier("history-restore-file-name")
                        }
                    }
                }
            }
            HistoryKeyField(title: HistoryCopy.restoreKey, text: $key, identifier: "history-restore-key")
            if !error.isEmpty {
                Text(error).font(.lexend(13.6, .semibold)).foregroundStyle(theme.accent)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isStaticText)
                    .accessibilityIdentifier("history-restore-error")
            }
            HStack(spacing: 10) {
                Spacer(minLength: 0)
                ProfileButton(title: HistoryCopy.cancel, kind: .outline, identifier: "history-restore-cancel") { if !busy { close() } }
                ProfileButton(title: busy ? HistoryCopy.restoring : HistoryCopy.restoreRun, kind: .primary, identifier: "history-restore-run") { restore() }
                    .disabled(!ready)
                    .opacity(ready ? 1 : 0.5)
            }
            .padding(.top, 4)
        }
        .accessibilityIdentifier("history-restore-sheet")
        .fileImporter(isPresented: $picking, allowedContentTypes: [.data]) { result in
            guard case .success(let url) = result else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if let data = try? Data(contentsOf: url) {
                file = data
                fileName = url.lastPathComponent
                error = ""
            } else {
                error = HistoryCopy.error(CoreError("invalid_chat_backup"))
            }
        }
    }

    private func restore() {
        guard ready else { return }
        busy = true
        error = ""
        Task {
            do {
                let added: Int
                if from == .file {
                    added = try await history.restoreFile(file ?? Data(), key: key)
                } else {
                    added = try await history.restoreCloud(key: key)
                }
                if added > 0 { model.mirrorLive() }
                model.notify(HistoryCopy.restored(added))
                close()
            } catch {
                self.error = HistoryCopy.error(error)
            }
            busy = false
        }
    }
}
