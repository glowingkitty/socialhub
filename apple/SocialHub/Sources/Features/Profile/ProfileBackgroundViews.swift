// Profile backgrounds (docs/specs/profile-images.md "Backgrounds", "Crop before upload"; signed-up
// accounts only):
// - `BackgroundFill`: a background filling its (already sized) box with the chosen visible area
//   (the kit's `CropPoint.frame`, the web's `cropStyle`); fixture covers of demo people draw
//   centred through `WebPhoto`. The box shows the colour behind it until the picture is decoded,
//   so nothing shifts.
// - `ProfileBackgroundPickerView`: one background (private or public): choose (system photo
//   picker), crop it to the header's shape in `ProfileCropEditor` (ProfileCropViews.swift; only
//   the crop is prepared on this device), check and save once; later reposition (the same
//   editor on the saved picture, then a new check), change or remove it. `compact` is the slot
//   of the own-profile Backgrounds sheet.
// - `ProfileBackgroundsEditor` (Edit profile, signup) and `SignupBackgroundSheet` (step 3 of 4).
//
// Bare-preview states (UI tests): `-SHUITest -SHProfileBackgroundPreview <variant>` with the
// variants of the web's ProfileBackgroundPicker.preview.ts (pictures drawn by this code).
//
// Web counterparts: frontend/src/lib/components/BackgroundImage.tsx/.css,
// ProfileCropEditor.tsx/.css, ProfileBackgroundPicker.tsx/.css, ProfileBackgroundPicker.preview.ts,
// ProfileBackgroundsEditor.tsx, frontend/src/lib/profile-backgrounds.ts,
// frontend/src/lib/backend/AccountGate.tsx (SignupBackgroundStep)
import CoreGraphics
import PhotosUI
import SwiftUI
import SocialHubKit

// MARK: Drawing

/// Decoded backgrounds by path (whole pictures; the header size is ≈2048 px; older ones ≈1600).
@MainActor
enum BackgroundImageCache {
    private static let cache: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        cache.countLimit = 24
        return cache
    }()

    static func image(_ path: String) -> CGImage? {
        let key = path as NSString
        if let hit = cache.object(forKey: key) { return hit }
        guard let data = ProfileImageStore.shared.data(path),
              let image = ProfileImageProcessing.whole(data, pixels: ProfileBackgrounds.headerEdge) else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }
}

struct ProfileBackgroundSurface: View {
    let display: ProfileBackgroundDisplay
    let isHeader: Bool
    var placeholderKey: String?

    var body: some View {
        switch display {
        case .contactPhoto(let photoId):
            ContactPhotoFill(photoId: photoId, name: "", showsInitials: false)
        case .profile(let background):
            BackgroundFill(path: isHeader ? background.header : background.card,
                           crop: isHeader ? background.crop.header : background.crop.card,
                           placeholderKey: placeholderKey)
        case .placeholder(let id):
            GeneratedProfileBackground(id: id)
        }
    }
}

/// A background filling its box (web BackgroundImage): "cover" with the chosen visible area.
/// The same deterministic rounded artwork as the web background placeholder.
struct GeneratedProfileBackground: View {
    let id: String

    var body: some View {
        Canvas { context, size in
            var seed = id.utf8.reduce(UInt32(2166136261)) { ($0 ^ UInt32($1)) &* 16777619 }
            func next(_ range: UInt32) -> Double {
                seed = seed &* 1664525 &+ 1013904223
                return Double((seed >> 8) % range)
            }
            let hue = next(360)
            let bounds = CGRect(origin: .zero, size: size)
            context.fill(Path(bounds), with: .color(Color(hue: hue / 360, saturation: 0.30, brightness: 0.82)))
            for layer in 0..<4 {
                let x = next(105) - 25
                let y = next(105) - 25
                let width = next(48) + 35
                let height = next(54) + 29
                let rect = CGRect(x: size.width * x / 100, y: size.height * y / 100,
                                  width: size.width * width / 100, height: size.height * height / 100)
                let fill = Color(hue: (hue + next(105)).truncatingRemainder(dividingBy: 360) / 360,
                                 saturation: 0.34 + Double(layer) * 0.08, brightness: 0.94 - Double(layer) * 0.09)
                context.fill(Path(ellipseIn: rect), with: .color(fill.opacity(0.78)))
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

/// Decorative; the AI label is added by the caller.
struct BackgroundFill: View {
    let path: String
    var crop: CropPoint = .center
    /// Demo media-off placeholder key ("cover/<person id>").
    var placeholderKey: String? = nil

    var body: some View {
        GeometryReader { proxy in
            if ProfileImageStore.isPath(path) {
                if let image = BackgroundImageCache.image(path) {
                    let rect = crop.frame(image: CGSize(width: image.width, height: image.height), box: proxy.size)
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .frame(width: rect.width, height: rect.height)
                        .offset(x: rect.minX, y: rect.minY)
                }
            } else if let url = URL(string: path), url.scheme == "https" || url.scheme == "http" {
                // A public background from the server (People directory cards; web BackgroundImage
                // with its crop): loaded once, then placed with the chosen visible area.
                RemoteBackground(url: url, crop: crop, box: proxy.size)
            } else {
                // A demo person's fixture cover, centred (the default crop is aspect fill).
                WebPhoto(path: path, placeholderKey: placeholderKey)
                    .frame(width: proxy.size.width, height: proxy.size.height)
            }
        }
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A public background by URL, decoded at header size and cropped like a saved one.
private struct RemoteBackground: View {
    @Environment(\.theme) private var theme
    let url: URL
    let crop: CropPoint
    let box: CGSize
    @State private var image: CGImage?

    var body: some View {
        Group {
            if let image {
                let rect = crop.frame(image: CGSize(width: image.width, height: image.height), box: box)
                Image(decorative: image, scale: 1)
                    .resizable()
                    .frame(width: rect.width, height: rect.height)
                    .offset(x: rect.minX, y: rect.minY)
            } else {
                Rectangle().fill(theme.surfaceStrong)
            }
        }
        .frame(width: box.width, height: box.height, alignment: .topLeading)
        .task(id: url) {
            guard let (data, response) = try? await URLSession.shared.data(from: url),
                  (response as? HTTPURLResponse)?.statusCode == 200 else { return }
            image = ProfileImageProcessing.whole(data, pixels: ProfileBackgrounds.headerEdge)
        }
    }
}

/// An ellipse at a fixed rect in the shape's coordinates (the header circle).
struct FixedEllipse: Shape {
    let rect: CGRect
    func path(in bounds: CGRect) -> Path { Path(ellipseIn: rect.offsetBy(dx: bounds.minX, dy: bounds.minY)) }
}

/// "Zoom" and a slim accent track (100 … 400 %).
struct ZoomSlider: View {
    @Environment(\.theme) private var theme
    @Binding var value: Double
    let label: String
    let disabled: Bool
    let identifier: String

    private var share: Double { (value - 1) / (CropPoint.maxZoom - 1) }

    var body: some View {
        HStack(spacing: 8) {
            Text(ProfileBackgroundCopy.zoom)
                .font(.lexend(12.8))
                .foregroundStyle(theme.muted)
            GeometryReader { proxy in
                let width = proxy.size.width
                let thumb = CGFloat(share) * max(0, width - 18) + 9
                ZStack(alignment: .leading) {
                    Capsule().fill(theme.line).frame(height: 4)
                    Capsule().fill(theme.accent).frame(width: thumb, height: 4)
                    Circle().fill(theme.accent).frame(width: 18, height: 18)
                        .shadow(color: theme.shadow, radius: 2, x: 0, y: 1)
                        .offset(x: thumb - 9)
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                    guard !disabled else { return }
                    let share = min(1, max(0, Double((drag.location.x - 9) / max(1, width - 18))))
                    value = ((1 + share * (CropPoint.maxZoom - 1)) * 100).rounded() / 100
                })
            }
            .frame(height: 32)
        }
        .opacity(disabled ? 0.5 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue("\(Int((value * 100).rounded())) %")
        .accessibilityAdjustableAction { direction in
            guard !disabled else { return }
            switch direction {
            case .increment: value = min(CropPoint.maxZoom, value + 0.1)
            case .decrement: value = max(1, value - 0.1)
            @unknown default: break
            }
        }
        .accessibilityIdentifier(identifier)
    }
}

// MARK: Picker

/// `.pbp-actions .button`: 40 pt, primary (accent) or outline (same look as the photo pickers).
private struct BackgroundButton: View {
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

/// One profile background (private or public): title (or, compact, its audience), the header-
/// shaped preview or the crop editor, status, rejection, actions and the note.
struct ProfileBackgroundPickerView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let kind: BackgroundKind
    let state: BackgroundPickerState
    /// The compact slot of the own-profile Backgrounds sheet: audience heading, no note.
    var compact = false
    let onChoose: (@escaping @Sendable () async throws -> Data) -> Void
    /// "Use this picture" / "Save position" with the edited crop, "Try again" with the same one.
    let onSave: (CropPoint, [InkStroke]) -> Void
    let onReposition: () -> Void
    let onRemove: () -> Void
    let onCancel: () -> Void
    @State private var item: PhotosPickerItem?
    /// The crop being edited (cropping, checking, after a rejection).
    @State private var strokes: [InkStroke] = []
    @State private var point: CropPoint?

    private var errorColor: Color { theme.isDark ? .hex(0xff9d8f) : .hex(0xa52a2a) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(compact ? ProfileBackgroundCopy.audience(kind) : ProfileBackgroundCopy.title(kind))
                .font(.lexend(compact ? 13.1 : 16, .semibold))
                .foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
            if state.editing, let preview = state.preview, point != nil {
                ProfileCropEditor(path: preview, shape: .header,
                                  point: Binding(get: { point ?? .center }, set: { point = $0 }),
                                  label: ProfileCrop.label(.header, kind: kind), zoomLabel: ProfileCrop.zoomLabel(.header, kind: kind),
                                  disabled: state.step != "cropping", annotation: $strokes)
            } else {
                previewBox
            }
            if !state.statusText.isEmpty {
                Text(state.statusText)
                    .font(.lexend(13.6, .medium))
                    .foregroundStyle(theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("background-status-\(kind.rawValue)")
                    .onAppear { AccessibilityNotification.Announcement(state.statusText).post() }
            }
            if let reason = state.rejection { rejection(reason) }
            actions
            if !compact {
                Text(ProfileBackgroundCopy.note(kind))
                    .font(.lexend(13.1))
                    .lineSpacing(3)
                    .foregroundStyle(theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(compact ? 12 : 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 23, style: .continuous).fill(theme.surfaceSoft))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(compact ? ProfileBackgroundCopy.audience(kind) : ProfileBackgroundCopy.title(kind))
        .accessibilityValue(state.step)
        .accessibilityIdentifier("background-picker-\(kind.rawValue)")
        .onAppear { point = state.point }
        .onChange(of: state.preview) { _, _ in strokes = [] }
        .onChange(of: state) { old, next in
            // A new crop starts from the model's point; checking and a rejection keep the edited one.
            if case .cropping = next, old.step != "cropping" || old.preview != next.preview { point = next.point }
            if next.point == nil { point = nil } else if point == nil { point = next.point }
        }
        .onChange(of: item) { _, picked in
            guard let picked else { return }
            item = nil
            onChoose {
                guard let data = try await picked.loadTransferable(type: Data.self) else { throw ProfilePhotoError.unreadable }
                return data
            }
        }
    }

    private var previewBox: some View {
        Color.clear
            .aspectRatio(ProfileHeaderCircle.editorAspect, contentMode: .fit)
            .overlay {
                if case .done(let preview, _, let saved, let ai) = state {
                    BackgroundFill(path: preview, crop: saved.header)
                        .overlay(alignment: .topTrailing) {
                            if ai { AiLabel(compact: true).padding(6) }
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(ProfileBackgroundCopy.alt(kind))
                        .accessibilityAddTraits(.isImage)
                        .accessibilityIdentifier("background-preview-\(kind.rawValue)")
                } else {
                    Text(state == .preparing ? "" : ProfileBackgroundCopy.empty)
                        .font(.lexend(13.6))
                        .foregroundStyle(theme.muted)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(theme.muted.opacity(0.45), style: StrokeStyle(lineWidth: 2, dash: [6, 4])))
                        .accessibilityIdentifier("background-empty-\(kind.rawValue)")
                }
            }
            .background(theme.accentSoft)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func rejection(_ reason: ProfileImageRejection) -> some View {
        var text = AttributedString(reason.backgroundText)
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
            .accessibilityIdentifier("background-error-\(kind.rawValue)")
            .onAppear { AccessibilityNotification.Announcement(reason.backgroundText).post() }
    }

    private var actions: some View {
        ButtonFlow(spacing: 8) {
            if case .cropping = state, let point {
                Button { onSave(point, strokes) } label: {
                    BackgroundButton(title: state.fresh ? ProfileBackgroundCopy.use : ProfileBackgroundCopy.savePosition, primary: true)
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("background-save-\(kind.rawValue)")
                Button(action: onCancel) { BackgroundButton(title: ProfileBackgroundCopy.cancel) }
                    .buttonStyle(.pressable)
                    .accessibilityIdentifier("background-cancel-\(kind.rawValue)")
            }
            if state.showsRetry, let point {
                Button { onSave(point, strokes) } label: { BackgroundButton(title: ProfileBackgroundCopy.tryAgain, primary: true) }
                    .buttonStyle(.pressable)
                    .accessibilityIdentifier("background-retry-\(kind.rawValue)")
            }
            if state.showsChoose {
                PhotosPicker(selection: $item, matching: .images) {
                    BackgroundButton(title: state.chooseLabel(compact: compact), primary: state == .empty, upload: true)
                }
                .buttonStyle(.pressable)
                .disabled(state.busy)
                .opacity(state.busy ? 0.5 : 1)
                .accessibilityLabel(ProfileBackgroundCopy.chooseAccessibility(kind))
                .accessibilityIdentifier("background-choose-\(kind.rawValue)")
            }
            if state.isDone {
                Button(action: onReposition) { BackgroundButton(title: ProfileBackgroundCopy.reposition) }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(ProfileBackgroundCopy.repositionAccessibility(kind))
                    .accessibilityIdentifier("background-reposition-\(kind.rawValue)")
                Button(action: onRemove) { BackgroundButton(title: ProfileBackgroundCopy.remove) }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(ProfileBackgroundCopy.removeAccessibility(kind))
                    .accessibilityIdentifier("background-remove-\(kind.rawValue)")
            }
            if state.rejection != nil {
                Button(action: onCancel) { BackgroundButton(title: ProfileBackgroundCopy.cancel) }
                    .buttonStyle(.pressable)
                    .accessibilityIdentifier("background-cancel-\(kind.rawValue)")
            }
        }
    }
}

/// Wrapping row of buttons (`flex-wrap: wrap; gap: 8px`); `centred` for the sheet's slots.
struct ButtonFlow: Layout {
    var spacing: CGFloat
    var centred = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(0, rows.count - 1))
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX + (centred ? max(0, (bounds.width - row.width) / 2) : 0)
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

/// A picker wired to the live session (the web's `useBackgroundPicker`); it follows changes made
/// elsewhere (the sheet, Edit profile).
struct LiveProfileBackgroundPicker: View {
    @State private var picker: ProfileBackgroundPickerModel
    let live: LiveSession
    var compact = false

    let onEditingChange: (Bool) -> Void

    init(kind: BackgroundKind, live: LiveSession, compact: Bool = false,
         onEditingChange: @escaping (Bool) -> Void = { _ in }) {
        _picker = State(initialValue: ProfileBackgroundPickerModel(
            kind: kind, backend: live, validate: { try ProfileImageProcessing.validate($0) },
            prepare: { try await ProfileImageProcessing.prepareBackground($0, crop: $1) },
            prepareAnnotated: { try await ProfileImageProcessing.prepareBackground($0, crop: $1, strokes: $2) }))
        self.live = live
        self.compact = compact
        self.onEditingChange = onEditingChange
    }

    var body: some View {
        ProfileBackgroundPickerView(kind: picker.kind, state: picker.state, compact: compact,
                                    onChoose: { load in Task { await picker.choose(load) } },
                                    onSave: { point, strokes in Task { await picker.save(point, strokes: strokes) } },
                                    onReposition: { picker.reposition() },
                                    onRemove: { Task { await picker.remove() } },
                                    onCancel: { picker.reset() })
            .onChange(of: live.ownBackgrounds[picker.kind]) { _, _ in picker.follow() }
            .onChange(of: picker.state.editing, initial: true) { _, editing in onEditingChange(editing) }
            .onDisappear { picker.discardPreviews() }
    }
}

/// Edit profile and the signup step (accounts): the private and the public background.
struct ProfileBackgroundsEditor: View {
    let live: LiveSession

    var body: some View {
        VStack(spacing: 12) {
            LiveProfileBackgroundPicker(kind: .private, live: live)
            LiveProfileBackgroundPicker(kind: .public, live: live)
        }
        .accessibilityIdentifier("profile-backgrounds-editor")
    }
}

// MARK: Signup step

/// Step 3 of 4 after a NEW signup: the optional backgrounds (web AccountGate `SignupBackgroundStep`).
struct SignupBackgroundStepView<Editor: View>: View {
    @Environment(\.theme) private var theme
    /// Any background saved: "Continue" instead of "Skip for now".
    let any: Bool
    let onNext: () -> Void
    @ViewBuilder var editor: () -> Editor

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(ProfileBackgroundCopy.stepProgress)
                .font(.lexend(12.5, .medium))
                .kerning(0.25)
                .foregroundStyle(theme.muted)
                .accessibilityIdentifier("profile-photos-progress")
            Text(ProfileBackgroundCopy.stepTitle)
                .font(.lexend(21.6, .semibold))
                .foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("profile-photos-title")
            Text(ProfileBackgroundCopy.stepLead)
                .font(.lexend(14.7))
                .foregroundStyle(theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            editor()
            Text(ProfileBackgroundCopy.stepLater)
                .font(.lexend(12.8))
                .foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Spacer(minLength: 0)
                ProfileButton(title: ProfileBackgroundCopy.stepNext(any: any), kind: any ? .primary : .outline,
                              identifier: any ? "profile-photos-continue" : "profile-photos-skip", action: onNext)
            }
            .padding(.top, 4)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("profile-background-step")
    }
}

/// The live step in the compact signup sheet.
struct SignupBackgroundSheet: View {
    let live: LiveSession

    var body: some View {
        CompactSheet(label: ProfileBackgroundCopy.stepTitle, maxWidth: 560, onClose: { live.signupBackgroundStep = false }) {
            SignupBackgroundStepView(any: !live.ownBackgrounds.isEmpty, onNext: {
                withAnimation(Motion.fade) { live.nextSignupPhotoStep() }
            }) {
                ProfileBackgroundsEditor(live: live)
            }
        }
        .accessibilityIdentifier("profile-photos-sheet")
    }
}

// MARK: Bare previews (UI tests)

/// The variants of the web's ProfileBackgroundPicker.preview.ts (and the signup step).
enum ProfileBackgroundPreviews {
    struct Variant {
        var kind: BackgroundKind = .private
        var state: BackgroundPickerState
        var compact = false
    }

    static let moved = BackgroundCrop(header: CropPoint(x: 0.2, y: 0.8, zoom: 2), card: CropPoint(x: 0.9, y: 0.1, zoom: 1.5))

    static func variant(_ name: String) -> Variant? {
        let picture = ProfileImagePreviewPictures.landscape
        let crop = BackgroundCrop.default
        switch name {
        case "default": return Variant(state: .empty)
        case "publicEmpty": return Variant(kind: .public, state: .empty)
        case "preparing": return Variant(state: .preparing)
        case "cropping": return Variant(state: .cropping(preview: picture, point: .center, fresh: true))
        case "repositioning": return Variant(kind: .public, state: .cropping(preview: picture, point: moved.header, fresh: false))
        case "checking": return Variant(state: .checking(preview: picture, point: .center))
        case "explicit": return Variant(state: .rejected(preview: picture, point: .center, reason: .explicit))
        case "guidelines": return Variant(kind: .public, state: .rejected(preview: picture, point: .center, reason: .guidelines))
        case "unavailable": return Variant(state: .rejected(preview: picture, point: .center, reason: .unavailable))
        case "done": return Variant(state: .done(preview: picture, card: picture, crop: moved, ai: false))
        case "publicDoneAi": return Variant(kind: .public, state: .done(preview: picture, card: picture, crop: crop, ai: true))
        case "compactEmpty": return Variant(state: .empty, compact: true)
        case "compactDone": return Variant(kind: .public, state: .done(preview: picture, card: picture, crop: crop, ai: true), compact: true)
        default: return nil
        }
    }

    /// This launch's bare preview: `-SHProfileBackgroundPreview <variant>` (the picker) or
    /// `-SHSignupBackgroundPreview <empty|any>` (the signup step with two empty slots).
    static let launch = requested()

    static func requested(_ arguments: [String] = ProcessInfo.processInfo.arguments) -> (component: String, variant: String)? {
        guard arguments.contains("-SHUITest") else { return nil }
        for flag in ["-SHProfileBackgroundPreview", "-SHSignupBackgroundPreview"] {
            if let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) {
                return (flag == "-SHProfileBackgroundPreview" ? "ProfileBackgroundPicker" : "SignupBackgroundStep", arguments[index + 1])
            }
        }
        return nil
    }
}

/// The bare preview page: the component alone, centred, 24 pt padding, at most 700 pt wide.
/// Actions only show which callback ran ("save:{x,y,zoom}" like the web preview's "change:").
struct ProfileBackgroundPreviewLayer: View {
    @Environment(\.theme) private var theme
    let component: String
    let variant: String
    @State private var action = ""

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
        .accessibilityIdentifier("profile-background-preview")
    }

    @ViewBuilder
    private var content: some View {
        let choose: (@escaping @Sendable () async throws -> Data) -> Void = { _ in action = "choose" }
        if component == "ProfileBackgroundPicker", let preview = ProfileBackgroundPreviews.variant(variant) {
            ProfileBackgroundPickerView(kind: preview.kind, state: preview.state, compact: preview.compact,
                                        onChoose: choose, onSave: { point, _ in action = "save:\(ProfileCrop.describe(point))" },
                                        onReposition: { action = "reposition" }, onRemove: { action = "remove" },
                                        onCancel: { action = "cancel" })
        } else if component == "SignupBackgroundStep" {
            SignupBackgroundStepView(any: variant == "any", onNext: { action = variant == "any" ? "continue" : "skip" }) {
                VStack(spacing: 12) {
                    ProfileBackgroundPickerView(kind: .private, state: variant == "any"
                                                ? .done(preview: ProfileImagePreviewPictures.landscape, card: ProfileImagePreviewPictures.landscape,
                                                        crop: .default, ai: false) : .empty,
                                                onChoose: choose, onSave: { _, _ in action = "save" },
                                                onReposition: { action = "reposition" }, onRemove: { action = "remove" },
                                                onCancel: { action = "cancel" })
                    ProfileBackgroundPickerView(kind: .public, state: .empty, onChoose: choose,
                                                onSave: { _, _ in action = "save" }, onReposition: { action = "reposition" },
                                                onRemove: { action = "remove" }, onCancel: { action = "cancel" })
                }
            }
        }
    }
}
