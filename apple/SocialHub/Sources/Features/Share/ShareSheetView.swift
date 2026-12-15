// "Share to SocialHub" (docs/specs/share-extension.md): the bottom sheet of the Share Extension,
// also shown inside the app for shares handed over without a destination and in UI tests. What is
// shared on top, then Chat / New post / New event. Chat: one list of every 1:1 chat, group and
// community channel, most recent message first, with a search on top; once a chat is chosen, the
// message field, a microphone for a voice message and Send stay pinned at the bottom (above the
// keyboard). Pictures are the ones the app already shows, handed over sealed in the App Group.
//
// Compiled into the app and into SocialHubShare: it uses only the theme, type, motion and avatar
// primitives (no AppModel).
//
// Web counterparts: frontend/src/lib/components/ShareIncomingSheet.tsx and ShareIncomingSheet.css.
import SwiftUI
import SocialHubKit
import ImageIO
import PDFKit
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

enum ShareSheetChoice: String, Identifiable {
    case chat, post, event
    var id: String { rawValue }

    var label: String {
        switch self {
        case .chat: L10n.ShareIn.toChat
        case .post: L10n.ShareIn.toPost
        case .event: L10n.ShareIn.toEvent
        }
    }

    /// The app's section icons (Figma artwork in the asset catalog).
    var asset: String {
        switch self {
        case .chat: "figma-people-imgBiChatDotsFill"
        case .post: "figma-people-imgFamiconsGlobeOutline"
        case .event: "figma-people-imgBoxiconsCalendarEventFilled"
        }
    }
}

struct ShareSheetView: View {
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced

    let share: IncomingShare
    let targets: [ShareTarget]
    var suggestedChat: String? = nil
    /// Where a voice message recorded here goes (the share's folder). Nil: no microphone.
    var voiceFolder: URL? = nil
    var fileFolder: URL? = nil
    var guest = false
    var compactComposers = false
    var publishingAllowed: Bool? = nil
    /// Nil: ready. Otherwise a message instead of the choices (signed out, unreadable, …).
    var blocked: String? = nil
    var busy = false
    var status: String? = nil
    let finish: (ShareDestination) -> Void
    let close: () -> Void

    @State private var choice: ShareSheetChoice = .chat
    @State private var query = ""
    @State private var selected: Set<String> = []
    @State private var message = ""
    @State private var visible = false
    @State private var configured = false
    @State private var voice: ShareVoiceRecorder?
    @FocusState private var messageFocused: Bool

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .bottom) {
                Rectangle().fill(.ultraThinMaterial).overlay(Color.black.opacity(0.28))
                    .ignoresSafeArea()
                    .onTapGesture { if !busy { dismiss() } }
                    .accessibilityHidden(true)
                sheet
                    .frame(maxWidth: 560)
                    .frame(maxHeight: proxy.size.height * 0.92)
                    .background(theme.page)
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 24, topTrailingRadius: 24))
                    .shadow(color: theme.shadow, radius: 16, y: -4)
                    .offset(y: visible || reduced ? 0 : proxy.size.height)
                    .opacity(visible ? 1 : 0)
                    .accessibilityAddTraits(.isModal)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
        .onAppear {
            if !configured {
                configured = true
                if let suggestedChat, targets.contains(where: { $0.id == suggestedChat }) { selected.insert(suggestedChat) }
                if !guest { voice = voiceFolder.map(ShareVoiceRecorder.init(folder:)) }
            }
            withAnimation(reduced ? .easeOut(duration: 0.14) : .timingCurve(0.215, 0.61, 0.355, 1, duration: 0.26)) { visible = true }
        }
        .onKeyPress(.escape) {
            if !busy { dismiss() }
            return .handled
        }
        .accessibilityAction(.escape) { if !busy { dismiss() } }
    }

    /// A recording started here never outlives the sheet.
    private func dismiss() {
        voice?.cancel()
        close()
    }

    private var blockedMessage: String? {
        blocked ?? (guest && !share.files.isEmpty ? L10n.Chats.attachLockedGuest : nil)
    }

    private var sheet: some View {
        VStack(spacing: 0) {
            Capsule().fill(theme.muted.opacity(0.5)).frame(width: 44, height: 4).padding(.top, 8).padding(.bottom, 6)
                .accessibilityHidden(true)
            HStack {
                Text(L10n.ShareIn.title).font(.lexend(20, .bold)).foregroundStyle(theme.ink)
                    .accessibilityAddTraits(.isHeader).accessibilityIdentifier("share-sheet-title")
                Spacer(minLength: 8)
                Button(action: dismiss) {
                    Image(systemName: "xmark").font(.system(size: 18, weight: .medium)).foregroundStyle(theme.ink)
                        .frame(width: 44, height: 44).background(Circle().fill(theme.surfaceStrong))
                }
                .buttonStyle(ShareSheetPress())
                .disabled(busy)
                .accessibilityLabel(L10n.Common.close)
                .accessibilityIdentifier("share-close")
            }
            .padding(.horizontal, 16).padding(.bottom, 10)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    preview
                    if share.isEventPage && !guest {
                        Label(L10n.ShareIn.eventPage, systemImage: "calendar")
                            .font(.lexend(12.8, .semibold)).foregroundStyle(theme.accent)
                            .accessibilityIdentifier("share-event-page")
                    }
                    if let blocked = blockedMessage {
                        Text(blocked).font(.lexend(15.2)).foregroundStyle(theme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("share-blocked")
                    } else {
                        choices
                        if choice == .chat {
                            chatPane
                        } else {
                            ShareComposer(choice: choice, share: share, publishingAllowed: publishingAllowed, busy: busy, finish: finish)
                                .id(choice)
                        }
                    }
                    if let status, !status.isEmpty {
                        Text(status).font(.lexend(14.4)).foregroundStyle(theme.ink)
                            .accessibilityIdentifier("share-status")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            if blockedMessage == nil, choice == .chat, !selected.isEmpty {
                Divider()
                composeBar
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.ShareIn.title)
        .accessibilityIdentifier("share-sheet")
    }

    // MARK: What is shared

    @ViewBuilder private var preview: some View {
        if share.files.isEmpty {
            HStack(alignment: .top, spacing: 12) {
                previewIcon(share.kinds.first ?? .text)
                VStack(alignment: .leading, spacing: 3) {
                    Text(share.title ?? share.url?.host ?? share.text ?? L10n.ShareIn.title)
                        .font(.lexend(15.2, .semibold)).foregroundStyle(theme.ink).lineLimit(2)
                    if let host = share.url?.host, share.title != nil {
                        Text(host).font(.lexend(13.6)).foregroundStyle(theme.muted).lineLimit(1)
                    }
                    Text(L10n.ShareIn.items(count: share.itemCount))
                        .font(.lexend(12.8)).foregroundStyle(theme.muted)

                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 16))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("share-preview")
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.ShareIn.items(count: share.itemCount)).font(.lexend(12.8)).foregroundStyle(theme.muted)
                ForEach(share.files, id: \.path) { file in
                    ShareFilePreview(file: file, folder: fileFolder ?? voiceFolder, icon: previewIcon(file.kind), label: label(file.kind))
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("share-preview")
        }
    }

    private func previewIcon(_ kind: SharedItemKind) -> some View {
        Image(systemName: symbol(kind))
            .font(.system(size: 20, weight: .semibold)).foregroundStyle(theme.accent)
            .frame(width: 44, height: 44)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.accentSoft))
            .accessibilityHidden(true)
    }

    private func symbol(_ kind: SharedItemKind) -> String {
        switch kind {
        case .link: "link"
        case .text: "text.alignleft"
        case .image: "photo"
        case .video: "video"
        case .pdf: "doc.richtext"
        case .file: "doc"
        }
    }

    private func label(_ kind: SharedItemKind) -> String {
        switch kind {
        case .link: L10n.ShareIn.itemLink
        case .text: L10n.ShareIn.itemText
        case .image: L10n.ShareIn.itemPhoto
        case .video: L10n.ShareIn.itemVideo
        case .pdf: L10n.ShareIn.itemPdf
        case .file: L10n.ShareIn.itemFile
        }
    }

    // MARK: Choices

    private var choices: some View {
        let options: [ShareSheetChoice] = guest ? [.chat] : share.allowsEvent ? [.chat, .post, .event] : [.chat, .post]
        return HStack(spacing: 8) {
            ForEach(options) { option in
                let active = option == choice
                Button {
                    if compactComposers || option == .chat {
                        voice?.cancel()
                        choice = option
                    } else if option == .post {
                        finish(.post)
                    } else {
                        finish(.event)
                    }
                } label: {
                    VStack(spacing: 6) {
                        Image(option.asset).renderingMode(.template).resizable().aspectRatio(contentMode: .fit)
                            .frame(width: 24, height: 24)
                            .accessibilityHidden(true)
                        Text(option.label).font(.lexend(13.6, .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(active ? theme.inverse : theme.ink)
                    .frame(maxWidth: .infinity, minHeight: 64)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(active ? theme.accent : theme.surfaceStrong))
                }
                .buttonStyle(ShareSheetPress())
                .disabled(busy)
                .accessibilityAddTraits(active ? .isSelected : [])
                .accessibilityIdentifier("share-dest-\(option.rawValue)")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.ShareIn.a11yDestinations)
    }

    // MARK: Chat

    private var chatPane: some View {
        let list = ShareTargetList.list(targets, query: query)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(theme.muted).accessibilityHidden(true)
                TextField(L10n.ShareIn.search, text: $query)
                    .font(.lexend(15.2)).foregroundStyle(theme.ink)
                    .textFieldStyle(.plain)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("share-search")
            }
            .padding(.horizontal, 14).frame(minHeight: 44)
            .background(Capsule().fill(theme.surfaceStrong))
            if targets.isEmpty {
                Text(L10n.ShareIn.noChats).font(.lexend(14.4)).foregroundStyle(theme.muted)
            } else if list.isEmpty {
                Text(L10n.ShareIn.noResults(query: query.trimmingCharacters(in: .whitespaces)))
                    .font(.lexend(14.4)).foregroundStyle(theme.muted).accessibilityIdentifier("share-no-results")
            }
            LazyVStack(spacing: 4) {
                ForEach(list) { target in row(target) }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(L10n.ShareIn.search)
        }
    }

    /// Pinned under the list once a chat is chosen: the message (or the running recording), the
    /// microphone while the message is empty, and Send.
    private var composeBar: some View {
        let recording = voice?.recording == true
        return VStack(alignment: .leading, spacing: 6) {
            if selected.count > 1 {
                Text(L10n.ShareIn.sentSeparately).font(.lexend(12.8)).foregroundStyle(theme.muted)
            }
            if let problem = voice?.problem {
                Text(problem).font(.lexend(12.8)).foregroundStyle(theme.muted).accessibilityIdentifier("share-voice-problem")
            }
            HStack(alignment: .bottom, spacing: 8) {
                if recording, let voice {
                    round("trash", label: L10n.Chats.a11yCancelRecording, identifier: "share-voice-cancel") { voice.cancel() }
                    HStack(spacing: 8) {
                        Circle().fill(Color.red).frame(width: 10, height: 10).accessibilityHidden(true)
                        Text(ChatMediaLogic.clock(voice.elapsed)).font(.lexend(15.2, .medium)).monospacedDigit()
                            .foregroundStyle(theme.ink)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(L10n.Chats.a11yRecordingTime)
                    .accessibilityValue(ChatMediaLogic.clock(voice.elapsed))
                    .accessibilityIdentifier("share-voice-recording")
                } else {
                    TextField(L10n.ShareIn.message, text: $message, axis: .vertical)
                        .font(.lexend(15.2)).foregroundStyle(theme.ink)
                        .textFieldStyle(.plain)
                        .lineLimit(1...5)
                        .focused($messageFocused)
                        .padding(.horizontal, 14).padding(.vertical, 11)
                        .frame(minHeight: 44)
                        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(theme.surfaceStrong))
                        .disabled(busy)
                        .accessibilityIdentifier("share-message")
                    if let voice, message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        round("mic.fill", label: L10n.Chats.a11yRecordVoice, identifier: "share-voice") {
                            messageFocused = false
                            Task { await voice.start() }
                        }
                    }
                }
                let send = selected.count == 1 ? L10n.Common.send : L10n.ShareIn.sendToCount(count: String(selected.count))
                primary(busy ? L10n.ShareIn.sending : send, identifier: "share-send", enabled: !selected.isEmpty && !busy) {
                    let recipients = targets.map(\.id).filter(selected.contains)
                    let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
                    let recorded = voice?.finish()
                    finish(.chats(ids: recipients, message: text.isEmpty ? nil : text, voice: recorded))
                }
            }
        }
        .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 12)
        .background(theme.page)
    }

    private func round(_ symbol: String, label: String, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 18, weight: .medium)).foregroundStyle(theme.ink)
                .frame(width: 44, height: 44).background(Circle().fill(theme.surfaceStrong))
        }
        .buttonStyle(ShareSheetPress())
        .disabled(busy)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }

    private func choose(_ id: String) {
        voice?.cancel()
        if selected.remove(id) == nil { selected.insert(id) }
    }

    private func kindLabel(_ target: ShareTarget) -> String {
        switch target.kind {
        case .direct: L10n.ShareIn.kindDirect
        case .group: L10n.ShareIn.kindGroup
        case .channel: L10n.ShareIn.kindChannel
        }
    }

    private func row(_ target: ShareTarget) -> some View {
        let active = selected.contains(target.id)
        return Button { choose(target.id) } label: {
            HStack(spacing: 12) {
                avatar(target, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(target.title).font(.lexend(15.2, .medium)).foregroundStyle(theme.ink).lineLimit(1)
                    Text(target.subtitle.map { "\(kindLabel(target)) · \($0)" } ?? kindLabel(target))
                        .font(.lexend(12.8)).foregroundStyle(theme.muted).lineLimit(1)
                }
                Spacer(minLength: 8)
                Image(systemName: active ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22)).foregroundStyle(active ? theme.accent : theme.line)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(active ? theme.accentSoft : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(ShareSheetPress())
        .disabled(busy)
        .accessibilityLabel(L10n.ShareIn.a11yChat(title: target.title, kind: kindLabel(target)))
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier("share-chat-\(target.id)")
    }

    @ViewBuilder private func avatar(_ target: ShareTarget, size: CGFloat) -> some View {
        ZStack {
            if let picture = target.avatar.flatMap(Self.picture) {
                picture.resizable().scaledToFill()
            } else if let person = target.personId {
                GeneratedAvatarFill(personId: person)
            } else {
                theme.accentSoft
                Image(systemName: target.kind == .channel ? "number" : "person.3.fill")
                    .font(.system(size: size * 0.36, weight: .semibold)).foregroundStyle(theme.accent)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }

    private static func picture(_ data: Data) -> Image? {
        #if canImport(UIKit)
        UIImage(data: data).map(Image.init(uiImage:))
        #else
        NSImage(data: data).map(Image.init(nsImage:))
        #endif
    }

    // MARK: Post and event

    private func primary(_ title: String, identifier: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.lexend(16, .semibold)).foregroundStyle(theme.inverse)
                .padding(.horizontal, 22).frame(minHeight: 44)
                .background(Capsule().fill(enabled ? theme.accent : theme.muted.opacity(0.5)))
        }
        .buttonStyle(ShareSheetPress())
        .disabled(!enabled)
        .accessibilityIdentifier(identifier)
    }
}

/// Decode at thumbnail size so the extension never constructs a full-resolution image.
private struct ShareFilePreview<Icon: View>: View {
    @Environment(\.theme) private var theme
    let file: IncomingShareFile
    let folder: URL?
    let icon: Icon
    let label: String
    @State private var thumb: Image?
    @State private var pages: Int?

    var body: some View {
        HStack(spacing: 10) {
            if let thumb {
                thumb.resizable().scaledToFit()
                    .frame(width: file.kind == .pdf ? 48 : 40, height: file.kind == .pdf ? 64 : 40)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .accessibilityHidden(true)
            } else { icon }
            VStack(alignment: .leading, spacing: 3) {
                Text(file.name).font(.lexend(15.2, .semibold)).foregroundStyle(theme.ink)
                    .lineLimit(1).truncationMode(.middle)
                Text([label, ChatFilesLogic.format(file.byteCount), pages.map { L10n.Chats.pageCount(count: $0) }]
                    .compactMap { $0 }.joined(separator: " · "))
                    .font(.lexend(12.8)).foregroundStyle(theme.muted)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 12))
        .task(id: file.path) { loadPreview() }
    }

    private func loadPreview() {
        guard let folder, !file.path.contains("/"), file.path != ".", file.path != ".." else { return }
        let url = folder.appendingPathComponent(file.path)
        if file.kind == .pdf, let pdf = PDFDocument(url: url), !pdf.isLocked, let page = pdf.page(at: 0) {
            pages = pdf.pageCount
            let rendered = page.thumbnail(of: CGSize(width: 192, height: 256), for: .cropBox)
            #if canImport(UIKit)
            thumb = Image(uiImage: rendered)
            #else
            thumb = Image(nsImage: rendered)
            #endif
        } else if file.kind == .image, let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceThumbnailMaxPixelSize: 160,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                  ] as CFDictionary) {
            thumb = Image(decorative: image, scale: 1)
        }
    }
}

/// Press feedback like the app's `PressableStyle` (the extension doesn't carry the app's styles).
struct ShareSheetPress: ButtonStyle {
    @Environment(\.reducedMotion) private var reduced
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduced ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
