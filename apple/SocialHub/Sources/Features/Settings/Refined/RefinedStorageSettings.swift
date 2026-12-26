// Settings → Storage and data, refined: what downloads by itself and what this device keeps. Export and
// import are rows at the end (the page `data`).
//
// Web counterparts: frontend/src/lib/components/refined-settings/StorageAndData.tsx, AutoDownloadSettings.tsx,
// StorageSettings.tsx, DownloadedModels.tsx
import SwiftUI
import SocialHubKit

struct RefinedStorageSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var usage = MediaSyncLogic.usage([])
    /// The chat whose "Delete media in this chat?" dialog is showing.
    @State private var confirming: Confirm?

    private struct Confirm: Identifiable {
        let chat: MediaSyncLogic.ChatUsage
        let title: String
        var id: String { chat.chat }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            autoDownload
            storage
        }
        .task(id: model.mediaSync.storeRevision) { await reload() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("storage-settings")
    }

    private func reload() async {
        let files = model.storedMediaFiles()
        usage = await Task.detached(priority: .userInitiated) { MediaSyncLogic.usage(files) }.value
    }

    // MARK: Auto-download

    private var autoDownload: some View {
        RefinedSettingsBlock(title: MediaSyncLogic.Copy.autoDownload, more: [
            RefinedSettingsMore(label: L10n.Settings.psAutoBigFiles, text: MediaSyncLogic.Copy.bigFileNote, identifier: "storage-big-file-note"),
            RefinedSettingsMore(label: L10n.Settings.psAutoStrangers, text: MediaSyncLogic.Copy.unknownNote, identifier: "storage-unknown-note"),
            RefinedSettingsMore(label: L10n.Settings.psAutoKept, text: MediaSyncLogic.Copy.choicesNote, identifier: "storage-choices-note"),
        ], identifier: "auto-download") {
            ForEach(MediaSyncLogic.MediaType.allCases) { type in
                RefinedSettingsSheetRow(glyph(type), type.label, value: summary(type),
                                 identifier: "auto-download-\(type.rawValue)") { _ in
                    RefinedCard {
                        toggle(type, .wifi)
                        toggle(type, .cellular)
                    }
                }
            }
        }
    }

    private func glyph(_ type: MediaSyncLogic.MediaType) -> SettingsGlyph {
        switch type {
        case .voice: .mic
        case .photo: .photo
        case .video: .video
        case .file: .file
        }
    }

    /// The row's value: Always, Wi-Fi only, Mobile data only or Never (web `autoDownloadSummary`).
    private func summary(_ type: MediaSyncLogic.MediaType) -> String {
        let settings = model.mediaSync.settings
        switch (settings.isOn(type, .wifi), settings.isOn(type, .cellular)) {
        case (true, true): return L10n.Settings.psAutoAlways
        case (true, false): return L10n.Settings.psAutoWifi
        case (false, true): return L10n.Settings.psAutoCellular
        case (false, false): return L10n.Settings.psAutoNever
        }
    }

    private func toggle(_ type: MediaSyncLogic.MediaType, _ network: MediaSyncLogic.Network) -> some View {
        let on = model.mediaSync.settings.isOn(type, network)
        let name = network == .wifi ? MediaSyncLogic.Copy.wifi : MediaSyncLogic.Copy.cellular
        return RefinedSettingsSwitch(network == .wifi ? .wifi : .cellular, name, isOn: on,
                                 identifier: "auto-download-\(type.rawValue)-\(network.rawValue)",
                                 name: L10n.Settings.autoDownloadOnNetwork(type: type.label, network: name)) { value in
            model.mediaSync.settings.set(type, network, value)
        }
    }

    // MARK: Storage

    private var storage: some View {
        let count = usage.chats.reduce(0) { $0 + $1.files }
        return RefinedSettingsBlock(title: MediaSyncLogic.Copy.storage, more: [
            RefinedSettingsMore(label: MediaSyncLogic.Copy.storage, text: MediaSyncLogic.Copy.storageNote),
            RefinedSettingsMore(label: L10n.Settings.psStorageDeleting, text: MediaSyncLogic.Copy.deleteNote, identifier: "storage-delete-note"),
            RefinedSettingsMore(label: MediaCacheCap.Copy.title, text: MediaCacheCap.Copy.note, identifier: "media-cap-note"),
        ], identifier: "storage-device") {
            RefinedSettingsSheetRow(.chat, MediaSyncLogic.Copy.byChat,
                             value: usage.isEmpty ? L10n.Settings.psNone : MediaSyncLogic.format(usage.total),
                             identifier: "storage-by-chat-row") { _ in
                byChat(count: count)
            }
            RefinedSettingsSheetRow(.photo, MediaSyncLogic.Copy.largest, value: String(min(10, usage.largest.count)),
                             identifier: "storage-largest-row") { _ in
                VStack(spacing: 0) {
                    if usage.isEmpty {
                        Text(MediaSyncLogic.Copy.empty).font(RefinedText.value).foregroundStyle(theme.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    ForEach(usage.largest.prefix(10)) { item in fileRow(item) }
                }
            }
            mediaCap
            RefinedSettingsSheetRow(.chip, L10n.Settings.downloadedModels, identifier: "downloaded-models-row") { _ in
                DownloadedModelsView()
            }
        }
    }

    /// The media per chat, largest first, with "Delete media in this chat" and its confirmation.
    private func byChat(count: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if usage.isEmpty {
                Text(MediaSyncLogic.Copy.empty).font(RefinedText.value).foregroundStyle(theme.ink)
                    .accessibilityIdentifier("storage-empty")
            } else {
                let total = L10n.Settings.storageUsedBy(count: count, size: MediaSyncLogic.format(usage.total))
                    .replacingOccurrences(of: "<b>", with: "**").replacingOccurrences(of: "</b>", with: "**")
                Text((try? AttributedString(markdown: total)) ?? AttributedString(MediaSyncLogic.Copy.total(usage.total, files: count)))
                    .font(RefinedText.value).foregroundStyle(theme.ink)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(MediaSyncLogic.Copy.total(usage.total, files: count))
                    .accessibilityIdentifier("storage-total")
                usageBar
                VStack(spacing: 0) {
                    ForEach(usage.chats) { chat in chatRow(chat) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .refinedSheet(item: $confirming) { item in
            RefinedSheet(title: MediaSyncLogic.Copy.deleteChatTitle, identifier: "storage-confirm", close: { confirming = nil }) {
                VStack(alignment: .leading, spacing: 12) {
                    RefinedSettingsNote(MediaSyncLogic.Copy.deleteChatBody(files: item.chat.files, bytes: item.chat.size, title: item.title),
                                        identifier: "storage-confirm-body")
                    RefinedSmallButton(title: MediaSyncLogic.Copy.deleteFile, kind: .danger, identifier: "storage-confirm-delete") {
                        confirming = nil
                        model.deleteStoredChatMedia(item.chat.chat)
                    }
                }
            }
        }
    }

    /// How much media this device keeps (native only; MediaCacheCap): a row with the size that
    /// opens the sizes; the oldest media leaves first, messages always stay.
    private var mediaCap: some View {
        RefinedSettingsSheetRow(.storage, MediaCacheCap.Copy.title, value: MediaCacheCap.Copy.choice(model.mediaCapGB),
                         identifier: "media-cap-row") { close in
            VStack(alignment: .leading, spacing: 10) {
                RefinedSettingsChoices(label: MediaCacheCap.Copy.title,
                                   options: MediaCacheCap.choices.map { RefinedChoice($0, .storage, MediaCacheCap.Copy.choice($0)) },
                                   selection: model.mediaCapGB, identify: { "media-cap-\($0)" }) { gb in
                    model.setMediaCap(gb)
                    close()
                }
                if let limited = capLimit {
                    RefinedNotice(text: MediaCacheCap.Copy.limited(limited))
                        .accessibilityIdentifier("media-cap-limited")
                }
            }
        }
    }

    /// The cap free space allows, when it is less than the chosen size.
    private var capLimit: Int64? {
        let chosen = Int64(model.mediaCapGB) * MediaCacheCap.gb
        let effective = MediaCacheCap.effective(chosenGB: model.mediaCapGB, used: Int64(usage.total), free: AppModel.freeSpace())
        return effective < chosen ? effective : nil
    }

    /// Each chat's share of the total, largest first (a quiet stacked bar).
    private var usageBar: some View {
        GeometryReader { proxy in
            HStack(spacing: 2) {
                ForEach(Array(usage.chats.prefix(5).enumerated()), id: \.element.id) { offset, chat in
                    Capsule().fill(theme.accent.opacity(1 - Double(offset) * 0.17))
                        .frame(width: max(4, proxy.size.width * CGFloat(chat.size) / CGFloat(max(1, usage.total)) - 2))
                }
                Spacer(minLength: 0)
            }
        }
        .frame(height: 8)
        .background(Capsule().fill(theme.surfaceStrong))
        .accessibilityHidden(true)
    }

    private func chatRow(_ chat: MediaSyncLogic.ChatUsage) -> some View {
        let title = model.mediaChatTitle(chat.chat)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(RefinedText.caption).foregroundStyle(theme.ink).lineLimit(1)
                    Text("\(MediaSyncLogic.Copy.files(chat.files)) · \(MediaSyncLogic.format(chat.size))")
                        .font(RefinedText.small).foregroundStyle(theme.muted).monospacedDigit()
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("storage-chat-\(chat.chat)")
                Spacer(minLength: 8)
                RefinedSmallButton(title: L10n.Common.delete, kind: .danger, name: "\(MediaSyncLogic.Copy.deleteChat): \(title)",
                                   identifier: "storage-delete-chat-\(chat.chat)") { confirming = Confirm(chat: chat, title: title) }
            }
            .frame(minHeight: 52)
        }
    }

    private func fileRow(_ item: MediaSyncLogic.UsageItem) -> some View {
        HStack(spacing: 10) {
            StoredMediaThumb(item: item)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.mediaChatTitle(item.chat)).font(RefinedText.smallStrong).foregroundStyle(theme.ink).lineLimit(1)
                Text("\(MediaSyncLogic.format(item.size)) · \(SharedFormatters.string(item.at, .template("dMMMyyyy")))")
                    .font(RefinedText.small).foregroundStyle(theme.muted).monospacedDigit()
            }
            Spacer(minLength: 6)
            RefinedSmallButton(title: MediaSyncLogic.Copy.deleteFile, kind: .danger,
                               name: L10n.Settings.a11yDeleteStoredFile(kind: kindName(item.kind), chat: model.mediaChatTitle(item.chat), size: MediaSyncLogic.format(item.size)),
                               identifier: "storage-delete-file") { model.deleteStoredMedia(item) }
        }
        .frame(minHeight: 54)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("storage-file")
    }

    private func kindName(_ kind: ChatMedia.Kind) -> String {
        switch kind {
        case .image: L10n.Settings.mediaPhoto
        case .video: L10n.Settings.mediaVideo
        case .audio: L10n.Settings.mediaVoiceMessage
        case .file: L10n.Settings.mediaFile
        }
    }
}
