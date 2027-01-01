// Shared composer for Posts and the own-profile Posts tab. Attachments are prepared on the
// device (three photo sizes; videos transcoded with "Preparing video… N%") and, on the live core,
// upload in the background with progress per tile while the post is written. Post shows one bar
// (preparing → uploading → "Publishing…" for public posts while they are checked → done)
// and keeps going when the app goes to the background. A blocked public post stays here with the
// guideline it broke and the reason; a flagged image is marked "Remove this image" and flagged
// text is highlighted, each with the reason, and Post waits until they are gone or changed (the
// same picture attached again is marked at once by its content hash). No strike information
// (strikes are private, Settings → Moderation status); paused public posting disables "Everyone"
// and a suspension disables the composer, each saying when posting works again. The unfinished post is
// restored after the app was closed. Each item of a PUBLIC draft is checked for AI generation
// right after its upload (a quiet pulsing dot, then the AI label of published posts with a hint);
// Met and close-friends drafts never are. The location uses the shared place picker (the same
// as "Where you met": nearby venues, search, the map, or just the city or country); the chip
// changes it, × removes it. Tapping an attachment opens it in the post viewer (draft mode), where
// photos can be edited (ComposerMediaPreview.swift). The audience sheet holds the Buffer
// destination toggles for Everyone. State and actions: PostComposerModel.swift.
// Web counterparts: frontend/src/lib/components/PostComposer.tsx and PostComposer.css,
// ComposerMediaPreview.tsx, CrosspostPicker.tsx.
import SwiftUI
import AVFoundation
import PhotosUI
import UniformTypeIdentifiers
import SocialHubKit
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// Dimmed + blurred backdrop with a centred 25pt card (web `.modal-backdrop` / `.modal`).
struct PostsDialog<Content: View>: View {
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    var label: String
    var closeLabel: String
    var identifier: String
    var padding: CGFloat = 30
    /// The card's width limit (the own-profile Backgrounds sheet is wider, web 820 px).
    var maxWidth: CGFloat = 520
    var showsClose = true
    let close: () -> Void
    @ViewBuilder var content: () -> Content
    @State private var shown = false

    var body: some View {
        ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)
                .overlay(Color.hex(0x17231f, alpha: 0x66))
                .ignoresSafeArea()
                .onTapGesture(perform: dismiss)
                .accessibilityHidden(true)
            ViewThatFits(in: .vertical) {
                card
                ScrollViewReader { reader in
                    ScrollView { card }
                        .environment(\.centerPostPanel, { id in
                            withAnimation(reduced ? nil : .easeInOut(duration: 0.3)) { reader.scrollTo(id, anchor: .center) }
                        })
                        .scrollIndicators(.hidden)
                }
            }
            .frame(maxWidth: maxWidth)
            .background(theme.page)
            .clipShape(RoundedRectangle(cornerRadius: 25, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 25, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
            .overlay(alignment: .topTrailing) {
                if showsClose {
                    Button(action: dismiss) {
                        Text("×")
                            .font(.lexend(20.8))
                            .foregroundStyle(theme.ink)
                            .frame(width: 34, height: 34)
                            .background(Circle().fill(theme.surfaceSoft))
                    }
                    .buttonStyle(.pressable)
                    .padding(.trailing, 13).padding(.top, 10)
                    .accessibilityLabel(closeLabel)
                    .accessibilityIdentifier("\(identifier)-close")
                }
            }
            .shadow(color: Color.black.opacity(0.2), radius: 40, x: 0, y: 25)
            .padding(18)
            .scaleEffect(shown || reduced ? 1 : 0.96)
            .opacity(shown ? 1 : 0)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(label)
            .accessibilityIdentifier(identifier)
            .accessibilityAddTraits(.isModal)
        }
        .presentationBackground(.clear)
        .modifier(PostActionsHost())
        .onAppear { withAnimation(Motion.small(reduced: reduced)) { shown = true } }
    }

    private var card: some View {
        content()
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func dismiss() {
        withAnimation(Motion.small(reduced: reduced)) { shown = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + (reduced ? 0.05 : 0.2)) { close() }
    }
}

struct PostComposerTap: Equatable {
    let point: CGPoint
    private let id = UUID()
}

struct PostsComposerExpanded: PreferenceKey {
    static let defaultValue = false

    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value || nextValue()
    }
}

struct PostComposer: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    var focusRequest = 0
    var pageTap: PostComposerTap?
    var shareReference: String?
    var sharedComposer: PostComposerModel?
    var inlineOnPosts = false
    /// Refined design: the box is on a page of its own and stays open; its × closes that page.
    var onClose: (() -> Void)?
    var onSent: () -> Void = {}
    var onPublished: (Bool) -> Void = { _ in }

    @State private var ownComposer = PostComposerModel()
    private var composer: PostComposerModel { sharedComposer ?? ownComposer }
    @State private var holdScheduled = false
    @State private var choosePhotos = false
    @State private var sketch = false
    @State private var chooseFile = false
    @State private var schedule: SchedulePresentation?
    /// iPhone and iPad: the system camera for a photo or a video (web `capture` input).
    @State private var systemCamera = false
    /// When the text field last lost focus: a picker opened right after it (its button took the
    /// focus) gives the focus back when it closes (owner, build 14).
    @State private var typingEndedAt: Date?
    @State private var refocusAfterPicker = false
    /// Mac: when this composer appeared. AppKit gives a new window's first text field the focus by
    /// itself, which opened the composer and hid the Posts buttons before anyone wrote (web: no
    /// focus on load).
    @State private var appearedAt: Date?
    @State private var items: [PhotosPickerItem] = []
    @State private var frame = CGRect.zero
    /// Any part of the composer is on screen: the Posts floating buttons hide only while an expanded
    /// composer is visible, so the + can still move a scrolled-away draft into the sheet (web `data-on-screen`).
    @State private var composerVisible = true
    @State private var scrollVisible = true
    @FocusState private var textFocused: Bool
    @Environment(\.scrollChrome) private var chrome
    @State private var followWriting = 0

    private typealias Picker = PostComposerModel.Picker
    private var picker: Picker? { composer.picker }
    private var canPost: Bool {
        composer.hasDraft && !composer.pollBlocked && picker != .audio && !composer.overText && !composer.publishing && composer.locating.isEmpty && !composer.suspended
            && composer.paidQuestion == nil && !composer.hasFlags && composer.crossTextIssue == nil
            && !(composer.paused && composer.audience == "public") && composer.overQuota == nil
    }
    /// The quota note while a post is being written, only near the limit (2 or fewer posts left;
    /// web `quotaText` / `quotaNote`). The server enforces the limits in the background.
    private var quotaText: String {
        guard textFocused || composer.hasDraft, !composer.suspended, composer.blocked == nil,
              !(composer.paused && composer.audience == "public") else { return "" }
        return QuotaCopy.note(composer.quota, audience: composer.audience)
    }
    private var expanded: Bool {
        textFocused || picker == .audio || composer.audio != nil || composer.poll != nil || !composer.media.isEmpty || !composer.preparing.isEmpty
            || composer.blocked != nil || composer.publishing || composer.paidQuestion != nil
    }
    private var audienceLabel: String {
        composer.audience == "close" ? L10n.Composer.audienceCloseFriends : composer.audience == "public" && composer.offersPublic ? L10n.Composer.audienceEveryone : L10n.Composer.audienceMetShort
    }
    private var location: PostLocation? { composer.location }
    /// The attachment viewer (draft mode) is open.
    private var viewingMedia: Binding<Bool> {
        Binding(get: { composer.viewing != nil && !composer.media.isEmpty },
                set: { if !$0 { composer.viewing = nil; composer.editing = nil } })
    }

    private var secondaryPresented: Binding<Bool> {
        Binding(get: {
            guard refinedPicker == nil else { return false }
            return switch picker {
            case .location, .audience, .project, .poll, .publicAudio: true
            // Only the composer view that opened the schedule presents it: Posts holds two views
            // on one shared composer (inline and the Create post sheet).
            case .scheduled: schedule != nil
            default: false
            }
        }, set: { if !$0 { closeSecondarySheet() } })
    }

    @State private var showingMore = false
    private var postMentions: some View {
        Group {
            if textFocused,
               let match = ChatMentions.query(in: composer.text, picked: composer.pickedMentions.map(\.name)) {
                let rows = ChatMentions.candidates(match.query, spaces: model.catalogSpaces, events: model.catalogEvents,
                                                   projects: model.projects(of: "me"), meId: model.state.me.id)
                MentionPicker(query: match.query, spaces: rows.spaces, events: rows.events, active: 0) { candidate in
                    composer.pickedMentions.append(candidate.mention)
                    composer.text = ChatMentions.insert(candidate.mention.name, prefix: match.prefix)
                }
            }
        }
    }

    @ViewBuilder private var box: some View {
        if RefinedDesign.isOn { refinedBox } else { currentBox }
    }

    private var currentBox: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !composer.restriction.isEmpty { restrictionNotice }
            if composer.restored { restoredRow }
            if let clip = composer.audio {
                HStack(alignment: .top, spacing: 8) {
                    PostAudioPlayer(clip: PostAudioClip(transcript: .init(text: ""), duration: clip.duration ?? 0),
                                    postID: clip.id, autoplay: false,
                                    draftURL: model.postDraft.files.url(clip, .full))
                        .id(clip.id)
                    Button {
                        Haptics.tap()
                        composer.removeAudio()
                    } label: {
                        UtilityCircle(size: 44) { Text(verbatim: "×").font(.lexend(20.8)) }
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(L10n.Composer.removeAudio)
                    .accessibilityIdentifier("post-remove-audio")
                    .disabled(composer.locked)
                }
                .transition(.identity)
                if composer.audioTranscriptionFailed { ItemHint(text: L10n.Composer.audioTranscriptError) }
            }
            textArea
            postMentions
            if let project = composer.projectReference {
                ComposerProjectRow(title: project.name, project: model.projects(of: "me").first { $0.id == project.id }) {
                    Button { composer.projectReference = nil } label: { ComposerCircle { Image(systemName: "xmark") } }
                        .buttonStyle(.pressable)
                        .accessibilityLabel(L10n.Composer.removeProject(name: project.name))
                        .accessibilityIdentifier("post-remove-project")
                        .disabled(composer.locked)
                }
            }
            if composer.textFlagged, let flag = composer.flaggedText {
                flagNote(ComposerCopy.textFlagNote(category: flag.category, reason: flag.reason), identifier: "post-text-flag")
            }
            if composer.poll != nil, picker != .poll {
                ItemButton(title: L10n.Posts.pollPoll, identifier: "post-poll-edit") { toggle(.poll) }
                    .disabled(composer.locked)
            }
            if !composer.media.isEmpty || !composer.preparing.isEmpty { previews.transition(.opacity) }
            if let first = composer.flaggedItems.first {
                flagNote(ComposerCopy.mediaFlagNote(count: composer.flaggedItems.count, category: first.category, reason: first.reason),
                         identifier: "post-media-flag")
            }
            toolRow
                #if os(iOS)
                .background(KeepAboveKeyboard(request: followWriting, keyboardTop: chrome.keyboardTop))
                #endif
            if picker == .audio {
                PostAudioRecorder(close: { composer.picker = nil }) { clip, failed in
                    composer.finishRecording(clip, transcriptionFailed: failed)
                }
            }
            if let bar = composer.bar { postingBar(bar) }
            if picker == .camera {
                PostCamera(onPhoto: { data in
                    composer.picker = nil
                    composer.attach([.photo(data)], fromCamera: true)
                }, onClose: { composer.picker = nil })
            }
            if picker != .audience && composer.crossPublic && !composer.crossChannels.isEmpty { crosspostSummary }
            if composer.pausedNote {
                notice {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(ComposerCopy.pausedFirst(composer.standing)).font(.lexend(14, .bold))
                        Text(ComposerCopy.pausedSecond)
                    }
                }
                .accessibilityIdentifier("post-paused-note")
            }
            if let location { locationChip(location) }
            // No general "public posts are checked" note while posting (owner decision, 29 Nov
            // 2026): the legal pages say it; the blocked-post warning and AI labels stay.
            if let blocked = composer.blocked { blockedNotice(blocked) }
            if let counter = PostTextLimit.counter(composer.text) { textCounter(counter) }
            if !quotaText.isEmpty && composer.overQuota == nil { quotaLine }
            if let over = composer.overQuota, textFocused || composer.hasDraft, !composer.publishing {
                notice { Text(QuotaCopy.limitMessage(over, quota: composer.quota, hasVideo: composer.hasVideo)) }
                    .accessibilityIdentifier("post-quota-reached")
            }
            if composer.paidQuestion != nil { paidQuestion }
            if composer.held {
                status(ComposerCopy.held).accessibilityIdentifier("post-held")
            }
            if !composer.locating.isEmpty {
                status(composer.locating).accessibilityIdentifier("post-preparing")
            }
            if !composer.error.isEmpty {
                Text(composer.error).font(.lexend(14)).foregroundStyle(theme.accent)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("post-compose-error")
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 23).fill(theme.surfaceSoft))
        .overlay(RoundedRectangle(cornerRadius: 23).strokeBorder(theme.line, lineWidth: 1))
        .shadow(color: theme.shadow, radius: 6, x: 0, y: 3)
        .preference(key: PostsComposerExpanded.self, value: inlineOnPosts && expanded && composerVisible)
        .frame(maxWidth: CollectionLayout.postsListMaxWidth)
    }

    private var composerContent: some View {
        box
        .animation(reduced ? nil : Motion.resize, value: expanded)
        .animation(reduced ? nil : Motion.resize, value: composer.media.count)
        #if os(iOS)
        // OS-owned flow: the system camera with photo and video (allowed difference: its UI).
        .fullScreenCover(isPresented: $systemCamera) {
            SystemPostCamera(onPhoto: { data in composer.attach([.photo(data)], fromCamera: true) },
                             onVideo: { url in composer.attach([.videoFile(url)], fromCamera: true) },  // the camera's recording, same preparation
                             onClose: { systemCamera = false })
                .ignoresSafeArea()
        }
        #endif
        .postViewerPresentation(isPresented: Binding(get: { composer.draftsOpen }, set: { composer.draftsOpen = $0 })) {
            if let store = composer.draftsStore {
                PostDraftsSheet(load: { try await store.list() }, synced: store.synced, current: composer.draftId,
                                busy: composer.draftsBusy, canStartNew: composer.hasDraft,
                                open: { id in try await composer.openDraft(id); textFocused = true },
                                delete: { id in try await composer.deleteDraft(id) },
                                startNew: { await composer.leaveDraft(); textFocused = true },
                                close: { composer.draftsOpen = false })
                    .presentationBackground(.clear)
                    .environment(model)
                    .environment(\.theme, theme)
            }
        }
        .postViewerPresentation(isPresented: secondaryPresented) {
            secondarySheet
                .presentationBackground(.clear)
                .environment(model)
                .environment(\.theme, theme)
                .environment(\.reducedMotion, reduced)
        }
        // Tapping an attachment: the post viewer in draft mode, photos with Edit (web ComposerMediaPreview).
        .postViewerPresentation(isPresented: viewingMedia) {
            ComposerMediaPreview(composer: composer, files: model.postDraft.files) {
                composer.viewing = nil
                composer.editing = nil
            }
            .environment(model)
            .environment(\.theme, theme)
            .environment(\.reducedMotion, reduced)
        }
        .coverPresentation(isPresented: $sketch) {
            SketchEditorView(onCancel: { sketch = false }) { image, vectors in
                sketch = false
                composer.attach([.drawnPhoto(image, vectors)])
            }
        }
        .fileImporter(isPresented: $chooseFile, allowedContentTypes: [.item]) { result in
            guard case .success(let url) = result else { return }
            Task { @MainActor in
                do {
                    let name = url.lastPathComponent
                    if url.pathExtension.lowercased() == "svg" {
                        let raster = try await DocumentAttachment.rasterSVG(at: url)
                        composer.attach([.rasterSVG(raster, filename: name)])
                    } else if ChatFilesLogic.isDocument(name) {
                        let document = PostDocument(filename: name, size: 0, mime: "")
                        guard composer.audience != "public" || document.allowsPublic else {
                            composer.error = PostDocument.publicError
                            return
                        }
                        composer.attach([.document(try await DocumentAttachment.readPostDocument(at: url), filename: name)])
                    } else {
                        composer.error = L10n.Composer.chooseDocumentOrSvg
                    }
                } catch {
                    composer.error = (error as? LocalizedError)?.errorDescription ?? L10n.Composer.fileOpenFailed
                }
            }
        }
    }

    /// In two parts, because one chain of all of it is more than the compiler checks in time (Xcode 26.6).
    var body: some View {
        followsDraft
        .onKeyPress(.escape) {
            guard picker != nil else { return .ignored }
            composer.picker = nil
            return .handled
        }
        .onAppear {
            appearedAt = Date()
            composer.connect(model, shareReference: shareReference)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Composer.a11yCreatePost)
        .accessibilityValue(pickerTrace)
        .accessibilityIdentifier("post-composer")
        .holdsShellControls(when: textFocused || picker != nil || choosePhotos || chooseFile || systemCamera || composer.viewing != nil)
    }

    private var followsScreen: some View {
        composerContent
        .refinedSheet(item: refinedSheetItem) { boxSheet($0.picker) }
        .photosPicker(isPresented: $choosePhotos, selection: $items, maxSelectionCount: PostMediaPreparation.imageLimit,
                      selectionBehavior: .ordered, matching: .any(of: [.images, .videos]), preferredItemEncoding: .current)
        .onChange(of: items) { _, selection in
            guard !selection.isEmpty else { return }
            items = []
            composer.attach(selection.map(PostAttachSource.picker))
        }
        .onChange(of: focusRequest, initial: true) { _, request in
            if request > 0 { textFocused = true }
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { new in
            frame = new
            // The visibility report below can come before the last position: then it still looked on
            // screen, and the + stayed hidden after scrolling away.
            let shown = scrollVisible || Self.onScreen(new)
            if composerVisible != shown { composerVisible = shown }
        }
        .onChange(of: pageTap) { _, tap in
            if let tap, !frame.contains(tap.point) { leaveInput("tap \(Int(tap.point.x)),\(Int(tap.point.y)) outside \(Int(frame.minY))-\(Int(frame.maxY))") } // i18n-ignore: debug trace
        }
        // Scrolled out of view (web IntersectionObserver): the keyboard and an open picker close. A
        // tall picker opening on a phone briefly reports the composer as scrolled away while it is
        // still on screen; that report is ignored.
        .onScrollVisibilityChange(threshold: 0.01) { visible in
            scrollVisible = visible
            composerVisible = visible || Self.onScreen(frame)
            if !visible, !Self.onScreen(frame) { leaveInput("scrolled away") } // i18n-ignore: debug trace
        }
        .onChange(of: textFocused) { _, focused in
            if focused && composer.standing == nil { Task { await composer.loadStanding() } }
            // Starting a post: fresh quota numbers (another device may have posted meanwhile).
            if focused { Task { await composer.loadQuota() } }
        }
    }

    private var followsDraft: some View {
        followsScreen
        .onChange(of: composer.draftKey) { _, _ in composer.scheduleSave() }
        .onChange(of: composer.draftId) { _, _ in composer.scheduleSave() }
        // The stored draft follows a little later (synced: once each attachment has finished uploading).
        .onChange(of: composer.storeKey) { _, _ in composer.scheduleStore() }
        .onChange(of: composer.aiSyncKey, initial: true) { _, _ in composer.syncAiChecks() }
        // What each chosen Buffer channel would refuse, checked as the draft changes (300 ms debounce).
        .task(id: composer.crossCheckKey) {
            guard !composer.crossCheckKey.isEmpty else { return }
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            await composer.checkCross()
        }
        .onChange(of: model.livePostsActive) { _, _ in composer.activate() }
        .onChange(of: model.guest.live?.status?.accountId) { _, _ in composer.refreshAudienceDefault(); composer.refreshAudioChoice() }
        .onChange(of: model.lockdownOn) { _, _ in composer.refreshAudienceDefault() }
        .onChange(of: model.postDraftDiscarded) { _, _ in composer.reset() }
        // A strike or an appeal elsewhere (a blocked edit or comment): the standing again.
        .onChange(of: model.standingRevision) { _, _ in Task { await composer.loadStanding() } }
        .onChange(of: model.guest.live?.uploads.busy ?? false, initial: true) { _, busy in
            model.postingBackground.uploads(running: busy)
        }
    }

    // MARK: Parts

    /// Whether a global frame still overlaps the screen (window on the Mac).
    private static func onScreen(_ frame: CGRect) -> Bool {
        #if os(iOS)
        let bounds = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.screen.bounds }.first ?? .zero
        #else
        let bounds = NSApp.keyWindow?.contentView?.bounds ?? .zero
        #endif
        return !frame.isEmpty && frame.intersects(bounds)
    }

    /// UI tests only: what opened and closed the pickers.
    private var pickerTrace: String {
        guard PostComposerModel.uiTest else { return "" }
        return composer.closeTrace.suffix(6).joined(separator: " | ")
    }

    private func leaveInput(_ why: String) {
        guard !secondaryPresented.wrappedValue, refinedPicker == nil else { return }
        if picker != nil { composer.closeTrace.append(why) }
        textFocused = false
        composer.picker = nil
    }

    private func status(_ text: String) -> some View {
        Text(text).font(.lexend(14)).foregroundStyle(theme.ink).fixedSize(horizontal: false, vertical: true)
    }

    /// Web `.composer-notice`: accent border, soft accent fill, 16pt corners.
    private func notice<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .font(.lexend(14))
            .foregroundStyle(theme.ink)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 16).fill(theme.accentSoft))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(theme.accent, lineWidth: 1))
            .accessibilityElement(children: .combine)
    }

    /// Suspended: when posting works again and where the details are (web `.composer-restriction`
    /// with `data-suspended-notice`). No strike information.
    private var restrictionNotice: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(composer.restriction).font(.lexend(14, .bold))
                .accessibilityIdentifier("post-restriction-text")
            Text(ComposerCopy.restrictionDetail)
                .accessibilityIdentifier("post-restriction-detail")
        }
        .font(.lexend(14))
        .foregroundStyle(theme.ink)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16).fill(theme.accentSoft))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(theme.accent, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("post-restriction")
    }

    /// The rejected post's appeal (nil when the server gave no id).
    private var blockedAppeal: (() async throws -> Void)? {
        let id = composer.blockedId
        guard !id.isEmpty else { return nil }
        return { try await model.appealPost(id) }
    }

    /// "Is this a paid partnership or ad?" after Post (a public post that looks like promotion;
    /// web `.composer-paid`): yes adds the label, no posts it unlabelled.
    private var paidQuestion: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(PaidPartnershipCopy.question).font(.lexend(14, .bold))
            Text(PaidPartnershipCopy.composerNote)
            HStack(spacing: 6) {
                Button { answerPaid(true) } label: { chip(title: PaidPartnershipCopy.yes) }
                    .buttonStyle(.pressable)
                    .disabled(composer.answeringPaid)
                    .accessibilityIdentifier("post-paid-yes")
                Button { answerPaid(false) } label: { chip(title: PaidPartnershipCopy.no) }
                    .buttonStyle(.pressable)
                    .disabled(composer.answeringPaid)
                    .accessibilityIdentifier("post-paid-no")
            }
        }
        .font(.lexend(14))
        .foregroundStyle(theme.ink)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16).fill(theme.accentSoft))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(theme.accent, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(PaidPartnershipCopy.question)
        .accessibilityIdentifier("post-paid-question")
    }

    private func answerPaid(_ paid: Bool) {
        Task { @MainActor in
            await composer.answerPaid(paid, onPublished: didPublish)
        }
    }

    private func didPublish(_ hasMedia: Bool, _ scheduled: Bool) {
        textFocused = false
        onPublished(hasMedia)
        // Refined design: a time is set first and Post sends it, so the box closes then too.
        if !scheduled || RefinedDesign.isOn { onSent() }
    }

    private var guidelinesLink: some View {
        Text(LegalLinkRun.make(.guidelines))
            .font(.lexend(14))
            .tint(theme.accent)
            .environment(\.openURL, LegalLinkRun.action(model))
    }

    private var restoredRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                status(ComposerCopy.restored)
                Spacer(minLength: 0)
                discardDraftButton
            }
            VStack(alignment: .leading, spacing: 4) {
                status(ComposerCopy.restored)
                discardDraftButton
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("post-restored")
    }

    private var discardDraftButton: some View {
        Button {
            composer.discardDraft()
            textFocused = true
        } label: {
            Text(ComposerCopy.discardDraft)
                .font(.lexend(14))
                .foregroundStyle(theme.accent)
                .underline()
                .frame(minHeight: 44)
        }
        .buttonStyle(.pressableFlat)
        .accessibilityIdentifier("post-discard-draft")
    }

    /// "This post violates the community guidelines: …", the reason, what to change (the marked
    /// image, the highlighted text), the guidelines link and "Edit and try again" / "Discard post"
    /// (web `.composer-blocked`). No strike information.
    private func blockedNotice(_ blocked: PostModeration) -> some View {
        let hint = ComposerCopy.blockedHint(media: !composer.flaggedItems.isEmpty, text: composer.textFlagged)
        return VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 6) {
                Text(ComposerCopy.blockedHeading(blocked))
                    .font(.lexend(14, .semibold))
                    .accessibilityIdentifier("post-blocked-heading")
                if let reason = blocked.reason, !reason.isEmpty {
                    Text(reason).accessibilityIdentifier("post-blocked-reason")
                }
                Text(hint).accessibilityIdentifier("post-blocked-hint")
            }
            if let statement = blocked.statement {
                StatementOfReasonsView(statement: statement, noun: .post, onAppeal: blockedAppeal,
                                       title: StrikesCopy.blockedTitle, identifier: "post-blocked-statement")
            }
            guidelinesLink
            HStack(spacing: 6) {
                Button { textFocused = true } label: { chip(icon: nil, title: ComposerCopy.editAndRetry) }
                    .buttonStyle(.pressable)
                    .disabled(composer.publishing || composer.suspended)
                    .accessibilityIdentifier("post-edit-retry")
                Button { composer.discardDraft() } label: { chip(icon: nil, title: ComposerCopy.discardPost) }
                    .buttonStyle(.pressable)
                    .disabled(composer.publishing)
                    .accessibilityIdentifier("post-discard-post")
            }
        }
        .font(.lexend(14))
        .foregroundStyle(theme.ink)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16).fill(theme.accentSoft))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(theme.accent, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Composer.a11yNotPublished)
        .accessibilityIdentifier("post-blocked")
    }

    /// What the check flagged, under the text or the attachments (web `.composer-flag-note`: a 3pt
    /// accent edge on the soft surface, 8pt corners).
    private func flagNote(_ note: (heading: String, detail: String), identifier: String) -> some View {
        (Text(note.heading).font(.lexend(14, .bold)) + Text(" " + note.detail).font(.lexend(14)))
            .foregroundStyle(theme.ink)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 8).padding(.horizontal, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 8).fill(theme.surfaceSoft)
                    .overlay(alignment: .leading) { Rectangle().fill(theme.accent).frame(width: 3) }
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(identifier)
    }

    /// The single bar while posting: preparing → uploading → checking → done (web `.composer-posting`).
    private func postingBar(_ bar: PostingBar) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ComposerBar(value: Double(bar.value) / 100, height: 8, fill: theme.accent, track: theme.surfaceSoft, border: theme.line)
                .accessibilityElement()
                .accessibilityLabel(L10n.Composer.a11yPostingProgress)
                .accessibilityValue(bar.label)
                .accessibilityIdentifier("post-posting-bar")
            status(bar.label).accessibilityIdentifier("post-posting-status")
        }
    }

    /// "2 public posts left today. More tomorrow." (web `.composer-quota`; shown only near the limit).
    private var quotaLine: some View {
        Text(quotaText)
            .font(.lexend(13))
            .foregroundStyle(theme.muted)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel(quotaText)
            .accessibilityIdentifier("post-quota")
    }

    /// "2,000 / 2,200" (end-aligned), and above the limit the red, start-aligned "N characters
    /// over the limit of 2,200. Shorten your post to share it." (web `.composer-count`).
    private func textCounter(_ counter: String) -> some View {
        let over = composer.overText
        return Text(counter)
            .font(.lexend(14, over ? .semibold : .regular))
            .foregroundStyle(over ? (theme.isDark ? Color.hex(0xf2b8b5) : Color.hex(0xb3261e)) : theme.ink)
            .multilineTextAlignment(over ? .leading : .trailing)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: over ? .leading : .trailing)
            .accessibilityLabel(counter)
            .accessibilityIdentifier(over ? "post-text-over" : "post-text-count")
            .onChange(of: over, initial: true) { _, isOver in
                // Web `role="alert"`: say it once when the text goes over the limit.
                if isOver { AccessibilityNotification.Announcement(counter).post() }
            }
    }

    /// Web `.post-composer textarea` with its autosize: one line (50pt) while empty and unfocused, open
    /// (88pt) when focused, then as tall as its text; it never scrolls inside. No length cap while
    /// typing: the counter and Post enforce the 2,200 characters (web removed `maxLength`).
    private var textArea: some View {
        @Bindable var bindable = composer
        // Owner, build 14: a field with text shows all of it, focused or not, and grows with it;
        // post text never scrolls inside the field and is never cut. Only an empty, unfocused
        // field stays one line.
        let flagged = composer.textFlagged
        let field = TextField("", text: $bindable.text, prompt: Text(ComposerCopy.placeholder).foregroundStyle(theme.muted), axis: .vertical)
            .font(.lexend(16))
            .lineSpacing(4)
            .foregroundStyle(theme.ink)
            // The same limit in every state: switching from 1 to none as the field got the focus kept its
            // one-line height on iPhone, and the text scrolled inside (Tier 1 51605629115).
            .lineLimit(1...)
            .scrollDisabled(true)
            .focused($textFocused)
            // On the text field itself, before the padding, the hidden measuring text and the
            // surface: applied outside them, SwiftUI also gave the label and identifier to a second,
            // frameless element that VoiceOver and UI tests could land on (22 Dec 2026).
            .accessibilityLabel(L10n.Composer.labelYourPost)
            .accessibilityHint(composer.overText ? PostTextLimit.counter(composer.text) ?? ""
                               : flagged ? composer.flaggedText.map { ComposerCopy.textFlagNote(category: $0.category, reason: $0.reason).heading } ?? "" : "")
            .accessibilityIdentifier("post-text-input")
            // The field can leave the viewport while the toolbar or attachments are still visible.
            .onScrollVisibilityChange(threshold: 0.01) { visible in
                if !visible, textFocused, picker == nil { textFocused = false }
            }
            .disabled(composer.suspended || composer.publishing)
            .opacity(composer.suspended ? 0.6 : 1)
            .padding(12)
            .frame(minHeight: expanded ? 88 : 50, alignment: .topLeading)
            .modifier(ComposerFieldSurface(radius: 12, focused: textFocused, flagged: flagged, invalid: composer.overText))
            // The drawn field (50pt collapsed, 88pt open, then as tall as its text) around the text field.
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("post-text-field")
        return keepsWriting(field)
    }

    /// What the field does around writing, in both designs: the page follows the text, and a picker
    /// opened while writing gives the focus back.
    private func keepsWriting(_ field: some View) -> some View {
        field
            .onChange(of: composer.text) { old, new in
                composer.held = false
                // Writing on at the end: once the field has grown, the page follows, so the last line and
                // the buttons below it stay above the keyboard. Editing further up doesn't move the page.
                if textFocused, new.count > old.count, new.hasPrefix(old) { followWriting += 1 }
            }
            .onChange(of: textFocused) { _, focused in
                #if os(macOS)
                if focused, focusCameFromTheWindow { textFocused = false; return }
                #endif
                typingEndedAt = focused ? nil : Date()
            }
            .onChange(of: picker) { old, new in
                if old == nil, new != nil {
                    refocusAfterPicker = typingEndedAt.map { Date().timeIntervalSince($0) < 1 } ?? false
                } else if new == nil, refocusAfterPicker {
                    refocusAfterPicker = false
                    // After the sheet's dismissal, so the keyboard returns to the field.
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(350))
                        if picker == nil, !composer.suspended, !composer.publishing { textFocused = true }
                    }
                }
            }
    }

    #if os(macOS)
    /// The inline composer on Posts got the focus as it appeared, without a click or a request to write.
    private var focusCameFromTheWindow: Bool {
        guard inlineOnPosts, focusRequest == 0, composer.text.isEmpty, let appearedAt, Date().timeIntervalSince(appearedAt) < 1.5 else { return false }
        let event = NSApp.currentEvent?.type
        return event != .leftMouseDown && event != .leftMouseUp
    }
    #endif

    private var toolRow: some View {
        ComposerActionRow(open: $showingMore, identifier: "post-more", actions: moreItems,
                          disabled: composer.locked, normal: normalTools)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("post-tool-row")
    }

    private var normalTools: AnyView {
        AnyView(HStack(spacing: 6) {
            Button { textFocused = false; toggle(.audience) } label: {
                ComposerCircle(active: picker == .audience || composer.audience == "close") {
                    AudienceIconView(kind: AudienceKind(audience: composer.audience) ?? .met)
                }
            }
            .buttonStyle(.pressable)
            .disabled(composer.locked)
            .accessibilityLabel(L10n.Composer.a11yAudience(audience: audienceLabel))
            .audienceGlyphHook(AudienceKind(audience: composer.audience))
            .accessibilityIdentifier("post-audience")
            Button { toggle(.location) } label: {
                ComposerCircle(active: picker == .location || location != nil) { Image(systemName: "mappin.circle.fill") }
            }
            .buttonStyle(.pressable)
            .disabled(composer.locked)
            .accessibilityLabel(L10n.Composer.a11yAddLocation)
            .accessibilityIdentifier("post-location")
            Spacer(minLength: 0)
            if !composer.hasDraft {
                Button(action: openCamera) {
                    ComposerCircle(active: picker == .camera || systemCamera) { Image(systemName: "camera.fill") }
                }
                .buttonStyle(.pressable)
                .disabled(composer.working || composer.suspended)
                .accessibilityLabel(L10n.Composer.a11yTakePhoto)
                .accessibilityIdentifier("post-camera")
            }
            Button { textFocused = false; toggle(.audio) } label: {
                ComposerCircle(active: picker == .audio) { Image(systemName: "mic.fill") }
            }
            .buttonStyle(.pressable)
            .disabled(composer.working || composer.suspended)
            .accessibilityLabel(L10n.Composer.recordAudio)
            .accessibilityIdentifier("post-record-audio")
            if canPost {
                publishTool()
            }
        })
    }

    private func publishTool() -> AnyView {
        // The main action (web `.composer-submit`) keeps its filled capsule and soft shadow.
        AnyView(
            Button(action: {
                if holdScheduled { holdScheduled = false } else { publish() }
            }) {
                Text(ComposerCopy.post)
                    .font(.lexend(16, .semibold))
                    .foregroundStyle(theme.inverse)
                    .lineLimit(1)
                    .padding(.horizontal, 12)
                    .frame(minWidth: 62, minHeight: 48)
                    .background(Capsule().fill(theme.accent))
                    .shadow(color: canPost ? theme.accent.opacity(0.35) : theme.shadow, radius: 4, x: 0, y: 2)
                    .contentShape(Capsule())
            }
            .buttonStyle(.pressable)
            .simultaneousGesture(LongPressGesture(minimumDuration: 0.5).onEnded { _ in
                guard canPost, !model.guest.active else { return }
                holdScheduled = true
                openSchedule(picker: true)
            })
            .disabled(!canPost)
            .accessibilityAction(named: Text(L10n.Schedule.newPost)) {
                if canPost { openSchedule(picker: true) }
            }
            .onChange(of: picker) { _, value in if value != .scheduled { holdScheduled = false } }
            .accessibilityLabel(composer.publishing ? (composer.scheduling ? ComposerCopy.scheduling : ComposerCopy.posting) : ComposerCopy.post)
            .accessibilityIdentifier("share-post")
        )
    }

    private var moreItems: [ComposerAction] {
        [
            // Native: Photo and File act directly, no intermediate chooser (owner, 22 Dec 2026).
            ComposerAction(id: "post-add-photo", icon: "photo.on.rectangle", label: L10n.Composer.photo,
                           disabled: composer.working, perform: pickPhotos),
            ComposerAction(id: "post-add-media", icon: "paperclip", label: L10n.Composer.file,
                           disabled: composer.working, perform: pickFile),
            ComposerAction(id: "post-add-poll", icon: "chart.bar", label: composer.poll == nil ? L10n.Posts.pollAdd : L10n.Posts.pollPoll,
                           disabled: composer.working) {
                toggle(.poll)
            },
            ComposerAction(id: "post-add-sketch", icon: "pencil", label: L10n.Composer.a11yAddSketch,
                           disabled: composer.working || composer.media.count >= PostMediaLimits.maxImages || composer.hasVideo) {
                composer.picker = nil
                textFocused = false
                sketch = true
            },
            ComposerAction(id: "post-projects", icon: "rocket", label: L10n.Composer.referenceProject) {
                composer.picker = .project
                model.loadProjects(of: "me")
            },
            ComposerAction(id: "post-drafts", icon: "doc.text", label: L10n.Composer.drafts) {
                textFocused = false
                composer.draftsOpen = true
            },
            ComposerAction(id: "post-scheduled", icon: "clock", label: L10n.Schedule.posts) {
                openSchedule(picker: false)
            },
        ].filter { $0.id != "post-drafts" || composer.draftsStore != nil }  // web: shown when drafts are available
    }

    private func closeSecondarySheet() {
        if composer.picker == .publicAudio { composer.answerPublicAudio(nil) }
        composer.picker = nil
        schedule = nil
    }

    @ViewBuilder private var secondarySheet: some View {
        switch picker {
        case .location:
            BottomSheet(title: L10n.Composer.a11yChooseLocation,
                        footer: AnyView(ItemButton(title: L10n.Common.done, kind: .primary, identifier: "location-done", fill: true, action: closeSecondarySheet)),
                        close: closeSecondarySheet) {
                placeSection
            }
        case .audience:
            composerAudienceSheet
        case .project:
            BottomSheet(title: L10n.Composer.yourProjects, close: closeSecondarySheet) {
                let projects = model.projects(of: "me")
                VStack(alignment: .leading, spacing: 8) {
                    if projects.isEmpty { ItemHint(text: L10n.Profile.projectsEmpty) }
                    ForEach(projects) { project in
                        Button {
                            composer.projectReference = ChatMention(kind: .project, id: project.id, name: project.title)
                            closeSecondarySheet()
                        } label: {
                            ComposerProjectRow(title: project.title, project: project) { EmptyView() }
                        }
                        .buttonStyle(.pressable)
                        .accessibilityIdentifier("post-project-\(project.id)")
                    }
                }
            }
            .accessibilityIdentifier("post-project-sheet")
        case .poll:
            ComposerPollSheet(initial: composer.poll ?? PostPollDefinition(), requiresPublic: composer.audience != "public",
                              action: L10n.Common.done, close: closeSecondarySheet) { poll in
                composer.changePoll(poll)
                closeSecondarySheet()
            }
        case .publicAudio:
            publicAudioSheet
        case .scheduled:
            if let schedule {
                SchedulePanel(presentation: schedule, close: closeSecondarySheet).id(schedule.id)
            }
        default:
            EmptyView()
        }
    }

    /// The one-time notice before the first post for Everyone with a clip (web `audioNotice`).
    private var publicAudioSheet: some View {
        BottomSheet(title: L10n.Composer.publicAudioNoticeTitle, close: closeSecondarySheet) {
            VStack(alignment: .leading, spacing: 12) {
                Text(L10n.Composer.publicAudioNotice)
                    .font(.body)
                    .foregroundStyle(theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("public-audio-notice")
                noticeButton(L10n.Composer.postWithAudio, prominent: true, id: "public-audio-post-audio") { composer.answerPublicAudio(.audio) }
                noticeButton(L10n.Composer.postTranscriptOnly, prominent: false, id: "public-audio-transcript-only") { composer.answerPublicAudio(.transcript) }
                noticeButton(L10n.Common.cancel, prominent: false, id: "public-audio-cancel") { closeSecondarySheet() }
            }
        }
        .accessibilityIdentifier("public-audio-sheet")
    }

    private func noticeButton(_ title: String, prominent: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(prominent ? theme.inverse : theme.ink)
                .background(Capsule().fill(prominent ? theme.accent : theme.surfaceSoft))
        }
        .buttonStyle(.pressable)
        .accessibilityIdentifier(id)
    }

    private var composerAudienceSheet: some View {
        BottomSheet(title: L10n.Composer.chooseAudience,
                    footer: AnyView(ItemButton(title: L10n.Common.done, kind: .primary, identifier: "crosspost-done", fill: true, action: closeSecondarySheet)),
                    close: closeSecondarySheet) {
            VStack(alignment: .leading, spacing: 8) {
                pickAudience("met", label: L10n.Composer.audiencePeopleMet)
                pickAudience("close", label: L10n.Composer.audienceCloseFriends)
                if composer.offersPublic { pickAudience("public", label: L10n.Composer.audienceEveryone, disabled: composer.paused) }
                if composer.paused {
                    status(ComposerCopy.pausedFirst(composer.standing) + " " + ComposerCopy.pausedSecond)
                        .accessibilityIdentifier("post-paused-note")
                }
                if composer.crossPublic && !composer.crossChannels.isEmpty {
                    CrosspostPickerView(channels: composer.crossChannels, selected: composer.crossSelected,
                                        media: composer.media, problems: composer.crossProblems, mode: composer.crossModeValue,
                                        toggle: { id, on in composer.chooseCross(defaults: Crosspost.toggled(composer.crossSelected, id, on: on)) })
                }
                if composer.crossPublic && !composer.crossSelected.isEmpty && composer.audio != nil {
                    status(L10n.Composer.bufferAudioNote)
                }
                if let issue = composer.crossTextIssue {
                    status(issue.text).padding(.top, 8).accessibilityIdentifier("post-crosspost-text-limit")
                }
            }
        }
        .accessibilityIdentifier("composer-audience-sheet")
    }

    @ViewBuilder private var crosspostSummary: some View {
        if composer.crossPublic && !composer.crossSelected.isEmpty && composer.audio != nil {
            Text(L10n.Composer.bufferAudioNote).font(.lexend(12.8)).foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        if !composer.crossTargets.isEmpty {
            let destinations = composer.crossChannels.filter { composer.crossTargets.contains($0.id) }
            let names = destinations.map { Crosspost.serviceName($0.service) }.joined(separator: ", ")
            let direct = destinations.contains { Crosspost.isDirect($0.service) }
            let queued = composer.crossModeValue == .queue
            Text(direct
                 ? (queued ? L10n.Crosspost.alsoPostingDirectQueue(services: names) : L10n.Crosspost.alsoPostingDirect(services: names))
                 : (queued ? L10n.Composer.alsoPostingToQueue(services: names) : L10n.Composer.alsoPostingTo(services: names)))
                .font(.lexend(12.8)).foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("post-crosspost-summary")
        }
        ForEach(composer.crossNotes, id: \.self) { note in
            Text(note).font(.lexend(12.8)).foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("post-crosspost-attachment")
        }
        if let issue = composer.crossTextIssue {
            Text(issue.text).font(.lexend(12.8)).foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("post-crosspost-text-limit")
        }
    }

    private func chip(icon: String? = nil, project: Bool = false, audience: AudienceKind? = nil, title: String? = nil, active: Bool = false) -> some View {
        HStack(spacing: 6) {
            if let icon { Image(systemName: icon).font(.system(size: 18, weight: .medium)) }
            if project { ProjectRocketGlyph() }
            if let audience { AudienceIconView(kind: audience) }
            if let title { Text(title).font(.lexend(13)).lineLimit(1).fixedSize() }
        }
        .foregroundStyle(active ? theme.accent : theme.ink)
        .padding(.horizontal, 9)
        .frame(minWidth: 44, minHeight: 44)
        .background(Capsule().fill(theme.surfaceSoft))
        .shadow(color: theme.shadow, radius: 4, x: 0, y: 3)
        .contentShape(Capsule())
    }

    /// Web `.composer-media-preview` (104pt tiles) and `.composer-media-preparing` (216pt).
    private var previews: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(composer.media) { item in attachmentTile(item) }
                ForEach(composer.preparing) { tile in preparingTile(tile) }
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 5)
        }
        .padding(.horizontal, -4)
        .scrollBounceBehavior(.basedOnSize)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Composer.a11yAttachments)
        .accessibilityIdentifier("post-attachment-row")
    }

    /// A flagged tile (or the same bytes as a flagged item; web `.composer-media-preview[data-flagged]`):
    /// dimmed, an accent outline, and "Remove this image" across the bottom. Post waits until it goes.
    private func flaggedTile(_ item: PreparedPostMedia, _ flag: FlaggedMedia) -> some View {
        return ZStack(alignment: .bottom) {
            DraftMediaThumb(url: model.postDraft.files.url(item, .thumb))
                .frame(width: 104, height: 104)
                .grayscale(0.6)
                .brightness(-0.3)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .accessibilityLabel(item.isVideo ? L10n.Composer.altVideoPreview : L10n.Composer.altPhotoPreview)
                .accessibilityIdentifier("post-media-preview")
            Button { openAttachment(item) } label: {
                Color.clear
                    .frame(width: 104, height: 104)
                    .contentShape(RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.pressableFlat)
            .accessibilityLabel(item.isVideo ? L10n.Composer.a11yOpenVideoPreview : L10n.Composer.a11yOpenPhotoPreview)
            .accessibilityIdentifier("post-media-open")
            Button { composer.removeMedia(item.id) } label: {
                Text(ComposerCopy.removeFlagged(video: item.isVideo))
                    .font(.lexend(12, .semibold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .lineSpacing(1)
                    .padding(.horizontal, 6).padding(.vertical, 4)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(RoundedRectangle(cornerRadius: 10).fill(theme.accent))
                    .contentShape(RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(.pressable)
            .disabled(composer.locked)
            .padding(4)
            .accessibilityHint(ComposerCopy.mediaFlagNote(count: 1, category: flag.category, reason: flag.reason).heading)
            .accessibilityIdentifier("post-media-flag-remove")
        }
        .frame(width: 104, height: 104)
        // Web `outline: 3px; outline-offset: 2px`: drawn outside the tile, the layout unchanged.
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(theme.accent, lineWidth: 3).padding(-5))
        .accessibilityElement(children: .contain)
        .accessibilityValue(flag.category.isEmpty ? "flagged" : flag.category)
        .accessibilityIdentifier("post-media-flagged")
    }

    @ViewBuilder private func attachmentTile(_ item: PreparedPostMedia) -> some View {
        if let flag = composer.flag(of: item.id) {
            flaggedTile(item, flag)
        } else {
            plainTile(item)
        }
    }

    private func plainTile(_ item: PreparedPostMedia) -> some View {
        let upload = composer.upload(item.id)
        let sending = upload?.sending == true
        let applying = composer.applying.contains(item.id)
        return ZStack(alignment: .topTrailing) {
            DraftMediaThumb(url: model.postDraft.files.url(item, .thumb))
                .frame(width: 104, height: 104)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .accessibilityLabel(item.isVideo ? L10n.Composer.altVideoPreview : L10n.Composer.altPhotoPreview)
                .accessibilityIdentifier("post-media-preview")
            // The whole tile opens the attachment in the post viewer (and photos in the editor).
            Button { openAttachment(item) } label: {
                Color.clear
                    .frame(width: 104, height: 104)
                    .contentShape(RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.pressableFlat)
            .accessibilityLabel(item.isVideo ? L10n.Composer.a11yOpenVideoPreview : L10n.Composer.a11yOpenPhotoPreview)
            .accessibilityIdentifier("post-media-open")
            Button { composer.removeMedia(item.id) } label: {
                Image(systemName: "xmark").font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(.black.opacity(0.72), in: Circle())
            }
            .buttonStyle(.pressable)
            .disabled(composer.locked)
            .accessibilityLabel(item.isVideo ? L10n.Composer.a11yRemoveVideo : L10n.Composer.a11yRemovePhoto)
            aiCheck(composer.ai(item.id))
        }
        .frame(width: 104, height: 104)
        .overlay(alignment: .bottom) {
            if applying {
                Text(L10n.Composer.applyingEdits)
                    .font(.lexend(11))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 5).padding(.vertical, 4)
                    .background(.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 7))
                    .padding(4)
                    .allowsHitTesting(false)
                    .accessibilityIdentifier("post-media-applying")
            } else if let upload, sending {
                TileProgress(label: upload.phase == .waiting ? ComposerCopy.waiting : ComposerCopy.uploading,
                             share: upload.share, onTile: true)
                    .padding(4)
            } else if upload?.phase == .failed {
                Text(ComposerCopy.uploadPaused)
                    .font(.lexend(11))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 5).padding(.vertical, 2)
                    .background(.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 5))
                    .padding(4)
                    .accessibilityIdentifier("post-upload-paused")
            }
        }
        .overlay(alignment: sending || upload?.phase == .failed || applying ? .topLeading : .bottomLeading) {
            if let duration = item.duration {
                PostMediaBadge(title: PostMediaPreparation.durationLabel(duration)).padding(4)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if upload?.phase == .uploaded {
                Text("✓")
                    .font(.lexend(12))
                    .foregroundStyle(.white)
                    .frame(width: 22, height: 22)
                    .background(.black.opacity(0.72), in: Circle())
                    .padding(4)
                    .accessibilityElement()
                    .accessibilityLabel(item.isVideo ? L10n.Composer.a11yVideoUploaded : L10n.Composer.a11yPhotoUploaded)
                    .accessibilityIdentifier("post-upload-done")
            }
        }
    }

    /// Upload-time AI check of a public draft (web `.composer-tile-ai-checking` / `.composer-tile-ai`):
    /// top right next to the remove button; a failure shows nothing.
    @ViewBuilder private func aiCheck(_ check: MediaAiCheck?) -> some View {
        switch check {
        case .checking:
            AiCheckingDot()
                .padding(.top, 17)
                .padding(.trailing, 50)
        case .done(ai: true):
            AiLabel(compact: true)
                .accessibilityHint(ComposerCopy.aiHint)
                .help(ComposerCopy.aiHint)
                .accessibilityIdentifier("post-ai-label")
                .padding(.top, 8)
                .padding(.trailing, 48)
        default:
            EmptyView()
        }
    }

    private func preparingTile(_ tile: PostComposerModel.PreparingTile) -> some View {
        return ZStack(alignment: .topTrailing) {
            RoundedRectangle(cornerRadius: 12)
                .fill(theme.surfaceSoft)
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme.line, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
            Button { composer.stopPreparing(tile.id) } label: {
                Image(systemName: "xmark").font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(.black.opacity(0.72), in: Circle())
            }
            .buttonStyle(.pressable)
            .disabled(composer.locked)
            .accessibilityLabel(tile.video ? L10n.Composer.a11yStopPreparingVideo : L10n.Composer.a11yStopPreparingPhoto)
        }
        .frame(width: 216, height: 104)
        .overlay(alignment: .bottom) {
            TileProgress(label: ComposerCopy.preparing(video: tile.video), share: tile.progress, onTile: false).padding(4)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("post-media-preparing")
    }

    /// Web: a touch device opens the system camera (photo or video, `capture`); otherwise the
    /// inline camera preview. iOS/iPadOS: UIImagePickerController; macOS: the inline camera.
    private func openCamera() {
        #if os(iOS)
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            composer.error = L10n.Composer.cameraError
            return
        }
        composer.picker = nil
        systemCamera = true
        #else
        toggle(.camera)
        #endif
    }

    private func toggle(_ next: Picker) {
        composer.closeTrace.append("toggle \(next) from \(picker.map { "\($0)" } ?? "none")") // i18n-ignore: debug trace
        composer.picker = picker == next ? nil : next
    }

    private func pickAudience(_ value: String, label: String, disabled: Bool = false) -> some View {
        Button {
            composer.chooseAudience(value)
            if value != "public" || composer.crossChannels.isEmpty { composer.picker = nil }
        } label: {
            let selected = composer.audience == value
            HStack(spacing: 10) {
                AudienceIconView(kind: AudienceKind(audience: value) ?? .met)
                Text(label).font(.lexend(15.2))
            }
            .foregroundStyle(theme.ink)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .padding(.horizontal, 12)
            .background(RoundedRectangle(cornerRadius: 12).fill(selected ? theme.accentSoft : theme.surfaceSoft))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(selected ? theme.accent : .clear, lineWidth: 1))
            .shadow(color: theme.shadow, radius: 4, x: 0, y: 2)
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.pressable)
        .disabled(disabled)
        .accessibilityLabel(label)
        .audienceGlyphHook(AudienceKind(audience: value))
        .accessibilityAddTraits(composer.audience == value ? .isSelected : [])
        .accessibilityHint(disabled ? ComposerCopy.pausedFirst(composer.standing) : "")
        .accessibilityIdentifier("audience-\(value)")
    }

    /// The chosen place (web `.composer-location-chip`): its name changes it in the place picker,
    /// × removes it.
    private func locationChip(_ location: PostLocation) -> some View {
        HStack(spacing: 4) {
            Button { toggle(.location) } label: {
                chip(icon: nil, title: location.label, active: true)
            }
            .buttonStyle(.pressable)
            .disabled(composer.locked)
            .accessibilityLabel(L10n.Composer.a11yChangeLocation(place: location.label))
            .accessibilityValue(picker == .location ? L10n.Composer.a11yOpen : "")
            .accessibilityIdentifier("post-location-chip")
            Button { composer.removeLocation() } label: {
                chip(icon: nil, title: "×", active: true)
            }
            .buttonStyle(.pressable)
            .disabled(composer.locked)
            .accessibilityLabel(L10n.Composer.a11yRemoveLocation(place: location.label))
            .accessibilityIdentifier("post-location-remove")
        }
    }

    /// Only the city or country (no lookup for the profile's), then the same place picker as
    /// "Where you met": nearby venues, search and the map (web `.composer-place`).
    private var placeSection: some View {
        let cityName = composer.cityName
        let country = composer.country
        return VStack(alignment: .leading, spacing: 8) {
            FlowLayout(spacing: 6) {
                Button { Task { await composer.chooseCity() } } label: {
                    chip(icon: nil, title: cityName.map { L10n.Composer.justCityNamed(city: $0) } ?? L10n.Composer.justCity,
                         active: location?.precision == "city")
                }
                .buttonStyle(.pressable)
                .disabled(cityName == nil && !composer.pickedSpot)
                .accessibilityAddTraits(location?.precision == "city" ? .isSelected : [])
                .accessibilityIdentifier("location-city")
                Button { if let country { composer.chooseCountry(country) } } label: {
                    chip(icon: nil, title: country.map { L10n.Composer.countryNamed(country: $0.label) } ?? L10n.Composer.country, active: location?.precision == "country")
                }
                .buttonStyle(.pressable)
                .disabled(country == nil)
                .accessibilityAddTraits(location?.precision == "country" ? .isSelected : [])
                .accessibilityIdentifier("location-country")
            }
            PlacePicker(value: Binding(get: { composer.place }, set: { _ in }),
                        fallback: composer.placeFallback,
                        photoPosition: composer.photoPosition,
                        gatherings: PrivateProfile.gatheringPlaces(events: model.state.events, spaces: model.state.spaces, fixtures: model.fixtures),
                        purpose: .post,
                        startLocating: composer.location == nil && !composer.isPreview,
                        inSheet: true,
                        onChoose: { composer.choosePlace($0) })
            if composer.place != nil && !composer.pickedSpot {
                status(PostPlacePick.needsSpot).accessibilityIdentifier("post-place-needs-spot")
            }
            Text(PostPlacePick.servicesNote)
                .font(.lexend(14))
                .foregroundStyle(theme.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Composer.a11yChooseLocation)
        .accessibilityIdentifier("post-place")
    }

    /// The attachment in the post viewer; photos can be edited there.
    private func openAttachment(_ item: PreparedPostMedia) {
        guard let index = composer.media.firstIndex(where: { $0.id == item.id }) else { return }
        composer.picker = nil
        composer.viewing = index
    }

    private func pickPhotos() {
        composer.picker = nil
        textFocused = false
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-SHUITest"), args.contains("-SHTestPostPhoto") {
            composer.attach([.testPhoto])
        } else if args.contains("-SHUITest"), args.contains("-SHTestPostVideo") {
            composer.attach([.testVideo])
        } else {
            choosePhotos = true
        }
    }

    private func pickFile() {
        composer.picker = nil
        textFocused = false
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-SHUITest"), args.contains("-SHTestPostDocument"), let item = DocumentAttachmentFixtures.files.first {
            composer.attach([.document(item.data, filename: item.filename)])
        } else {
            chooseFile = true
        }
    }

    private func openSchedule(picker: Bool) {
        textFocused = false
        if RefinedDesign.isOn {
            composer.picker = .scheduled
            return
        }
        let create: (@MainActor (Date) async throws -> Void)?
        if canPost && !model.guest.active {
            create = { @MainActor (date: Date) async throws -> Void in
                guard await composer.publish(scheduleAt: date, onPublished: didPublish) else {
                    throw CoreError("scheduled_post_not_approved")
                }
                // Owner, build 14: scheduled, the sheets close and Posts shows (the list isn't
                // reopened; reopening it on the shared composer left an empty cover).
                schedule = nil
                composer.picker = nil
                onSent()
            }
        } else {
            create = nil
        }
        schedule = SchedulePresentation(startsWithPicker: picker, create: create)
        composer.picker = .scheduled
    }

    private func publish() {
        guard canPost else { return }
        var time: Date?
        if let chosen = composer.scheduleAt {
            time = PostSchedule.usable(chosen, now: Date())
            guard time != nil else {
                composer.error = L10n.Schedule.dateRange
                return
            }
        }
        Task { @MainActor in
            await composer.publish(scheduleAt: time, onPublished: didPublish)
        }
    }
}

// MARK: Refined post box

/// The refined design's box (PostBoxField, PostBoxParts, PostBoxSheets, PostLaterSheet). Notices,
/// attachments and all actions are the same as today's.
/// Web counterpart: PostComposer.tsx `postBox`.
extension PostComposer {
    private struct SheetItem: Identifiable {
        let picker: Picker
        var id: String { "\(picker)" }
    }

    /// The open picker when it is one of the refined sheets.
    private var refinedPicker: Picker? {
        guard RefinedDesign.isOn else { return nil }
        switch picker {
        case .add, .audience, .location, .event, .scheduled: return picker
        default: return nil
        }
    }

    private var refinedSheetItem: Binding<SheetItem?> {
        Binding(get: { refinedPicker.map { SheetItem(picker: $0) } },
                set: { if $0 == nil { composer.picker = nil } })
    }

    private var boxOpen: Bool { expanded || onClose != nil }

    private var refinedBox: some View {
        VStack(alignment: .leading, spacing: boxOpen ? 14 : 6) {
            refinedWriting
            refinedAbout
            refinedTools
                #if os(iOS)
                .background(KeepAboveKeyboard(request: followWriting, keyboardTop: chrome.keyboardTop))
                #endif
            refinedNotices
        }
        .padding(.horizontal, boxOpen ? 12 : 8)
        .padding(.top, boxOpen ? 16 : 6)
        .padding(.bottom, boxOpen ? 12 : 8)
        .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(theme.surface))
        .preference(key: PostsComposerExpanded.self, value: inlineOnPosts && expanded && composerVisible)
        .frame(maxWidth: 720)
    }

    private var closeBox: (() -> Void)? {
        guard textFocused || onClose != nil else { return nil }
        return {
            textFocused = false
            composer.picker = nil
            onClose?()
        }
    }

    // Text and what is attached to it.
    @ViewBuilder private var refinedWriting: some View {
        if !composer.restriction.isEmpty { restrictionNotice }
        if composer.restored { restoredRow }
        if let clip = composer.audio {
            refinedPlayer(clip).transition(.identity)
            if composer.audioTranscriptionFailed { ItemHint(text: L10n.Composer.audioTranscriptError) }
        }
        keepsWriting(PostBoxField(composer: composer, open: boxOpen, focused: $textFocused, close: closeBox))
        postMentions
        if composer.textFlagged, let flag = composer.flaggedText {
            flagNote(ComposerCopy.textFlagNote(category: flag.category, reason: flag.reason), identifier: "post-text-flag")
        }
        if composer.poll != nil, picker != .poll {
            ItemButton(title: L10n.Posts.pollPoll, identifier: "post-poll-edit") { toggle(.poll) }
                .disabled(composer.locked)
        }
        if !composer.media.isEmpty || !composer.preparing.isEmpty { previews.transition(.opacity) }
        if let first = composer.flaggedItems.first {
            flagNote(ComposerCopy.mediaFlagNote(count: composer.flaggedItems.count, category: first.category, reason: first.reason),
                     identifier: "post-media-flag")
        }
    }

    private func refinedPlayer(_ clip: PreparedPostMedia) -> some View {
        // The words are in the text already.
        let sound = PostAudioClip(transcript: .init(text: ""), duration: clip.duration ?? 0)
        return HStack(alignment: .top, spacing: 8) {
            PostAudioPlayer(clip: sound, postID: clip.id, autoplay: false, draftURL: model.postDraft.files.url(clip, .full))
                .id(clip.id)
            RefinedRoundButton(icon: .x, label: L10n.Composer.removeAudio, size: 40, iconSize: 16, identifier: "post-remove-audio") {
                Haptics.tap()
                composer.removeAudio()
            }
            .disabled(composer.locked)
        }
    }

    // Linked project, event or space, place, time, and where else the post goes.
    @ViewBuilder private var refinedAbout: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let link = composer.projectReference { linkLine(link) }
            if let location { placeLine(location) }
            if let time = composer.scheduleAt { timeLine(time) }
        }
        .disabled(composer.locked)
        if composer.pollBlocked && composer.audience != "public" { status(L10n.Posts.pollPublic) }
        if composer.crossPublic && !composer.crossChannels.isEmpty && (boxOpen || composer.hasDraft) {
            PostBoxNetworks(channels: composer.crossChannels, selected: composer.crossSelected,
                            problems: composer.crossProblems, mode: composer.crossModeValue) { id, on in
                // For this post only: the account's defaults stay as they are.
                composer.cross = Crosspost.toggled(composer.crossSelected, id, on: on)
            }
            .disabled(composer.locked)
        }
    }

    private func linkLine(_ link: ChatMention) -> some View {
        let icon: LucideIcon = link.kind == .project ? .folderKanban : link.kind == .event ? .calendar : .building2
        let remove = link.kind == .project ? L10n.Composer.removeProject(name: link.name) : L10n.Places.pickerRemove(name: link.name)
        return PostBoxLine(icon: icon, text: link.name, label: link.name, removeLabel: remove, identifier: "post-link") {
            composer.picker = link.kind == .project ? .project : link.kind == .event ? .event : .location
        } remove: {
            composer.projectReference = nil
        }
    }

    private func placeLine(_ location: PostLocation) -> some View {
        PostBoxLine(icon: .mapPin, text: location.label, label: L10n.Composer.a11yChangeLocation(place: location.label),
                    removeLabel: L10n.Composer.a11yRemoveLocation(place: location.label), identifier: "post-location-chip") {
            openBoxSheet(.location)
        } remove: {
            composer.removeLocation()
        }
    }

    private func timeLine(_ time: Date) -> some View {
        let when = PostBoxCopy.time(time)
        let buffer = composer.crossPublic && !composer.crossTargets.isEmpty
        return PostBoxLine(icon: .calendarClock, text: L10n.Schedule.scheduledFor(when: when),
                           detail: buffer ? L10n.Schedule.scheduledBuffer : nil,
                           label: L10n.Schedule.changeTime(when: when), removeLabel: L10n.Schedule.removeTime,
                           identifier: "post-time") {
            openBoxSheet(.scheduled)
        } remove: {
            composer.scheduleAt = nil
        }
    }

    private func openBoxSheet(_ next: Picker) {
        textFocused = false
        composer.picker = next
    }

    /// From the smallest circle to the largest.
    private var boxAudiences: [PostBoxAudience] {
        var list = [PostBoxAudience(value: "close", label: L10n.Composer.audienceCloseFriends),
                    PostBoxAudience(value: "met", label: L10n.Composer.audienceMetShort)]
        if composer.offersPublic {
            list.append(PostBoxAudience(value: "public", label: L10n.Composer.audienceEveryone, paused: composer.paused))
        }
        return list
    }

    private var compactChannels: [BufferChannel] {
        guard composer.crossPublic, !boxOpen, !composer.hasDraft else { return [] }
        let targets = composer.crossTargets
        return composer.crossChannels.filter { targets.contains($0.id) }
    }

    private var placeImage: AnyView? {
        guard location != nil, let picture = composer.placePicture else { return nil }
        return AnyView(WebPhoto(path: picture.path, placeholderKey: picture.key, shape: .square))
    }

    private var refinedTools: some View {
        PostBoxTools(open: boxOpen, audiences: boxAudiences, audience: composer.audience,
                     chooseAudience: { composer.chooseAudience($0) },
                     openAudience: { openBoxSheet(.audience) },
                     add: { openBoxSheet(.add) },
                     record: { textFocused = false; toggle(.audio) },
                     recording: picker == .audio, recordDisabled: composer.working,
                     placeLabel: location?.label, placeImage: placeImage,
                     openPlace: { openBoxSheet(.location) },
                     compact: compactChannels) {
            if canPost { refinedSubmit }
        }
        .disabled(composer.locked)
    }

    private var refinedSubmit: some View {
        Button {
            if holdScheduled { holdScheduled = false } else { publish() }
        } label: {
            Text(composer.scheduleAt == nil ? ComposerCopy.post : L10n.Schedule.button)
                .font(.lexend(16, .semibold))
                .foregroundStyle(theme.inverse)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 16)
                .frame(minWidth: 62, minHeight: 44)
                .background(Capsule().fill(theme.accent))
                .contentShape(Capsule())
        }
        .buttonStyle(.pressableFlat)
        .simultaneousGesture(LongPressGesture(minimumDuration: 0.5).onEnded { _ in
            guard !model.guest.active else { return }
            holdScheduled = true
            openSchedule(picker: true)
        })
        .accessibilityAction(named: Text(L10n.Schedule.newPost)) { openSchedule(picker: true) }
        .onChange(of: picker) { _, value in if value != .scheduled { holdScheduled = false } }
        .accessibilityIdentifier("share-post")
    }

    // Recorder, camera, progress and everything the box has to say.
    @ViewBuilder private var refinedNotices: some View {
        refinedCapture
        if composer.pausedNote {
            notice { Text(ComposerCopy.pausedFirst(composer.standing) + " " + ComposerCopy.pausedSecond) }
                .accessibilityIdentifier("post-paused-note")
        }
        if composer.crossPublic && !composer.crossSelected.isEmpty && composer.audio != nil { status(L10n.Composer.bufferAudioNote) }
        ForEach(composer.crossNotes, id: \.self) { note in
            status(note).accessibilityIdentifier("post-crosspost-attachment")
        }
        if let blocked = composer.blocked { blockedNotice(blocked) }
        if let counter = PostTextLimit.counter(composer.text) { textCounter(counter) }
        refinedStatus
    }

    @ViewBuilder private var refinedCapture: some View {
        if picker == .audio {
            PostAudioRecorder(close: { composer.picker = nil }) { clip, failed in
                composer.finishRecording(clip, transcriptionFailed: failed)
            }
        }
        if let bar = composer.bar { postingBar(bar) }
        if picker == .camera {
            PostCamera(onPhoto: { data in
                composer.picker = nil
                composer.attach([.photo(data)], fromCamera: true)
            }, onClose: { composer.picker = nil })
        }
    }

    @ViewBuilder private var refinedStatus: some View {
        if !quotaText.isEmpty && composer.overQuota == nil { quotaLine }
        if let over = composer.overQuota, boxOpen || composer.hasDraft, !composer.publishing {
            notice { Text(QuotaCopy.limitMessage(over, quota: composer.quota, hasVideo: composer.hasVideo)) }
                .accessibilityIdentifier("post-quota-reached")
        }
        if composer.paidQuestion != nil { paidQuestion }
        if composer.held { status(ComposerCopy.held).accessibilityIdentifier("post-held") }
        if !composer.locating.isEmpty { status(composer.locating).accessibilityIdentifier("post-preparing") }
        if !composer.error.isEmpty {
            Text(composer.error).font(.lexend(14)).foregroundStyle(theme.error)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("post-compose-error")
        }
    }

    // MARK: Refined sheets

    private func closeBoxSheet() { composer.picker = nil }

    @ViewBuilder private func boxSheet(_ picker: Picker) -> some View {
        switch picker {
        case .add:
            PostBoxAddSheet(tiles: addTiles, more: draftTiles, pick: runTile, close: closeBoxSheet)
        case .audience:
            PostBoxAudienceSheet(audiences: boxAudiences, audience: composer.audience, note: pausedText,
                                 choose: { composer.chooseAudience($0) }, close: closeBoxSheet)
        case .event:
            PlaceChooser(purpose: .post, allow: [.event], heading: L10n.Places.kindEvent,
                         onPick: { composer.projectReference = $0.mention }, close: closeBoxSheet)
        case .location:
            placeSheet
        case .scheduled:
            laterSheet
        default:
            EmptyView()
        }
    }

    private var pausedText: String? {
        composer.paused ? ComposerCopy.pausedFirst(composer.standing) + " " + ComposerCopy.pausedSecond : nil
    }

    private var placeSheet: some View {
        let known = composer.place?.city == nil ? composer.placeFallback : nil
        let city = composer.cityName.map { MeetingPlace(name: $0, latitude: known?.latitude, longitude: known?.longitude) }
        return PlaceChooser(purpose: .post, city: city, country: composer.country?.label, photoPosition: composer.photoPosition,
                            onPick: { composer.pickPlace($0, picture: placePicture($0)) }, close: closeBoxSheet)
    }

    private func placePicture(_ choice: PlaceChoice) -> PostPlacePicture? {
        guard let mention = choice.mention else { return nil }
        let image: String? = mention.kind == .event ? model.catalogEvents.first { $0.id == mention.id }?.image
            : model.catalogSpaces.first { $0.id == mention.id }?.image
        guard let image, !image.isEmpty else { return nil }
        return PostPlacePicture(path: image, key: "\(mention.kind.rawValue)/\(mention.id)")
    }

    private var laterSheet: some View {
        let targets = composer.crossPublic ? composer.crossTargets : []
        let names = composer.crossChannels.filter { targets.contains($0.id) && !Crosspost.isDirect($0.service) }.map(\.displayName)
        let quota = composer.quota
        let limit = quota?.enforced == true ? quota?.quotas[composer.audience == "public" ? .publicPosts : .privatePosts]?.day?.limit : nil
        return PostLaterSheet(canSchedule: !model.guest.active && !composer.locked, at: composer.scheduleAt, bufferNames: names,
                              audience: composer.audience, dayLimit: limit, openPost: openNearbyPost,
                              onSetTime: { composer.scheduleAt = $0 }, close: closeBoxSheet)
    }

    /// A waiting post is in the list of the same sheet; a published one opens.
    private func openNearbyPost(_ id: String) {
        guard model.state.posts.contains(where: { $0.id == id }) else { return }
        closeBoxSheet()
        afterSheet { model.push(.post(id)) }
    }

    private var addTiles: [PostBoxTile] {
        let busy = composer.working
        let full = composer.media.count >= PostMediaLimits.maxImages || composer.hasVideo
        return [
            PostBoxTile(id: "post-camera", icon: .camera, label: L10n.Composer.a11yCamera, disabled: busy || composer.suspended, run: openCamera),
            PostBoxTile(id: "post-add-photo", icon: .image, label: L10n.Composer.photo, disabled: busy, run: pickPhotos),
            PostBoxTile(id: "post-add-media", icon: .fileText, label: L10n.Composer.file, disabled: busy, run: pickFile),
            PostBoxTile(id: "post-projects", icon: .folderKanban, label: L10n.Shell.kindProject) {
                model.loadProjects(of: "me")
                composer.picker = .project
            },
            PostBoxTile(id: "post-add-event", icon: .calendar, label: L10n.Places.kindEvent) { composer.picker = .event },
            PostBoxTile(id: "post-add-poll", icon: .chartColumn, label: L10n.Posts.pollPoll, disabled: busy) { composer.picker = .poll },
            PostBoxTile(id: "post-add-sketch", icon: .penTool, label: L10n.Drawing.sketch, disabled: busy || full) { sketch = true },
            PostBoxTile(id: "post-scheduled", icon: .clock, label: L10n.Shell.later) { composer.picker = .scheduled },
        ]
    }

    private var draftTiles: [PostBoxTile] {
        guard composer.draftsStore != nil else { return [] }
        return [PostBoxTile(id: "post-drafts", icon: .pencil, label: L10n.Composer.drafts) { composer.draftsOpen = true }]
    }

    private func runTile(_ tile: PostBoxTile) {
        // The next sheet follows; the cursor would open the keyboard under it.
        refocusAfterPicker = false
        closeBoxSheet()
        afterSheet(tile.run)
    }

    /// iOS shows one sheet at a time: the next one waits until this one has slid away.
    private func afterSheet(_ action: @escaping () -> Void) {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(RefinedSheetPhase.duration + 0.1))
            action()
        }
    }
}

/// The quiet "checking" dot of an upload-time AI check (web `.composer-tile-ai-checking`: 10pt
/// white dot with a dark 3pt ring, pulsing to 35% every 1.2 s; still with Reduce Motion).
private struct AiCheckingDot: View {
    @Environment(\.reducedMotion) private var reduced
    @State private var dim = false

    var body: some View {
        Circle()
            .fill(Color.white.opacity(0.85))
            .frame(width: 10, height: 10)
            .background(Circle().fill(Color.black.opacity(0.35)).padding(-3))
            .opacity(dim && !reduced ? 0.35 : 1)
            .onAppear {
                guard !reduced else { return }
                withAnimation(.easeInOut(duration: 0.6).repeatForever(autoreverses: true)) { dim = true }
            }
            .help(ComposerCopy.aiChecking)
            .accessibilityElement()
            .accessibilityAddTraits(.isImage)
            .accessibilityLabel(ComposerCopy.aiChecking)
            .accessibilityIdentifier("post-ai-checking")
    }
}

/// A thin progress bar (web `.composer-bar`): on a tile it's white on the dark label, on the
/// preparing tile and under the composer it uses the theme.
struct ComposerBar: View {
    var value: Double
    var height: CGFloat = 4
    var fill: Color
    var track: Color
    var border: Color?

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(track)
                Capsule().fill(fill).frame(width: proxy.size.width * max(0, min(1, value)))
            }
            .overlay { if let border { Capsule().strokeBorder(border, lineWidth: 1) } }
        }
        .frame(height: height)
        .animation(.easeOut(duration: 0.24), value: value)
    }
}

/// "Uploading… 38%" above a thin bar, inside a tile's lower edge (web `.composer-tile-progress`).
private struct TileProgress: View {
    @Environment(\.theme) private var theme
    let label: String
    let share: Double
    /// On a photo: white on a dark label. On the preparing tile: theme ink, no backing.
    let onTile: Bool

    var body: some View {
        let ink = onTile ? Color.white : theme.ink
        VStack(alignment: .leading, spacing: 4) {
            Text(ComposerCopy.tileLabel(label, share: share))
                .font(.lexend(11))
                .foregroundStyle(ink)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            ComposerBar(value: share, fill: ink, track: ink.opacity(0.25))
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(onTile ? Color.black.opacity(0.72) : Color.clear, in: RoundedRectangle(cornerRadius: 7))
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue("\(ComposerCopy.percent(share))%")
        .accessibilityIdentifier("post-tile-progress")
    }
}

/// A prepared attachment's thumb from the draft folder.
struct DraftMediaThumb: View {
    @Environment(\.theme) private var theme
    let url: URL
    @State private var data: Data?

    var body: some View {
        Group {
            if let image = PlatformImage.image(data) {
                image.resizable().scaledToFill()
            } else {
                Rectangle().fill(theme.surfaceStrong)
            }
        }
        .task(id: url) {
            let bytes = await Task.detached { try? Data(contentsOf: url) }.value
            if !Task.isCancelled { data = bytes }
        }
    }
}

/// A field-style select: shows the current option with a chevron; a tap lists the options
/// inline below it (one select open at a time).
struct PostSelect: View {
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    let title: String
    let id: String
    @Binding var open: String?
    let value: String
    let options: [(String, String)]
    let choose: (String) -> Void

    private var isOpen: Bool { open == id }
    private var currentLabel: String { options.first { $0.0 == value }?.1 ?? "" }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.lexend(14.4))
                .foregroundStyle(theme.ink)
            Button {
                withAnimation(Motion.small(reduced: reduced)) { open = isOpen ? nil : id }
            } label: {
                HStack {
                    Text(currentLabel)
                        .font(.lexend(16))
                        .foregroundStyle(theme.ink)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.ink)
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                }
                .padding(.horizontal, 16)
                .frame(height: 48)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.page))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(isOpen ? theme.accent : theme.line, lineWidth: 1))
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressableFlat)
            .accessibilityLabel(title)
            .accessibilityValue(currentLabel)
            .accessibilityHint(L10n.Composer.a11yShowsChoices)
            .accessibilityIdentifier("select-\(id)")
            if isOpen {
                VStack(spacing: 0) {
                    ForEach(options.indices, id: \.self) { index in
                        let option = options[index]
                        Button {
                            choose(option.0)
                            withAnimation(Motion.small(reduced: reduced)) { open = nil }
                        } label: {
                            HStack {
                                Text(option.1)
                                    .font(.lexend(15))
                                    .foregroundStyle(option.0 == value ? theme.accent : theme.ink)
                                Spacer(minLength: 8)
                                if option.0 == value {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundStyle(theme.accent)
                                }
                            }
                            .padding(.horizontal, 16)
                            .frame(minHeight: 44)
                            .background(option.0 == value ? theme.accentSoft : Color.clear)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.pressableFlat)
                        .accessibilityLabel(option.1)
                        .accessibilityAddTraits(option.0 == value ? .isSelected : [])
                        .accessibilityIdentifier("option-\(id)-\(option.1)")
                    }
                }
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.surface))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
                .transition(.opacity)
            }
        }
    }
}
