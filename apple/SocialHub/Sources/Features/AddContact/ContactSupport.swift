// Shared pieces of the add-contact flow and saved contacts: the pending "edit this contact"
// request, the on-device contact photo store with its downsampled thumbnail cache, the
// contact portrait (photo or initials; shared photo views are in Common/ContactPhotoViews.swift),
// platform icons, the teardrop place pin, the small map preview, the chip flow layout and the
// form field style.
//
// Web counterparts: frontend/src/lib/components/PlatformIcon.tsx, PlatformIcon.css,
// frontend/src/lib/components/MapPreview.tsx, MapPreview.css, frontend/src/lib/map-pin-svg.ts,
// frontend/src/lib/map-pin.css, frontend/src/lib/photo-store.ts, frontend/src/lib/contact-cards.ts
// (placeholder portrait), frontend/src/lib/components/HomeCitiesInput.css (chips)
import SwiftUI
import MapKit
import Observation
import SocialHubKit
import ImageIO
import CryptoKit
import UniformTypeIdentifiers
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// MARK: Pending edit

/// What the refined "Share my profile" page (scan, add someone) hands to the add-contact screen (web
/// add-handoff.ts).
enum AddHandoff {
    case form
    case importing
    case code(String, via: String)
    case account(ParsedContactLink, via: String)
    case person(Person)
}

/// "Edit contact" from a saved contact opens the add-contact screen with that contact's form
/// (web `?edit=<id>`). Kept here because AppModel extensions cannot add stored properties.
@MainActor
@Observable
final class AddContactLaunch {
    static let shared = AddContactLaunch()
    var editId: String?
    /// Just accepted a connection request in People: "where you met" for them (web
    /// accepted-contact.ts `handOverAccepted`), read once by the screen.
    var accepted: AcceptedContact?
    var recoverContacts = false
    var handoff: AddHandoff?
}

// MARK: Photos

/// Contact photos as JPEG files (at most 1024 px per side) in Application Support, sealed
/// (`SocialHubDemo/ContactPhotos/<id>.jpg.sealed`, purpose `contact-photos`; PrivateFiles.swift;
/// plaintext photos of older builds are sealed and shredded on first read), so they survive
/// relaunches and are never purged like caches;
/// in memory for UI tests (web: IndexedDB photo store, `photo-store.ts`). Thread-safe so
/// thumbnails decode off the main thread. Photo ids are unique per stored photo: a changed
/// photo gets a new id, and the old one is deleted with its thumbnails.
final class ContactPhotoStore: @unchecked Sendable {
    static let shared = ContactPhotoStore()

    /// Longest side of a stored photo (web `preparePhoto` MAX_SIDE).
    static let maxSide = 1024
    static let purpose = "contact-photos"

    private let lock = NSLock()
    /// UI tests only (no directory): the photos themselves.
    private var memory: [String: Data] = [:]
    private let directory: URL?

    init() {
        // Live mode: this store holds decrypted bytes only in memory (F4).
        if ProcessInfo.processInfo.arguments.contains("-SHUITest") || DataMode.live {
            directory = nil
        } else {
            directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
                .appendingPathComponent("SocialHubDemo/ContactPhotos", isDirectory: true)
        }
    }

    private func url(_ id: String) -> URL? {
        // Ids are our own lowercased UUIDs; refuse anything that could leave the folder.
        guard !id.isEmpty, !id.contains("/"), !id.contains("..") else { return nil }
        return directory?.appendingPathComponent("\(id).jpg")
    }

    /// Stores the photo (re-encoded as an upright JPEG of at most 1024 px) and returns its id.
    func put(_ data: Data) -> String {
        let id = UUID().uuidString.lowercased()
        let jpeg = ContactPhotoImaging.prepared(data) ?? data
        if let url = url(id) {
            do {
                try PrivateFiles.write(jpeg, to: url, purpose: Self.purpose)
            } catch {
                // Disk full or unavailable: keep it for this session rather than losing it.
                lock.lock(); memory[id] = jpeg; lock.unlock()
            }
        } else {
            lock.lock(); memory[id] = jpeg; lock.unlock()
        }
        ContactPhotoThumbnails.shared.evict(id)
        return id
    }

    /// A photo decrypted by the core (`core:` ids), kept in memory for this launch.
    func put(id: String, data: Data) {
        lock.lock(); memory[id] = data; lock.unlock()
        ContactPhotoThumbnails.shared.evict(id)
    }
    /// Forget every photo (sign-out, account deletion).
    func clearMemory() {
        lock.lock(); let ids = Array(memory.keys); memory = [:]; lock.unlock()
        for id in ids { ContactPhotoThumbnails.shared.evict(id) }
    }

    /// The stored JPEG, read from disk on demand (thumbnails are cached instead).
    func data(_ id: String?) -> Data? {
        guard let id, !id.isEmpty else { return nil }
        lock.lock()
        let cached = memory[id]
        lock.unlock()
        if let cached { return cached }
        guard let url = url(id) else { return nil }
        return PrivateFiles.read(url, purpose: Self.purpose)
    }

    /// Whether a photo with this id exists (cards report "photo" vs "initials" to tests).
    func has(_ id: String?) -> Bool {
        guard let id, !id.isEmpty else { return false }
        lock.lock()
        let inMemory = memory[id] != nil
        lock.unlock()
        if inMemory { return true }
        guard let url = url(id) else { return false }
        return PrivateFiles.exists(url)
    }

    func delete(_ id: String) {
        lock.lock(); memory[id] = nil; lock.unlock()
        if let url = url(id) { PrivateFiles.remove(url) }
        ContactPhotoThumbnails.shared.evict(id)
    }
}

/// A device-local rendering cache. Live photos stay encrypted at rest under a separate
/// key derived from the core's device-only master key. The server and backups never receive it.
actor LiveContactPhotoCache {
    static let shared = LiveContactPhotoCache()
    private let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
        .appendingPathComponent("SocialHubContactPhotos", isDirectory: true)

    private func key() -> SymmetricKey? {
        guard let stored = KeychainMasterKeyStore().load(), let master = Data(base64Encoded: stored) else { return nil }
        return HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: master),
                                      info: Data("socialhub/contact-photo-cache/v1".utf8), outputByteCount: 32)
    }

    private func file(_ id: String) -> URL? {
        let hash = SHA256.hash(data: Data(id.utf8)).map { String(format: "%02x", $0) }.joined()
        return folder?.appendingPathComponent(hash)
    }

    func restore(_ ids: [String]) -> [String: Data] {
        guard let key = key() else { return [:] }
        var result: [String: Data] = [:]
        for id in ids {
            guard let file = file(id), let bytes = try? Data(contentsOf: file),
                  let box = try? AES.GCM.SealedBox(combined: bytes),
                  let data = try? AES.GCM.open(box, using: key, authenticating: Data(id.utf8)) else { continue }
            result[id] = data
        }
        return result
    }

    func save(_ data: Data, id: String) {
        guard let folder, let file = file(id), let key = key(),
              let bytes = try? AES.GCM.seal(data, using: key, authenticating: Data(id.utf8)).combined else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Ciphertext, but still never in backups; Data Protection where the platform has it.
        DeviceFiles.excludeFromBackup(folder)
        var options: Data.WritingOptions = [.atomic]
        #if os(iOS) || os(watchOS)
        options.insert(.completeFileProtectionUntilFirstUserAuthentication)
        #endif
        try? bytes.write(to: file, options: options)
    }

    func keep(_ ids: Set<String>) {
        guard let folder,
              let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return }
        let current = Set(ids.compactMap { file($0)?.lastPathComponent })
        for item in files where !current.contains(item.lastPathComponent) {
            try? FileManager.default.removeItem(at: item)
        }
    }

    func clear() {
        if let folder { try? FileManager.default.removeItem(at: folder) }
    }
}

/// ImageIO helpers: re-encode a picked photo, and decode downsampled thumbnails.
enum ContactPhotoImaging {
    /// An upright JPEG (quality 0.85) of at most `ContactPhotoStore.maxSide` px, or nil when
    /// the data is not an image (web `preparePhoto`).
    static func prepared(_ data: Data) -> Data? {
        guard let image = thumbnail(data, maxPixels: ContactPhotoStore.maxSide) else { return nil }
        return jpeg(image)
    }

    /// JPEG data (quality 0.85) of an image.
    static func jpeg(_ image: CGImage) -> Data? {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        let options = [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary
        CGImageDestinationAddImage(destination, image, options)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }

    /// A geometric photo fixture for UI tests and screenshot parity.
    static func testJPEG() -> Data? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: 480, height: 600, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.setFillColor(red: 22.0 / 255, green: 123.0 / 255, blue: 128.0 / 255, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 480, height: 600))
        context.setFillColor(red: 210.0 / 255, green: 123.0 / 255, blue: 50.0 / 255, alpha: 1)
        context.fillEllipse(in: CGRect(x: 110, y: 210, width: 260, height: 260))
        return context.makeImage().flatMap(jpeg)
    }

    /// The image downsampled so its longest side is at most `maxPixels`, EXIF orientation
    /// applied, decoded now (not lazily at first draw on the main thread).
    static func thumbnail(_ data: Data?, maxPixels: Int) -> CGImage? {
        guard let data else { return nil }
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions) else { return nil }
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(16, maxPixels),
        ] as [CFString: Any] as CFDictionary
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options)
    }
}

/// Downsampled contact-photo thumbnails, cached in memory by photo id and pixel size. Decoding
/// runs off the main thread; NSCache drops entries under memory pressure; `evict` runs when a
/// photo is stored or deleted (an edited photo gets a new id, so nothing stale is shown).
final class ContactPhotoThumbnails: @unchecked Sendable {
    static let shared = ContactPhotoThumbnails()
    static let listPixels = 192

    /// Immutable holder, so a decoded image can leave the background task.
    private final class Entry: @unchecked Sendable {
        let image: CGImage
        init(_ image: CGImage) { self.image = image }
    }

    private let cache = NSCache<NSString, Entry>()
    private let lock = NSLock()
    /// Cache keys per photo id, so one photo's sizes can be evicted together.
    private var keys: [String: Set<String>] = [:]

    init() {
        cache.countLimit = 400
        cache.totalCostLimit = 64 * 1024 * 1024
    }

    /// Pixel size for a frame: the longest side × screen scale, rounded up to 64 px steps so
    /// nearby sizes share one entry, capped at the stored photo's size.
    static func pixels(points: CGFloat, scale: CGFloat) -> Int {
        let raw = Int((max(points, 1) * max(scale, 1)).rounded(.up))
        let stepped = ((raw + 63) / 64) * 64
        return min(ContactPhotoStore.maxSide, max(64, stepped))
    }

    private static func key(_ id: String, _ pixels: Int) -> String { "\(id)@\(pixels)" }

    /// A cached thumbnail, without decoding (cheap enough for `body`).
    func cached(_ id: String, pixels: Int) -> CGImage? {
        cache.object(forKey: Self.key(id, pixels) as NSString)?.image
    }

    /// The thumbnail, decoded in the background on a cache miss; nil when the photo is gone.
    func thumbnail(_ id: String, pixels: Int) async -> CGImage? {
        if let hit = cached(id, pixels: pixels) { return hit }
        let entry: Entry? = await Task.detached(priority: .userInitiated) {
            ContactPhotoImaging.thumbnail(ContactPhotoStore.shared.data(id), maxPixels: pixels).map { Entry($0) }
        }.value
        guard let entry else { return nil }
        let key = Self.key(id, pixels)
        cache.setObject(entry, forKey: key as NSString, cost: entry.image.bytesPerRow * entry.image.height)
        lock.lock(); keys[id, default: []].insert(key); lock.unlock()
        return entry.image
    }

    func evict(_ id: String) {
        lock.lock()
        let removed = keys.removeValue(forKey: id) ?? []
        lock.unlock()
        for key in removed { cache.removeObject(forKey: key as NSString) }
    }
}

/// Round contact portrait: the stored photo, else initials on the web's placeholder colours.
/// `pendingPhoto` is a photo picked in the form but not saved yet. Shared photo view:
/// `ContactPhotoView` (Features/Common/ContactPhotoViews.swift).
struct ContactPortrait: View {
    let photoId: String?
    let name: String
    var size: CGFloat
    /// A photo picked in the form but not saved yet.
    var pendingPhoto: Data?

    var body: some View {
        if let pendingPhoto, let image = Self.image(pendingPhoto) {
            image.resizable().aspectRatio(contentMode: .fill)
                .frame(width: size, height: size)
                .clipShape(Circle())
                .accessibilityHidden(true)
        } else {
            ContactPhotoView(photoId: photoId, name: name, size: size)
        }
    }

    static func image(_ data: Data?) -> Image? {
        PlatformImage.image(data)
    }
}

// MARK: Vector shapes

/// Draws SVG path data (parsed by SocialHubKit) scaled from its view box into the frame.
struct SVGShape: Shape {
    let commands: [SVGPathCommand]
    let viewBox: CGSize

    init(_ data: String, viewBox: CGSize) {
        commands = SVGPath.parse(data)
        self.viewBox = viewBox
    }

    func path(in rect: CGRect) -> Path {
        let scaleX = rect.width / max(viewBox.width, 0.001)
        let scaleY = rect.height / max(viewBox.height, 0.001)
        func point(_ value: SVGPoint) -> CGPoint {
            CGPoint(x: rect.minX + CGFloat(value.x) * scaleX, y: rect.minY + CGFloat(value.y) * scaleY)
        }
        var path = Path()
        for command in commands {
            switch command {
            case .move(let target): path.move(to: point(target))
            case .line(let target): path.addLine(to: point(target))
            case .cubic(let c1, let c2, let target): path.addCurve(to: point(target), control1: point(c1), control2: point(c2))
            case .close: path.closeSubpath()
            }
        }
        return path
    }
}

/// Glyph paths (simple-icons, CC0) for platforms without Figma artwork.
enum PlatformGlyph {
    static let bluesky = "M5.202 2.857C7.954 4.922 10.913 9.11 12 11.358c1.087-2.247 4.046-6.436 6.798-8.501C20.783 1.366 24 .213 24 3.883c0 .732-.42 6.156-.667 7.037-.856 3.061-3.978 3.842-6.755 3.37 4.854.826 6.089 3.562 3.422 6.299-5.065 5.196-7.28-1.304-7.847-2.97-.104-.305-.152-.448-.153-.327 0-.121-.05.022-.153.327-.568 1.666-2.782 8.166-7.847 2.97-2.667-2.737-1.432-5.473 3.422-6.3-2.777.473-5.899-.308-6.755-3.369C.42 10.04 0 4.615 0 3.883c0-3.67 3.217-2.517 5.202-1.026" // i18n-ignore: SVG path
    static let mastodon = "M23.268 5.313c-.35-2.578-2.617-4.61-5.304-5.004C17.51.242 15.792 0 11.813 0h-.03c-3.98 0-4.835.242-5.288.309C3.882.692 1.496 2.518.917 5.127.64 6.412.61 7.837.661 9.143c.074 1.874.088 3.745.26 5.611.118 1.24.325 2.47.62 3.68.55 2.237 2.777 4.098 4.96 4.857 2.336.792 4.849.923 7.256.38.265-.061.527-.132.786-.213.585-.184 1.27-.39 1.774-.753a.057.057 0 0 0 .023-.043v-1.809a.052.052 0 0 0-.02-.041.053.053 0 0 0-.046-.01 20.282 20.282 0 0 1-4.709.545c-2.73 0-3.463-1.284-3.674-1.818a5.593 5.593 0 0 1-.319-1.433.053.053 0 0 1 .066-.054c1.517.363 3.072.546 4.632.546.376 0 .75 0 1.125-.01 1.57-.044 3.224-.124 4.768-.422.038-.008.077-.015.11-.024 2.435-.464 4.753-1.92 4.989-5.604.008-.145.03-1.52.03-1.67.002-.512.167-3.63-.024-5.545zm-3.748 9.195h-2.561V8.29c0-1.309-.55-1.976-1.67-1.976-1.23 0-1.846.79-1.846 2.35v3.403h-2.546V8.663c0-1.56-.617-2.35-1.848-2.35-1.112 0-1.668.668-1.67 1.977v6.218H4.822V8.102c0-1.31.337-2.35 1.011-3.12.696-.77 1.608-1.164 2.74-1.164 1.311 0 2.302.5 2.962 1.498l.638 1.06.638-1.06c.66-.999 1.65-1.498 2.96-1.498 1.13 0 2.043.395 2.74 1.164.675.77 1.012 1.81 1.012 3.12z" // i18n-ignore: SVG path
    static let signal = "M12 0q-.934 0-1.83.139l.17 1.111a11 11 0 0 1 3.32 0l.172-1.111A12 12 0 0 0 12 0M9.152.34A12 12 0 0 0 5.77 1.742l.584.961a10.8 10.8 0 0 1 3.066-1.27zm5.696 0-.268 1.094a10.8 10.8 0 0 1 3.066 1.27l.584-.962A12 12 0 0 0 14.848.34M12 2.25a9.75 9.75 0 0 0-8.539 14.459c.074.134.1.292.064.441l-1.013 4.338 4.338-1.013a.62.62 0 0 1 .441.064A9.7 9.7 0 0 0 12 21.75c5.385 0 9.75-4.365 9.75-9.75S17.385 2.25 12 2.25m-7.092.068a12 12 0 0 0-2.59 2.59l.909.664a11 11 0 0 1 2.345-2.345zm14.184 0-.664.909a11 11 0 0 1 2.345 2.345l.909-.664a12 12 0 0 0-2.59-2.59M1.742 5.77A12 12 0 0 0 .34 9.152l1.094.268a10.8 10.8 0 0 1 1.269-3.066zm20.516 0-.961.584a10.8 10.8 0 0 1 1.27 3.066l1.093-.268a12 12 0 0 0-1.402-3.383M.138 10.168A12 12 0 0 0 0 12q0 .934.139 1.83l1.111-.17A11 11 0 0 1 1.125 12q0-.848.125-1.66zm23.723.002-1.111.17q.125.812.125 1.66c0 .848-.042 1.12-.125 1.66l1.111.172a12.1 12.1 0 0 0 0-3.662M1.434 14.58l-1.094.268a12 12 0 0 0 .96 2.591l-.265 1.14 1.096.255.36-1.539-.188-.365a10.8 10.8 0 0 1-.87-2.35m21.133 0a10.8 10.8 0 0 1-1.27 3.067l.962.584a12 12 0 0 0 1.402-3.383zm-1.793 3.848a11 11 0 0 1-2.345 2.345l.664.909a12 12 0 0 0 2.59-2.59zm-19.959 1.1L.357 21.48a1.8 1.8 0 0 0 2.162 2.161l1.954-.455-.256-1.095-1.953.455a.675.675 0 0 1-.81-.81l.454-1.954zm16.832 1.769a10.8 10.8 0 0 1-3.066 1.27l.268 1.093a12 12 0 0 0 3.382-1.402zm-10.94.213-1.54.36.256 1.095 1.139-.266c.814.415 1.683.74 2.591.961l.268-1.094a10.8 10.8 0 0 1-2.35-.869zm3.634 1.24-.172 1.111a12.1 12.1 0 0 0 3.662 0l-.17-1.111q-.812.125-1.66.125a11 11 0 0 1-1.66-.125" // i18n-ignore: SVG path
    static let tiktok = "M12.525.02c1.31-.02 2.61-.01 3.91-.02.08 1.53.63 3.09 1.75 4.17 1.12 1.11 2.7 1.62 4.24 1.79v4.03c-1.44-.05-2.89-.35-4.2-.97-.57-.26-1.1-.59-1.62-.93-.01 2.92.01 5.84-.02 8.75-.08 1.4-.54 2.79-1.35 3.94-1.31 1.92-3.58 3.17-5.91 3.21-1.43.08-2.86-.31-4.08-1.03-2.02-1.19-3.44-3.37-3.65-5.71-.02-.5-.03-1-.01-1.49.18-1.9 1.12-3.72 2.58-4.96 1.66-1.44 3.98-2.13 6.15-1.72.02 1.48-.04 2.96-.04 4.44-.99-.32-2.15-.23-3.02.37-.63.41-1.11 1.04-1.36 1.75-.21.51-.15 1.07-.14 1.61.24 1.64 1.82 3.02 3.5 2.87 1.12-.01 2.19-.66 2.77-1.61.19-.33.4-.67.41-1.06.1-1.79.06-3.57.07-5.36.01-4.03-.01-8.05.02-12.07z" // i18n-ignore: SVG path
    static let linkedin = "M20.45 2H3.55C2.69 2 2 2.67 2 3.5v17c0 .83.69 1.5 1.55 1.5h16.9c.86 0 1.55-.67 1.55-1.5v-17c0-.83-.69-1.5-1.55-1.5zM7.94 18.74H4.97V9.2h2.97zM6.45 7.89a1.72 1.72 0 1 1 0-3.44 1.72 1.72 0 0 1 0 3.44zm12.3 10.85h-2.96V14.1c0-1.11-.02-2.54-1.55-2.54-1.55 0-1.79 1.21-1.79 2.46v4.72H9.49V9.2h2.84v1.3h.04c.39-.75 1.36-1.55 2.8-1.55 3 0 3.56 1.98 3.56 4.55z" // i18n-ignore: SVG path
    static let sms = "M3 4h18a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2H7l-4 3v-3a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2Zm3 5v2h12V9Zm0 4v2h8v-2Z" // i18n-ignore: SVG path
    static let email = "M20 4H4a2 2 0 0 0-2 2v12a2 2 0 0 0 2 2h16a2 2 0 0 0 2-2V6a2 2 0 0 0-2-2Zm0 4-8 5-8-5V6l8 5 8-5v2Z" // i18n-ignore: SVG path
    static let whatsapp = "M17.472 14.382c-.297-.149-1.758-.867-2.03-.967-.273-.099-.471-.148-.67.15-.197.297-.767.966-.94 1.164-.173.199-.347.223-.644.075-.297-.15-1.255-.463-2.39-1.475-.883-.788-1.48-1.761-1.653-2.059-.173-.297-.018-.458.13-.606.134-.133.298-.347.446-.52.149-.174.198-.298.298-.497.099-.198.05-.371-.025-.52-.075-.149-.669-1.612-.916-2.207-.242-.579-.487-.5-.669-.51-.173-.008-.371-.01-.57-.01-.198 0-.52.074-.792.372-.272.297-1.04 1.016-1.04 2.479 0 1.462 1.065 2.875 1.213 3.074.149.198 2.096 3.2 5.077 4.487.709.306 1.262.489 1.694.625.712.227 1.36.195 1.871.118.571-.085 1.758-.719 2.006-1.413.248-.694.248-1.289.173-1.413-.074-.124-.272-.198-.57-.347m-5.421 7.403h-.004a9.87 9.87 0 01-5.031-1.378l-.361-.214-3.741.982.998-3.648-.235-.374a9.86 9.86 0 01-1.51-5.26c.001-5.45 4.436-9.884 9.888-9.884 2.64 0 5.122 1.03 6.988 2.898a9.825 9.825 0 012.893 6.994c-.003 5.45-4.437 9.884-9.885 9.884m8.413-18.297A11.815 11.815 0 0012.05 0C5.495 0 .16 5.335.157 11.892c0 2.096.547 4.142 1.588 5.945L.057 24l6.305-1.654a11.882 11.882 0 005.683 1.448h.005c6.554 0 11.89-5.335 11.893-11.893a11.821 11.821 0 00-3.48-8.413Z" // i18n-ignore: SVG path
    static let telegram = "M11.944 0A12 12 0 0 0 0 12a12 12 0 0 0 12 12 12 12 0 0 0 12-12A12 12 0 0 0 12 0a12 12 0 0 0-.056 0zm4.962 7.224c.1-.002.321.023.465.14a.506.506 0 0 1 .171.325c.016.093.036.306.02.472-.18 1.898-.962 6.502-1.36 8.627-.168.9-.499 1.201-.82 1.23-.696.065-1.225-.46-1.9-.902-1.056-.693-1.653-1.124-2.678-1.8-1.185-.78-.417-1.21.258-1.91.177-.184 3.247-2.977 3.307-3.23.007-.032.014-.15-.056-.212s-.174-.041-.249-.024c-.106.024-1.793 1.14-5.061 3.345-.48.33-.913.49-1.302.48-.428-.008-1.252-.241-1.865-.44-.752-.245-1.349-.374-1.297-.789.027-.216.325-.437.893-.663 3.498-1.524 5.83-2.529 6.998-3.014 3.332-1.386 4.025-1.627 4.476-1.635z" // i18n-ignore: SVG path
    static let link = "M10.6 13.4a1 1 0 0 1 0-1.4l3.5-3.5a3 3 0 1 1 4.2 4.2l-2.1 2.1a1 1 0 1 1-1.4-1.4l2.1-2.1a1 1 0 1 0-1.4-1.4L12 13.4a1 1 0 0 1-1.4 0Zm2.8-2.8a1 1 0 0 1 0 1.4L9.9 15.5a3 3 0 1 1-4.2-4.2l2.1-2.1a1 1 0 0 1 1.4 1.4l-2.1 2.1a1 1 0 1 0 1.4 1.4l3.5-3.5a1 1 0 0 1 1.4 0Z" // i18n-ignore: SVG path
    static let text = "M5 6h14v2H5zm0 5h14v2H5zm0 5h9v2H5z" // i18n-ignore: SVG path
}

/// Platform icon: "phone" or a `ContactPlatform` raw value.
enum ContactIconPlatform: Hashable {
    case phone
    case email
    case sms
    case platform(ContactPlatform)
}

/// Round, decorative platform icon (grey circle + glyph); callers give the accessible name.
struct PlatformIconView: View {
    let platform: ContactIconPlatform
    var size: CGFloat = 46
    /// Monochrome glyph in this colour, without the grey circle (the tinted reach tiles).
    var tint: Color? = nil

    init(_ platform: ContactPlatform, size: CGFloat = 46) {
        self.platform = .platform(platform); self.size = size
    }
    init(phone size: CGFloat = 46) {
        self.platform = .phone; self.size = size
    }

    init(sms size: CGFloat) {
        self.platform = .sms; self.size = size
    }

    init(email size: CGFloat) {
        self.platform = .email; self.size = size
    }

    private var figmaAsset: String? {
        switch platform {
        case .phone: "figma-profile-share-group49"
        case .platform(.instagram): "figma-profile-share-group51"
        default: nil
        }
    }

    private var glyph: String {
        switch platform {
        case .sms: PlatformGlyph.sms
        case .email: PlatformGlyph.email
        case .platform(.bluesky): PlatformGlyph.bluesky
        case .platform(.mastodon): PlatformGlyph.mastodon
        case .platform(.signal): PlatformGlyph.signal
        case .platform(.tiktok): PlatformGlyph.tiktok
        case .platform(.linkedin): PlatformGlyph.linkedin
        case .platform(.whatsapp): PlatformGlyph.whatsapp
        case .platform(.telegram): PlatformGlyph.telegram
        case .platform(.link): PlatformGlyph.link
        default: PlatformGlyph.text
        }
    }

    /// Original line glyphs where no brand glyph is licensed in (web `accentGlyphs`).
    private var tintGlyph: String {
        switch platform {
        case .phone: "M6.6 3h2.9l1.4 4-1.9 1.4a11 11 0 0 0 5.6 5.6l1.4-1.9 4 1.4v2.9a2 2 0 0 1-2 2A15.5 15.5 0 0 1 4.6 5a2 2 0 0 1 2-2Z"
        case .platform(.instagram): "M7 3h10a4 4 0 0 1 4 4v10a4 4 0 0 1-4 4H7a4 4 0 0 1-4-4V7a4 4 0 0 1 4-4Zm0 2a2 2 0 0 0-2 2v10a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2V7a2 2 0 0 0-2-2Zm5 2.5a4.5 4.5 0 1 1 0 9 4.5 4.5 0 0 1 0-9Zm0 2a2.5 2.5 0 1 0 0 5 2.5 2.5 0 0 0 0-5Zm5.2-3.2a1.1 1.1 0 1 1 0 2.2 1.1 1.1 0 0 1 0-2.2Z"
        default: glyph
        }
    }

    var body: some View {
        Group {
            if let tint {
                SVGShape(tintGlyph, viewBox: CGSize(width: 24, height: 24))
                    .fill(tint, style: FillStyle(eoFill: true))
            } else if let figmaAsset {
                Image(figmaAsset)
                    .renderingMode(.original)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                ZStack(alignment: .topLeading) {
                    Circle().fill(Color.hex(0xD9D9D9))
                    SVGShape(glyph, viewBox: CGSize(width: 24, height: 24))
                        .fill(Color.hex(0x161616), style: FillStyle(eoFill: false))
                        .frame(width: size * 24 / 46, height: size * 24 / 46)
                        .offset(x: size * 11 / 46, y: size * 11 / 46)
                }
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// The shared teardrop place pin (32×44, tip at 16,43): accent fill, white outline and dot.
struct PlacePinView: View {
    @Environment(\.theme) private var theme
    var width: CGFloat = 32

    private static let outline = "M16 43C16 43 3 27.6 3 16a13 13 0 0 1 26 0c0 11.6-13 27-13 27z" // i18n-ignore: SVG path

    var body: some View {
        let scale = width / 32
        ZStack(alignment: .topLeading) {
            SVGShape(Self.outline, viewBox: CGSize(width: 32, height: 44)).fill(theme.accent)
            SVGShape(Self.outline, viewBox: CGSize(width: 32, height: 44))
                .stroke(Color.white, style: StrokeStyle(lineWidth: 2 * scale, lineJoin: .round))
            Circle().fill(Color.white)
                .frame(width: 10.4 * scale, height: 10.4 * scale)
                .offset(x: 10.8 * scale, y: 10.8 * scale)
        }
        .frame(width: width, height: 44 * scale)
        .shadow(color: .black.opacity(0.3), radius: 1, x: 0, y: 2)
        .accessibilityHidden(true)
    }
}

/// Small map around a point with the place pin (tip on the point) and an optional label chip.
struct MapPreviewView: View {
    @Environment(\.theme) private var theme
    let point: GeoPoint
    var label: String?
    var small = false
    /// Fills the place it is given, without corners of its own (a sheet's picture).
    var fills = false
    /// Visible span in metres (the web shows zoom 14–16).
    var span: CLLocationDistance = 900

    var body: some View {
        let coordinate = CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude)
        let region = MKCoordinateRegion(center: coordinate, latitudinalMeters: span, longitudinalMeters: span)
        ZStack(alignment: .bottom) {
            Map(initialPosition: .region(region), interactionModes: []) {
                Annotation("", coordinate: coordinate, anchor: .bottom) {
                    PlacePinView()
                }
                .annotationTitles(.hidden)
            }
            .themedMapSurface()
            .allowsHitTesting(false)
            if let label, !label.isEmpty {
                Text(label)
                    .font(.lexend(14.4, .medium))
                    .foregroundStyle(theme.ink)
                    .lineLimit(1)
                    .padding(.horizontal, 14.4).padding(.vertical, 10.4)
                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(theme.page))
                    .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
                    .padding(.bottom, 7.2)
                    .padding(.horizontal, 8)
            }
        }
        .frame(height: fills ? nil : small ? 120 : 180)
        .frame(maxWidth: .infinity, maxHeight: fills ? .infinity : nil)
        .background(theme.surfaceSoft)
        .clipShape(RoundedRectangle(cornerRadius: fills ? 0 : 11, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label.map { L10n.People.a11yMapOf(place: $0) } ?? L10n.People.a11yMapMeetingPlace)
        .accessibilityAddTraits(.isImage)
    }
}

// MARK: Layout and fields

/// Wrapping row of chips/icons (web flex-wrap), centred or leading.
struct ChipFlow: Layout {
    var spacing: CGFloat = 6.4
    var lineSpacing: CGFloat = 6.4
    var centered = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let height = rows.reduce(CGFloat(0)) { $0 + $1.height } + lineSpacing * CGFloat(max(0, rows.count - 1))
        let widest = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? widest, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = arrange(width: bounds.width, subviews: subviews)
        var y = bounds.minY
        for row in rows {
            var x = centered ? bounds.minX + (bounds.width - row.width) / 2 : bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + lineSpacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            if needed > width && !current.indices.isEmpty {
                rows.append(current)
                current = Row()
            }
            current.width = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            current.height = max(current.height, size.height)
            current.indices.append(index)
        }
        if !current.indices.isEmpty { rows.append(current) }
        return rows
    }
}

/// The form's 46pt rounded input (web `.fields input`): 16pt text, 15pt inset, muted placeholder.
struct FieldBox: ViewModifier {
    @Environment(\.theme) private var theme
    var fill: Color?
    func body(content: Content) -> some View {
        content
            .font(.lexend(16))
            .foregroundStyle(theme.ink)
            .textFieldStyle(.plain)
            .padding(.horizontal, 15.2)
            .frame(height: 46)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(fill ?? theme.surfaceStrong))
    }
}

extension View {
    func fieldBox(fill: Color? = nil) -> some View { modifier(FieldBox(fill: fill)) }
}

/// Underlined accent text action ("Remove place", "Change address").
struct TextLink: View {
    @Environment(\.theme) private var theme
    let title: String
    var color: Color?
    var size: CGFloat = 13.6
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.lexend(size))
                .underline()
                .foregroundStyle(color ?? theme.accent)
                .padding(4.8)
        }
        .buttonStyle(.pressableFlat)
    }
}

/// Muted placeholder for TextField prompts.
func fieldPrompt(_ text: String, _ theme: Theme) -> Text {
    Text(text).foregroundStyle(theme.muted)
}
