// Message field with a local attachment button, the emoji/sticker toggle (the panel takes the
// keyboard's place), and a Send button that only appears when there is something to send: its
// slot grows from nothing while the field shrinks, and the button springs in (scale .4 → 1,
// fade, 200 ms) and eases out (160 ms). Reduce Motion: no movement. Guests see the attach
// button dimmed; tapping it shows "Create an account to send files".
//
// Web counterparts: frontend/src/lib/components/MessageComposer.tsx, MessageComposer.css
import PhotosUI
import SwiftUI
import SocialHubKit
import UniformTypeIdentifiers

struct MessageComposer: View {
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    let onSend: (String) -> Void
    let onSticker: (MessageSticker) -> Void
    /// Files are for accounts only: the attach button stays visible but dimmed and explains why.
    var attachLockedReason: String? = nil
    /// Live accounts: the picked file is sent with the text (instead of the local note).
    var onSendFile: ((String, URL) -> Void)? = nil
    /// Photos and videos (docs/specs/chat-media.md): several at once, sent as one message with the
    /// text as the caption (web `onSendFile` with media files).
    var onSendMedia: ((String, [PostAttachSource]) -> Void)? = nil

    @State private var draft = ""
    @State private var attachment: String?
    @State private var attachmentURL: URL?
    @State private var panelOpen = false
    @State private var pickingFile = false
    @State private var attachHint = false
    /// "Photos and videos" / "File", shown by the attach button when photos can be sent.
    @State private var attachChoices = false
    @State private var pickingMedia = false
    @State private var pickerItems: [PhotosPickerItem] = []
    /// Chosen photos and videos (picker items, or image/video files from the importer).
    @State private var mediaSources: [PostAttachSource] = []
    @FocusState private var focused: Bool

    private var hasContent: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || attachment != nil || !mediaSources.isEmpty
    }

    /// cubic-bezier(0.34, 1.4, 0.64, 1): the send button's slight spring.
    private static let spring = Animation.timingCurve(0.34, 1.4, 0.64, 1, duration: 0.2)
    /// cubic-bezier(0.22, 1, 0.36, 1) 200 ms: the slot width.
    private static let slot = Animation.timingCurve(0.22, 1, 0.36, 1, duration: 0.2)

    var body: some View {
        VStack(spacing: 0) {
            if !mediaSources.isEmpty {
                attachmentChip(mediaSources.count == 1 ? (mediaSources[0].isVideo ? "1 video" : "1 photo") : "\(mediaSources.count) photos and videos", media: true)
                    .padding(.bottom, 8)
            }
            if let attachment {
                attachmentChip(attachment).padding(.bottom, 8)
            }
            if attachChoices {
                HStack(spacing: 8) {
                    choice("Photos and videos", id: "attach-media") {
                        // UI tests: synthetic photos and a video made on the device (the system
                        // picker can't be driven), like the post composer's `-SHTestPostPhoto`.
                        if ProcessInfo.processInfo.arguments.contains("-SHTestChatMedia") {
                            mediaSources = [.testPhoto, .testPhoto, .testVideo]
                            attachChoices = false
                        } else {
                            pickingMedia = true
                        }
                    }
                    choice("File", id: "attach-other-file") { pickingFile = true }
                    Spacer(minLength: 0)
                }
                .padding(.bottom, 8)
                .transition(.opacity)
            }
            if attachHint, let attachLockedReason {
                // The composer clips its content, so the hint sits in a row above the field.
                Text(attachLockedReason)
                    .font(.lexend(12.8))
                    .foregroundStyle(theme.inverse)
                    .padding(.vertical, 7).padding(.horizontal, 11)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.ink))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 4).padding(.bottom, 6)
                    .transition(.opacity)
                    .accessibilityIdentifier("attach-hint")
            }
            HStack(alignment: .bottom, spacing: 7.2) {
                attachButton
                inputWrap
                sendSlot
            }

            if !panelOpen {
                Text("Enter to send · Shift + Enter for a new line")
                    .font(.lexend(9.12))
                    .foregroundStyle(theme.muted)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)
                    .padding(.bottom, 3.2)
            }
            if panelOpen {
                EmojiPanel(onEmoji: insert, onSticker: onSticker)
                    .transition(reduced ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(.top, 11.2)
        .padding(.horizontal, 4)
        .padding(.bottom, panelOpen ? 0 : 4.8)
        .clipped()
        .holdsShellControls(when: focused || panelOpen || pickingFile)
        .fileImporter(isPresented: $pickingFile, allowedContentTypes: [.item]) { result in
            attachChoices = false
            guard case .success(let url) = result else { return }
            // A photo or video file goes the media way (prepared on this device, with thumbnails).
            let type = UTType(filenameExtension: url.pathExtension)
            if onSendMedia != nil, let type, type.conforms(to: .image) || type.conforms(to: .movie) {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                if type.conforms(to: .image), let data = try? Data(contentsOf: url) {
                    mediaSources.append(.photo(data))
                } else if type.conforms(to: .movie) {
                    let copy = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "." + url.pathExtension)
                    if (try? FileManager.default.copyItem(at: url, to: copy)) != nil { mediaSources.append(.videoFile(copy)) }
                }
                return
            }
            attachment = url.lastPathComponent
            attachmentURL = url
        }
        .photosPicker(isPresented: $pickingMedia, selection: $pickerItems, maxSelectionCount: ChatMediaLogic.maxItems,
                      matching: .any(of: [.images, .videos]))
        .onChange(of: pickerItems) { _, items in
            guard !items.isEmpty else { return }
            mediaSources = Array((mediaSources + items.map(PostAttachSource.picker)).prefix(ChatMediaLogic.maxItems))
            pickerItems = []
            attachChoices = false
        }
        .onChange(of: focused) { _, now in
            // Tapping the field brings the keyboard back in place of the panel.
            if now && panelOpen { animate(reduced, Motion.small(reduced:)) { panelOpen = false } }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("message-composer")
    }

    // MARK: Pieces

    private var attachButton: some View {
        Button {
            if let attachLockedReason {
                withAnimation(Motion.fade) { attachHint = true }
                AccessibilityNotification.Announcement(attachLockedReason).post()
                return
            }
            if onSendMedia != nil {
                animate(reduced, Motion.small(reduced:)) { attachChoices.toggle() }
            } else {
                pickingFile = true
            }
        } label: {
            IconView(.attachment, size: 24)
                .foregroundStyle(theme.accent)
                .frame(width: 40, height: 44)
                .background(Ellipse().fill(theme.surfaceStrong))
                .opacity(attachLockedReason == nil ? 1 : 0.45)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(attachLockedReason == nil ? "Attach a local file" : "Attach a file")
        .accessibilityValue(attachLockedReason == nil ? "" : "Not available")
        .accessibilityHint(attachLockedReason ?? "")
        .accessibilityIdentifier("attach-file")
        .task(id: attachHint) {
            guard attachHint else { return }
            try? await Task.sleep(for: .seconds(3))
            withAnimation(Motion.fade) { attachHint = false }
        }
    }

    private var inputWrap: some View {
        HStack(alignment: .bottom, spacing: 0) {
            TextField("", text: $draft, prompt: Text("Write a message…").foregroundStyle(theme.muted), axis: .vertical)
                .font(.lexend(16))
                .foregroundStyle(theme.ink)
                .lineLimit(1...5)
                .focused($focused)
                .padding(.vertical, 8.8)
                .padding(.horizontal, 9.6)
                .frame(minHeight: 37.6)
                .onKeyPress(keys: [.return], phases: .down) { press in
                    // Hardware keyboards: Enter sends, Shift + Enter makes a new line.
                    if press.modifiers.contains(.shift) { return .ignored }
                    submit()
                    return .handled
                }
                .accessibilityLabel("Message")
                .accessibilityIdentifier("message-field")
            emojiToggle
        }
        .padding(3.2)
        .background(RoundedRectangle(cornerRadius: 20.8, style: .continuous).fill(theme.surfaceSoft))
        .overlay(RoundedRectangle(cornerRadius: 20.8, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
    }

    private var emojiToggle: some View {
        Button(action: togglePanel) {
            Group {
                if panelOpen {
                    Image(systemName: "keyboard")
                        .font(.system(size: 19, weight: .regular))
                        .foregroundStyle(theme.accent)
                } else {
                    IconView(.emoji, size: 22.67)
                        .foregroundStyle(theme.accent)
                }
            }
            .frame(width: 36.8, height: 37.6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(panelOpen ? "Show keyboard" : "Show emoji and stickers")
        .accessibilityIdentifier("emoji-toggle")
    }

    private var sendSlot: some View {
        ZStack(alignment: .trailing) {
            if hasContent {
                Button(action: submit) {
                    Text("Send")
                        .font(.lexend(12.8, .bold))
                        .foregroundStyle(theme.inverse)
                        .frame(width: 64)
                        .frame(minHeight: 44)
                        .background(Capsule().fill(theme.accent))
                }
                .buttonStyle(.pressable)
                .accessibilityLabel("Send")
                .accessibilityIdentifier("send-message")
                .transition(sendTransition)
            }
        }
        .frame(width: hasContent ? 64 : 0, alignment: .trailing)
        .padding(.leading, hasContent ? 0 : -7.2)
        .animation(reduced ? nil : Self.slot, value: hasContent)
    }

    private var sendTransition: AnyTransition {
        if reduced { return .identity }
        let appear = AnyTransition.scale(scale: 0.4).combined(with: .opacity).animation(Self.spring)
        let leave = AnyTransition.scale(scale: 0.4).combined(with: .opacity).animation(.easeIn(duration: 0.16))
        return .asymmetric(insertion: appear, removal: leave)
    }

    private func choice(_ title: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.lexend(12.8, .medium)).foregroundStyle(theme.ink)
                .padding(.horizontal, 14).frame(minHeight: 38)
                .background(Capsule().fill(theme.surfaceSoft))
                .overlay(Capsule().strokeBorder(theme.line, lineWidth: 1))
        }
        .buttonStyle(.pressable)
        .accessibilityIdentifier(id)
    }

    private func attachmentChip(_ name: String, media: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 6.4) {
            HStack(alignment: .firstTextBaseline, spacing: 6.4) {
                Text(media ? "Attached: \(name)" : onSendFile == nil ? "Local attachment: \(name)" : "Attachment: \(name)")
                    .font(.lexend(11.2))
                    .foregroundStyle(theme.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    if media { mediaSources = [] } else {
                        attachment = nil
                        attachmentURL = nil
                    }
                } label: {
                    Text("Remove").font(.lexend(11.2)).underline().foregroundStyle(theme.accent).padding(4)
                }
                .buttonStyle(.pressableFlat)
                .accessibilityLabel("Remove attachment")
                .accessibilityIdentifier("remove-attachment")
            }
            Text(media ? "Photos and videos are prepared and end-to-end encrypted on this device."
                 : onSendFile == nil ? "File contents stay on your device." : "Encrypted on this device before it is sent.")
                .font(.lexend(9.6))
                .foregroundStyle(theme.ink)
        }
        .padding(.vertical, 10.4)
        .padding(.horizontal, 12.8)
        .background(RoundedRectangle(cornerRadius: 12.8, style: .continuous).fill(theme.accentSoft))
    }

    // MARK: Actions

    private func submit() {
        if let onSendMedia, !mediaSources.isEmpty {
            onSendMedia(draft.trimmingCharacters(in: .whitespacesAndNewlines), mediaSources)
            mediaSources = []
            if let onSendFile, let attachmentURL { onSendFile("", attachmentURL) }
        } else if let onSendFile, let attachmentURL {
            onSendFile(draft.trimmingCharacters(in: .whitespacesAndNewlines), attachmentURL)
        } else {
            guard let text = ChatMessages.compose(draft: draft, attachment: attachment) else { return }
            onSend(text)
        }
        draft = ""
        attachment = nil
        attachmentURL = nil
        // With the panel open, stay in the panel (no keyboard jump).
        if !panelOpen { focused = true }
    }

    private func insert(_ emoji: String) {
        draft += emoji
    }

    private func togglePanel() {
        if panelOpen {
            animate(reduced, Motion.small(reduced:)) { panelOpen = false }
            focused = true
        } else {
            // The panel replaces the on-screen keyboard.
            focused = false
            animate(reduced, Motion.small(reduced:)) { panelOpen = true }
        }
    }
}
