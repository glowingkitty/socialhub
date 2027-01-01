// Profile images (signed-up accounts only; guests show the person icon): the private photo for
// people the account has met and the public photo everyone sees. Both are optional, prepared
// on this device (orientation applied, metadata dropped by the re-encode, a ≈480 px thumb and a
// ≈1280 px large JPEG, aspect ratio kept; avatars crop them to a circle), and checked once by the
// server before they are saved. This file holds the presentation logic shared by the signup
// photo steps and Edit profile: the copy, the picker states, the core error → sentence table,
// the processing sizes, which picture a person shows, and the registry of decoded thumbs the
// views read by path ("profile-image:<key>"). The ImageIO work is in the app
// (SocialHub/Sources/Features/Profile/ProfileImageProcessing.swift); the live state is in
// LiveProfileImages.swift.
//
// Web counterparts: frontend/src/lib/profile-images.ts, frontend/src/lib/components/ProfileImagePicker.tsx,
// ProfilePhotosStep.tsx, ProfileImagesEditor.tsx, frontend/src/lib/pages/ProfilePage.tsx (Edit profile
// sheet), frontend/src/lib/demo-post-media.ts (prepareProfilePhoto, PROFILE_PHOTO_ACCEPT),
// frontend/src/lib/backend/real.ts (profileImages, applyOwnAvatar, refreshPeerImages)
import Foundation
import Observation

public enum ProfileImageKind: String, CaseIterable, Sendable {
    case `public`, `private`
}

// MARK: Copy

/// The exact web wording (ProfileImagePicker.tsx COPY, ProfilePhotosStep.tsx HEADINGS, ProfilePage.tsx).
public enum ProfileImageCopy {
    public static func title(_ kind: ProfileImageKind) -> String {
        kind == .private ? L10n.Profile.photoTitlePrivate : L10n.Profile.photoTitlePublic
    }

    public static func intro(_ kind: ProfileImageKind) -> String {
        kind == .private ? L10n.Profile.photoIntroPrivate
            : L10n.Profile.photoIntroPublic
    }

    /// The preview image's accessibility label.
    public static func alt(_ kind: ProfileImageKind) -> String {
        kind == .private ? L10n.Profile.photoAltPrivate : L10n.Profile.photoAltPublic
    }

    public static func note(_ kind: ProfileImageKind) -> String {
        kind == .private ? L10n.Profile.photoNotePrivate
            : L10n.Profile.photoNotePublic
    }

    /// The choose button's accessibility label (the visible text is `chooseLabel`).
    public static func chooseAccessibility(_ kind: ProfileImageKind) -> String {
        kind == .private ? L10n.Profile.a11yChoosePrivatePhoto : L10n.Profile.a11yChoosePublicPhoto
    }

    public static func removeAccessibility(_ kind: ProfileImageKind) -> String {
        kind == .private ? L10n.Profile.a11yRemovePrivatePhoto : L10n.Profile.a11yRemovePublicPhoto
    }

    public static var use: String { L10n.Profile.useThisPhoto }
    public static var tryAgain: String { L10n.Profile.tryAgain }
    public static var remove: String { L10n.Common.remove }
    public static var guidelinesLink: String { L10n.Profile.guidelinesLink }

    // Signup steps (owner design, 23 Dec 2026): 1 the optional public picture, 2 the private name
    // with the face photo (PrivateName.swift), both built on the real profile header.
    public static func stepTitle(_ kind: ProfileImageKind) -> String {
        kind == .private ? L10n.Profile.stepTitleFace : L10n.Profile.stepTitlePublic
    }

    /// The one short line under the step (the face step's opens "How we protect it").
    public static func shortLine(_ kind: ProfileImageKind) -> String {
        kind == .private ? L10n.Profile.faceShortLine : L10n.Profile.publicShortLine
    }

    public static var protectLink: String { L10n.Profile.faceProtectLink }

    /// "How we protect it": iPhone says "phone", iPad and Mac "device" (web `deviceWord`).
    public static func protectBody(phone: Bool) -> String {
        phone ? L10n.Profile.faceProtectBodyPhone : L10n.Profile.faceProtectBodyDevice
    }

    public static var ratherNot: String { L10n.Profile.faceRatherNot }
    public static var lockdownNote: String { L10n.Profile.faceLockdownNote }
    /// The photo button: "Choose a photo", "Checking your photo…", then "Change photo".
    public static func photoButton(_ state: ProfileImagePickerState) -> String {
        if state.step == "checking" { return L10n.Profile.checkingPhoto }
        return state.isDone ? L10n.Profile.changePhoto : L10n.Profile.choosePhoto
    }

    /// The hidden file input's label (web `choosePrivatePhotoShort` / `choosePublicPhotoShort`).
    public static func chooseShort(_ kind: ProfileImageKind) -> String {
        kind == .private ? L10n.Profile.choosePrivatePhotoShort : L10n.Profile.choosePublicPhotoShort
    }

    public static func stepLead(_ kind: ProfileImageKind) -> String {
        kind == .private ? PrivateName.stepLead
            : L10n.Profile.stepLeadPublic
    }

    /// The picture steps are 1 and 2; the interests step follows (ProfileInterestsStep). Numbered
    /// from `SignupSteps.order`.
    public static func stepProgress(_ kind: ProfileImageKind) -> String {
        if kind == .private { return PrivateName.stepProgress }
        let step = SignupSteps.progress(.publicPhoto)
        return L10n.Profile.stepProgressOptional(index: step.index, total: step.total)
    }

    public static func stepLater(_ kind: ProfileImageKind) -> String {
        kind == .private ? PrivateName.stepLater : L10n.Profile.stepLaterPublic
    }

    /// Only the public step can be skipped (the private one needs the name); interests follow.
    public static var skip: String { L10n.Profile.skipForNow }

    public static func next(_ kind: ProfileImageKind) -> String {
        kind == .public ? L10n.Common.continue : PrivateName.stepContinue
    }

    // Edit profile sheet (accounts).
    public static var editTitle: String { L10n.Profile.editProfileTitle }
    public static var editLead: String { L10n.Profile.editProfileLead }
    public static var editClose: String { L10n.Profile.a11yCloseEditProfile }

}

// MARK: Rejections

/// Why a photo was not saved (web `ProfileImageRejection`), with the sentence under the picker.
public enum ProfileImageRejection: String, CaseIterable, Sendable {
    case noFace = "no_face"
    case explicit
    case guidelines
    case invalid
    case notAllowed = "not_allowed"
    case unavailable
    /// A check provider needs the owner (used-up plan, refused key); the server alerted them.
    case paused
    case suspended
    case accountRequired = "account_required"
    case failed

    public var text: String {
        switch self {
        case .noFace: L10n.Profile.rejectNoFace
        case .explicit: L10n.Profile.rejectExplicit
        case .guidelines: L10n.Profile.rejectGuidelines
        case .invalid: L10n.Profile.rejectInvalid
        case .notAllowed: L10n.Profile.rejectNotAllowed
        case .unavailable: L10n.Profile.rejectUnavailable
        case .paused: L10n.Profile.rejectPaused
        case .suspended: L10n.Profile.rejectSuspended
        case .accountRequired: L10n.Profile.rejectAccountRequired
        case .failed: L10n.Profile.rejectFailed
        }
    }

    /// The guidelines refusal links to the Community Guidelines.
    public var linksGuidelines: Bool { self == .guidelines }

    /// "Try again" is offered when the check could not run or the save failed (web `retry`).
    public var retryable: Bool { self == .unavailable || self == .failed }

    static let codes: [(String, ProfileImageRejection)] = [
        ("image_no_face", .noFace),
        ("image_explicit", .explicit),
        ("image_guidelines", .guidelines),
        ("image_variants_mismatch", .invalid),
        ("image_not_allowed", .notAllowed),
        ("image_check_unavailable", .unavailable),
        ("image_check_paused", .paused),
        ("account_suspended", .suspended),
        ("account_required", .accountRequired),
        ("invalid", .invalid),
    ]

    /// Core error ("422: image_no_face", "503: …", …) → the reason (web `profileImageRejection`).
    public static func from(_ error: Error) -> ProfileImageRejection {
        let raw = (error as? CoreError)?.raw ?? String(describing: error)
        return from(raw: raw)
    }

    public static func from(raw: String) -> ProfileImageRejection {
        for (code, reason) in codes where raw.contains(code) { return reason }
        if raw.hasPrefix("503"), raw.dropFirst(3).first.map({ !$0.isLetter && !$0.isNumber && $0 != "_" }) ?? true {
            return .unavailable
        }
        return .failed
    }
}

// MARK: Picker state

/// What the picker shows (web `ProfileImagePickerState`). `preview` is a `ProfileImageStore` path:
/// while cropping, the picture being cropped (it stays on this device; `point` is the crop).
public enum ProfileImagePickerState: Equatable, Sendable {
    case empty
    case preparing
    case cropping(preview: String, point: CropPoint, fresh: Bool)
    case checking(preview: String)
    case rejected(preview: String?, reason: ProfileImageRejection)
    case done(preview: String, ai: Bool)

    /// The web's `data-step` (UI tests read it as the picker's accessibility value).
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
        case .cropping(let preview, _, _), .checking(let preview), .done(let preview, _): preview
        case .rejected(let preview, _): preview
        }
    }

    public var busy: Bool { self == .preparing || step == "checking" }
    public var isDone: Bool { step == "done" }
    /// Profile pictures carry no AI label (owner, 19 Dec 2026: no outside service looks at them);
    /// `ai` of `.done` is ignored.
    public var showsAiLabel: Bool { false }
    public func showsAiLabel(for kind: ProfileImageKind) -> Bool { false }

    public var rejection: ProfileImageRejection? {
        if case .rejected(_, let reason) = self { reason } else { nil }
    }

    /// The choose button's visible title.
    public var chooseLabel: String {
        switch self {
        case .empty, .preparing: L10n.Profile.choosePhoto
        case .done: L10n.Profile.changePhoto
        default: L10n.Profile.chooseAnother
        }
    }

    /// Primary styling for the choose button only while nothing is chosen.
    public var choosePrimary: Bool { self == .empty }
    public var showsUse: Bool { step == "cropping" }
    /// "Use this photo" for a new photo, "Save position" for a reposition.
    public var useLabel: String { if case .cropping(_, _, false) = self { L10n.Profile.savePosition } else { L10n.Profile.useThisPhoto } }
    /// The crop editor shows (with Cancel) while cropping.
    public var cropping: Bool { step == "cropping" }
    public var cropPoint: CropPoint? { if case .cropping(_, let point, _) = self { point } else { nil } }
    /// Nothing else to choose while cropping.
    public var showsChoose: Bool { !cropping }
    public var showsReposition: Bool { isDone }
    /// "Try again" after a check that could not run or a failed save, with the photo still here.
    public var showsRetry: Bool {
        if case .rejected(let preview, let reason) = self { preview != nil && reason.retryable } else { false }
    }
    public var showsRemove: Bool { isDone }

    /// The status line (empty: hidden).
    public var statusText: String {
        switch self {
        case .preparing: L10n.Profile.preparingPhoto
        case .cropping: ProfileCrop.pictureStatus
        case .checking: L10n.Profile.checkingPhoto
        case .done: L10n.Profile.saved
        default: ""
        }
    }
}

// MARK: Processing sizes

/// The three sizes of a profile picture (docs/specs/profile-images.md "Sizes"; web
/// lib/profile-picture-sizes.ts): small ≈160 px (post authors, People and chat list rows, chat
/// headers), medium ≈1024 px (People cards up to ≈420 pt at 2× on iPad and Mac, the profile circle,
/// picker circles; ≈640 px before 7 Dec 2026, backfilled by the core and server), large ≈2048 px
/// (full screen). Small and medium by the short edge, large by the long edge; never upscaled.
/// Pictures saved before 5 Dec 2026 have two sizes; the core maps small → their ≈480 px thumb
/// and medium/large → their ≈1280 px large one.
public enum ProfileImageSize: String, CaseIterable, Sendable {
    case small, medium, large

    public var edge: Int {
        switch self {
        case .small: 160
        case .medium: 1024
        case .large: 2048
        }
    }

    public var maxBytes: Int {
        switch self {
        case .small: 256 * 1024
        case .medium: 1024 * 1024
        case .large: 3_500_000
        }
    }

    /// The size an avatar drawn `points` wide needs on a screen of `scale` (retina aware):
    /// up to 160 device pixels small, up to 1024 medium, else large (web `avatarSizeFor`).
    public static func forAvatar(points: Double, scale: Double) -> ProfileImageSize {
        let pixels = points * scale
        return pixels <= Double(ProfileImageSize.small.edge) ? .small
            : pixels <= Double(ProfileImageSize.medium.edge) ? .medium : .large
    }
}

/// A profile picture prepared on this device in its three sizes (web `prepareProfilePicture`).
public struct PreparedProfilePicture: Equatable, Sendable {
    public var aiProvenance: AiProvenance?
    public var small: Data
    public var medium: Data
    public var large: Data
    public var width: Int
    public var height: Int
    public init(small: Data, medium: Data, large: Data, width: Int, height: Int) {
        self.small = small; self.medium = medium; self.large = large; self.width = width; self.height = height
    }
}

/// A group photo prepared on this device: the ≈480 px thumb and the ≈1280 px large JPEG
/// (profile pictures use `PreparedProfilePicture`), aspect ratio kept.
public struct PreparedProfilePhoto: Equatable, Sendable {
    public var thumb: Data
    public var large: Data
    public var width: Int
    public var height: Int
    public init(thumb: Data, large: Data, width: Int, height: Int) {
        self.thumb = thumb; self.large = large; self.width = width; self.height = height
    }
}

public struct PixelRect: Equatable, Sendable {
    public var x: Int
    public var y: Int
    public var width: Int
    public var height: Int
    public init(x: Int, y: Int, width: Int, height: Int) { self.x = x; self.y = y; self.width = width; self.height = height }
}

public enum ProfileImageLimits {
    public static let thumbEdge = PostImageVariant.thumb.maxEdge
    public static let largeEdge = PostImageVariant.feed.maxEdge
    public static let thumbMaxBytes = PostMediaLimits.thumbMaxBytes
    public static let largeMaxBytes = PostMediaLimits.feedMaxBytes
    public static let maxFileBytes = PostMediaLimits.maxFileBytes

    /// JPEG, PNG, WebP and HEIC/HEIF (web PROFILE_PHOTO_ACCEPT; no GIF), as uniform type identifiers.
    public static let acceptedTypes: Set<String> = ["public.jpeg", "public.png", "org.webmproject.webp", "public.heic", "public.heif"]

    public static func accepts(type: String) -> Bool { acceptedTypes.contains(type) }

    /// Thumb and large size of an oriented `width`×`height` photo: never upscaled, aspect kept.
    public static func sizes(width: Int, height: Int) -> (thumb: PixelSize, large: PixelSize) {
        (PostImageVariant.size(width: width, height: height, maxEdge: thumbEdge),
         PostImageVariant.size(width: width, height: height, maxEdge: largeEdge))
    }

    /// Pixel size of a profile picture `size` for an oriented `width`×`height` picture (web
    /// `profilePictureSize`): small and medium by the short edge (within 4× the edge for a
    /// panorama), large by the long edge; never upscaled.
    public static func pictureSize(width: Int, height: Int, size: ProfileImageSize) -> PixelSize {
        let w = Double(max(1, width)), h = Double(max(1, height))
        let edge = Double(size.edge)
        let scale = size == .large ? min(1, edge / max(w, h))
            : min(1, edge / min(w, h), edge * 4 / max(w, h))
        return PixelSize(width: max(1, Int((w * scale).rounded())), height: max(1, Int((h * scale).rounded())))
    }

    /// The centred square an avatar shows of a `width`×`height` picture (aspect fill in a circle).
    public static func avatarCrop(width: Int, height: Int) -> PixelRect {
        let side = max(1, min(width, height))
        return PixelRect(x: max(0, (width - side) / 2), y: max(0, (height - side) / 2), width: side, height: side)
    }
}

/// Why a chosen photo can't be prepared (web prepareProfilePhoto messages; the picker shows "invalid").
public enum ProfilePhotoError: Error, Equatable, Sendable, LocalizedError {
    case unsupported, tooLarge, unreadable

    public var errorDescription: String? {
        switch self {
        case .unsupported: L10n.Profile.photoUnsupported
        case .tooLarge: L10n.Profile.photoTooLarge
        case .unreadable: L10n.Profile.rejectInvalid
        }
    }
}

// MARK: Which picture a person shows

/// `profile_image_status` {public: {version, ai, ai_generated} | null, private: bool}.
public struct ProfileImageStatus: Equatable, Sendable {
    public struct Public: Equatable, Sendable {
        public var version: Int
        public var ai: Bool
        public var aiGenerated: Double?
        public init(version: Int, ai: Bool, aiGenerated: Double? = nil) {
            self.version = version; self.ai = ai; self.aiGenerated = aiGenerated
        }
    }

    public var publicImage: Public?
    public var hasPrivate: Bool
    /// A private picture exists for this viewer but isn't on this device yet (replaced on another
    /// own device, or a connection's newer card on its way): shown as loading, never as the
    /// public picture (docs/specs/profile-images.md "Own devices").
    public var pending: Bool = false
    /// Changes with the private picture this device shows (nil: none or an older core).
    public var privateKey: String?
    /// Profile verification of the private image this device shows (the core compares hashes).
    public var verified: VerifiedBadge?
    /// A drawing stands in for every picture (Lockdown mode, docs/specs/drawn-pictures.md).
    public var drawing: DrawnPicture?
    /// Own: a face photo is kept and comes back when Lockdown mode ends.
    public var faceKept = false
    /// Sizes of each picture (`sizes`): 3, or 2 for one saved before the three sizes; nil: none.
    public var publicSizes: Int?
    public var privateSizes: Int?
    /// Any of the pictures has only two sizes (the own profile shows the upload-again line).
    public var legacy: Bool

    public init(publicImage: Public? = nil, hasPrivate: Bool = false, verified: VerifiedBadge? = nil,
                publicSizes: Int? = nil, privateSizes: Int? = nil, legacy: Bool = false) {
        self.publicImage = publicImage; self.hasPrivate = hasPrivate; self.verified = verified
        self.publicSizes = publicSizes; self.privateSizes = privateSizes; self.legacy = legacy
    }

    public init(_ json: JSONValue) {
        let item = json["public"]
        publicImage = item.object == nil ? nil
            : Public(version: item["version"].int ?? 0, ai: item["ai"].bool ?? false, aiGenerated: item["ai_generated"].double)
        hasPrivate = json["private"].bool ?? false
        pending = !hasPrivate && json["pending"].bool == true
        privateKey = hasPrivate ? json["private_key"].string : nil
        verified = VerifiedBadge(json: json["verified"])
        drawing = DrawnPicture(json: json["drawing"])
        faceKept = json["face_kept"].bool ?? false
        // An older core reports no sizes: its pictures have two.
        publicSizes = publicImage == nil ? nil : json["sizes"]["public"].int ?? 2
        privateSizes = hasPrivate ? json["sizes"]["private"].int ?? 2 : nil
        legacy = json["legacy"].bool ?? [publicSizes, privateSizes].contains { ($0 ?? 3) < 3 }
    }

    /// The picture a person shows (web refreshPeerImages): the private one (they are a
    /// connection and it decrypted here), else the public one, else none (initials).
    /// Pending: nothing yet (the loading picture), never the public one.
    public var shownKind: ProfileImageKind? { drawing != nil ? nil : hasPrivate ? .private : pending ? nil : publicImage != nil ? .public : nil }

    /// Labelled "AI generated": only a shown public picture the check found AI generated.
    public var shownAi: Bool { shownKind == .public && publicImage?.ai == true }

    /// Changes when the shown picture changes (a private one is refetched after a while too).
    public var shownKey: String {
        if let drawing { return "drawing:\(drawing.hashValue)" }
        return pending ? "pending" : "\(shownKind?.rawValue ?? "none"):\(publicImage.map { String($0.version) } ?? "")"
    }
}

/// What an avatar shows: a saved picture (path, AI label), the initials, or the person icon.
public enum ProfileAvatar: Equatable, Sendable {
    case picture(path: String, ai: Bool)
    /// No photo: the generated avatar of the identity's public key (GeneratedAvatar.swift).
    case generated
    /// No identity on this device yet: the person glyph.
    case personIcon
    /// The private picture exists but is still on its way to this device (web LOADING_AVATAR).
    case loading

    /// The own avatar (web applyOwnAvatar + avatarSrc): accounts the private photo (what people
    /// they met see), else the public one (with its AI label); without a photo the generated
    /// avatar once this device has an identity (guests too), else the person icon.
    /// A private picture still on its way shows as loading, never as the public one.
    public static func own(signedIn: Bool, hasIdentity: Bool, privatePath: String?, publicPath: String?, publicAi: Bool,
                           privatePending: Bool = false) -> ProfileAvatar {
        if signedIn, privatePending { return .loading }
        if signedIn, let privatePath { return .picture(path: privatePath, ai: false) }
        if signedIn, let publicPath { return .picture(path: publicPath, ai: publicAi) }
        return hasIdentity ? .generated : .personIcon
    }

    /// Someone else: the picture decrypted or fetched for them, else their generated avatar.
    public static func person(path: String?, ai: Bool) -> ProfileAvatar {
        path.map { .picture(path: $0, ai: ai) } ?? .generated
    }

    /// `Person.avatar`: the picture's path, or the loading path (views draw the loading fill).
    public var path: String? {
        switch self {
        case .picture(let path, _): path
        case .loading: ProfileImageStore.loadingPath
        default: nil
        }
    }
    public var ai: Bool { if case .picture(_, true) = self { true } else { false } }
}

// MARK: Thumb registry

/// The profile image JPEGs on this device, by path ("profile-image:<key>"): own thumbs, people's
/// shown pictures and chosen photos before they are saved. Views decode them by path
/// (`Person.avatar` carries it, like "contact-photo:<id>"). Nothing is written to disk.
public final class ProfileImageStore: @unchecked Sendable {
    public static let shared = ProfileImageStore()
    public static let prefix = "profile-image:"

    private let lock = NSLock()
    private var images: [String: Data] = [:]
    private var counter = 0

    public init() {}

    public static func isPath(_ path: String?) -> Bool { path?.hasPrefix(prefix) == true }
    /// A private picture or background still on its way (web `LOADING_AVATAR`): views draw a
    /// neutral loading fill, never the public picture.
    public static let loadingPath = "loading:private"
    public static func isLoading(_ path: String?) -> Bool { path == loadingPath }

    /// Stores `data` under a new path (a new path for every picture, so views reload).
    @discardableResult
    public func add(_ data: Data, name: String) -> String {
        lock.withLock {
            counter += 1
            let path = "\(Self.prefix)\(name)-\(counter)"
            images[path] = data
            return path
        }
    }

    public func data(_ path: String?) -> Data? {
        guard let path else { return nil }
        return lock.withLock { images[path] }
    }

    public func remove(_ path: String?) {
        guard let path else { return }
        lock.withLock { _ = images.removeValue(forKey: path) }
    }

    public var count: Int { lock.withLock { images.count } }
}

// MARK: Picker model

/// Where the picker saves (the live session for an account).
@MainActor
public protocol ProfileImageBackend: AnyObject {
    /// The saved image of that kind on this device, if any.
    func currentProfileImage(_ kind: ProfileImageKind) -> OwnProfileImage?
    /// Checks (once, on the server) and saves a prepared picture (three sizes); returns its AI label.
    func setProfileImage(_ kind: ProfileImageKind, _ photo: PreparedProfilePicture) async throws -> Bool
    /// Reposition (`samePicture`): the same picture in a new crop, no past picture, likes kept
    /// (docs/specs/profile-picture-history.md).
    func setProfileImage(_ kind: ProfileImageKind, _ photo: PreparedProfilePicture, samePicture: Bool) async throws -> Bool
    func removeProfileImage(_ kind: ProfileImageKind) async throws
    var profileImageStore: ProfileImageStore { get }
    /// The saved picture's large size (Reposition crops it again); nil: use the small one.
    func largeProfileImage(_ kind: ProfileImageKind) async -> Data?
}

extension ProfileImageBackend {
    public func largeProfileImage(_ kind: ProfileImageKind) async -> Data? { nil }
    public func setProfileImage(_ kind: ProfileImageKind, _ photo: PreparedProfilePicture, samePicture: Bool) async throws -> Bool {
        try await setProfileImage(kind, photo)
    }
}

/// An own saved image: its small size's path, (public) AI label and how many sizes it has
/// (3, or 2 for a picture saved before the three sizes).
public struct OwnProfileImage: Equatable, Sendable {
    public var path: String
    public var ai: Bool
    public var sizes: Int
    public init(path: String, ai: Bool, sizes: Int = 3) { self.path = path; self.ai = ai; self.sizes = sizes }

    /// Saved before the three sizes: full screen is soft until it is uploaded again.
    public var legacy: Bool { sizes < 3 }
}

/// One picker's states (web `useProfileImagePicker`): choose (opened on this device, then cropped
/// to a square), save (only the crop is prepared; "Checking your photo…", the server check runs
/// once), reposition (the saved large size cropped again), remove. Starts from the saved image.
@MainActor
@Observable
public final class ProfileImagePickerModel {
    /// Prepares the three square sizes of the crop at `point` from the picture's bytes.
    public typealias Prepare = @Sendable (Data, CropPoint) async throws -> PreparedProfilePicture
    public typealias PrepareAnnotated = @Sendable (Data, CropPoint, [InkStroke]) async throws -> PreparedProfilePicture
    /// Checks a chosen file before the editor opens (type and size); throws to refuse it.
    public typealias Validate = @Sendable (Data) async throws -> Void
    public typealias InitialCrop = @Sendable (Data) async -> CropPoint

    public let kind: ProfileImageKind
    public private(set) var state: ProfileImagePickerState
    @ObservationIgnored private weak var backend: ProfileImageBackend?
    @ObservationIgnored private let prepare: Prepare
    @ObservationIgnored private let prepareAnnotated: PrepareAnnotated?
    @ObservationIgnored private let validate: Validate
    @ObservationIgnored private let initialCrop: InitialCrop
    /// The picture being cropped (in memory only; never uploaded).
    @ObservationIgnored private var source: Data?
    @ObservationIgnored private var prepared: PreparedProfilePicture?
    /// The prepared crop is a reposition of the saved picture (the same picture, no past one).
    @ObservationIgnored private var repositioning = false
    /// Previews this picker added to the store (removed on reset and when it goes away).
    @ObservationIgnored private var previews: [String] = []
    @ObservationIgnored private let store: ProfileImageStore

    public init(kind: ProfileImageKind, backend: ProfileImageBackend?, store: ProfileImageStore = .shared,
                validate: @escaping Validate = { _ in }, initialCrop: @escaping InitialCrop = { _ in .center },
                prepare: @escaping Prepare, prepareAnnotated: PrepareAnnotated? = nil) {
        self.kind = kind
        self.backend = backend
        self.prepare = prepare
        self.prepareAnnotated = prepareAnnotated
        self.validate = validate
        self.initialCrop = initialCrop
        self.store = backend?.profileImageStore ?? store
        if let saved = backend?.currentProfileImage(kind) {
            state = .done(preview: saved.path, ai: saved.ai)
        } else {
            state = .empty
        }
    }

    public var canRetry: Bool { prepared != nil }

    private func open(_ data: Data, fresh: Bool, point: CropPoint = .center) {
        source = data
        prepared = nil
        let preview = store.add(data, name: "crop-\(kind.rawValue)")
        previews.append(preview)
        state = .cropping(preview: preview, point: point, fresh: fresh)
    }

    /// A photo from the system picker: `load` reads its bytes; then the square crop editor opens.
    public func choose(_ load: @escaping @Sendable () async throws -> Data) async {
        guard !state.busy else { return }
        state = .preparing
        do {
            let data = try await load()
            try await validate(data)
            let point = await initialCrop(data)
            guard !Task.isCancelled, state == .preparing else { return }
            open(data, fresh: true, point: point)
        } catch {
            source = nil
            prepared = nil
            state = .rejected(preview: nil, reason: .invalid)
        }
    }

    /// Crop the saved picture again: its large size (an older, uncropped one from its centred square).
    public func reposition() async {
        guard let backend, case .done(let preview, _) = state else { return }
        state = .preparing
        guard let data = await backend.largeProfileImage(kind) ?? store.data(preview) else {
            state = .rejected(preview: nil, reason: .invalid)
            return
        }
        open(data, fresh: false)
    }

    /// "Use this photo" / "Save position": prepare the square crop (only those pixels), then
    /// check and save it. "Try again" (no crop): send the prepared one again.
    public func save(_ point: CropPoint? = nil, strokes: [InkStroke] = []) async {
        guard let backend else { return }
        if case .cropping(let preview, let current, _) = state {
            guard let source else { return }
            let at = (point ?? current).cleaned
            if case .cropping(_, _, let fresh) = state { repositioning = !fresh }
            state = .checking(preview: preview)
            do {
                if kind == .public, !strokes.isEmpty, let prepareAnnotated {
                    prepared = try await prepareAnnotated(source, at, strokes)
                } else {
                    prepared = try await prepare(source, at)
                }
            } catch {
                state = .rejected(preview: nil, reason: .invalid)
                return
            }
            self.source = nil
            store.remove(preview)
            // The large size: the own-profile sheet shows the chosen crop full screen.
            let large = store.add(prepared!.large, name: "chosen-\(kind.rawValue)")
            previews.append(large)
            await upload(backend, prepared!, preview: large)
        } else if state.step == "rejected", let photo = prepared, let preview = state.preview {
            await upload(backend, photo, preview: preview)
        }
    }

    private func upload(_ backend: ProfileImageBackend, _ photo: PreparedProfilePicture, preview: String) async {
        state = .checking(preview: preview)
        do {
            let ai = try await backend.setProfileImage(kind, photo, samePicture: repositioning)
            prepared = nil
            repositioning = false
            state = .done(preview: backend.currentProfileImage(kind)?.path ?? preview, ai: ai)
        } catch {
            state = .rejected(preview: preview, reason: ProfileImageRejection.from(error))
        }
    }

    public func remove() async {
        guard let backend else { return }
        let before = state
        state = .preparing
        do {
            try await backend.removeProfileImage(kind)
            prepared = nil
            state = .empty
        } catch {
            state = before.isDone ? before : .rejected(preview: nil, reason: ProfileImageRejection.from(error))
        }
    }

    /// Back to the saved image (or empty) after a rejection or a cancelled crop.
    public func reset() {
        prepared = nil
        source = nil
        if let saved = backend?.currentProfileImage(kind) {
            state = .done(preview: saved.path, ai: saved.ai)
        } else {
            state = .empty
        }
    }

    /// Drops the chosen previews (the saved image belongs to the session).
    public func discardPreviews() {
        let saved = backend?.currentProfileImage(kind)?.path
        for path in previews where path != saved && path != state.preview { store.remove(path) }
        previews.removeAll { $0 != state.preview && $0 != saved }
    }
}

/// Asking again for private media that is pending (docs/specs/profile-images.md "Own devices";
/// web `pendingRetryMs`): 5 s doubling up to a minute.
public enum PrivateMediaLoading {
    public static func retryDelay(attempt: Int) -> Duration {
        .seconds(min(60, 5 << min(max(0, attempt), 4)))
    }
    /// Own pictures are checked again this often (web `OWN_IMAGE_MS`), and when the app comes
    /// back after `foregroundRecheck` (web `OWN_FOCUS_MS`).
    public static let ownRecheck: TimeInterval = 3 * 60
    public static let foregroundRecheck: TimeInterval = 30
}
