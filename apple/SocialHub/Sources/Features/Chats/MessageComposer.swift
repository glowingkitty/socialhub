// Message field with a local attachment button, the emoji/sticker toggle (the panel takes the
// keyboard's place), and a Send button that only appears when there is something to send: its
// slot grows from nothing while the field shrinks, and the button springs in (scale .4 → 1,
// fade, 200 ms) and eases out (160 ms). Reduce Motion: no movement. Guests see the attach
// button dimmed; tapping it shows "Create an account to send files".
//
// "@" opens the space and event picker above the field (docs/specs/chat-mentions.md, MentionViews.swift).
//
// Web counterparts: frontend/src/lib/components/MessageComposer.tsx, MessageComposer.css,
// frontend/src/lib/chat-mentions.ts
import AVFoundation
import Combine
import PhotosUI
import SwiftUI
import SocialHubKit
import UniformTypeIdentifiers

struct MessageComposer: View {
    @Environment(AppModel.self) private var model
    @AppStorage("socialhub.schedule-hint-seen") private var scheduleHintSeen = false
    @State private var holdScheduled = false

    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    let onSend: (String, ChatLinkPreview?) -> Void
    let onSticker: (MessageSticker) -> Void
    /// Spaces and events for the "@" picker, searched on this device; nil: no picker (requests).
    var mentionCandidates: ((String) -> (spaces: [ChatMentionCandidate], events: [ChatMentionCandidate]))? = nil
    /// A text naming spaces or events (web `onSend` with `mentions`).
    var onSendMentions: ((String, ChatLinkPreview?, [ChatMention]) -> Void)? = nil
    var onSharePlace: ((ChatPlace) -> Void)? = nil
    /// Files are for accounts only: the attach button stays visible but dimmed and explains why.
    var attachLockedReason: String? = nil
    var onLockedAttachment: (() -> Void)? = nil
    /// Live accounts: the picked file is sent with the text (instead of the local note).
    var onSendFile: ((String, URL) -> Void)? = nil
    /// Photos and videos (docs/specs/chat-media.md): several at once, sent as one message with the
    /// text as the caption (web `onSendFile` with media files).
    var onSendMedia: ((String, [PostAttachSource], [PreparedChatItem]?, [ChatFileUpload]) -> Void)? = nil
    /// A recorded voice message (docs/specs/chat-files.md); voice messages count as files.
    var onSendVoice: ((ChatFileUpload) -> Void)? = nil
    /// The chat this composer writes to and the app-level recording (VoiceSession): a recording
    /// keeps running while you move around the app, and its draft comes back here.
    var voiceChat: (id: String, title: String)? = nil
    var voiceSession: VoiceSession? = nil
    var draftChatID: String? = nil
    var onSchedule: (@MainActor (String, Date, ChatLinkPreview?, [ChatMention]) async throws -> Void)? = nil

    /// Prepares a chosen photo or video at once (the tile's thumbnail, progress 0…1).
    var prepareMedia: ((PostAttachSource, @escaping @MainActor @Sendable (Double) -> Void) async throws -> PreparedChatItem)? = nil
    /// A tile removed before sending.
    var discardMedia: ((PreparedChatItem) -> Void)? = nil
    var onSendEditedMedia: ((String, [PostAttachSource], [PreparedChatItem], [ChatFileUpload], ChatMediaPolicy?) -> Void)? = nil
    private enum SecondaryPanel: String, Identifiable {
        case location, poll, project, schedule
        var id: String { rawValue }
    }
    @State private var toolsOpen = false
    @State private var secondaryPanel: SecondaryPanel?
    @State private var schedule: SchedulePresentation?
    @State private var sketch = false
    @State private var sketched: PostAttachSource?
    @State private var fullScreenMedia: ChatMediaComposerRequest?
    /// The camera (web ChatCamera): iPhone and iPad open the system camera, the Mac an in-app one.
    @State private var cameraRequest: ChatCameraRequest?

    @State private var localDraft = ""
    private var draft: String {
        get { draftChatID.flatMap { model.chatDrafts[$0] } ?? localDraft }
        nonmutating set {
            if let draftChatID { model.chatDrafts[draftChatID] = newValue.isEmpty ? nil : newValue }
            else { localDraft = newValue }
        }
    }
    // "@" mentions: what was picked, the highlighted row, and the draft the picker was closed for.
    @State private var localMentions: [ChatMention] = []
    private var chosenMentions: [ChatMention] {
        get { draftChatID.flatMap { model.chatDraftMentions[$0] } ?? localMentions }
        nonmutating set {
            if let draftChatID { model.chatDraftMentions[draftChatID] = newValue.isEmpty ? nil : newValue }
            else { localMentions = newValue }
        }
    }
    @State private var mentionActive = 0
    @State private var mentionDismissed: String?
    private var mentionQuery: (prefix: String, query: String)? {
        guard mentionCandidates != nil, mentionDismissed != draft, live == nil, voice == nil else { return nil }
        return ChatMentions.query(in: draft, picked: chosenMentions.map(\.name))
    }
    private var mentionResults: (spaces: [ChatMentionCandidate], events: [ChatMentionCandidate])? {
        mentionQuery.flatMap { query in mentionCandidates?(query.query) }
    }
    private var mentionRows: [ChatMentionCandidate] { mentionResults.map { $0.spaces + $0.events } ?? [] }
    @State private var linkTask: Task<Void, Never>?
    @State private var richLink: (url: URL, preview: ChatLinkPreview)?
    @State private var linkFailed = false
    @State private var attachment: String?
    @State private var attachmentURL: URL?
    @State private var panelOpen = false
    @State private var pickingFile = false
    @State private var attachHint = false
    /// A pointer (Mac, iPad) rests on the locked attach button: the hint stays while it does.
    @State private var hintHovering = false
    /// "Files can be up to 100 MB", a file that couldn't be read, or the microphone refused.
    @State private var fileError: String?
    @State private var fileTooMany = false
    /// "Photos and videos" / "File", shown by the attach button when photos can be sent.
    @State private var pickingMedia = false
    @State private var pickerItems: [PhotosPickerItem] = []
    /// Chosen photos and videos (picker items, or image/video files from the importer), shown as
    /// square tiles above the field and prepared right away (web `attachments`).
    @State private var mediaItems: [ComposerMediaItem] = []
    @State private var jobs: [UUID: Task<Void, Never>] = [:]
    private var mediaSources: [PostAttachSource] { mediaItems.map(\.source) }
    /// Any other chosen files (up to 100 MB each), sent with the photos and videos.
    @State private var fileItems: [ChatFileUpload] = []
    /// This chat's recording (app level, VoiceSession), then its preview before sending.
    private var live: VoiceSession.Live? {
        guard let id = voiceChat?.id, let live = voiceSession?.live, live.chatId == id else { return nil }
        return live
    }
    private var preview: VoiceSession.Preview? { voiceChat.flatMap { voiceSession?.previews[$0.id] } }
    private var voice: ChatFileUpload? { preview?.upload }
    @State private var previewPlayer: AVAudioPlayer?
    @State private var previewPlaying = false
    @State private var previewStarting = false
    @AppStorage("voice-tap-hint-seen") private var micHintSeen = false

    private var playbackUpload: ChatFileUpload? {
        voice ?? (live?.phase == .paused ? voiceSession?.pausedPlayback : nil)
    }
    // Press and hold the microphone (SocialHubKit VoiceHold; web voice-hold.ts): the finger's
    // slide while held, when it started, and whether this press already locked or cancelled.
    @State private var hold: CGSize?
    @State private var holdStarted: Date?
    @State private var holdDone = false
    @GestureState private var pressing = false
    @State private var micHint = false
    @State private var micHintTask: Task<Void, Never>?
    /// This chat's recording while the finger is still on the microphone.
    private var holding: Bool { hold != nil && live != nil }
    private let meter = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()
    @FocusState private var focused: Bool

    private var hasContent: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || attachment != nil || !mediaSources.isEmpty
            || !fileItems.isEmpty || voice != nil
            // Locked (hands-free): Send stops and sends in one step.
            || (!holding && (live?.phase == .recording || live?.phase == .paused))
    }

    private var draftLink: URL? {
        guard attachment == nil, mediaItems.isEmpty, fileItems.isEmpty, live == nil, voice == nil,
              let url = ChatLinkPreview.address(draft), ChatLinkPreview.canFetch(url) else { return nil }
        return url
    }

    /// cubic-bezier(0.34, 1.4, 0.64, 1): the send button's slight spring.
    private static let spring = Animation.timingCurve(0.34, 1.4, 0.64, 1, duration: 0.2)
    /// cubic-bezier(0.22, 1, 0.36, 1) 200 ms: the slot width.
    private static let slot = Animation.timingCurve(0.22, 1, 0.36, 1, duration: 0.2)

    var body: some View {
        VStack(spacing: 0) {
            if let query = mentionQuery, let results = mentionResults {
                MentionPicker(query: query.query, spaces: results.spaces, events: results.events,
                              active: min(mentionActive, max(0, results.spaces.count + results.events.count - 1)),
                              onPick: pickMention)
                    .padding(.bottom, 7.2)
                    .transition(.opacity)
            } else if !draftMentions.isEmpty {
                // The picked spaces and events (web `.mention-composer-chips`).
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5.6) {
                        ForEach(draftMentions.filter { $0.kind != .project }) { MentionCard(mention: $0).fixedSize() }
                    }
                }
                .padding(.bottom, 7.2)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(L10n.Chats.a11yMentioned)
                .accessibilityIdentifier("mention-draft")
            }
            ForEach(draftMentions.filter { $0.kind == .project }) { item in
                ComposerProjectRow(title: item.name, project: model.projects(of: "me").first { $0.id == item.id }) { EmptyView() }
            }
            if let url = draftLink { draftLinkControls(url).padding(.bottom, 7.2) }
            if !mediaItems.isEmpty || !fileItems.isEmpty {
                mediaRow.padding(.bottom, 8)
            }
            if let attachment {
                attachmentChip(attachment).padding(.bottom, 8)
            }
            if attachHint, let attachLockedReason {
                // The composer clips its content, so the hint sits in a row above the field.
                Text(attachLockedReason)
                    .font(.lexend(12.8))
                    .foregroundStyle(theme.inverse)
                    .padding(.vertical, 7).padding(.horizontal, 11)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.ink)
                        .shadow(color: theme.shadow, radius: 9, y: 5))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 4).padding(.bottom, 6)
                    .transition(.opacity)
                    .allowsHitTesting(false)
                    .accessibilityIdentifier("attach-hint")
            }
            if micHint {
                // One-time recording hint above the right edge of the field.
                // In its own row like the attach hint: as an overlay of the button the composer's
                // clip cut it to a thin light strip above the mic (Marco, 7 Dec 2026).
                Text(L10n.Chats.holdToRecord)
                    .font(.lexend(12.8))
                    .foregroundStyle(theme.inverse)
                    .padding(.vertical, 7).padding(.horizontal, 11)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.ink)
                        .shadow(color: theme.shadow, radius: 9, y: 5))
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.trailing, 4).padding(.bottom, 6)
                    .transition(.opacity)
                    .allowsHitTesting(false)
                    .accessibilityIdentifier("voice-hold-hint")
            }
            if canSchedule && !scheduleHintSeen && !toolsOpen && secondaryPanel == nil {
                scheduleTip
            }
            ComposerActionRow(open: toolsBinding, identifier: "chat-add", actions: chatActions,
                              disabled: live != nil || voice != nil, normal: normalTools)
            .onReceive(meter) { _ in
                if let previewPlayer, previewPlaying, !previewStarting, !previewPlayer.isPlaying { previewPlaying = false }
            }

            if panelOpen {
                EmojiPanel(onEmoji: insert, onSticker: onSticker,
                           onOwnSticker: { sticker, pack in onSticker(Stickers.messageSticker(sticker, pack)) })
                    .transition(reduced ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(.top, 11.2)
        .padding(.horizontal, 4)
        .padding(.bottom, panelOpen ? 0 : 4.8)
        // Clipped like before, except above and to the left while held, where the lock and the
        // enlarged microphone float (the shape stays, so the gesture survives).
        .mask(Rectangle().padding(.top, holding ? -200 : 0).padding(.leading, holding ? -300 : 0))
        .frame(maxWidth: CollectionLayout.postsListMaxWidth)
        .frame(maxWidth: .infinity)
        .onChange(of: pressing) { _, now in
            // The system took the touch (an alert, a call): never lose the recording.
            // One run loop later, so a normal release (onEnded) is handled first.
            if !now { DispatchQueue.main.async { if holdStarted != nil { holdCancelledBySystem() } } }
        }
        .onChange(of: draftLink) { _, _ in clearLinkPreview() }
        .onDisappear { clearLinkPreview() }
        .holdsShellControls(when: focused || panelOpen || pickingFile || live != nil)
        .alert(fileError ?? "", isPresented: Binding(get: { fileError != nil }, set: { if !$0 { fileError = nil } })) {
            Button(L10n.Common.ok, role: .cancel) {}
        }
        .alert(L10n.Chats.tooManyAttachments(max: L10nFormat.number(ChatMediaLogic.maxItems)), isPresented: $fileTooMany) {
            Button(L10n.Common.ok, role: .cancel) {}
        }
        // The recording runs on when the chat closes; the pill shows it elsewhere.
        .onAppear {
            // Ready for a mic tap: permission read and recording category set off the main thread.
            if onSendVoice != nil, attachLockedReason == nil { AudioSessionGate.prewarmRecording() }
            guard let id = voiceChat?.id else { return }
            voiceSession?.showing(id)
            voiceSession?.restoreDraft(id)
        }
        // The Recent chats widget's Message button (docs/specs/widgets.md): the keyboard comes up.
        .task(id: model.widgetComposeChat) {
            guard let id = voiceChat?.id, model.widgetComposeChat == id else { return }
            model.widgetComposeChat = nil
            try? await Task.sleep(for: .milliseconds(450))
            focused = true
        }
        .onDisappear {
            resetPreviewPlayback()
            micHintTask?.cancel()
            if let id = voiceChat?.id { voiceSession?.hidden(id) }
        }
        .onChange(of: playbackUpload, initial: true) { _, upload in
            resetPreviewPlayback()
            previewPlayer = upload.flatMap { try? AVAudioPlayer(data: $0.data) }
        }
        .fileImporter(isPresented: $pickingFile, allowedContentTypes: [.item]) { result in
            guard case .success(let url) = result else { return }
            if onSendMedia != nil, url.pathExtension.lowercased() == "svg" {
                Task { @MainActor in
                    do {
                        add([.rasterSVG(try await DocumentAttachment.rasterSVG(at: url), filename: url.lastPathComponent)])
                    } catch {
                        fileError = SVGAttachment.Failure.unreadable.errorDescription
                    }
                }
                return
            }
            // A photo or video file goes the media way (prepared on this device, with thumbnails).
            let type = UTType(filenameExtension: url.pathExtension)
            // Accounts: any other file goes as a chat file (encrypted chunks, up to 100 MB).
            if onSendMedia != nil, !(type?.conforms(to: .image) == true || type?.conforms(to: .movie) == true) {
                guard mediaItems.count + fileItems.count < ChatMediaLogic.maxItems else {
                    fileTooMany = true
                    return
                }
                // Read off the main thread, after the size check (up to 100 MB).
                Task { @MainActor in
                    do {
                        let name = url.lastPathComponent
                        let data = try await Self.readPicked(url) { try ChatFilesLogic.check(name: name, bytes: $0) }
                        guard mediaItems.count + fileItems.count < ChatMediaLogic.maxItems else {
                            fileTooMany = true
                            return
                        }
                        let clean = ChatFilesLogic.cleanName(name)
                        let item = ChatFileUpload(kind: .file, data: data, filename: clean,
                                                  mime: type?.preferredMIMEType ?? ChatFilesLogic.mime(clean))
                        let prepared = await DocumentAttachment.prepare(item)
                        guard mediaItems.count + fileItems.count < ChatMediaLogic.maxItems else {
                            fileTooMany = true
                            return
                        }
                        fileItems.append(prepared)
                    } catch {
                        fileError = (error as? LocalizedError)?.errorDescription ?? L10n.Chats.unreadableFileDevice
                    }
                }
                return
            }
            if onSendMedia != nil, let type, type.conforms(to: .image) || type.conforms(to: .movie) {
                Task { @MainActor in
                    do {
                        if type.conforms(to: .image) {
                            // Photos are capped like the post composer (40 MB) and read off the main thread.
                            let data = try await Self.readPicked(url) { bytes in
                                guard bytes <= PostMediaPreparation.byteLimit else { throw PostMediaError.tooLarge }
                            }
                            guard data.count <= PostMediaPreparation.byteLimit else { throw PostMediaError.tooLarge }
                            add([.photo(data)])
                        } else if let copy = await Self.copyPicked(url) {
                            add([.videoFile(copy)])
                        }
                    } catch {
                        fileError = (error as? LocalizedError)?.errorDescription ?? L10n.Chats.unreadableFileDevice
                    }
                }
                return
            }
            attachment = url.lastPathComponent
            attachmentURL = url
        }
        .onChange(of: model.pendingVideoMessage, initial: true) { takeVideoMessage() }
        .coverPresentation(item: $cameraRequest) { request in
            ChatCameraView(onPhoto: { data in add([.photo(data)]) },
                           onVideo: { url in add([.videoFile(url)]) },
                           onClose: { cameraRequest = nil },
                           messageSeconds: request.messageSeconds)
        }
        .postViewerPresentation(item: $secondaryPanel) { panel in
            secondarySheet(panel)
                .presentationBackground(.clear)
                .environment(model)
                .environment(\.theme, theme)
                .environment(\.reducedMotion, reduced)
        }
        .coverPresentation(isPresented: $sketch, onDismiss: {
            if let sketched {
                self.sketched = nil
                add([sketched])
            }
        }) {
            SketchEditorView(onCancel: { sketch = false }) { image, vectors in
                sketched = .drawnPhoto(image, vectors, filename: "Sketch.png") // i18n-ignore: generated attachment filename or sample bytes
                sketch = false
            }
        }
        .coverPresentation(item: $fullScreenMedia) { request in
            ChatMediaComposer(chatName: voiceChat?.title ?? "chat", sources: request.sources, caption: draft,
                              limit: ChatMediaLogic.maxItems - fileItems.count, canExpire: fileItems.isEmpty,
                              close: { fullScreenMedia = nil }) { caption, sources, prepared, expiry in
                onSendEditedMedia?(caption, sources, prepared, fileItems, expiry)
                fullScreenMedia = nil
                fileItems = []
                draft = ""
            }
        }
        .photosPicker(isPresented: $pickingMedia, selection: $pickerItems, maxSelectionCount: ChatMediaLogic.maxItems,
                      matching: .any(of: [.images, .videos]))
        .onChange(of: pickerItems) { _, items in
            guard !items.isEmpty else { return }
            add(items.map(PostAttachSource.picker))
            pickerItems = []
        }
        .onChange(of: focused) { _, now in
            // Tapping the field brings the keyboard back in place of the panel.
            if now && panelOpen { animate(reduced, Motion.small(reduced:)) { panelOpen = false } }
        }
        .task(id: attachHint) {
            guard attachHint else { return }
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { attachHint = false }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("message-composer")
    }

    // MARK: Pieces

    private var toolsBinding: Binding<Bool> {
        Binding(get: { toolsOpen }, set: { showing in
            if showing {
                focused = false
                panelOpen = false
                secondaryPanel = nil
                mentionDismissed = draft
            }
            toolsOpen = showing
        })
    }

    private var normalTools: AnyView {
        AnyView(HStack(alignment: .bottom, spacing: 6) {
            // Keep the gesture's button mounted while the microphone is held.
            if (live != nil && !holding) || voice != nil { voiceStrip } else { inputWrap }
            if showsCamera { cameraButton }
            if onSendVoice != nil && (holding || (!hasContent && live == nil && voice == nil)) { micButton }
            sendSlot
        })
    }

    private var chatActions: [ComposerAction] {
        var pickerChoices = [ComposerMenuAction(icon: "doc", label: L10n.Composer.chooseFile, perform: pickFile)]
        if onSendMedia != nil {
            pickerChoices.insert(ComposerMenuAction(icon: "photo.on.rectangle", label: L10n.Composer.photoLibrary,
                                                     perform: pickPhotos), at: 0)
        }
        var items = [ComposerAction(id: "attach-file", icon: "paperclip", label: L10n.Composer.addAttachment,
                                    unavailable: attachLockedReason != nil && onLockedAttachment == nil,
                                    menu: attachLockedReason == nil ? pickerChoices : [], perform: pickFile)]
        if onSharePlace != nil {
            items.append(ComposerAction(id: "chat-share-place", icon: "mappin.circle.fill", label: L10n.Chats.sharePlace) {
                secondaryPanel = .location
            })
        }
        if mentionCandidates != nil {
            items.append(ComposerAction(id: "chat-add-poll", icon: "chart.bar", label: L10n.Posts.pollAdd) {
                secondaryPanel = .poll
            })
        }
        if onSendMedia != nil {
            items.append(ComposerAction(id: "chat-add-sketch", icon: "pencil", label: L10n.Chats.a11yAddSketch,
                                        disabled: attachLockedReason != nil || mediaItems.count + fileItems.count >= ChatMediaLogic.maxItems) {
                sketch = true
            })
        }
        if mentionCandidates != nil {
            items.append(ComposerAction(id: "chat-projects", icon: "rocket", label: L10n.Composer.referenceProject) {
                secondaryPanel = .project
                model.loadProjects(of: "me")
            })
        }
        if onSchedule != nil {
            items.append(ComposerAction(id: "chat-scheduled", icon: "clock", label: L10n.Schedule.messages) {
                openSchedule(picker: false)
            })
        }
        return items
    }

    private func allowAttachment() -> Bool {
        guard let attachLockedReason else { return true }
        if let onLockedAttachment { onLockedAttachment() }
        else {
            withAnimation(Motion.fade) { attachHint = true }
            AccessibilityNotification.Announcement(attachLockedReason).post()
        }
        return false
    }

    private func pickPhotos() {
        guard allowAttachment() else { return }
        if ProcessInfo.processInfo.arguments.contains("-SHTestChatMedia") {
            add([.testPhoto, .testPhoto, .testVideo])
        } else {
            pickingMedia = true
        }
    }

    private func pickFile() {
        guard allowAttachment() else { return }
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-SHTestPDF"), let pdf = DocumentAttachmentFixtures.files.first {
            Task { @MainActor in fileItems.append(await DocumentAttachment.prepare(pdf)) }
        } else if arguments.contains("-SHTestDocumentAttachments") {
            Task { @MainActor in
                for item in DocumentAttachmentFixtures.files {
                    fileItems.append(await DocumentAttachment.prepare(item))
                }
                if let raster = try? await DocumentAttachment.rasterSVG(DocumentAttachmentFixtures.svg) {
                    add([.rasterSVG(raster, filename: "Workshop sign.svg")]) // i18n-ignore: generated attachment filename
                }
            }
        } else if arguments.contains("-SHTestChatFile") {
            fileItems += [ChatFileUpload(kind: .file, data: Data("%PDF-1.4\n%%EOF".utf8), filename: "Plan.pdf", mime: "application/pdf"), // i18n-ignore: generated attachment filename or sample bytes
                          ChatFileUpload(kind: .file, data: Data("#!/bin/sh\necho hi\n".utf8), filename: "setup.sh", mime: "text/x-sh")]
        } else {
            pickingFile = true
        }
    }

    @ViewBuilder private func secondarySheet(_ panel: SecondaryPanel) -> some View {
        switch panel {
        case .location:
            ComposerPlaceShareSheet(close: closeSecondarySheet) { place in
                onSharePlace?(ChatPlace(place))
                closeSecondarySheet()
            }
        case .poll:
            ComposerPollSheet(initial: PostPollDefinition(), requiresPublic: false,
                              action: L10n.Common.add, close: closeSecondarySheet) { poll in
                if let poll {
                    let questions = poll.normalized.questions.map { question in
                        ([question.prompt] + question.options.enumerated().map { "\($0.offset + 1). \($0.element)" })
                            .joined(separator: "\n")
                    }
                    appendDraft(questions.joined(separator: "\n\n"))
                }
                closeSecondarySheet()
            }
        case .project:
            BottomSheet(title: L10n.Composer.yourProjects, detents: true, close: closeSecondarySheet) {
                let projects = model.projects(of: "me")
                VStack(alignment: .leading, spacing: 8) {
                    if projects.isEmpty { ItemHint(text: L10n.Profile.projectsEmpty) }
                    ForEach(projects) { project in
                        Button {
                            chosenMentions.removeAll { $0.id == project.id }
                            chosenMentions.append(ChatMention(kind: .project, id: project.id, name: project.title))
                            appendDraft("@\(project.title)")
                        } label: {
                            ComposerProjectRow(title: project.title, project: project) { EmptyView() }
                        }
                        .buttonStyle(.pressable)
                        .accessibilityIdentifier("chat-project-\(project.id)")
                    }
                }
            }
            .accessibilityIdentifier("chat-project-sheet")
        case .schedule:
            if let schedule {
                SchedulePanel(presentation: schedule, close: closeSecondarySheet).id(schedule.id)
            }
        }
    }

    private func closeSecondarySheet() {
        secondaryPanel = nil
        schedule = nil
    }

    private func appendDraft(_ text: String) {
        draft = [draft.trimmingCharacters(in: .whitespacesAndNewlines), text]
            .filter { !$0.isEmpty }.joined(separator: "\n")
        secondaryPanel = nil
    }

    private var inputWrap: some View {
        HStack(alignment: .bottom, spacing: 0) {
            if holding, let live, let hold { holdStrip(live, hold) } else {
            TextField("", text: Binding(get: { draft }, set: { draft = $0 }), prompt: Text(L10n.Chats.composerPlaceholder).foregroundStyle(theme.muted), axis: .vertical)
                .font(.lexend(16))
                .foregroundStyle(theme.ink)
                .lineLimit(1...5)
                .focused($focused)
                .padding(.vertical, 8.8)
                .padding(.horizontal, 9.6)
                .frame(minHeight: 37.6)
                .onKeyPress(keys: [.return, .tab], phases: .down) { press in
                    // The "@" picker: Enter or Tab picks the highlighted row.
                    if mentionQuery != nil, !mentionRows.isEmpty, !press.modifiers.contains(.shift) {
                        pickMention(mentionRows[min(mentionActive, mentionRows.count - 1)])
                        return .handled
                    }
                    if press.key == .tab { return .ignored }
                    // Hardware keyboards: Enter sends, Shift + Enter makes a new line.
                    if press.modifiers.contains(.shift) { return .ignored }
                    submit()
                    return .handled
                }
                .onKeyPress(keys: [.upArrow, .downArrow, .escape], phases: .down) { press in
                    guard mentionQuery != nil else { return .ignored }
                    if press.key == .escape { mentionDismissed = draft; return .handled }
                    guard !mentionRows.isEmpty else { return .ignored }
                    mentionActive = (mentionActive + (press.key == .downArrow ? 1 : -1) + mentionRows.count) % mentionRows.count
                    return .handled
                }
                .onChange(of: draft) { _, _ in mentionActive = 0 }
                .accessibilityLabel(L10n.Chats.a11yMessage)
                .accessibilityIdentifier("message-field")
            emojiToggle
            }
        }
        .padding(3.2)
        .modifier(ComposerFieldSurface(radius: 20.8, focused: focused && !holding))
    }

    // MARK: Camera

    /// Photos and videos can be sent, a camera exists, and nothing is being typed or recorded
    /// (Signal: the camera steps aside for text; web `cameraKind`).
    private var showsCamera: Bool {
        (onSendMedia != nil || onSendEditedMedia != nil) && (ChatCameraAccess.available || onLockedAttachment != nil)
            && live == nil && voice == nil && !hasContent
    }

    private var cameraButton: some View {
        Button(action: openCamera) {
            ComposerCircle {
                Image(systemName: "camera.fill").opacity(attachLockedReason == nil ? 1 : 0.45)
            }
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(L10n.Chats.a11yTakePhotoVideo)
        .accessibilityHint(attachLockedReason ?? "")
        .accessibilityIdentifier("chat-camera-button")
    }

    /// "Record a video message" from an unanswered video call in this chat (AppModel.leaveMessage).
    private func takeVideoMessage() {
        guard let id = voiceChat?.id, model.pendingVideoMessage == id else { return }
        model.pendingVideoMessage = nil
        guard allowAttachment() else { return }
        // UI tests: the simulator has no camera; a synthetic photo stands in (like openCamera).
        if ProcessInfo.processInfo.arguments.contains("-SHTestChatCamera") || !ChatCameraAccess.available {
            if ProcessInfo.processInfo.arguments.contains("-SHTestChatCamera") { add([.testPhoto]) }
            return
        }
        if ChatCameraAccess.denied {
            fileError = ChatCameraAccess.deniedText
            return
        }
        cameraRequest = ChatCameraRequest(messageSeconds: LeaveMessage.videoSeconds)
    }

    private func openCamera() {
        guard allowAttachment() else { return }
        focused = false
        panelOpen = false
        secondaryPanel = nil
        // UI tests: a synthetic photo (the simulator has no camera), like `-SHTestChatMedia`.
        if ProcessInfo.processInfo.arguments.contains("-SHTestChatCamera") {
            add([.testPhoto])
            return
        }
        // Refused earlier: say where to turn it on instead of showing a black camera.
        if ChatCameraAccess.denied {
            fileError = ChatCameraAccess.deniedText
            return
        }
        cameraRequest = ChatCameraRequest()
    }

    // MARK: Voice messages

    /// Tap for hands-free recording. Hold to send on release, slide left to cancel or up to lock.
    @ViewBuilder private var micButton: some View {
        if let onLockedAttachment {
            Button(action: onLockedAttachment) {
                    ComposerCircle { Image(systemName: "mic.fill").opacity(0.45) }
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(L10n.Chats.a11yRecordVoice)
                .accessibilityHint(attachLockedReason ?? "")
                .accessibilityIdentifier("voice-record")
            } else {
            ComposerCircle {
                Image(systemName: "mic.fill").opacity(attachLockedReason == nil ? (holding ? 0 : 1) : 0.45)
            }
                .overlay { if holding, let hold { holdFloat(hold).allowsHitTesting(false) } }
                .gesture(
                    DragGesture(minimumDistance: 0, coordinateSpace: .global)
                        .updating($pressing) { _, state, _ in state = true }
                        .onChanged(holdChanged)
                        .onEnded { _ in holdEnded() }
                )
                .onAppear { holdStarted = nil; hold = nil; holdDone = false }
                .accessibilityElement()
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel(L10n.Chats.a11yRecordVoice)
                .accessibilityHint(attachLockedReason ?? L10n.Chats.recordHintDevice)
                .accessibilityAction { record() }
                .accessibilityIdentifier("voice-record")
        }
    }

    /// While held: the red dot, the time and "‹ Slide to cancel" following the finger.
    private func holdStrip(_ live: VoiceSession.Live, _ hold: CGSize) -> some View {
        let timer = VoiceSessionLogic.timerText(elapsed: live.elapsed)
        let dx = min(0, hold.width)
        return HStack(spacing: 8) {
            Circle().fill(Color.hex(0xc0392b)).frame(width: 9, height: 9).accessibilityHidden(true)
            Text(timer.text).font(.lexend(12, timer.warn ? .semibold : .regular)).monospacedDigit()
                .foregroundStyle(timer.warn ? Color.hex(0xc0392b) : theme.muted)
                .accessibilityLabel(L10n.Chats.a11yRecordingTime).accessibilityValue(timer.text)
                .accessibilityIdentifier("voice-timer")
            Text("‹ " + L10n.Chats.slideToCancel).font(.lexend(13)).foregroundStyle(theme.muted).lineLimit(1)
                .frame(maxWidth: .infinity)
                .offset(x: max(dx, -VoiceHold.cancelDistance) * 0.6)
                .opacity(1 - min(1, -dx / VoiceHold.cancelDistance) * 0.8)
                .accessibilityIdentifier("voice-slide-cancel")
        }
        .padding(.horizontal, 9.6)
        .frame(minHeight: 37.6)
        .clipped()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("voice-hold-strip")
    }

    /// Under the finger: the lock above (slide up to lock) and the enlarged microphone.
    private func holdFloat(_ hold: CGSize) -> some View {
        let dx = min(0, hold.width), dy = min(0, hold.height)
        let near = -dy > VoiceHold.lockDistance * 0.6
        return ZStack {
            VStack(spacing: 4) {
                Image(systemName: near ? "lock.fill" : "lock.open").font(.system(size: 16))
                Image(systemName: "chevron.up").font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(near ? theme.accent : theme.muted)
            .padding(.vertical, 10).padding(.horizontal, 9)
            .background(Capsule().fill(theme.surface).shadow(color: .black.opacity(0.16), radius: 6, y: 3))
            .offset(y: -96 + max(dy, -VoiceHold.lockDistance) * 0.5)
            .accessibilityIdentifier("voice-lock")
            Image(systemName: "mic.fill").font(.system(size: 24)).foregroundStyle(theme.inverse)
                .frame(width: 70, height: 70)
                .background(Circle().fill(theme.accent).shadow(color: .black.opacity(0.22), radius: 9, y: 6))
                .offset(x: dx, y: dy)
        }
        .frame(width: 34, height: 37.6)
    }

    private func holdChanged(_ value: DragGesture.Value) {
        secondaryPanel = nil
        guard !holdDone else { return }
        guard holdStarted != nil else {
            if attachLockedReason != nil {
                holdDone = true
                animate(reduced, Motion.small(reduced:)) { attachHint = true }
                return
            }
            guard let voiceChat, let voiceSession, live == nil, voice == nil else { holdDone = true; return }
            holdStarted = Date()
            hold = .zero
            if panelOpen { panelOpen = false }
            micHint = false
            Haptics.tap()
            voiceSession.start(chatId: voiceChat.id, title: voiceChat.title)
            return
        }
        hold = value.translation
        switch VoiceHold.outcome(dx: value.translation.width, dy: value.translation.height) {
        case .lock:
            holdDone = true
            hold = nil
            showMicHint()
            Haptics.tap()
        case .cancel:
            holdDone = true
            hold = nil
            if live != nil { voiceSession?.cancel() }
            Haptics.tap()
        case nil:
            break
        }
    }

    private func holdEnded() {
        let started = holdStarted
        let done = holdDone
        holdStarted = nil
        hold = nil
        holdDone = false
        guard !done, let started, let current = live else { return }
        showMicHint()
        if VoiceHold.isTap(held: Date().timeIntervalSince(started)) { return }
        if current.phase == .starting { voiceSession?.cancel(); return }
        Task { await stopAndSend() }
    }

    /// The system took the touch mid-hold: keep a running recording hands-free (locked).
    private func holdCancelledBySystem() {
        holdStarted = nil
        hold = nil
        holdDone = false
    }

    private func showMicHint() {
        guard !micHintSeen else { return }
        micHintSeen = true
        micHintTask?.cancel()
        withAnimation(Motion.fade) { micHint = true }
        micHintTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled else { return }
            withAnimation(Motion.fade) { micHint = false }
        }
    }

    /// Release (or Send while locked): stop, then send the recording at once. `reviewShortened`:
    /// when long pauses were shortened, keep the preview instead (web: MessageComposer `send`).
    private func stopAndSend(reviewShortened: Bool = false) async {
        resetPreviewPlayback()
        guard let voiceSession, let id = voiceChat?.id, let preview = await voiceSession.stop(), let onSendVoice else { return }
        if reviewShortened, preview.pauses != nil { return }
        onSendVoice(preview.upload)
        voiceSession.clearPreview(id)
    }

    private var voiceStrip: some View {
        HStack(spacing: 7) {
            Button(action: discardVoice) {
                Image(systemName: "trash").font(.system(size: 16)).foregroundStyle(theme.ink).frame(width: 34, height: 34)
            }
            .buttonStyle(.pressableFlat)
            .accessibilityLabel(voice == nil ? L10n.Chats.a11yCancelRecording : L10n.Chats.a11yDeleteRecording)
            .accessibilityIdentifier("voice-cancel")
            if let voice {
                previewPlayButton
                bars((voice.waveform ?? []).map { Double($0) / 255 })
                Text(ChatMediaLogic.clock(voice.duration)).font(.lexend(12)).monospacedDigit().foregroundStyle(theme.muted)
                if preview?.recovered == true {
                    Text(L10n.Chats.voiceRecovered).font(.lexend(11, .semibold)).foregroundStyle(theme.muted)
                        .accessibilityIdentifier("voice-recovered")
                }
            } else if let live {
                if live.phase == .finishing {
                    Text(L10n.Chats.voiceShortening).font(.lexend(11, .semibold)).foregroundStyle(theme.muted)
                        .accessibilityIdentifier("voice-shortening")
                }
                let paused = live.phase == .paused
                Circle().fill(Color.hex(0xc0392b)).frame(width: 9, height: 9).opacity(paused ? 0.45 : 1).accessibilityHidden(true)
                if paused { previewPlayButton }
                bars(live.levels).accessibilityLabel(L10n.Chats.a11yRecordingLevel)
                    .accessibilityValue(paused ? (live.interrupted ? L10n.Chats.voicePausedInterrupted : L10n.Chats.voicePaused) : "")
                let timer = VoiceSessionLogic.timerText(elapsed: live.elapsed)
                Text(timer.text).font(.lexend(12, timer.warn ? .semibold : .regular)).monospacedDigit()
                    .foregroundStyle(timer.warn ? Color.hex(0xc0392b) : theme.muted)
                    .accessibilityLabel(L10n.Chats.a11yRecordingTime).accessibilityValue(timer.text)
                    .accessibilityIdentifier("voice-timer")
                if live.phase == .recording || paused {
                    Button {
                        if paused {
                            resetPreviewPlayback()
                            voiceSession?.resume()
                        } else {
                            voiceSession?.pause()
                        }
                    } label: {
                        Image(systemName: paused ? "record.circle" : "pause.fill").font(.system(size: 13)).foregroundStyle(paused ? Color.hex(0xc0392b) : theme.ink)
                            .frame(width: 34, height: 34).background(Circle().fill(theme.ink.opacity(0.09)))
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(paused ? L10n.Chats.a11yResumeRecording : L10n.Chats.a11yPauseRecording)
                    .accessibilityIdentifier("voice-pause")
                }

            }
        }
        .padding(.horizontal, 5).frame(minHeight: 44)
        .safeAreaInset(edge: .bottom, spacing: 0) { shortenedNote }
        .background(RoundedRectangle(cornerRadius: 20.8, style: .continuous).fill(theme.surfaceSoft))
        .overlay(RoundedRectangle(cornerRadius: 20.8, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("voice-strip")
    }

    /// Long pauses were shortened on this device before sending (VoicePauseShortener): the lengths
    /// and the switch to the original, on their own line under the preview (web `.voice-shortened`).
    @ViewBuilder private var shortenedNote: some View {
        if voice != nil, let id = voiceChat?.id, let pauses = preview?.pauses {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(pauses.useOriginal ? L10n.Chats.voiceOriginalChosen(from: ChatMediaLogic.clock(pauses.from))
                     : L10n.Chats.voiceShortened(from: ChatMediaLogic.clock(pauses.from), to: ChatMediaLogic.clock(pauses.to)))
                    .font(.lexend(11.5)).foregroundStyle(theme.muted)
                    .help(L10n.Chats.voiceShortenedHint)
                    .accessibilityHint(L10n.Chats.voiceShortenedHint)
                    .accessibilityIdentifier("voice-shortened")
                Button {
                    resetPreviewPlayback()
                    voiceSession?.chooseOriginal(id, !pauses.useOriginal)
                } label: {
                    Text(pauses.useOriginal ? L10n.Chats.voiceSendShortened : L10n.Chats.voiceSendOriginal)
                        .font(.lexend(11.5, .semibold)).foregroundStyle(theme.accent)
                        .frame(minHeight: 28)
                }
                .buttonStyle(.pressableFlat)
                .accessibilityIdentifier("voice-send-original")
                Spacer(minLength: 0)
            }
            .padding(.leading, 46).padding(.trailing, 8).padding(.bottom, 4)
        }
    }

    private var previewPlayButton: some View {
        Button(action: togglePreview) {
            Image(systemName: previewPlaying ? "pause.fill" : "play.fill").font(.system(size: 13)).foregroundStyle(theme.inverse)
                .frame(width: 34, height: 34).background(Circle().fill(theme.accent))
        }
        .buttonStyle(.pressable)
        .disabled(previewPlayer == nil)
        .accessibilityLabel(previewPlaying ? L10n.Chats.a11yPausePlayback : L10n.Chats.a11yPlayRecording)
        .accessibilityIdentifier("voice-preview-play")
    }

    private func bars(_ values: [Double]) -> some View {
        Canvas { context, size in
            let count = min(values.count, Int(size.width / 5))
            guard count > 0 else { return }
            for index in 0..<count {
                let sample = values[index * values.count / count]
                let height = max(3, 26 * (0.12 + 0.88 * sample))
                let x = size.width - CGFloat(count - index) * 5 + 2
                let rect = CGRect(x: x, y: (size.height - height) / 2, width: 3, height: height)
                context.fill(Path(roundedRect: rect, cornerRadius: 1.5), with: .color(theme.accent.opacity(0.75)))
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 28, maxHeight: 28)
        .clipped()
    }

    private func record() {
        secondaryPanel = nil
        guard allowAttachment() else { return }
        guard let voiceChat, let voiceSession, live == nil, voice == nil else { return }
        if panelOpen { panelOpen = false }
        voiceSession.start(chatId: voiceChat.id, title: voiceChat.title)
        if live != nil { showMicHint() }
    }
    private func resetPreviewPlayback() {
        previewPlayer?.stop()
        previewPlaying = false
        previewStarting = false
    }

    private func discardVoice() {
        resetPreviewPlayback()
        if voice != nil, let id = voiceChat?.id { voiceSession?.clearPreview(id) } else { voiceSession?.cancel() }
    }
    private func togglePreview() {
        guard let previewPlayer else { return }
        if previewPlaying { previewPlayer.pause(); previewPlaying = false; return }
        // Optimistic, and the session is activated off the main thread first: calling play()
        // straight away activated it synchronously and hung the UI for ~1 s (Marco, 5 Dec 2026,
        // TestFlight 202612041029, this button right after recording).
        previewPlaying = true
        previewStarting = true
        Task { @MainActor in
            await AudioSessionGate.prepare(.voice)
            guard self.previewPlayer === previewPlayer else { return }
            previewStarting = false
            if previewPlaying { previewPlaying = previewPlayer.play() }
        }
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
        .accessibilityLabel(panelOpen ? L10n.Chats.a11yShowKeyboard : L10n.Chats.a11yShowEmoji)
        .accessibilityIdentifier("emoji-toggle")
    }

    private var canSchedule: Bool {
        onSchedule != nil && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && attachment == nil && mediaItems.isEmpty && fileItems.isEmpty && live == nil && voice == nil
    }

    private func openSchedule(picker: Bool) {
        guard let id = voiceChat?.id, onSchedule != nil else { return }
        let body = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        let mentions = draftMentions
        let preview = richLink?.url == draftLink ? richLink?.preview : nil
        focused = false
        let create: (@MainActor (Date) async throws -> Void)?
        if canSchedule, let onSchedule {
            create = { @MainActor (date: Date) async throws -> Void in
                try await onSchedule(body, date, preview, mentions)
                scheduleHintSeen = true
                if draft.trimmingCharacters(in: .whitespacesAndNewlines) == body {
                    draft = ""
                    chosenMentions = []
                    clearLinkPreview()
                }
            }
        } else {
            create = nil
        }
        schedule = SchedulePresentation(chat: id, startsWithPicker: picker, create: create)
        secondaryPanel = .schedule
    }

    private var sendSlot: some View {
        ZStack(alignment: .trailing) {
            if hasContent {
                Button(action: {
                    if holdScheduled { holdScheduled = false } else { submit() }
                }) {
                    Text(L10n.Common.send)
                        .font(.lexend(12.8, .bold))
                        .foregroundStyle(theme.inverse)
                        .frame(width: 64)
                        .frame(minHeight: 44)
                        .background(Capsule().fill(theme.accent))
                }
                .buttonStyle(.pressable)
                .simultaneousGesture(LongPressGesture(minimumDuration: 0.5).onEnded { _ in
                    guard canSchedule else { return }
                    holdScheduled = true
                    openSchedule(picker: true)
                })
                .accessibilityAction(named: Text(L10n.Schedule.newMessage)) {
                    if canSchedule { openSchedule(picker: true) }
                }
                .onChange(of: schedule?.id) { _, id in if id == nil { holdScheduled = false } }
                .accessibilityLabel(L10n.Common.send)
                .accessibilityIdentifier("send-message")
                .transition(sendTransition)
            }
        }
        .frame(width: hasContent ? 64 : 0, alignment: .trailing)
        .padding(.leading, hasContent ? 0 : -7.2)
        .animation(reduced ? nil : Self.slot, value: hasContent)
    }

    private var scheduleTip: some View {
        HStack(spacing: 8) {
            Text(L10n.Schedule.holdHint)
                .font(.lexend(13))
                .foregroundStyle(theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("schedule-hold-hint")
            Button { scheduleHintSeen = true } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.ink)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(theme.surface))
            }
            .buttonStyle(.pressable)
            .accessibilityLabel(L10n.Common.close)
            .accessibilityIdentifier("schedule-hold-hint-close")
        }
        .padding(.leading, 12)
        .padding(.trailing, 4)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 12).fill(theme.surfaceStrong))
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.bottom, 6)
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

    private func attachmentChip(_ name: String) -> some View {
        VStack(alignment: .leading, spacing: 6.4) {
            HStack(alignment: .firstTextBaseline, spacing: 6.4) {
                Text(onSendFile == nil ? L10n.Chats.localAttachmentFile(file: name) : L10n.Chats.attachedFile(file: name))
                    .font(.lexend(11.2))
                    .foregroundStyle(theme.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    attachment = nil
                    attachmentURL = nil
                } label: {
                    Text(L10n.Common.remove).font(.lexend(11.2)).underline().foregroundStyle(theme.accent).padding(4)
                }
                .buttonStyle(.pressableFlat)
                .accessibilityLabel(L10n.Chats.a11yRemoveAttachment)
                .accessibilityIdentifier("remove-attachment")
            }
            Text(onSendFile == nil ? L10n.Chats.attachmentLocalNote : L10n.Chats.attachmentOnDevice)
                .font(.lexend(9.6))
                .foregroundStyle(theme.ink)
        }
        .padding(.vertical, 10.4)
        .padding(.horizontal, 12.8)
        .background(RoundedRectangle(cornerRadius: 12.8, style: .continuous).fill(theme.accentSoft))
    }

    private func draftLinkControls(_ url: URL) -> some View {
        HStack(spacing: 7.2) {
            if let richLink, richLink.url == url {
                ChatLinkCard(url: url, preview: richLink.preview, draft: true)
                Button(action: clearLinkPreview) {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(theme.ink)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(theme.surface))
                        .overlay(Circle().strokeBorder(theme.line))
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(L10n.Chats.a11yRemoveLinkPreview)
                .accessibilityIdentifier("remove-link-preview")
            } else {
                choice(linkTask != nil ? "Loading link preview…" : "Add link preview", id: "add-link-preview") {
                    loadLinkPreview(url)
                }
                .disabled(linkTask != nil)
                if linkFailed {
                    Text(L10n.Chats.linkPreviewUnavailable)
                        .font(.lexend(12.5)).foregroundStyle(theme.muted)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func clearLinkPreview() {
        linkTask?.cancel()
        linkTask = nil
        richLink = nil
        linkFailed = false
    }

    private func loadLinkPreview(_ url: URL) {
        linkFailed = false
        linkTask = Task { @MainActor in
            #if canImport(SocialHubCore)
            let result = try? await FFICore.fetchLinkPreview(url)
            #else
            let result: ChatLinkPreview? = nil
            #endif
            guard !Task.isCancelled, draftLink == url else { return }
            linkTask = nil
            if let result { richLink = (url, result) }
            else { linkFailed = true }
        }
    }

    // MARK: Actions

    private func submit() {
        if let voice, let onSendVoice {
            onSendVoice(voice)
            discardVoice()
            return
        }
        if !holding, live?.phase == .recording || live?.phase == .paused {
            // Send while locked: unless long pauses were shortened, then the preview stays for a
            // look ("Shortened from 1:12 to 0:58 · Send original") and the next Send sends it.
            Task { await stopAndSend(reviewShortened: true) }
            return
        }
        if let onSendMedia, mediaItems.isEmpty, !fileItems.isEmpty {
            onSendMedia(draft.trimmingCharacters(in: .whitespacesAndNewlines), [], nil, fileItems)
            fileItems = []
            draft = ""
            if !panelOpen { focused = true }
            return
        }
        if let onSendMedia, !mediaItems.isEmpty {
            let files = fileItems
            fileItems = []
            let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
            let pending = Array(jobs.values)
            let ids = Set(mediaItems.map(\.id))
            Task { @MainActor in
                // Tiles still preparing finish first (web: Send waits for them too).
                for job in pending { await job.value }
                let usable = mediaItems.filter { ids.contains($0.id) && $0.status != .failed }
                let prepared = usable.compactMap(\.prepared)
                if !usable.isEmpty {
                    onSendMedia(text, usable.map(\.source), prepared.count == usable.count ? prepared : nil, files)
                } else if !files.isEmpty {
                    onSendMedia(text, [], nil, files)
                }
                mediaItems.removeAll { ids.contains($0.id) }
            }
            if let onSendFile, let attachmentURL { onSendFile("", attachmentURL) }
        } else if let onSendFile, let attachmentURL {
            onSendFile(draft.trimmingCharacters(in: .whitespacesAndNewlines), attachmentURL)
        } else {
            guard let text = ChatMessages.compose(draft: draft, attachment: attachment) else { return }
            let mentions = ChatMentions.inText(text, chosenMentions)
            if let onSendMentions, !mentions.isEmpty {
                onSendMentions(text, richLink?.url == draftLink ? richLink?.preview : nil, mentions)
            } else {
                onSend(text, richLink?.url == draftLink ? richLink?.preview : nil)
            }
        }
        chosenMentions = []
        mentionDismissed = nil
        clearLinkPreview()
        draft = ""
        attachment = nil
        attachmentURL = nil
        // With the panel open, stay in the panel (no keyboard jump).
        if !panelOpen { focused = true }
    }

    // MARK: "@" mentions

    private var draftMentions: [ChatMention] {
        mentionCandidates == nil ? [] : ChatMentions.inText(draft, chosenMentions)
    }

    /// Replaces "@query" with "@Name " and remembers the snapshot for sending.
    private func pickMention(_ candidate: ChatMentionCandidate) {
        guard let query = mentionQuery else { return }
        Haptics.tap()
        chosenMentions.removeAll { $0.key == candidate.mention.key }
        chosenMentions.append(candidate.mention)
        draft = ChatMentions.insert(candidate.mention.name, prefix: query.prefix)
        mentionActive = 0
        focused = true
    }

    // MARK: Chosen photos and videos

    /// The tiles: square, scrolling sideways; a video shows play and its length; × removes.
    private var mediaRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(mediaItems.enumerated()), id: \.element.id) { index, item in
                    tile(item, number: index + 1)
                }
                ForEach(Array(fileItems.enumerated()), id: \.offset) { index, item in
                    fileTile(item, number: index + 1)
                }
            }
            .padding(.vertical, 5.6).padding(.horizontal, 4)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Chats.a11yAttachments)
        .accessibilityIdentifier("composer-attachments")
    }

    private func tile(_ item: ComposerMediaItem, number: Int) -> some View {
        let position = L10nFormat.number(number)
        return ZStack {
            if let thumb = item.prepared?.thumb {
                DraftMediaThumb(url: thumb)
            } else {
                Rectangle().fill(theme.surfaceStrong)
            }
            if item.status == .preparing {
                ZStack {
                    Circle().stroke(theme.ink.opacity(0.15), lineWidth: 3.5)
                    Circle().trim(from: 0, to: max(0.02, item.progress)).stroke(theme.accent, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .frame(width: 30, height: 30)
                .accessibilityElement()
                .accessibilityLabel(item.isVideo ? L10n.Chats.a11yPreparingVideo(number: position) : L10n.Chats.a11yPreparingPhoto(number: position))
                .accessibilityValue(item.progress.formatted(.percent.precision(.fractionLength(0)).locale(L10n.locale)))
            }
            if item.status == .failed {
                Color(red: 0.65, green: 0.16, blue: 0.16).opacity(0.55)
                Text("!").font(.lexend(16, .bold)).foregroundStyle(.white)
            }
            if item.isVideo, item.status == .ready {
                HStack(spacing: 2.4) {
                    Image(systemName: "play.fill").font(.system(size: 8))
                    if let duration = item.prepared?.prepared.duration { Text(ChatMediaLogic.clock(duration)) }
                }
                .font(.lexend(10.4)).monospacedDigit().foregroundStyle(.white)
                .padding(.vertical, 1).padding(.leading, 3.2).padding(.trailing, 5.6)
                .background(Capsule().fill(.black.opacity(0.55)))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                .padding(4.8)
            }
            Button { remove(item.id) } label: {
                Text("×").font(.system(size: 15)).foregroundStyle(.white)
                    .frame(width: 22.4, height: 22.4).background(Circle().fill(.black.opacity(0.6)))
            }
            .buttonStyle(.pressableFlat)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            .padding(3.2)
            .accessibilityLabel(item.isVideo ? L10n.Chats.a11yRemoveVideo(number: position) : L10n.Chats.a11yRemovePhoto(number: position))
            .accessibilityIdentifier("remove-media-\(number)")
        }
        .frame(width: 72, height: 72)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("composer-tile-\(number)")
    }

    /// A chosen file: its icon and type, no name (like the photo tiles); × removes it.
    private func fileTile(_ item: ChatFileUpload, number: Int) -> some View {
        ZStack {
            Rectangle().fill(theme.surfaceStrong)
            FileIconView(name: item.filename, mime: item.mime)
            Button { fileItems.removeAll { $0 == item } } label: {
                Text("×").font(.system(size: 15)).foregroundStyle(.white)
                    .frame(width: 22.4, height: 22.4).background(Circle().fill(.black.opacity(0.6)))
            }
            .buttonStyle(.pressableFlat)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            .padding(3.2)
            .accessibilityLabel(L10n.Chats.a11yRemoveFile(number: L10nFormat.number(number)))
            .accessibilityIdentifier("remove-file-\(number)")
        }
        .frame(width: 72, height: 72)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("composer-file-\(number)")
    }

    /// A chosen file's bytes, read off the main thread once `check` accepts its size.
    private static func readPicked(_ url: URL, check: @escaping @Sendable (Int) throws -> Void) async throws -> Data {
        try await Task.detached(priority: .userInitiated) {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            try check((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            return try Data(contentsOf: url)
        }.value
    }

    /// A chosen video copied to a temporary file off the main thread, or nil.
    private static func copyPicked(_ url: URL) async -> URL? {
        await Task.detached(priority: .userInitiated) {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let copy = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "." + url.pathExtension)
            return (try? FileManager.default.copyItem(at: url, to: copy)) != nil ? copy : nil
        }.value
    }

    private func add(_ sources: [PostAttachSource]) {
        let room = max(0, ChatMediaLogic.maxItems - mediaItems.count - fileItems.count)
        if onSendEditedMedia != nil {
            let chosen = Array(sources.prefix(room))
            if !chosen.isEmpty {
                focused = false; panelOpen = false
                fullScreenMedia = ChatMediaComposerRequest(sources: chosen)
            } else if !sources.isEmpty { fileTooMany = true }
            return
        }
        for source in sources.prefix(room) {
            let item = ComposerMediaItem(source: source, status: prepareMedia == nil ? .ready : .preparing)
            mediaItems.append(item)
            guard let prepareMedia else { continue }
            let id = item.id
            jobs[id] = Task { @MainActor in
                do {
                    let ready = try await prepareMedia(source) { share in update(id) { $0.progress = share } }
                    if Task.isCancelled || !mediaItems.contains(where: { $0.id == id }) { discardMedia?(ready); return }
                    update(id) { $0.prepared = ready; $0.status = .ready; $0.progress = 1 }
                } catch {
                    update(id) { $0.status = .failed }
                }
                jobs[id] = nil
            }
        }
    }
    private func update(_ id: UUID, _ change: (inout ComposerMediaItem) -> Void) {
        guard let index = mediaItems.firstIndex(where: { $0.id == id }) else { return }
        change(&mediaItems[index])
    }
    private func remove(_ id: UUID) {
        jobs[id]?.cancel()
        jobs[id] = nil
        if let gone = mediaItems.first(where: { $0.id == id })?.prepared { discardMedia?(gone) }
        mediaItems.removeAll { $0.id == id }
    }

    private func insert(_ emoji: String) {
        draft += emoji
    }

    private func togglePanel() {
        secondaryPanel = nil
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

/// One chosen photo or video in the composer (web MessageComposer `Attachment`).
struct ComposerMediaItem: Identifiable {
    enum Status { case preparing, ready, failed }
    let id = UUID()
    let source: PostAttachSource
    var status: Status
    var progress: Double = 0
    var prepared: PreparedChatItem?
    var isVideo: Bool { prepared.map { $0.prepared.kind == .video } ?? source.isVideo }
}
