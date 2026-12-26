// Profile backgrounds (docs/specs/profile-images.md "Backgrounds", "Crop before upload"): a
// private and a public picture behind the profile header and the People card. The picture is
// cropped on this device to the header's shape (ProfileCrop.swift) and only the crop is prepared
// (orientation applied, metadata dropped, ≈1024 px high card and ≤2048 px header); new ones keep
// both stored crops centred. Backgrounds saved before 5 Dec 2026 are the whole picture with a
// crop per shape (focus point and zoom over "cover") and still render with it. The check, the
// encryption of the private one and the upload are done by the shared core.
//
// This file holds what both apps compute the same way: the crop types and their wire form, the
// rendering formula (`CropPoint.frame`, the web's `cropStyle`), the header circle's geometry,
// which background a viewer sees, the rejection sentences and the picker state machine.
//
// Web counterparts: frontend/src/lib/profile-backgrounds.ts (cropStyle, cropToWire/cropFromWire,
// backgroundOf, BACKGROUND_REJECTION_TEXT, useBackgroundPicker),
// frontend/src/lib/components/ProfileBackgroundPicker.tsx (BACKGROUND_COPY, labels),
// frontend/src/lib/components/ProfileCropEditor.css (header frame), ProfileHeader.css
import Foundation
import Observation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Private (people you've met, end-to-end encrypted) or public (everyone).
public typealias BackgroundKind = ProfileImageKind

/// The visible area of one shape: focus point (0…1 of the picture) and zoom (1…4) over "cover".
public struct CropPoint: Codable, Hashable, Sendable {
    public var x: Double
    public var y: Double
    public var zoom: Double

    public init(x: Double, y: Double, zoom: Double) { self.x = x; self.y = y; self.zoom = zoom }

    public static let center = CropPoint(x: 0.5, y: 0.5, zoom: 1)
    public static let maxZoom = 4.0

    /// Clamped to its ranges and rounded to 1/1000 (web `cleanCrop`).
    public var cleaned: CropPoint {
        func round(_ v: Double) -> Double { (v * 1000).rounded() / 1000 }
        func clamp(_ v: Double, _ lo: Double, _ hi: Double) -> Double { min(hi, max(lo, v)) }
        return CropPoint(x: round(clamp(x, 0, 1)), y: round(clamp(y, 0, 1)), zoom: round(clamp(zoom, 1, Self.maxZoom)))
    }

    /// Where a picture of `image` size is drawn in a box of `box` size (the web's `cropStyle`:
    /// object-fit cover, object-position x% y%, then scale(zoom) around that same point). The
    /// rect is in the box's coordinates; the caller clips to the box.
    public func frame(image: CGSize, box: CGSize) -> CGRect {
        let iw = Double(image.width), ih = Double(image.height)
        let bw = Double(box.width), bh = Double(box.height)
        guard iw > 0, ih > 0 else { return CGRect(x: 0, y: 0, width: bw, height: bh) }
        let s: Double = max(bw / iw, bh / ih)
        let w: Double = iw * s
        let h: Double = ih * s
        let left: Double = (bw - w) * x
        let top: Double = (bh - h) * y
        // Scale by zoom about the box point (W·x, H·y).
        let px: Double = bw * x
        let py: Double = bh * y
        let rx: Double = px + (left - px) * zoom
        let ry: Double = py + (top - py) * zoom
        return CGRect(x: rx, y: ry, width: w * zoom, height: h * zoom)
    }

    /// How far the picture can travel inside the box at this zoom, per axis (pt).
    public func travel(image: CGSize, box: CGSize) -> CGSize {
        let iw = Double(image.width), ih = Double(image.height)
        let bw = Double(box.width), bh = Double(box.height)
        guard iw > 0, ih > 0 else { return CGSize(width: 0, height: 0) }
        let s: Double = max(bw / iw, bh / ih)
        let tx: Double = iw * s * zoom - bw
        let ty: Double = ih * s * zoom - bh
        return CGSize(width: tx, height: ty)
    }

    /// Dragged by (dx, dy) points in the box: the picture follows the finger (web `moveBy`).
    public func moved(dx: Double, dy: Double, image: CGSize, box: CGSize) -> CropPoint {
        let t = travel(image: image, box: box)
        var next = self
        if t.width > 0.5 { next.x = x - dx / t.width }
        if t.height > 0.5 { next.y = y - dy / t.height }
        return next.cleaned
    }

    /// Keyboard and VoiceOver steps (web arrow keys 0.02, + and − 0.1 zoom).
    public func nudged(dx: Double = 0, dy: Double = 0, zoom dz: Double = 0) -> CropPoint {
        CropPoint(x: x + dx, y: y + dy, zoom: zoom + dz).cleaned
    }

    /// "120 %" (the zoom slider's value).
    public var zoomPercent: Int { Int((zoom * 100).rounded()) }
}

public enum BackgroundShape: String, CaseIterable, Sendable {
    case header, card

    /// The crop editor's frame captions (web `LABEL`).
    public var label: String { self == .header ? L10n.Profile.shapeHeader : L10n.Profile.shapeCard }
}

/// The visible areas of a background in both shapes it appears in.
public struct BackgroundCrop: Codable, Hashable, Sendable {
    public var header: CropPoint
    public var card: CropPoint

    public init(header: CropPoint, card: CropPoint) { self.header = header; self.card = card }

    public static let `default` = BackgroundCrop(header: .center, card: .center)

    public subscript(shape: BackgroundShape) -> CropPoint {
        get { shape == .header ? header : card }
        set { if shape == .header { header = newValue.cleaned } else { card = newValue.cleaned } }
    }

    /// The rendering formula for one shape (see `CropPoint.frame`).
    public static func frame(_ point: CropPoint, image: CGSize, box: CGSize) -> CGRect {
        point.frame(image: image, box: box)
    }

    /// Wire format (canonical JSON has no floats): focus in permille, zoom in percent.
    public var wire: JSONValue {
        func one(_ p: CropPoint) -> JSONValue {
            let q = p.cleaned
            return ["x": .number((q.x * 1000).rounded()), "y": .number((q.y * 1000).rounded()), "zoom": .number((q.zoom * 100).rounded())]
        }
        return ["header": one(header), "card": one(card)]
    }

    /// From the wire format; the default crop when it is missing or incomplete.
    public init(wire: JSONValue) {
        guard wire["header"].object != nil, wire["card"].object != nil else { self = .default; return }
        func one(_ p: JSONValue) -> CropPoint {
            CropPoint(x: (p["x"].double ?? 500) / 1000, y: (p["y"].double ?? 500) / 1000, zoom: (p["zoom"].double ?? 100) / 100).cleaned
        }
        self.init(header: one(wire["header"]), card: one(wire["card"]))
    }
}

/// A background as shown: paths of both sizes (`ProfileImageStore` paths for real accounts, a
/// fixture web path for demo people), the crops and the AI label.
public struct ProfileBackground: Codable, Hashable, Sendable {
    public var card: String
    public var header: String
    public var crop: BackgroundCrop
    public var ai: Bool

    public init(card: String, header: String, crop: BackgroundCrop = .default, ai: Bool = false) {
        self.card = card; self.header = header; self.crop = crop; self.ai = ai
    }

    /// A private background still on its way (web `loadingBackground`): the loading fill, never
    /// the public background.
    public static let loading = ProfileBackground(card: ProfileImageStore.loadingPath, header: ProfileImageStore.loadingPath)
    public var isLoading: Bool { ProfileImageStore.isLoading(header) }
}

public enum ProfileBackgroundDisplay: Equatable, Sendable {
    case contactPhoto(String)
    case profile(ProfileBackground)
    case placeholder(String)
}

public enum ProfileBackgrounds {
    /// The background a viewer sees (web `backgroundOf`): real accounts carry `background` (the
    /// private one for connections, else the public one; decided where it is loaded), demo
    /// people their fixture cover, centred. nil: the default style (the accent circle, the
    /// card's surface colour).
    public static func shown(for person: Person?) -> ProfileBackground? {
        guard let person else { return nil }
        if let background = person.background { return background }
        guard !person.cover.isEmpty,
              !isSavedContact(person) || person.cover != person.avatar else { return nil }
        return ProfileBackground(card: person.cover, header: person.cover)
    }

    public static func isSavedContact(_ person: Person) -> Bool {
        person.id.hasPrefix(PeopleDirectory.contactPrefix)
    }

    public static func display(id: String, background: ProfileBackground?, contactPhotoId: String? = nil) -> ProfileBackgroundDisplay {
        if let contactPhotoId { return .contactPhoto(contactPhotoId) }
        if let background {
            if let photoId = ContactBook.photoId(fromPath: background.card) { return .contactPhoto(photoId) }
            return .profile(background)
        }
        return .placeholder(id)
    }

    /// Long edges of the two prepared sizes (web `BACKGROUND_CARD_EDGE`/`BACKGROUND_HEADER_EDGE`).
    public static let cardEdge = 1024  // 640 before 7 Dec 2026 (soft behind ≈420 pt grid tiles at 2×)
    public static let headerEdge = 2048  // 1600 before 5 Dec 2026 (soft full screen on 2× iPad and Mac)
    /// Byte budgets (web `THUMB_MAX_BYTES` for the card, `BACKGROUND_MAX_BYTES` for the header).
    public static let cardMaxBytes = PostMediaLimits.thumbMaxBytes
    public static let headerMaxBytes = 3_500_000

    public static func sizes(width: Int, height: Int) -> (card: PixelSize, header: PixelSize) {
        (PostImageVariant.size(width: width, height: height, maxEdge: cardEdge),
         PostImageVariant.size(width: width, height: height, maxEdge: headerEdge))
    }
}

/// The big header circle and the part of it that shows (the background fills that part, cut by
/// the circle). Phone: a 587 pt circle 420 pt above the header's top; wide: 1967×1566 pt,
/// 1223 pt above (ProfileHeaderView `curve`, web AppShell.css).
public struct ProfileHeaderCircle: Equatable, Sendable {
    public var width: Double
    public var height: Double
    /// The circle's top relative to the header's top (negative: above it).
    public var top: Double

    public static let phone = ProfileHeaderCircle(width: 587, height: 587, top: -420)
    public static let wide = ProfileHeaderCircle(width: 1967, height: 1566, top: -1223)
    /// Refined design, measured from the top of the page.
    public static let refinedPhone = ProfileHeaderCircle(width: 760, height: 760, top: -540)
    public static let refinedWide = ProfileHeaderCircle(width: 1400, height: 1400, top: -1150)

    public init(width: Double, height: Double, top: Double) { self.width = width; self.height = height; self.top = top }

    /// Height of the visible part from the header's top (with `topOffset` above the circle).
    public func visibleHeight(topOffset: Double) -> Double { max(0, topOffset + top + height) }

    /// The circle's rect in a header box `boxWidth` wide (centred horizontally).
    public func rect(boxWidth: Double, topOffset: Double) -> CGRect {
        CGRect(x: (boxWidth - width) / 2, y: topOffset + top, width: width, height: height)
    }

    /// The crop editor's header frame: the phone profile's visible header with the 80 pt top bar
    /// (390 × 247, web `aspect-ratio: 390 / 247`).
    public static let editorAspect = 390.0 / 247.0
    /// Its clip (web `ellipse(75.3% 118.8% at 50% -18.8%)`), relative to the frame's size.
    public static func editorEllipse(in size: CGSize) -> CGRect {
        let sw = Double(size.width), sh = Double(size.height)
        let rx: Double = sw * 0.753
        let ry: Double = sh * 1.188
        let cx: Double = sw * 0.5
        let cy: Double = sh * -0.188
        return CGRect(x: cx - rx, y: cy - ry, width: rx * 2, height: ry * 2)
    }
    /// The dashed portrait hint in the editor's header frame (web `.bce-portrait`), relative.
    public static func editorPortrait(in size: CGSize) -> CGRect {
        let sw = Double(size.width), sh = Double(size.height)
        let side: Double = sw * 0.436
        return CGRect(x: sw * 0.282, y: sh * 0.656, width: side, height: side)
    }
}

/// `profile_background_status` {public: {version, ai, crop} | null, private: {key, crop, ai} | null}
/// (private only for yourself and active connections).
public struct ProfileBackgroundStatus: Equatable, Sendable {
    public struct Public: Equatable, Sendable {
        public var version: Int
        public var ai: Bool
        public var crop: BackgroundCrop
    }
    public struct Private: Equatable, Sendable {
        public var key: String
        public var ai: Bool
        public var crop: BackgroundCrop
    }

    public var publicBackground: Public?
    public var privateBackground: Private?
    /// A private background exists for this viewer but isn't on this device yet: loading, never
    /// the public one (docs/specs/profile-images.md "Own devices").
    public var pending = false

    public init(publicBackground: Public? = nil, privateBackground: Private? = nil) {
        self.publicBackground = publicBackground; self.privateBackground = privateBackground
    }

    public init(_ json: JSONValue) {
        let pub = json["public"], priv = json["private"]
        publicBackground = pub.object == nil ? nil
            : Public(version: pub["version"].int ?? 0, ai: pub["ai"].bool ?? false, crop: BackgroundCrop(wire: pub["crop"]))
        privateBackground = priv.object == nil ? nil
            : Private(key: priv["key"].string ?? "", ai: priv["ai"].bool ?? false, crop: BackgroundCrop(wire: priv["crop"]))
        pending = privateBackground == nil && json["pending"].bool == true
    }

    /// Who sees what: the private one (connections and yourself), else the public one, else none.
    public var shownKind: BackgroundKind? { privateBackground != nil ? .private : pending ? nil : publicBackground != nil ? .public : nil }

    /// Changes when the picture does (a public reposition bumps the version; a private one only
    /// moves the crops), so the bytes are fetched again only then.
    public var shownKey: String {
        if pending { return "pending" }
        return switch shownKind {
        case .private: "private:\(privateBackground?.key ?? "")"
        case .public: "public:\(publicBackground?.version ?? 0)"
        case nil: "none"
        }
    }

    public var shownCrop: BackgroundCrop {
        shownKind == .private ? privateBackground?.crop ?? .default : publicBackground?.crop ?? .default
    }

    /// Backgrounds carry no AI label (owner, 19 Dec 2026).
    public var shownAi: Bool { false }
}

extension ProfileImageRejection {
    /// The background picker's sentence (web `BACKGROUND_REJECTION_TEXT`; no face is needed).
    public var backgroundText: String {
        switch self {
        case .noFace, .notAllowed: L10n.Profile.rejectNotAllowed
        case .accountRequired: L10n.Profile.rejectAccountRequiredBackground
        default: text
        }
    }
}

public enum ProfileBackgroundCopy {
    public static func title(_ kind: BackgroundKind) -> String { kind == .private ? L10n.Profile.backgroundTitlePrivate : L10n.Profile.backgroundTitlePublic }
    public static func audience(_ kind: BackgroundKind) -> String {
        kind == .private ? L10n.Profile.audiencePrivate : L10n.Profile.audiencePublic
    }
    public static func note(_ kind: BackgroundKind) -> String {
        kind == .private ? L10n.Profile.backgroundNotePrivate
            : L10n.Profile.photoNotePublic
    }
    public static func alt(_ kind: BackgroundKind) -> String { kind == .private ? L10n.Profile.backgroundAltPrivate : L10n.Profile.backgroundAltPublic }
    public static func chooseAccessibility(_ kind: BackgroundKind) -> String { kind == .private ? L10n.Profile.a11yChoosePrivateBackground : L10n.Profile.a11yChoosePublicBackground }
    public static func repositionAccessibility(_ kind: BackgroundKind) -> String { kind == .private ? L10n.Profile.a11yRepositionPrivateBackground : L10n.Profile.a11yRepositionPublicBackground }
    public static func removeAccessibility(_ kind: BackgroundKind) -> String { kind == .private ? L10n.Profile.a11yRemovePrivateBackground : L10n.Profile.a11yRemovePublicBackground }

    public static var empty: String { L10n.Profile.noBackground }
    public static var use: String { L10n.Profile.useThisPicture }
    public static var savePosition: String { L10n.Profile.savePosition }
    public static var cancel: String { L10n.Common.cancel }
    public static var tryAgain: String { L10n.Profile.tryAgain }
    public static var reposition: String { L10n.Profile.reposition }
    public static var remove: String { L10n.Common.remove }
    public static var zoom: String { L10n.Profile.zoom }
    public static var editorHint: String { L10n.Profile.cropEditorHint }
    public static func zoomAccessibility(_ shape: BackgroundShape) -> String { L10n.Profile.a11yZoomOf(label: shape.label) }

    // Signup step (web AccountGate `SignupBackgroundStep`).
    public static var stepTitle: String { L10n.Profile.backgroundStepTitle }
    public static var stepLead: String { L10n.Profile.backgroundStepLead }
    public static var stepLater: String { L10n.Profile.backgroundStepLater }
    public static var stepProgress: String {
        let step = SignupSteps.progress(.background)
        return L10n.Profile.stepProgressOptional(index: step.index, total: step.total)
    }
    public static func stepNext(any: Bool) -> String { any ? L10n.Common.continue : L10n.Profile.skipForNow }
}

/// The own-profile sheets opened by tapping your picture or background (web ProfileMediaSheet).
public enum ProfileMediaKind: String, Identifiable, Sendable {
    case picture, background
    public var id: String { rawValue }
    public var title: String { self == .picture ? L10n.Profile.mediaPictures : L10n.Profile.mediaBackgrounds }
    public var closeLabel: String { self == .picture ? L10n.Profile.a11yCloseMediaPictures : L10n.Profile.a11yCloseMediaBackgrounds }
    /// The header's tap targets (web `aria-label` of `.portrait-edit` / `.header-bg-edit`; not "Edit …", which collided with the Edit profile button).
    public var editLabel: String { self == .picture ? L10n.Profile.a11yChangePictures : L10n.Profile.a11yChangeBackground }

    /// A profile picture slot's status and choose label (web `PictureSlot`).
    public static func pictureStatus(_ state: ProfileImagePickerState) -> String {
        switch state {
        case .preparing: L10n.Profile.preparingPhoto
        case .cropping: ProfileCrop.pictureStatus
        case .checking: L10n.Profile.checkingPhoto
        case .done: L10n.Profile.saved
        default: ""
        }
    }
    public static func pictureChooseLabel(_ state: ProfileImagePickerState) -> String {
        state.isDone ? L10n.Profile.replace : state.step == "rejected" ? L10n.Profile.chooseAnother : L10n.Profile.addShort
    }
    public static func pictureRemoveAccessibility(_ kind: ProfileImageKind) -> String { kind == .private ? L10n.Profile.a11yRemovePrivatePhoto : L10n.Profile.a11yRemovePublicPhoto }
}

// MARK: Picker

/// What a background picker shows. `preview` is the header-size picture's path; while cropping,
/// the picture being cropped (it stays on this device; `point` is the header crop on it).
public enum BackgroundPickerState: Equatable, Sendable {
    case empty
    case preparing
    case cropping(preview: String, point: CropPoint, fresh: Bool)
    case checking(preview: String, point: CropPoint)
    case rejected(preview: String?, point: CropPoint?, reason: ProfileImageRejection)
    case done(preview: String, card: String, crop: BackgroundCrop, ai: Bool)

    public var step: String {
        switch self {
        case .empty: "empty"
        case .preparing: "preparing"
        case .cropping: "cropping"
        case .checking: "checking"
        case .rejected: "rejected"
        case .done: "done"
        }
    }

    public var preview: String? {
        switch self {
        case .empty, .preparing: nil
        case .cropping(let preview, _, _), .checking(let preview, _), .done(let preview, _, _, _): preview
        case .rejected(let preview, _, _): preview
        }
    }

    /// The header crop being edited (cropping, checking, after a rejection of a cropped picture).
    public var point: CropPoint? {
        switch self {
        case .cropping(_, let point, _), .checking(_, let point): point
        case .rejected(_, let point, _): point
        default: nil
        }
    }

    /// The saved background's stored crops (older backgrounds render with them).
    public var crop: BackgroundCrop? { if case .done(_, _, let crop, _) = self { crop } else { nil } }

    public var busy: Bool { self == .preparing || step == "checking" }
    public var isDone: Bool { step == "done" }
    /// No AI label on a background (owner, 19 Dec 2026).
    public var ai: Bool { false }
    public var rejection: ProfileImageRejection? { if case .rejected(_, _, let reason) = self { reason } else { nil } }
    /// The crop editor shows while cropping, checking, and after a rejection of a cropped picture.
    public var editing: Bool {
        switch self {
        case .cropping, .checking: true
        case .rejected(let preview, let point, _): preview != nil && point != nil
        default: false
        }
    }
    /// A new picture rather than a reposition of the saved one ("Use this picture" / "Save position").
    public var fresh: Bool { if case .cropping(_, _, let fresh) = self { fresh } else { true } }

    public func chooseLabel(compact: Bool) -> String {
        switch self {
        case .empty, .preparing: compact ? L10n.Profile.addShort : L10n.Profile.choosePicture
        case .done: compact ? L10n.Profile.replace : L10n.Profile.changePicture
        default: L10n.Profile.chooseAnother
        }
    }

    public var showsChoose: Bool { step != "cropping" }
    public var showsRetry: Bool {
        if case .rejected(let preview, let point, let reason) = self { preview != nil && point != nil && reason.retryable } else { false }
    }

    public var statusText: String {
        switch self {
        case .preparing: L10n.Profile.preparingPicture
        case .checking: L10n.Profile.checkingPicture
        case .cropping: ProfileCrop.backgroundStatus
        case .done: L10n.Profile.saved
        default: ""
        }
    }
}

public struct PreparedBackground: Equatable, Sendable {
    public var aiProvenance: AiProvenance?
    public var card: Data
    public var header: Data
    public var width: Int
    public var height: Int
    public init(card: Data, header: Data, width: Int, height: Int) {
        self.card = card; self.header = header; self.width = width; self.height = height
    }
}

@MainActor
public protocol ProfileBackgroundBackend: AnyObject {
    func currentBackground(_ kind: BackgroundKind) -> ProfileBackground?
    /// Check and save a prepared picture (the header crop's sizes); returns the AI label.
    func setBackground(_ kind: BackgroundKind, _ picture: PreparedBackground, crop: BackgroundCrop) async throws -> Bool
    /// Move the visible areas only (no new check). Older apps' path; this app uploads a new crop.
    func repositionBackground(_ kind: BackgroundKind, crop: BackgroundCrop) async throws
    func removeBackground(_ kind: BackgroundKind) async throws
    var profileImageStore: ProfileImageStore { get }
}

/// Picker state for one background (web `useBackgroundPicker`): choose (opened here, then cropped
/// to the header's shape), save (only the crop is prepared, then checked once), reposition (the
/// saved picture cropped again from its current crop, then checked and saved like a new one) and
/// remove.
@MainActor
@Observable
public final class ProfileBackgroundPickerModel {
    /// Prepares the card and header sizes of the header crop at `point` from the picture's bytes.
    public typealias Prepare = @Sendable (Data, CropPoint) async throws -> PreparedBackground
    public typealias PrepareAnnotated = @Sendable (Data, CropPoint, [InkStroke]) async throws -> PreparedBackground
    /// Checks a chosen file before the editor opens (type and size); throws to refuse it.
    public typealias Validate = @Sendable (Data) async throws -> Void

    public let kind: BackgroundKind
    public private(set) var state: BackgroundPickerState
    @ObservationIgnored private weak var backend: ProfileBackgroundBackend?
    @ObservationIgnored private let prepare: Prepare
    @ObservationIgnored private let prepareAnnotated: PrepareAnnotated?
    @ObservationIgnored private let validate: Validate
    /// The picture being cropped (in memory only; never uploaded).
    @ObservationIgnored private var source: Data?
    @ObservationIgnored private var prepared: PreparedBackground?
    @ObservationIgnored private var previews: [String] = []
    @ObservationIgnored private let store: ProfileImageStore

    public init(kind: BackgroundKind, backend: ProfileBackgroundBackend?, store: ProfileImageStore = .shared,
                validate: @escaping Validate = { _ in }, prepare: @escaping Prepare, prepareAnnotated: PrepareAnnotated? = nil) {
        self.kind = kind
        self.backend = backend
        self.prepare = prepare
        self.prepareAnnotated = prepareAnnotated
        self.validate = validate
        self.store = backend?.profileImageStore ?? store
        state = Self.state(backend?.currentBackground(kind))
    }

    private static func state(_ saved: ProfileBackground?) -> BackgroundPickerState {
        saved.map { .done(preview: $0.header, card: $0.card, crop: $0.crop, ai: $0.ai) } ?? .empty
    }

    public var canRetry: Bool { state.rejection?.retryable == true && prepared != nil }

    /// Follow the saved background when another place (sheet, Edit profile) changed it.
    public func follow() {
        if state == .empty || state.isDone { state = Self.state(backend?.currentBackground(kind)) }
    }

    private func open(_ data: Data, point: CropPoint, fresh: Bool) {
        source = data
        prepared = nil
        let preview = store.add(data, name: "crop-background-\(kind.rawValue)")
        previews.append(preview)
        state = .cropping(preview: preview, point: point.cleaned, fresh: fresh)
    }

    public func choose(_ load: @escaping @Sendable () async throws -> Data) async {
        guard !state.busy else { return }
        state = .preparing
        do {
            let data = try await load()
            try await validate(data)
            open(data, point: .center, fresh: true)
        } catch {
            source = nil
            prepared = nil
            state = .rejected(preview: nil, point: nil, reason: .invalid)
        }
    }

    /// Crop the saved background again, from its current crop (older ones: on the whole picture).
    public func reposition() {
        guard case .done(let preview, _, let crop, _) = state, let data = store.data(preview) else { return }
        open(data, point: crop.header, fresh: false)
    }

    /// Prepare the crop (only those pixels), then check and save it; "Try again" (no crop) sends
    /// the prepared one again.
    public func save(_ point: CropPoint? = nil, strokes: [InkStroke] = []) async {
        guard let backend else { return }
        if case .cropping(let preview, let current, _) = state {
            guard let source else { return }
            let at = (point ?? current).cleaned
            state = .checking(preview: preview, point: at)
            do {
                if !strokes.isEmpty, let prepareAnnotated {
                    prepared = try await prepareAnnotated(source, at, strokes)
                } else {
                    prepared = try await prepare(source, at)
                }
            } catch {
                state = .rejected(preview: preview, point: at, reason: .invalid)
                return
            }
            await upload(backend, prepared!, preview: preview, point: at)
        } else if case .rejected(let preview?, let at?, _) = state, let picture = prepared {
            await upload(backend, picture, preview: preview, point: at)
        }
    }

    private func upload(_ backend: ProfileBackgroundBackend, _ picture: PreparedBackground, preview: String, point: CropPoint) async {
        state = .checking(preview: preview, point: point)
        do {
            // A cropped picture is the header crop itself: both stored crops stay centred.
            let ai = try await backend.setBackground(kind, picture, crop: .default)
            prepared = nil
            source = nil
            let now = backend.currentBackground(kind)
            state = .done(preview: now?.header ?? preview, card: now?.card ?? preview, crop: now?.crop ?? .default, ai: ai)
        } catch {
            state = .rejected(preview: preview, point: point, reason: ProfileImageRejection.from(error))
        }
    }

    public func remove() async {
        guard let backend else { return }
        let before = state
        state = .preparing
        do {
            try await backend.removeBackground(kind)
            prepared = nil
            state = .empty
        } catch {
            state = before.isDone ? before : .rejected(preview: nil, point: nil, reason: ProfileImageRejection.from(error))
        }
    }

    /// Back to the saved background (or empty) after a rejection or a cancelled crop.
    public func reset() {
        prepared = nil
        source = nil
        state = Self.state(backend?.currentBackground(kind))
    }

    /// Drop chosen pictures that were never saved (the picker is closing).
    public func discardPreviews() {
        let saved = backend?.currentBackground(kind)
        let keep: Set<String?> = [saved?.header, saved?.card, state.preview]
        for path in previews where !keep.contains(path) { store.remove(path) }
        previews.removeAll { !keep.contains($0) }
    }
}
