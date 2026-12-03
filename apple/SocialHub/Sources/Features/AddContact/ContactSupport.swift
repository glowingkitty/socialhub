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
import UniformTypeIdentifiers
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// MARK: Pending edit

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
    var importSignal = false
    var recoverContacts = false
}

// MARK: Photos

/// Contact photos as JPEG files (at most 1024 px per side) in Application Support, with
/// complete file protection, so they survive relaunches and are never purged like caches;
/// in memory for UI tests (web: IndexedDB photo store, `photo-store.ts`). Thread-safe so
/// thumbnails decode off the main thread. Photo ids are unique per stored photo: a changed
/// photo gets a new id, and the old one is deleted with its thumbnails.
final class ContactPhotoStore: @unchecked Sendable {
    static let shared = ContactPhotoStore()

    /// Longest side of a stored photo (web `preparePhoto` MAX_SIDE).
    static let maxSide = 1024

    private let lock = NSLock()
    /// UI tests only (no directory): the photos themselves.
    private var memory: [String: Data] = [:]
    private let directory: URL?

    init() {
        // Live mode: photos are held in memory only; the encrypted core journal keeps them (F4).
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
            let folder = url.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            DeviceFiles.excludeFromBackup(folder)
            var options: Data.WritingOptions = [.atomic]
            #if os(iOS)
            options.insert(.completeFileProtection)
            #endif
            do {
                try jpeg.write(to: url, options: options)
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
        return try? Data(contentsOf: url, options: .mappedIfSafe)
    }

    /// Whether a photo with this id exists (cards report "photo" vs "initials" to tests).
    func has(_ id: String?) -> Bool {
        guard let id, !id.isEmpty else { return false }
        lock.lock()
        let inMemory = memory[id] != nil
        lock.unlock()
        if inMemory { return true }
        guard let url = url(id) else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    func delete(_ id: String) {
        lock.lock(); memory[id] = nil; lock.unlock()
        if let url = url(id) { try? FileManager.default.removeItem(at: url) }
        ContactPhotoThumbnails.shared.evict(id)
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
    static let whatsapp = "M17.472 14.382c-.297-.149-1.758-.867-2.03-.967-.273-.099-.471-.148-.67.15-.197.297-.767.966-.94 1.164-.173.199-.347.223-.644.075-.297-.15-1.255-.463-2.39-1.475-.883-.788-1.48-1.761-1.653-2.059-.173-.297-.018-.458.13-.606.134-.133.298-.347.446-.52.149-.174.198-.298.298-.497.099-.198.05-.371-.025-.52-.075-.149-.669-1.612-.916-2.207-.242-.579-.487-.5-.669-.51-.173-.008-.371-.01-.57-.01-.198 0-.52.074-.792.372-.272.297-1.04 1.016-1.04 2.479 0 1.462 1.065 2.875 1.213 3.074.149.198 2.096 3.2 5.077 4.487.709.306 1.262.489 1.694.625.712.227 1.36.195 1.871.118.571-.085 1.758-.719 2.006-1.413.248-.694.248-1.289.173-1.413-.074-.124-.272-.198-.57-.347m-5.421 7.403h-.004a9.87 9.87 0 01-5.031-1.378l-.361-.214-3.741.982.998-3.648-.235-.374a9.86 9.86 0 01-1.51-5.26c.001-5.45 4.436-9.884 9.888-9.884 2.64 0 5.122 1.03 6.988 2.898a9.825 9.825 0 012.893 6.994c-.003 5.45-4.437 9.884-9.885 9.884m8.413-18.297A11.815 11.815 0 0012.05 0C5.495 0 .16 5.335.157 11.892c0 2.096.547 4.142 1.588 5.945L.057 24l6.305-1.654a11.882 11.882 0 005.683 1.448h.005c6.554 0 11.89-5.335 11.893-11.893a11.821 11.821 0 00-3.48-8.413Z"
    static let telegram = "M11.944 0A12 12 0 0 0 0 12a12 12 0 0 0 12 12 12 12 0 0 0 12-12A12 12 0 0 0 12 0a12 12 0 0 0-.056 0zm4.962 7.224c.1-.002.321.023.465.14a.506.506 0 0 1 .171.325c.016.093.036.306.02.472-.18 1.898-.962 6.502-1.36 8.627-.168.9-.499 1.201-.82 1.23-.696.065-1.225-.46-1.9-.902-1.056-.693-1.653-1.124-2.678-1.8-1.185-.78-.417-1.21.258-1.91.177-.184 3.247-2.977 3.307-3.23.007-.032.014-.15-.056-.212s-.174-.041-.249-.024c-.106.024-1.793 1.14-5.061 3.345-.48.33-.913.49-1.302.48-.428-.008-1.252-.241-1.865-.44-.752-.245-1.349-.374-1.297-.789.027-.216.325-.437.893-.663 3.498-1.524 5.83-2.529 6.998-3.014 3.332-1.386 4.025-1.627 4.476-1.635z"
    static let link = "M10.6 13.4a1 1 0 0 1 0-1.4l3.5-3.5a3 3 0 1 1 4.2 4.2l-2.1 2.1a1 1 0 1 1-1.4-1.4l2.1-2.1a1 1 0 1 0-1.4-1.4L12 13.4a1 1 0 0 1-1.4 0Zm2.8-2.8a1 1 0 0 1 0 1.4L9.9 15.5a3 3 0 1 1-4.2-4.2l2.1-2.1a1 1 0 0 1 1.4 1.4l-2.1 2.1a1 1 0 1 0 1.4 1.4l3.5-3.5a1 1 0 0 1 1.4 0Z"
    static let text = "M5 6h14v2H5zm0 5h14v2H5zm0 5h9v2H5z"
}

/// Platform icon: "phone" or a `ContactPlatform` raw value.
enum ContactIconPlatform: Hashable {
    case phone
    case platform(ContactPlatform)
}

/// Round, decorative platform icon (grey circle + glyph); callers give the accessible name.
struct PlatformIconView: View {
    let platform: ContactIconPlatform
    var size: CGFloat = 46

    init(_ platform: ContactPlatform, size: CGFloat = 46) {
        self.platform = .platform(platform); self.size = size
    }
    init(phone size: CGFloat = 46) {
        self.platform = .phone; self.size = size
    }

    private var figmaAsset: String? {
        switch platform {
        case .phone: "figma-profile-share-group49"
        case .platform(.signal): "figma-profile-share-group50"
        case .platform(.instagram): "figma-profile-share-group51"
        default: nil
        }
    }

    private var glyph: String {
        switch platform {
        case .platform(.whatsapp): PlatformGlyph.whatsapp
        case .platform(.telegram): PlatformGlyph.telegram
        case .platform(.link): PlatformGlyph.link
        default: PlatformGlyph.text
        }
    }

    private var profileMonogram: String? {
        switch platform {
        case .platform(let platform) where [.linkedin, .tiktok, .bluesky, .mastodon].contains(platform): platform.monogram
        default: nil
        }
    }

    var body: some View {
        Group {
            if let figmaAsset {
                Image(figmaAsset)
                    .renderingMode(.original)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else if let profileMonogram {
                Text(profileMonogram)
                    .font(.system(size: size * 16 / 46, weight: .semibold))
                    .foregroundStyle(Color.hex(0x161616))
                    .frame(width: size, height: size)
                    .background(Circle().fill(Color.hex(0xD9D9D9)))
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

    private static let outline = "M16 43C16 43 3 27.6 3 16a13 13 0 0 1 26 0c0 11.6-13 27-13 27z"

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
        .frame(height: small ? 120 : 180)
        .frame(maxWidth: .infinity)
        .background(theme.surfaceSoft)
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label.map { "Map of \($0)" } ?? "Map of the meeting place")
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
