// Profile images (signed-up accounts only): the picker for one image (round preview on the
// left; title, status, rejection, actions and note on the right), the signup steps right after
// a NEW signup ("Introduce yourself": the required private name with the required private photo,
// then the optional "Add a public photo"), the account's Edit profile sheet with the username,
// the private name (PrivateNameViews.swift) and both pickers, and the views that draw a stored picture
// by its "profile-image:<key>" path (avatars crop it to a circle). Photos come from the system
// photo picker (an allowed native-only difference: the OS owns that flow), cropped to a square in
// `ProfileCropEditor` (ProfileCropViews.swift; docs/specs/profile-images.md "Crop before upload")
// and only the crop is prepared on this device (ProfileImageProcessing.swift) before the one
// server check. Reposition opens the same editor on the saved picture's large size. Guests keep the
// username sheet and never see these controls.
//
// Bare-preview states (UI tests): `-SHUITest -SHProfileHeaderPreview <variant>` (private media
// loading), `-SHUITest -SHProfileImagePreview <variant>` and
// `-SHProfilePhotosStepPreview <variant>` show the component alone, with the variants of the
// web's ProfileImagePicker.preview.ts and ProfilePhotosStep.preview.ts (pictures drawn by this
// code like the web's profile-image-preview.ts SVGs, never photos).
//
// Web counterparts: frontend/src/lib/components/ProfileImagePicker.tsx, ProfileImagePicker.css,
// ProfileImagePicker.preview.ts, ProfilePhotosStep.tsx, ProfilePhotosStep.css, ProfilePhotosStep.preview.ts,
// ProfileImagesEditor.tsx, profile-image-preview.ts, frontend/src/lib/profile-images.ts,
// frontend/src/lib/pages/ProfilePage.tsx (Edit profile sheet; PublicProfileForm.tsx in it), frontend/src/lib/backend/AccountGate.tsx
// (SignupPhotos)
// Edit profile also holds the interests editor: frontend/src/lib/components/InterestsEditor.tsx.
import CoreGraphics
import ImageIO
import PhotosUI
import SwiftUI
import SocialHubKit
import UniformTypeIdentifiers

// MARK: Stored pictures

/// Decoded avatar squares by path and pixel size (the thumbs are small; decoding is quick).
@MainActor
enum ProfileImageCache {
    private static let cache = NSCache<NSString, CGImage>()

    static func image(_ path: String, pixels: Int, cropped: Bool) -> CGImage? {
        let key = "\(path)@\(pixels):\(cropped)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        guard let data = ProfileImageStore.shared.data(path) else { return nil }
        let decoded = cropped ? ProfileImageProcessing.avatar(data, pixels: pixels)
            : ProfileImageProcessing.whole(data, pixels: pixels)
        guard let image = decoded else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }
}

/// Fills its frame with a stored profile picture (aspect fill), else the placeholder tint. Full
/// screen (`.fit`) shows the same centred square the circle shows: new pictures are that square
/// already, older ones stored whole are cut to it (docs/specs/profile-images.md "Crop before upload").
struct ProfileImageFill: View {
    @Environment(\.theme) private var theme
    @Environment(\.displayScale) private var displayScale
    let path: String
    var contentMode: ContentMode = .fill
    /// How much larger than its frame the picture is drawn (a `scaleEffect` around it), so it is
    /// decoded at its drawn size: the People card's portrait rests at ×2.04 (1 / 0.49). Without it
    /// the card decoded at half its drawn size and looked blocky (owner report, 7 Dec 2026).
    var sharpness: CGFloat = 1

    var body: some View {
        GeometryReader { proxy in
            let pixels = Int((max(proxy.size.width, proxy.size.height) * displayScale * max(1, sharpness)).rounded(.up))
            if ProfileImageStore.isLoading(path) {
                PrivateMediaLoadingFill()
            } else if let image = ProfileImageCache.image(path, pixels: max(1, pixels), cropped: true) {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .clipped()
            } else {
                theme.surfaceStrong
            }
        }
    }
}

/// A stored picture at the size its place needs (docs/specs/profile-images.md "Sizes"; web
/// `useAvatarSrc`): `shown` is the small size every person carries and stays until the bigger
/// one is loaded once (cached by the session). Demo and drawn pictures keep `shown`.
struct SizedProfileImageFill: View {
    let live: LiveSession?
    /// "me" or the person's id ("acct:<id>").
    let person: String
    let shown: String
    let size: ProfileImageSize
    var contentMode: ContentMode = .fill
    /// See `ProfileImageFill.sharpness`.
    var sharpness: CGFloat = 1
    @State private var loaded: [String: String] = [:]

    private var key: String { "\(person)|\(shown)|\(size.rawValue)" }

    var body: some View {
        ProfileImageFill(path: loaded[key] ?? shown, contentMode: contentMode, sharpness: sharpness)
            .task(id: key) {
                guard let live, size != .small, ProfileImageStore.isPath(shown),
                      let path = await live.profileImagePath(person: person, shown: shown, size: size) else { return }
                loaded = [key: path]
            }
    }
}

// MARK: Picker

/// `.pip-actions .button`: 40pt tall, 9/16 padding; primary (accent) or outline.
private struct PickerButton: View {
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
            .padding(.vertical, 9).padding(.horizontal, 16)
            .frame(minHeight: 40)
            .background(Capsule().fill(primary ? theme.accent : theme.page))
            .overlay(Capsule().strokeBorder(theme.line, lineWidth: primary ? 0 : 1))
            .shadow(color: theme.buttonShadow, radius: 1, x: 0, y: 2)
    }
}

/// The spinner over the preview while the photo is checked (`.pip-spinner`, inset 30 of 96).
struct PickerSpinner: View {
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    @State private var turning = false

    var body: some View {
        ZStack {
            Circle().stroke(theme.surface.opacity(0.7), lineWidth: 4)
            Circle().trim(from: 0, to: 0.25).stroke(theme.ink, style: StrokeStyle(lineWidth: 4, lineCap: .butt))
                .rotationEffect(.degrees(turning ? 360 : 0))
        }
        .frame(width: 36, height: 36)
        .onAppear {
            withAnimation(.linear(duration: reduced ? 2.4 : 0.9).repeatForever(autoreverses: false)) { turning = true }
        }
        .accessibilityHidden(true)
    }
}

/// One profile image (private or public): choose a photo (system photo picker), crop it to a
/// square (the circle shows what the picture will show; one column while cropping), check and
/// save it once ("Use this photo"), then reposition, change or remove it. Rejections are shown
/// inline; the guidelines refusal links to the Community Guidelines.
struct ProfileImagePickerView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let kind: ProfileImageKind
    let state: ProfileImagePickerState
    /// Signup: a short line on why the photo helps (hidden in Edit profile).
    var intro = false
    let onChoose: (@escaping @Sendable () async throws -> Data) -> Void
    /// "Use this photo" / "Save position" with the crop; "Try again" with nil (the same crop).
    let onSave: (CropPoint?, [InkStroke]) -> Void
    let onRemove: () -> Void
    var onReposition: (() -> Void)? = nil
    var onCancel: (() -> Void)? = nil
    @State private var item: PhotosPickerItem?
    @State private var strokes: [InkStroke] = []
    @State private var point: CropPoint = .center

    private var errorColor: Color { theme.isDark ? .hex(0xff9d8f) : .hex(0xa52a2a) }

    var body: some View {
        Group {
            if state.cropping, let preview = state.preview { cropping(preview) } else { picker }
        }
        .onChange(of: state.preview) { _, _ in strokes = [] }
        .onChange(of: state.cropPoint, initial: true) { _, next in if let next { point = next } }
    }

    /// While cropping (web `.pip-crop`): one column with the editor, the status and the actions.
    private func cropping(_ preview: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(ProfileImageCopy.title(kind))
                .font(.lexend(16, .semibold))
                .foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
            ProfileCropEditor(path: preview, shape: .picture, point: $point,
                              label: ProfileCrop.label(.picture, kind: kind), zoomLabel: ProfileCrop.zoomLabel(.picture, kind: kind),
                                  annotation: kind == .public ? $strokes : nil)
            Text(state.statusText)
                .font(.lexend(13.6, .medium))
                .foregroundStyle(theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("profile-image-status-\(kind.rawValue)")
            FlowRow(spacing: 8) {
                Button { onSave(point, strokes) } label: { PickerButton(title: state.useLabel, primary: true) }
                    .buttonStyle(.pressable)
                    .accessibilityIdentifier("profile-image-use-\(kind.rawValue)")
                if let onCancel {
                    Button(action: onCancel) { PickerButton(title: ProfileBackgroundCopy.cancel) }
                        .buttonStyle(.pressable)
                        .accessibilityIdentifier("profile-image-cancel-\(kind.rawValue)")
                }
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 23, style: .continuous).fill(theme.surfaceSoft))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(ProfileImageCopy.title(kind))
        .accessibilityValue(state.step)
        .accessibilityIdentifier("profile-image-picker-\(kind.rawValue)")
    }

    private var picker: some View {
        HStack(alignment: .top, spacing: 16) {
            avatar
            VStack(alignment: .leading, spacing: 8) {
                Text(ProfileImageCopy.title(kind))
                    .font(.lexend(16, .semibold))
                    .foregroundStyle(theme.ink)
                    .accessibilityAddTraits(.isHeader)
                if intro {
                    Text(ProfileImageCopy.intro(kind))
                        .font(.lexend(13.1))
                        .lineSpacing(3)
                        .foregroundStyle(theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !state.statusText.isEmpty {
                    Text(state.statusText)
                        .font(.lexend(13.6, .medium))
                        .foregroundStyle(theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("profile-image-status-\(kind.rawValue)")
                        .onAppear { AccessibilityNotification.Announcement(state.statusText).post() }
                }
                if let reason = state.rejection { rejection(reason) }
                actions
                Text(ProfileImageCopy.note(kind))
                    .font(.lexend(13.1))
                    .lineSpacing(3)
                    .foregroundStyle(theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("profile-image-note-\(kind.rawValue)")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 23, style: .continuous).fill(theme.surfaceSoft))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(ProfileImageCopy.title(kind))
        .accessibilityValue(state.step)
        .accessibilityIdentifier("profile-image-picker-\(kind.rawValue)")
        .onChange(of: item) { _, picked in
            guard let picked else { return }
            item = nil
            onChoose {
                guard let data = try await picked.loadTransferable(type: Data.self) else { throw ProfilePhotoError.unreadable }
                return data
            }
        }
    }

    private var avatar: some View {
        ZStack(alignment: .bottomTrailing) {
            Group {
                if let preview = state.preview {
                    // A 96 pt circle: the saved picture's medium size.
                    SizedProfileImageFill(live: model.guest.live, person: "me", shown: preview, size: .medium)
                        .opacity(state.step == "checking" ? 0.55 : 1)
                        .accessibilityHidden(false)
                        .accessibilityLabel(ProfileImageCopy.alt(kind))
                        .accessibilityAddTraits(.isImage)
                        .accessibilityIdentifier("profile-image-preview-\(kind.rawValue)")
                } else {
                    ZStack {
                        theme.surfaceStrong
                        PersonGlyphShape().fill(theme.muted).padding(20)
                    }
                    .accessibilityHidden(true)
                }
            }
            .frame(width: 96, height: 96)
            .clipShape(Circle())
            .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
            if state.step == "checking" {
                PickerSpinner().frame(width: 96, height: 96)
            }
            if state.showsAiLabel(for: kind) {
                AiLabel(compact: true).offset(x: 2, y: 2)
            }
        }
        .frame(width: 96, height: 96)
    }

    private func rejection(_ reason: ProfileImageRejection) -> some View {
        var text = AttributedString(reason.text)
        if reason.linksGuidelines {
            text.append(AttributedString(" "))
            var link = AttributedString(ProfileImageCopy.guidelinesLink)
            link.link = LegalLink.url(.guidelines)
            link.underlineStyle = Text.LineStyle.single
            text.append(link)
        }
        return Text(text)
            .font(.lexend(13.6))
            .lineSpacing(3)
            .foregroundStyle(errorColor)
            .tint(errorColor)
            .fixedSize(horizontal: false, vertical: true)
            .environment(\.openURL, LegalLinkRun.action(model))
            .accessibilityIdentifier("profile-image-error-\(kind.rawValue)")
            .onAppear { AccessibilityNotification.Announcement(reason.text).post() }
    }

    private var actions: some View {
        FlowRow(spacing: 8) {
            if state.showsRetry {
                Button { onSave(nil, []) } label: { PickerButton(title: ProfileImageCopy.tryAgain, primary: true) }
                    .buttonStyle(.pressable)
                    .accessibilityIdentifier("profile-image-retry-\(kind.rawValue)")
            }
            PhotosPicker(selection: $item, matching: .images) {
                PickerButton(title: state.chooseLabel, primary: state.choosePrimary, upload: true)
            }
            .buttonStyle(.pressable)
            .disabled(state.busy)
            .opacity(state.busy ? 0.45 : 1)
            .accessibilityLabel(ProfileImageCopy.chooseAccessibility(kind))
            .accessibilityIdentifier("profile-image-choose-\(kind.rawValue)")
            if state.showsReposition, let onReposition {
                Button(action: onReposition) { PickerButton(title: ProfileBackgroundCopy.reposition) }
                    .buttonStyle(.pressable)
                    .disabled(state.busy)
                    .accessibilityIdentifier("profile-image-reposition-\(kind.rawValue)")
            }
            if state.rejection != nil, let onCancel {
                Button(action: onCancel) { PickerButton(title: ProfileBackgroundCopy.cancel) }
                    .buttonStyle(.pressable)
                    .accessibilityIdentifier("profile-image-cancel-\(kind.rawValue)")
            }
            if state.showsRemove {
                if kind != .private {
                    Button(action: onRemove) { PickerButton(title: ProfileImageCopy.remove) }
                        .buttonStyle(.pressable)
                        .accessibilityLabel(ProfileImageCopy.removeAccessibility(kind))
                        .accessibilityIdentifier("profile-image-remove-\(kind.rawValue)")
                }
            }
        }
    }
}

/// Wrapping row of buttons (`flex-wrap: wrap; gap: 8px`).
private struct FlowRow: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(0, rows.count - 1))
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2), proposal: .unspecified)
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let next = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            if !row.indices.isEmpty, next > width {
                rows.append(row)
                row = Row()
            }
            row.width = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.indices.append(index)
        }
        if !row.indices.isEmpty { rows.append(row) }
        return rows
    }
}

/// A picker wired to the live session (the web's `useProfileImagePicker`).
struct LiveProfileImagePicker: View {
    @State private var picker: ProfileImagePickerModel
    var intro = false

    init(kind: ProfileImageKind, backend: ProfileImageBackend?, intro: Bool = false) {
        _picker = State(initialValue: ProfileImagePickerModel(kind: kind, backend: backend, validate: { try ProfileImageProcessing.validate($0) },
                                                              initialCrop: ProfileImageProcessing.suggestFaceCrop,
                                                              prepare: { try await ProfileImageProcessing.preparePicture($0, crop: $1) },
            prepareAnnotated: { try await ProfileImageProcessing.preparePicture($0, crop: $1, strokes: $2) }))
        self.intro = intro
    }

    var body: some View {
        ProfileImagePickerView(kind: picker.kind, state: picker.state, intro: intro,
                               onChoose: { load in Task { await picker.choose(load) } },
                               onSave: { point, strokes in Task { await picker.save(point, strokes: strokes) } },
                               onRemove: { Task { await picker.remove() } },
                               onReposition: { Task { await picker.reposition() } },
                               onCancel: { picker.reset() })
            .onDisappear { picker.discardPreviews() }
    }
}

// MARK: Signup steps

/// The private step's name field (step 1 only): the private name is required there.
struct SignupNameInput {
    var name: Binding<String>
    var error: String
    var saving: Bool
}

/// One step after signup (`.profile-photos-step`): step 1 asks for the private name (required)
/// together with the required private photo; step 2 the optional public photo.
struct ProfilePhotosStepView<PickerContent: View>: View {
    @Environment(\.theme) private var theme
    let kind: ProfileImageKind
    let state: ProfileImagePickerState
    /// Step 1's private name; nil only for the public step.
    var name: SignupNameInput?
    let onSkip: () -> Void
    let onContinue: () -> Void
    @ViewBuilder var picker: () -> PickerContent

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(ProfileImageCopy.stepProgress(kind))
                .font(.lexend(12.5, .medium))
                .kerning(0.25)
                .foregroundStyle(theme.muted)
                .accessibilityIdentifier("profile-photos-progress")
            Text(ProfileImageCopy.stepTitle(kind))
                .font(.lexend(21.6, .semibold))
                .foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("profile-photos-title")
            Text(ProfileImageCopy.stepLead(kind))
                .font(.lexend(14.7))
                .foregroundStyle(theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            if kind == .private, let name {
                PrivateNameField(text: name.name, error: name.error, disabled: name.saving,
                                 identifier: "signup-private-name", onSubmit: onContinue)
            }
            picker()
            Text(ProfileImageCopy.stepLater(kind))
                .font(.lexend(12.8))
                .foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Spacer(minLength: 0)
                if kind == .private {
                    let saving = name?.saving ?? false
                    ProfileButton(title: saving ? PrivateName.saving : ProfileImageCopy.next(kind), kind: .primary,
                                  identifier: "profile-photos-continue", action: onContinue)
                        .disabled(!state.isDone || saving)
                        .opacity(!state.isDone || saving ? 0.45 : 1)
                } else if state.isDone {
                    ProfileButton(title: ProfileImageCopy.next(kind), kind: .primary, identifier: "profile-photos-continue", action: onContinue)
                } else {
                    ProfileButton(title: ProfileImageCopy.skip, kind: .outline, identifier: "profile-photos-skip", action: onSkip)
                        .disabled(state.busy)
                        .opacity(state.busy ? 0.45 : 1)
                }
            }
            .padding(.top, 4)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("profile-photos-step")
    }
}

/// The live step: its own picker model per kind (`.id(kind)` starts each step fresh). Step 1
/// saves the private name through the core before moving on (web AccountGate `SignupPhotoStep`).
private struct LiveSignupPhotoStep: View {
    @State private var picker: ProfileImagePickerModel
    @State private var name = ""
    @State private var nameError = ""
    @State private var saving = false
    let live: LiveSession
    let onNext: () -> Void

    init(kind: ProfileImageKind, live: LiveSession, onNext: @escaping () -> Void) {
        _picker = State(initialValue: ProfileImagePickerModel(kind: kind, backend: live, validate: { try ProfileImageProcessing.validate($0) },
                                                              initialCrop: ProfileImageProcessing.suggestFaceCrop,
                                                              prepare: { try await ProfileImageProcessing.preparePicture($0, crop: $1) },
            prepareAnnotated: { try await ProfileImageProcessing.preparePicture($0, crop: $1, strokes: $2) }))
        self.live = live
        self.onNext = onNext
        // The private name entered as a guest is kept (already in the private profile), editable.
        _name = State(initialValue: live.name)
    }

    var body: some View {
        ProfilePhotosStepView(kind: picker.kind, state: picker.state,
                              name: picker.kind == .private
                                ? SignupNameInput(name: Binding(get: { name }, set: { name = $0; nameError = "" }),
                                                  error: nameError, saving: saving)
                                : nil,
                              onSkip: onNext, onContinue: picker.kind == .private ? saveName : onNext) {
            ProfileImagePickerView(kind: picker.kind, state: picker.state,
                                   onChoose: { load in Task { await picker.choose(load) } },
                                   onSave: { point, strokes in Task { await picker.save(point, strokes: strokes) } },
                                   onRemove: { Task { await picker.remove() } },
                                   onReposition: { Task { await picker.reposition() } },
                                   onCancel: { picker.reset() })
        }
        .onDisappear { picker.discardPreviews() }
    }

    private func saveName() {
        guard !saving, picker.state.isDone else { return }
        let problem = PrivateName.problem(name, required: true)
        guard problem.isEmpty else { nameError = problem; return }
        saving = true
        Task {
            do {
                try await live.setPrivateName(name)
                saving = false
                onNext()
            } catch {
                saving = false
                nameError = CoreErrors.message(error)
            }
        }
    }
}

/// After a NEW signup (not a login): the private, then the public photo step, in the compact
/// sheet (web AccountGate `SignupPhotos`).
struct SignupPhotosSheet: View {
    @Environment(\.reducedMotion) private var reduced
    let live: LiveSession
    let step: ProfileImageKind

    var body: some View {
        CompactSheet(label: ProfileImageCopy.stepTitle(step), maxWidth: 480, onClose: { if step != .private { live.signupPhotoStep = nil } }) {
            LiveSignupPhotoStep(kind: step, live: live, onNext: {
                withAnimation(Motion.fade) { live.nextSignupPhotoStep() }
            })
            .id(step)
        }
        .accessibilityIdentifier("profile-photos-sheet")
    }
}

// MARK: Edit profile (accounts)

/// An account's "Edit profile": change or remove the private and the public photo and the
/// private and public background (web ProfilePage Edit profile sheet).
struct ProfileImagesSheet: View {
    @Environment(\.theme) private var theme
    let live: LiveSession
    let close: () -> Void

    var body: some View {
        CompactSheet(label: ProfileImageCopy.editTitle, maxWidth: 520, onClose: close) {
            HStack(alignment: .top) {
                Text(ProfileImageCopy.editTitle)
                    .font(.lexend(20, .bold))
                    .foregroundStyle(theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Button(action: close) {
                    Text("×")
                        .font(.lexend(20.8))
                        .foregroundStyle(theme.ink)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(theme.surfaceSoft))
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(ProfileImageCopy.editClose)
                .accessibilityIdentifier("profile-images-close")
            }
            Text(ProfileImageCopy.editLead)
                .font(.lexend(14.4))
                .foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            // The username next to the private name (web ProfilePage `OwnNamesEditor`).
            LiveProfileNamesForm(live: live)
            // The public display name and city (docs/specs/message-requests.md; web PublicProfileForm).
            PublicProfileFormView(live: live)
            VStack(spacing: 12) {
                LiveProfileImagePicker(kind: .private, backend: live)
                LiveProfileImagePicker(kind: .public, backend: live)
            }
            // The private and public background (ProfileBackgroundViews.swift; web ProfileBackgroundsEditor).
            ProfileBackgroundsEditor(live: live)
            // Your interests: public ones on your profile, private ones end-to-end encrypted.
            InterestsEditorView()
                .padding(.top, 8)
        }
        .accessibilityIdentifier("profile-images-sheet")
    }
}

// MARK: Bare previews (UI tests)

/// The pictures of the web's profile-image-preview.ts (simple drawings made by this code).
enum ProfileImagePreviewPictures {
    /// Head and shoulders on a blue background (portrait 480×600).
    static let portrait: String = register(name: "preview-portrait") { context in
        context.setFillColor(CGColor(srgbRed: 90 / 255, green: 150 / 255, blue: 210 / 255, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 480, height: 600))
        let body = CGMutablePath()
        body.move(to: CGPoint(x: 60, y: 600))
        body.addCurve(to: CGPoint(x: 240, y: 400), control1: CGPoint(x: 70, y: 470), control2: CGPoint(x: 150, y: 400))
        body.addCurve(to: CGPoint(x: 420, y: 600), control1: CGPoint(x: 330, y: 400), control2: CGPoint(x: 410, y: 470))
        body.closeSubpath()
        fill(context, body, 0x3b4a6b)
        fill(context, CGPath(ellipseIn: CGRect(x: 140, y: 150, width: 200, height: 240), transform: nil), 0xe0ac69)
        let hair = CGMutablePath()
        hair.move(to: CGPoint(x: 140, y: 250))
        hair.addCurve(to: CGPoint(x: 240, y: 120), control1: CGPoint(x: 140, y: 160), control2: CGPoint(x: 190, y: 120))
        hair.addCurve(to: CGPoint(x: 340, y: 250), control1: CGPoint(x: 290, y: 120), control2: CGPoint(x: 340, y: 160))
        hair.addCurve(to: CGPoint(x: 240, y: 190), control1: CGPoint(x: 310, y: 200), control2: CGPoint(x: 270, y: 190))
        hair.addCurve(to: CGPoint(x: 140, y: 250), control1: CGPoint(x: 210, y: 190), control2: CGPoint(x: 170, y: 200))
        hair.closeSubpath()
        fill(context, hair, 0x5a3b28)
    }

    /// Hills under an evening sky (480×600).
    static let landscape: String = register(name: "preview-landscape") { context in
        context.setFillColor(color(0xf2b880))
        context.fill(CGRect(x: 0, y: 0, width: 480, height: 600))
        fill(context, CGPath(ellipseIn: CGRect(x: 270, y: 170, width: 120, height: 120), transform: nil), 0xfff1c9)
        let far = CGMutablePath()
        far.move(to: CGPoint(x: 0, y: 380))
        far.addCurve(to: CGPoint(x: 250, y: 350), control1: CGPoint(x: 90, y: 320), control2: CGPoint(x: 170, y: 310))
        far.addCurve(to: CGPoint(x: 480, y: 350), control1: CGPoint(x: 330, y: 390), control2: CGPoint(x: 400, y: 390))
        far.addLine(to: CGPoint(x: 480, y: 600))
        far.addLine(to: CGPoint(x: 0, y: 600))
        far.closeSubpath()
        fill(context, far, 0x6f8f5a)
        let near = CGMutablePath()
        near.move(to: CGPoint(x: 0, y: 460))
        near.addCurve(to: CGPoint(x: 300, y: 460), control1: CGPoint(x: 110, y: 420), control2: CGPoint(x: 220, y: 430))
        near.addCurve(to: CGPoint(x: 480, y: 460), control1: CGPoint(x: 380, y: 490), control2: CGPoint(x: 430, y: 480))
        near.addLine(to: CGPoint(x: 480, y: 600))
        near.addLine(to: CGPoint(x: 0, y: 600))
        near.closeSubpath()
        fill(context, near, 0x45663e)
    }

    private static func color(_ hex: UInt32) -> CGColor {
        CGColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
                blue: CGFloat(hex & 0xff) / 255, alpha: 1)
    }

    private static func fill(_ context: CGContext, _ path: CGPath, _ hex: UInt32) {
        context.addPath(path)
        context.setFillColor(color(hex))
        context.fillPath()
    }

    /// Draws in SVG coordinates (origin top left) and stores the JPEG under a profile-image path.
    private static func register(name: String, draw: (CGContext) -> Void) -> String {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: 480, height: 600, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return "" }
        context.translateBy(x: 0, y: 600)
        context.scaleBy(x: 1, y: -1)
        draw(context)
        guard let image = context.makeImage(),
              let jpeg = try? PostMediaProcessing.encodeJPEG(image, maxBytes: nil) else { return "" }
        return ProfileImageStore.shared.add(jpeg, name: name)
    }
}

/// The variants of the web's ProfileImagePicker.preview.ts / ProfilePhotosStep.preview.ts.
enum ProfileImagePreviews {
    static func pickerVariant(_ name: String) -> (kind: ProfileImageKind, state: ProfileImagePickerState, intro: Bool)? {
        let portrait = ProfileImagePreviewPictures.portrait
        let landscape = ProfileImagePreviewPictures.landscape
        func rejected(_ reason: ProfileImageRejection, _ kind: ProfileImageKind = .private) -> (kind: ProfileImageKind, state: ProfileImagePickerState, intro: Bool) {
            (kind, .rejected(preview: portrait, reason: reason), false)
        }
        switch name {
        case "default": return (.private, .empty, false)
        case "publicEmpty": return (.public, .empty, false)
        case "signup": return (.private, .empty, true)
        case "preparing": return (.private, .preparing, false)
        case "faceCrop": return (.private, .cropping(preview: portrait, point: CropPoint(x: 0.5, y: 0.25, zoom: 1.4), fresh: true), false)
        case "publicCropping": return (.public, .cropping(preview: landscape, point: .center, fresh: true), false)
        case "cropping": return (.private, .cropping(preview: landscape, point: .center, fresh: true), false)
        case "repositioning": return (.private, .cropping(preview: portrait, point: .center, fresh: false), false)
        case "checking": return (.private, .checking(preview: portrait), false)
        case "noFace": return rejected(.noFace)
        case "aiGenerated": return rejected(.aiGenerated)
        case "explicit": return rejected(.explicit)
        case "guidelines": return rejected(.guidelines, .public)
        case "invalid": return (.private, .rejected(preview: nil, reason: .invalid), false)
        case "notAllowed": return rejected(.notAllowed, .public)
        case "unavailable": return rejected(.unavailable)
        case "suspended": return rejected(.suspended)
        case "done": return (.private, .done(preview: portrait, ai: false), false)
        case "publicDone": return (.public, .done(preview: landscape, ai: false), false)
        case "privateDoneAi": return (.private, .done(preview: portrait, ai: true), false)
        case "publicDoneAi": return (.public, .done(preview: landscape, ai: true), false)
        default: return nil
        }
    }

    /// A step variant: kind, picker state and, for step 1, the private name, its error and
    /// whether it is saving (web ProfilePhotosStep.preview.ts).
    struct StepVariant {
        let kind: ProfileImageKind
        let state: ProfileImagePickerState
        var name = ""
        var nameError = ""
        var saving = false
    }

    static func stepVariant(_ name: String) -> StepVariant? {
        let portrait = ProfileImagePreviewPictures.portrait
        let landscape = ProfileImagePreviewPictures.landscape
        switch name {
        case "default": return StepVariant(kind: .private, state: .empty)
        case "privateNamed": return StepVariant(kind: .private, state: .empty, name: "Christopher")
        // After signing up as a guest: the name entered then is kept (web `privateFromGuest`).
        case "privateFromGuest": return StepVariant(kind: .private, state: .empty, name: "Marco")
        case "privateNameMissing": return StepVariant(kind: .private, state: .empty, nameError: PrivateName.missing)
        case "privateSaving": return StepVariant(kind: .private, state: .empty, name: "Christopher", saving: true)
        case "privateCropping": return StepVariant(kind: .private, state: .cropping(preview: portrait, point: .center, fresh: true), name: "Christopher")
        case "privateChecking": return StepVariant(kind: .private, state: .checking(preview: portrait), name: "Christopher")
        case "privateNoFace": return StepVariant(kind: .private, state: .rejected(preview: portrait, reason: .noFace))
        case "privateAi": return StepVariant(kind: .private, state: .rejected(preview: portrait, reason: .aiGenerated))
        case "privateDone": return StepVariant(kind: .private, state: .done(preview: portrait, ai: false), name: "Christopher")
        case "public": return StepVariant(kind: .public, state: .empty)
        case "publicChecking": return StepVariant(kind: .public, state: .checking(preview: landscape))
        case "publicDoneAi": return StepVariant(kind: .public, state: .done(preview: landscape, ai: true))
        default: return nil
        }
    }

    /// This launch's bare preview, if any.
    static let launch = requested()

    /// The variant asked for by the launch arguments (UI tests only).
    static func requested(_ arguments: [String] = ProcessInfo.processInfo.arguments) -> (component: String, variant: String)? {
        guard arguments.contains("-SHUITest") else { return nil }
        let components = ["-SHProfileImagePreview": "ProfileImagePicker", "-SHProfilePhotosStepPreview": "ProfilePhotosStep",
                          "-SHProfileHeaderPreview": "ProfileHeader"]
        for flag in ["-SHProfileImagePreview", "-SHProfilePhotosStepPreview", "-SHProfileHeaderPreview"] {
            if let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1), let component = components[flag] {
                return (component, arguments[index + 1])
            }
        }
        return nil
    }
}

/// The bare preview page (`/dev/preview/<Component>?chrome=0&variant=…`): the component alone,
/// centred, 24pt padding, at most 700pt wide. Actions only show which callback ran.
struct ProfileImagePreviewLayer: View {
    @Environment(\.theme) private var theme
    let component: String
    let variant: String
    @State private var action = ""
    /// Step 1's name as typed (a fixture field; the web preview only reports the change).
    @State private var typed: String?

    var body: some View {
        ZStack {
            theme.page.ignoresSafeArea()
            ScrollView {
                content
                    .frame(maxWidth: 700)
                    .padding(24)
                    .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            Text(action)
                .font(.lexend(1))
                .opacity(0.01)
                .accessibilityIdentifier("preview-action")
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        }
        .accessibilityIdentifier("profile-image-preview")
    }

    @ViewBuilder
    private var content: some View {
        let choose: (@escaping @Sendable () async throws -> Data) -> Void = { _ in action = "choose" }
        if component == "ProfileImagePicker", let preview = ProfileImagePreviews.pickerVariant(variant) {
            ProfileImagePickerView(kind: preview.kind, state: preview.state, intro: preview.intro, onChoose: choose,
                                   onSave: { point, _ in action = point.map { "save:\(ProfileCrop.describe($0))" } ?? "retry" }, onRemove: { action = "remove" },
                                   onReposition: { action = "reposition" }, onCancel: { action = "cancel" })
        } else if component == "ProfilePhotosStep", let preview = ProfileImagePreviews.stepVariant(variant) {
            let name = SignupNameInput(name: Binding(get: { typed ?? preview.name }, set: { typed = $0; action = "name:\($0)" }),
                                       error: preview.nameError, saving: preview.saving)
            ProfilePhotosStepView(kind: preview.kind, state: preview.state, name: preview.kind == .private ? name : nil,
                                  onSkip: { action = "skip" }, onContinue: { action = "continue" }) {
                ProfileImagePickerView(kind: preview.kind, state: preview.state, onChoose: choose,
                                       onSave: { point, _ in action = point.map { "save:\(ProfileCrop.describe($0))" } ?? "retry" }, onRemove: { action = "remove" },
                                       onCancel: { action = "cancel" })
            }
        } else if component == "ProfileHeader", ["ownPrivateLoading", "connectedPrivateLoading"].contains(variant) {
            // A private picture and background still on their way (web ProfileHeader.preview.ts
            // ownPrivateLoading / connectedPrivateLoading): the loading fill, never the public ones.
            let own = variant == "ownPrivateLoading"
            ProfileHeaderView(name: own ? "Marco" : "Amina", handle: own ? "@marco" : nil, photo: ProfileImageStore.loadingPath,
                              personId: own ? "me" : "acct:preview", background: .loading, badges: own) { EmptyView() }
        }
    }
}
