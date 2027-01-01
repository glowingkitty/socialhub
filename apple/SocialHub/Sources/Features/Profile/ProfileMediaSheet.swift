// Own profile (owner request, 30 Nov 2026): tapping your profile picture or your background opens
// the viewer with private and public tabs. Picture controls sit over the full-window image.
// The slots share the crop, prepare and check pipeline used during signup and in Edit profile:
// Replace and Reposition open the crop editor over the full-window picture (docs/specs/
// profile-images.md "Crop before upload"), and full screen shows exactly the crop the circle and
// the header show (`CroppedProfileMedia` for backgrounds saved whole before 5 Dec 2026).
//
// Pictures also have a Past tab (docs/specs/profile-picture-history.md): each past picture with
// its visibility, its likes and Delete (OwnPastPicturesView); the current ones show their likes
// ("Liked by").
//
// Web counterparts: frontend/src/lib/components/ProfileMediaSheet.tsx, ProfileMediaSheet.css,
// frontend/src/lib/pages/ProfilePage.tsx (mediaSheet), ProfilePictureCarousel.tsx, PictureLikes.tsx
import PhotosUI
import SwiftUI
import SocialHubKit

/// The live sheet: slots wired to the session's pickers.
struct ProfileMediaSheet: View {
    @Environment(AppModel.self) private var model
    let kind: ProfileMediaKind
    let live: LiveSession
    var origin: CGRect?
    let close: () -> Void

    @State private var audience: ProfileImageKind = .private
    @State private var editingBackground = false
    @State private var showBackgroundControls = false
    /// The Past tab of the picture sheet (profile-picture-history.md).
    @State private var past = false
    /// All own pictures (`profile_pictures` "me") and the past ones the Past tab swipes through.
    @State private var pictures: [ProfilePicture] = []
    @State private var pastCarousel = ProfilePictureCarousel(pictures: [])
    @State private var likedBy: [ProfilePictureLike]?
    @State private var likedByOpen = false
    private var background: ProfileBackground? { live.currentBackground(audience == .private ? .private : .public) }
    /// Profile pictures and backgrounds carry no AI label (owner, 19 Dec 2026; web
    /// ProfileMediaSheet): no outside service looks at them.
    private var ai: Bool { false }

    var body: some View {
        FullProfileMediaViewer(title: kind.title, picture: kind == .picture || (background != nil && !showBackgroundControls),
                               ai: ai, origin: origin, close: close) {
            if kind == .picture, past {
                OwnPastPicturesView(live: live, carousel: $pastCarousel, tabs: AnyView(tabs), openLikes: openLikes)
            } else if kind == .picture {
                Group {
                    if audience == .private, model.lockdownOn {
                        DrawnPictureSlot(live: live)
                    } else {
                        ProfilePictureSlot(kind: audience, live: live, previewSize: 280)
                    }
                }
                    .id(audience)
                    .overlay(alignment: .top) {
                        ProfilePictureControls(top: true) {
                            tabs
                            if let current = pictures.first(where: { $0.current && $0.kind == audience }) {
                                PictureLikesCount(likes: current.likes) { openLikes(current) }
                            }
                        }
                    }
            } else if let background, !showBackgroundControls {
                FullscreenProfilePicture { _ in CroppedProfileMedia(path: background.header, shape: .header, point: background.crop.header) }
                    .id(background.header)
                    .overlay(alignment: .top) { ProfilePictureControls(top: true) { tabs } }
                    .overlay(alignment: .bottom) {
                        ProfilePictureControls { ProfileButton(title: L10n.Profile.editBackground, kind: .outline) { showBackgroundControls = true } }
                    }
            } else {
                tabs
                LiveProfileBackgroundPicker(kind: audience == .private ? .private : .public, live: live, compact: true) {
                    editingBackground = $0
                }
                .id(audience)
                if background != nil {
                    ProfileButton(title: L10n.Profile.viewFullBackground, kind: .outline) { showBackgroundControls = false }
                }
            }
        }
        .id(kind == .background && background != nil && !showBackgroundControls)
        .simultaneousGesture(DragGesture(minimumDistance: 40).onEnded { drag in
            // The Past tab swipes through the past pictures instead.
            guard !editingBackground, !past, abs(drag.translation.width) > abs(drag.translation.height) * 1.5 else { return }
            audience = drag.translation.width < 0 ? .public : .private
        })
        .overlay {
            if likedByOpen {
                PictureLikedByPanel(likes: likedBy) { likedByOpen = false }
                    .transition(.opacity)
            }
        }
        .task(id: ownPicturesKey) { await loadPictures() }
    }

    /// Changes when a current picture is set, repositioned or removed (the list is read again).
    private var ownPicturesKey: String {
        "\(kind.rawValue)|\(live.ownProfileImages[.private]?.path ?? "")|\(live.ownProfileImages[.public]?.path ?? "")"
    }

    private func loadPictures() async {
        guard kind == .picture, let list = try? await live.profilePictures(of: "me") else { return }
        pictures = list
        pastCarousel.replace(list.filter(\.past))
    }

    /// The owner's count opens "Liked by" (owner only).
    private func openLikes(_ picture: ProfilePicture) {
        Haptics.tap()
        likedBy = nil
        withAnimation(Motion.fade) { likedByOpen = true }
        Task { @MainActor in
            likedBy = (try? await live.profilePictureLikes(picture.id)) ?? []
        }
    }

    private var tabs: some View {
        HStack(spacing: 16) {
            ProfileButton(title: L10n.Profile.audiencePrivateShort, kind: !past && audience == .private ? .primary : .outline, identifier: "profile-media-private") {
                audience = .private
                past = false
            }
            .accessibilityAddTraits(!past && audience == .private ? .isSelected : [])
            ProfileButton(title: L10n.Profile.audiencePublicShort, kind: !past && audience == .public ? .primary : .outline, identifier: "profile-media-public") {
                audience = .public
                past = false
            }
            .accessibilityAddTraits(!past && audience == .public ? .isSelected : [])
            // Past pictures (profile-picture-history.md): with the count, while there are any.
            if kind == .picture, past || pastCarousel.count > 0 {
                ProfileButton(title: ProfilePictureCopy.pastTab(pastCarousel.count), kind: past ? .primary : .outline,
                              identifier: "profile-media-past") {
                    past = true
                }
                .accessibilityAddTraits(past ? .isSelected : [])
            }
        }
    }
}

/// The sheet around two slots: bottom sheet on iPhone, centred card on iPad and Mac.
struct ProfileMediaSheetFrame<Slots: View>: View {
    @Environment(\.theme) private var theme
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif
    let kind: ProfileMediaKind
    let close: () -> Void
    @ViewBuilder var slots: () -> Slots

    private var compact: Bool {
        #if os(iOS)
        sizeClass == .compact
        #else
        false
        #endif
    }

    var body: some View {
        Group {
            if compact {
                PostSheet(label: kind.title, closeLabel: kind.closeLabel, identifier: "profile-media-sheet",
                          titleIdentifier: "profile-media-title", close: close) { content }
            } else {
                PostsDialog(label: kind.title, closeLabel: kind.closeLabel, identifier: "profile-media-sheet", padding: 18,
                            maxWidth: kind == .background ? 820 : 520, close: close) { content }
            }
        }
        #if os(macOS)
        .onExitCommand(perform: close)
        #endif
        .onKeyPress(.escape) { close(); return .handled }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 14) {
            // On iPhone the sheet's own header carries the title.
            if !compact {
                Text(kind.title)
                    .font(.lexend(18.4, .bold))
                    .foregroundStyle(theme.ink)
                    .padding(.trailing, 40)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("profile-media-title")
            }
            if kind == .background && compact {
                // Backgrounds stack on phones (web: one column below 760 px).
                VStack(spacing: 12) { slots() }
            } else {
                HStack(alignment: .top, spacing: 12) { slots() }
            }
        }
        .accessibilityIdentifier("profile-media-\(kind.rawValue)")
    }
}

/// A picture slot wired to the live session; follows changes made in Edit profile.
private struct ProfilePictureSlot: View {
    @State private var picker: ProfileImagePickerModel
    let live: LiveSession
    let previewSize: CGFloat

    init(kind: ProfileImageKind, live: LiveSession, previewSize: CGFloat = 120) {
        _picker = State(initialValue: ProfileImagePickerModel(kind: kind, backend: live, validate: { try ProfileImageProcessing.validate($0) },
                                                              initialCrop: ProfileImageProcessing.suggestFaceCrop,
                                                              prepare: { try await ProfileImageProcessing.preparePicture($0, crop: $1) },
            prepareAnnotated: { try await ProfileImageProcessing.preparePicture($0, crop: $1, strokes: $2) }))
        self.live = live
        self.previewSize = previewSize
    }

    var body: some View {
        ProfilePictureSlotView(kind: picker.kind, state: picker.state,
                               onChoose: { load in Task { await picker.choose(load) } },
                               onSave: { point, strokes in Task { await picker.save(point, strokes: strokes) } },
                               onRemove: { Task { await picker.remove() } },
                               onCancel: { picker.reset() },
                               onReposition: { Task { await picker.reposition() } }, previewSize: previewSize, live: live)
            .onChange(of: live.ownProfileImages[picker.kind]) { _, _ in
                if picker.state == .empty || picker.state.isDone { picker.reset() }
            }
            .onDisappear { picker.discardPreviews() }
    }
}

/// One profile picture slot (web `PictureSlot`): audience, round preview (full window: the
/// picture, or the crop editor while cropping), status, Replace/Add (system photo picker),
/// Reposition, "Use this photo"/"Save position" and "Cancel" while cropping, Remove.
struct ProfilePictureSlotView: View {
    @Environment(\.theme) private var theme
    @Environment(\.profilePictureFlight) private var flight
    let kind: ProfileImageKind
    let state: ProfileImagePickerState
    let onChoose: (@escaping @Sendable () async throws -> Data) -> Void
    /// The crop while cropping; nil for "Try again".
    let onSave: (CropPoint?, [InkStroke]) -> Void
    let onRemove: () -> Void
    let onCancel: () -> Void
    var onReposition: (() -> Void)? = nil
    var previewSize: CGFloat = 120
    /// Loads the saved picture's large size for full screen (docs/specs/profile-images.md "Sizes").
    var live: LiveSession?
    @State private var item: PhotosPickerItem?
    @State private var strokes: [InkStroke] = []
    @State private var point: CropPoint = .center

    private var errorColor: Color { theme.isDark ? .hex(0xff9d8f) : .hex(0xa52a2a) }

    var body: some View {
        Group {
            if flight != nil, state.cropping, let preview = state.preview {
                // Web `.av-crop`: the editor between the tabs and the controls.
                ProfileCropEditor(path: preview, shape: .picture, point: $point,
                                  label: ProfileCrop.label(.picture, kind: kind), zoomLabel: ProfileCrop.zoomLabel(.picture, kind: kind),
                                  annotation: kind == .public ? $strokes : nil)
                    .padding(.horizontal, 12)
                    .padding(.top, 132)
                    .padding(.bottom, 176)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay(alignment: .bottom) {
                        ProfilePictureControls {
                            Text(ProfileBackgroundCopy.audience(kind)).font(.lexend(14, .semibold))
                            status
                            actions
                        }
                    }
            } else if flight != nil {
                FullscreenProfilePicture(hasPicture: state.preview != nil) { expanded in
                    if let preview = state.preview {
                        SizedProfileImageFill(live: live, person: "me", shown: preview, size: .large,
                                              contentMode: expanded ? .fit : .fill)
                            .opacity(state.step == "checking" ? 0.55 : 1)
                            .accessibilityLabel(ProfileImageCopy.alt(kind))
                            .accessibilityAddTraits(.isImage)
                    } else {
                        PersonGlyphShape().fill(.white).frame(width: 132, height: 132).accessibilityHidden(true)
                    }
                }
                .overlay {
                    if state.step == "checking" { PickerSpinner().frame(width: 72, height: 72) }
                }
                .overlay(alignment: .bottom) {
                    ProfilePictureControls {
                        Text(ProfileBackgroundCopy.audience(kind)).font(.lexend(14, .semibold))
                        status
                        actions
                    }
                }
            } else {
                slot
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(ProfileBackgroundCopy.audience(kind))
        .accessibilityValue(state.step)
        .accessibilityIdentifier("profile-media-picture-\(kind.rawValue)")
        .onChange(of: state.preview) { _, _ in strokes = [] }
        .onChange(of: state.cropPoint, initial: true) { _, next in if let next { point = next } }
        .onChange(of: item) { _, picked in
            guard let picked else { return }
            item = nil
            onChoose {
                guard let data = try await picked.loadTransferable(type: Data.self) else { throw ProfilePhotoError.unreadable }
                return data
            }
        }
    }

    private var slot: some View {
        VStack(spacing: 8) {
            Text(ProfileBackgroundCopy.audience(kind))
                .font(.lexend(13.1, .semibold))
                .foregroundStyle(theme.ink)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if state.cropping, let preview = state.preview {
                ProfileCropEditor(path: preview, shape: .picture, point: $point,
                                  label: ProfileCrop.label(.picture, kind: kind), zoomLabel: ProfileCrop.zoomLabel(.picture, kind: kind),
                                  annotation: kind == .public ? $strokes : nil)
            } else {
                avatar
            }
            status
            actions
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .top)
        .background(RoundedRectangle(cornerRadius: 23, style: .continuous).fill(theme.surfaceSoft))
    }

    @ViewBuilder private var status: some View {
        let message = ProfileMediaKind.pictureStatus(state)
        if !message.isEmpty {
            Text(message)
                .font(.lexend(13.1, .medium))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("profile-media-status-\(kind.rawValue)")
                .onAppear { AccessibilityNotification.Announcement(message).post() }
        }
        if let reason = state.rejection {
            Text(reason.text)
                .font(.lexend(12.8))
                .foregroundStyle(errorColor)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("profile-media-error-\(kind.rawValue)")
                .onAppear { AccessibilityNotification.Announcement(reason.text).post() }
        }
    }

    private var avatar: some View {
        ZStack(alignment: .bottomTrailing) {
            Group {
                if let preview = state.preview {
                    ProfileImageFill(path: preview)
                        .opacity(state.step == "checking" ? 0.55 : 1)
                        .accessibilityLabel(ProfileImageCopy.alt(kind))
                        .accessibilityAddTraits(.isImage)
                } else {
                    ZStack {
                        theme.surfaceStrong
                        PersonGlyphShape().fill(theme.muted).padding(26)
                    }
                    .overlay(Circle().strokeBorder(theme.muted.opacity(0.45), style: StrokeStyle(lineWidth: 2, dash: [6, 4])))
                    .accessibilityHidden(true)
                }
            }
            .frame(width: previewSize, height: previewSize)
            .clipShape(Circle())
            .shadow(color: state.preview == nil ? .clear : theme.shadow, radius: 9, x: 0, y: 5)
            if state.step == "checking" {
                PickerSpinner().frame(width: previewSize, height: previewSize)
            }
        }
        .frame(width: previewSize, height: previewSize)
    }

    private var actions: some View {
        ButtonFlow(spacing: 6, centred: true) {
            if state.showsUse {
                Button { onSave(point, strokes) } label: { SlotButton(title: state.useLabel, primary: true) }
                    .buttonStyle(.pressable)
                    .accessibilityIdentifier("profile-media-use-\(kind.rawValue)")
                Button(action: onCancel) { SlotButton(title: ProfileBackgroundCopy.cancel) }
                    .buttonStyle(.pressable)
                    .accessibilityIdentifier("profile-media-cancel-\(kind.rawValue)")
            } else {
                PhotosPicker(selection: $item, matching: .images) {
                    SlotButton(title: ProfileMediaKind.pictureChooseLabel(state), primary: state == .empty, upload: true)
                }
                .buttonStyle(.pressable)
                .disabled(state.busy)
                .opacity(state.busy ? 0.5 : 1)
                .accessibilityLabel(ProfileImageCopy.chooseAccessibility(kind))
                .accessibilityIdentifier("profile-media-choose-\(kind.rawValue)")
            }
            if state.showsReposition, let onReposition {
                Button(action: onReposition) { SlotButton(title: ProfileBackgroundCopy.reposition) }
                    .buttonStyle(.pressable)
                    .accessibilityIdentifier("profile-media-reposition-\(kind.rawValue)")
            }
            if state.showsRetry {
                Button { onSave(nil, []) } label: { SlotButton(title: ProfileImageCopy.tryAgain, primary: true) }
                    .buttonStyle(.pressable)
                    .accessibilityIdentifier("profile-media-retry-\(kind.rawValue)")
            }
            if state.isDone && kind != .private {
                Button(action: onRemove) { SlotButton(title: ProfileImageCopy.remove) }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(ProfileMediaKind.pictureRemoveAccessibility(kind))
                    .accessibilityIdentifier("profile-media-remove-\(kind.rawValue)")
            }
            if state.rejection != nil {
                Button(action: onCancel) { SlotButton(title: ProfileBackgroundCopy.cancel) }
                    .buttonStyle(.pressable)
                    .accessibilityIdentifier("profile-media-cancel-\(kind.rawValue)")
            }
        }
    }
}

/// `.pms-actions .button`: 40 pt, 14 pt side padding.
private struct SlotButton: View {
    @Environment(\.theme) private var theme
    let title: String
    var primary = false
    var upload = false

    var body: some View {
        HStack(spacing: 8) {
            if upload { UploadGlyph() }
            Text(title)
        }
            .font(.lexend(14.4, .medium))
            .foregroundStyle(primary ? theme.inverse : theme.ink)
            .lineLimit(1)
            .padding(.vertical, 9).padding(.horizontal, 14)
            .frame(minHeight: 40)
            .background(Capsule().fill(primary ? theme.accent : theme.page))
            .overlay(Capsule().strokeBorder(theme.line, lineWidth: primary ? 0 : 1))
    }
}

// MARK: Bare preview (UI tests)

/// `-SHUITest -SHProfileMediaSheetPreview <variant>`: the sheet over the page with fixed slot
/// states (pictures drawn by this code): `picture` (private saved, public empty), `pictureCropping`,
/// `pictureChecking`, `pictureRejected`, `background` (private saved, public AI labelled),
/// `backgroundCropping`.
enum ProfileMediaSheetPreview {
    static let launch: String? = {
        let arguments = ProcessInfo.processInfo.arguments
        guard arguments.contains("-SHUITest"), let index = arguments.firstIndex(of: "-SHProfileMediaSheetPreview"),
              arguments.indices.contains(index + 1) else { return nil }
        return arguments[index + 1]
    }()
}

struct ProfileMediaSheetPreviewLayer: View {
    @Environment(\.theme) private var theme
    let variant: String
    @State private var action = ""
    @State private var open = true

    var body: some View {
        ZStack {
            theme.page.ignoresSafeArea()
            if open {
                ProfileMediaSheetFrame(kind: variant.hasPrefix("background") ? .background : .picture, close: { open = false; action = "close" }) {
                    slots
                }
            }
            Text(action)
                .font(.lexend(1))
                .opacity(0.01)
                .accessibilityIdentifier("preview-action")
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        }
        .accessibilityElement(children: .contain) // else this name hides the one of `preview-action`
        .accessibilityIdentifier("profile-media-preview")
    }

    @ViewBuilder private var slots: some View {
        let portrait = ProfileImagePreviewPictures.portrait
        let landscape = ProfileImagePreviewPictures.landscape
        let choose: (@escaping @Sendable () async throws -> Data) -> Void = { _ in action = "choose" }
        switch variant {
        case "background", "backgroundCropping":
            ProfileBackgroundPickerView(kind: .private,
                                        state: variant == "background"
                                            ? .done(preview: landscape, card: landscape, crop: ProfileBackgroundPreviews.moved, ai: false)
                                            : .cropping(preview: landscape, point: .center, fresh: true),
                                        compact: true, onChoose: choose,
                                        onSave: { point, _ in action = "save:\(ProfileCrop.describe(point))" }, onReposition: { action = "reposition" },
                                        onRemove: { action = "remove" }, onCancel: { action = "cancel" })
            ProfileBackgroundPickerView(kind: .public, state: .done(preview: landscape, card: landscape, crop: .default, ai: true),
                                        compact: true, onChoose: choose, onSave: { _, _ in action = "save" },
                                        onReposition: { action = "reposition" }, onRemove: { action = "remove" },
                                        onCancel: { action = "cancel" })
        default:
            ProfilePictureSlotView(kind: .private,
                                   state: variant == "pictureChecking" ? .checking(preview: portrait)
                                       : variant == "pictureRejected" ? .rejected(preview: portrait, reason: .noFace)
                                       : variant == "pictureCropping" ? .cropping(preview: landscape, point: .center, fresh: true)
                                       : .done(preview: portrait, ai: false),
                                   onChoose: choose, onSave: { point, _ in action = point.map { "save:\(ProfileCrop.describe($0))" } ?? "retry" },
                                   onRemove: { action = "remove" }, onCancel: { action = "cancel" }, onReposition: { action = "reposition" })
            ProfilePictureSlotView(kind: .public, state: .empty, onChoose: choose, onSave: { _, _ in action = "save" },
                                   onRemove: { action = "remove" }, onCancel: { action = "cancel" })
        }
    }
}
