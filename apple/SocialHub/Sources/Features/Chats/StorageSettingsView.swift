// Settings → Storage & data (docs/specs/media-sync.md §1 and §5): auto-download per type (Voice
// messages, Photos, Videos, Files) for Wi-Fi and mobile data, the notes on files over 100 MB and
// unknown senders, and the media this device keeps: the total, per chat (largest first, with file
// counts; "Delete media in this chat" with its confirmation), and the largest files (thumbnail,
// chat, size, date; Delete). Deleting frees space on this device only; the message then shows
// "Not available on this device" with "Request from your other device". The fixture demo lists
// its media sync fixtures (`-SHMediaSyncPreview`, the web's `?media-demo`).
//
// Chat history (backups, restores, new devices) lives in Settings → Backups (ChatHistorySettingsView),
// and native devices choose how much media they keep (MediaCacheCap; 10 GB to start, oldest first).
//
// Web counterparts: frontend/src/lib/components/StorageAndData.tsx, StorageSettings.tsx (+ .css),
// AutoDownloadSettings.tsx, frontend/src/lib/components/SettingsMenu.tsx, frontend/src/lib/media-store.ts
import SwiftUI
import SocialHubKit

struct StorageSettingsView: View {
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
        VStack(alignment: .leading, spacing: 18) {
            autoDownload
            storage
            DownloadedModelsView()
        }
        .task(id: model.mediaSync.storeRevision) { await reload() }
        .coverPresentation(item: $confirming) { item in
            confirm(item.chat, title: item.title)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("storage-settings")
    }

    private func reload() async {
        let files = model.storedMediaFiles()
        usage = await Task.detached(priority: .userInitiated) { MediaSyncLogic.usage(files) }.value
    }

    // MARK: Auto-download

    private var autoDownload: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(MediaSyncLogic.Copy.autoDownload).font(.lexend(15.2, .bold)).foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
            HStack {
                Spacer()
                Text(MediaSyncLogic.Copy.wifi).frame(width: 78)
                Text(MediaSyncLogic.Copy.cellular).frame(width: 78)
            }
            .font(.lexend(11.2, .semibold)).foregroundStyle(theme.muted)
            .accessibilityHidden(true)
            ForEach(MediaSyncLogic.MediaType.allCases) { type in
                HStack(spacing: 0) {
                    Text(type.label).font(.lexend(14.4)).foregroundStyle(theme.ink)
                    Spacer(minLength: 8)
                    box(type, .wifi)
                    box(type, .cellular)
                }
                .frame(minHeight: 40)
                .overlay(alignment: .bottom) { Rectangle().fill(theme.line).frame(height: 1) }
            }
            Text(MediaSyncLogic.Copy.bigFileNote)
                .font(.lexend(12.8)).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
                .accessibilityIdentifier("storage-big-file-note")
            Text(MediaSyncLogic.Copy.unknownNote)
                .font(.lexend(12.8)).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("storage-unknown-note")
            Text(MediaSyncLogic.Copy.choicesNote)
                .font(.lexend(12.8)).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("storage-choices-note")
        }
    }

    private func box(_ type: MediaSyncLogic.MediaType, _ network: MediaSyncLogic.Network) -> some View {
        let on = model.mediaSync.settings.isOn(type, network)
        let name = network == .wifi ? MediaSyncLogic.Copy.wifi : MediaSyncLogic.Copy.cellular
        return Button { model.mediaSync.settings.set(type, network, !on) } label: {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(on ? theme.accent : theme.page)
                .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(on ? theme.accent : theme.muted, lineWidth: 1.5))
                .overlay { if on { StrokeGlyph(path: "M5 12.5l4.5 4.5L19 7.5", size: 16, lineWidth: 3).foregroundStyle(theme.inverse) } }
                .frame(width: 20, height: 20)
                .frame(width: 78, height: 40)
                .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(L10n.Settings.autoDownloadOnNetwork(type: type.label, network: name))
        .accessibilityValue(on ? L10n.Common.on : L10n.Common.off)
        .accessibilityAddTraits(on ? [.isToggle, .isSelected] : [.isToggle])
        .accessibilityIdentifier("auto-download-\(type.rawValue)-\(network.rawValue)")
    }

    // MARK: Storage

    @ViewBuilder private var storage: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(MediaSyncLogic.Copy.storage).font(.lexend(15.2, .bold)).foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
            Text(MediaSyncLogic.Copy.storageNote)
                .font(.lexend(12.8)).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true)
            if usage.isEmpty {
                Text(MediaSyncLogic.Copy.empty).font(.lexend(14.4)).foregroundStyle(theme.ink)
                    .accessibilityIdentifier("storage-empty")
            } else {
                let count = usage.chats.reduce(0) { $0 + $1.files }
                let total = L10n.Settings.storageUsedBy(count: count, size: MediaSyncLogic.format(usage.total))
                    .replacingOccurrences(of: "<b>", with: "**").replacingOccurrences(of: "</b>", with: "**")
                Text((try? AttributedString(markdown: total)) ?? AttributedString(MediaSyncLogic.Copy.total(usage.total, files: count)))
                    .font(.lexend(14.4)).foregroundStyle(theme.ink)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(MediaSyncLogic.Copy.total(usage.total, files: count))
                    .accessibilityIdentifier("storage-total")
                usageBar
                Text(MediaSyncLogic.Copy.byChat).font(.lexend(12, .semibold)).foregroundStyle(theme.muted).padding(.top, 4)
                    .accessibilityAddTraits(.isHeader)
                VStack(spacing: 0) {
                    ForEach(usage.chats) { chat in chatRow(chat) }
                }
                Text(MediaSyncLogic.Copy.largest).font(.lexend(12, .semibold)).foregroundStyle(theme.muted).padding(.top, 6)
                    .accessibilityAddTraits(.isHeader)
                VStack(spacing: 0) {
                    ForEach(usage.largest.prefix(10)) { item in fileRow(item) }
                }
            }
            mediaCap
            Text(MediaSyncLogic.Copy.deleteNote)
                .font(.lexend(12.8)).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("storage-delete-note")
        }
    }

    /// How much media this device keeps (native only; MediaCacheCap): chips for the sizes, the
    /// oldest media leaves first, messages always stay.
    private var mediaCap: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(MediaCacheCap.Copy.title).font(.lexend(12, .semibold)).foregroundStyle(theme.muted).padding(.top, 6)
                .accessibilityAddTraits(.isHeader)
            ButtonFlow(spacing: 8) {
                ForEach(MediaCacheCap.choices, id: \.self) { gb in
                    let on = model.mediaCapGB == gb
                    Button { model.setMediaCap(gb) } label: {
                        Text(MediaCacheCap.Copy.choice(gb)).font(.lexend(13.6, on ? .bold : .medium))
                            .foregroundStyle(on ? theme.inverse : theme.ink)
                            .padding(.horizontal, 14).frame(minHeight: 36)
                            .background(Capsule().fill(on ? theme.accent : theme.surfaceSoft))
                            .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.pressableFlat)
                    .accessibilityLabel("\(MediaCacheCap.Copy.title) \(MediaCacheCap.Copy.choice(gb))")
                    .accessibilityAddTraits(on ? [.isSelected] : [])
                    .accessibilityIdentifier("media-cap-\(gb)")
                }
            }
            Text(MediaCacheCap.Copy.note)
                .font(.lexend(12.8)).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("media-cap-note")
            if let limited = capLimit {
                Text(MediaCacheCap.Copy.limited(limited))
                    .font(.lexend(12.8)).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("media-cap-limited")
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
        .background(Capsule().fill(theme.surfaceSoft))
        .accessibilityHidden(true)
    }

    private func chatRow(_ chat: MediaSyncLogic.ChatUsage) -> some View {
        let title = model.mediaChatTitle(chat.chat)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.lexend(14.4, .semibold)).foregroundStyle(theme.ink).lineLimit(1)
                    Text("\(MediaSyncLogic.Copy.files(chat.files)) · \(MediaSyncLogic.format(chat.size))")
                        .font(.lexend(12)).foregroundStyle(theme.muted).monospacedDigit()
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("storage-chat-\(chat.chat)")
                Spacer(minLength: 8)
                Button { confirming = Confirm(chat: chat, title: title) } label: {
                    Text(MediaSyncLogic.Copy.deleteChat).font(.lexend(12, .semibold)).foregroundStyle(Color.hex(0xB3261E))
                        .multilineTextAlignment(.trailing)
                        .padding(.horizontal, 10).frame(minHeight: 32)
                        .background(Capsule().fill(theme.surfaceSoft))
                }
                .buttonStyle(.pressable)
                .accessibilityLabel("\(MediaSyncLogic.Copy.deleteChat): \(title)")
                .accessibilityIdentifier("storage-delete-chat-\(chat.chat)")
            }
            .frame(minHeight: 52)
        }
        .overlay(alignment: .bottom) { Rectangle().fill(theme.line).frame(height: 1) }
    }

    /// "Delete media in this chat?": the app's dialog card over a dimmed backdrop, like the web
    /// `Modal` (`.storage-confirm`).
    private func confirm(_ chat: MediaSyncLogic.ChatUsage, title: String) -> some View {
        ChatDialogCard(label: MediaSyncLogic.Copy.deleteChatTitle, close: { confirming = nil }) {
            ChatDialogTitle(text: MediaSyncLogic.Copy.deleteChatTitle)
            Text(MediaSyncLogic.Copy.deleteChatBody(files: chat.files, bytes: chat.size, title: title))
                .font(.lexend(14)).foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("storage-confirm-body")
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                ChatDialogButton(title: MediaSyncLogic.Copy.cancel, identifier: "storage-confirm-cancel") {
                    confirming = nil
                }
                ChatDialogButton(title: MediaSyncLogic.Copy.deleteFile, kind: .danger, identifier: "storage-confirm-delete") {
                    confirming = nil
                    model.deleteStoredChatMedia(chat.chat)
                }
            }
        }
        .presentationBackground(.clear)
    }

    private func fileRow(_ item: MediaSyncLogic.UsageItem) -> some View {
        HStack(spacing: 10) {
            StoredMediaThumb(item: item)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.mediaChatTitle(item.chat)).font(.lexend(13.6, .semibold)).foregroundStyle(theme.ink).lineLimit(1)
                Text("\(MediaSyncLogic.format(item.size)) · \(SharedFormatters.string(item.at, .template("dMMMyyyy")))")
                    .font(.lexend(11.2)).foregroundStyle(theme.muted).monospacedDigit()
            }
            Spacer(minLength: 6)
            Button { model.deleteStoredMedia(item) } label: {
                Text(MediaSyncLogic.Copy.deleteFile).font(.lexend(12.8, .semibold)).foregroundStyle(Color.hex(0xB3261E))
                    .padding(.horizontal, 10).frame(minHeight: 32)
                    .background(Capsule().fill(theme.surfaceSoft))
            }
            .buttonStyle(.pressable)
            .accessibilityLabel(L10n.Settings.a11yDeleteStoredFile(kind: kindName(item.kind), chat: model.mediaChatTitle(item.chat), size: MediaSyncLogic.format(item.size)))
            .accessibilityIdentifier("storage-delete-file")
        }
        .frame(minHeight: 54)
        .overlay(alignment: .bottom) { Rectangle().fill(theme.line).frame(height: 1) }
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

/// A stored file's picture: the stored thumb of a photo or video, else an icon for the type.
private struct StoredMediaThumb: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let item: MediaSyncLogic.UsageItem
    @State private var image: CGImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous).fill(theme.surfaceSoft)
            if let image {
                Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: icon).font(.system(size: 16)).foregroundStyle(theme.accent)
            }
        }
        .frame(width: 44, height: 44)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityHidden(true)
        .task(id: item.id) {
            guard item.kind == .image || item.kind == .video else { return }
            let store = model.mediaStore
            let item = item
            let decoded = await Task.detached(priority: .utility) { () -> StoredThumbImage in
                guard let data = store.read(item.chat, item.message, item.index, .thumb, kind: item.kind) else { return StoredThumbImage(image: nil) }
                return StoredThumbImage(image: ContactPhotoImaging.thumbnail(data, maxPixels: 120))
            }.value
            image = decoded.image
        }
    }

    private var icon: String {
        switch item.kind {
        case .image: L10n.Settings.mediaPhoto
        case .video: L10n.Settings.mediaVideo
        case .audio: "waveform"
        case .file: "doc"
        }
    }
}

private struct StoredThumbImage: @unchecked Sendable { let image: CGImage? }
