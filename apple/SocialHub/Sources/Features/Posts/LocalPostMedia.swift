// Picked photos and videos, the demo's local post media (thumb, feed and full files beside the
// fixture JSON), live posts' decrypted media (thumb and feed with the feed; the full photo or
// video only when the viewer opens it) and the progressive image view: the smaller size stays
// underneath until the larger one has loaded, so nothing visibly swaps or flashes.
//
// Web counterparts: demo-post-media.ts, demo-post-store.ts (registerRemoteMedia, loadFullMedia),
// PostCard.tsx and PostMediaViewer.tsx (feed over the thumb, full in the viewer).
import AVFoundation
import CoreGraphics
import CoreTransferable
import CoreVideo
import Foundation
import ImageIO
import SocialHubKit
import SwiftUI
import UniformTypeIdentifiers

enum PostMediaError: LocalizedError {
    case tooLarge, unsupported, unreadableImage, unreadableVideo, selection, tooManyPhotos, tooDetailed

    var errorDescription: String? {
        switch self {
        case .tooLarge: L10n.Chats.photoTooLarge
        case .unsupported: L10n.Composer.localUnsupported
        case .unreadableImage: L10n.Composer.imageUnreadable
        case .unreadableVideo: L10n.Composer.videoUnreadable
        case .selection: ComposerCopy.selection
        case .tooManyPhotos: ComposerCopy.tooManyPhotos
        case .tooDetailed: L10n.Composer.pictureTooDetailed
        }
    }
}

struct PickerPostImage: Transferable {
    let data: Data

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { received in
            try PostMediaPreparation.checkSize(received.file)
            return PickerPostImage(data: try Data(contentsOf: received.file))
        }
        DataRepresentation(importedContentType: .image) { data in
            guard data.count <= PostMediaPreparation.byteLimit else { throw PostMediaError.tooLarge }
            return PickerPostImage(data: data)
        }
    }
}

struct PickerPostVideo: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in
            // Videos are transcoded on this device, so the source may be large (web 4 GiB).
            if let size = try received.file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
               Int64(size) > PostMediaLimits.maxVideoSourceBytes {
                throw PostVideoError.tooLarge
            }
            let ext = try PostMediaPreparation.videoExtension(received.file)
            let copy = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                .appendingPathExtension(ext)
            try FileManager.default.copyItem(at: received.file, to: copy)
            return PickerPostVideo(url: copy)
        }
    }
}

enum PostMediaPreparation {
    static let byteLimit = PostMediaLimits.maxFileBytes
    static let imageLimit = PostMediaLimits.maxImages

    static func checkSize(_ url: URL) throws {
        if let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > byteLimit {
            throw PostMediaError.tooLarge
        }
    }

    static func videoExtension(_ url: URL) throws -> String {
        let ext = url.pathExtension.lowercased()
        guard ["mov", "mp4", "webm", "m4v"].contains(ext) else { throw PostMediaError.unsupported }
        return ext
    }

    static func durationLabel(_ seconds: Double) -> String {
        let rounded = max(1, Int(seconds.rounded()))
        return String(format: "%d:%02d", rounded / 60, rounded % 60)
    }

    /// Synthetic screenshot fixture. The web reference draws the same shapes at run time.
    static func testPhoto(id: String = UUID().uuidString, files: PostDraftFiles) throws -> PreparedPostMedia {
        guard let context = CGContext(data: nil, width: 480, height: 300, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw PostMediaError.unreadableImage
        }
        context.translateBy(x: 0, y: 300)
        context.scaleBy(x: 1, y: -1)
        func fill(_ rect: CGRect, _ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, ellipse: Bool = false) {
            context.setFillColor(red: red / 255, green: green / 255, blue: blue / 255, alpha: 1)
            if ellipse { context.fillEllipse(in: rect) } else { context.fill(rect) }
        }
        fill(CGRect(x: 0, y: 0, width: 480, height: 300), 234, 185, 113)
        fill(CGRect(x: 0, y: 175, width: 480, height: 125), 54, 122, 113)
        fill(CGRect(x: 270, y: 41, width: 104, height: 104), 255, 242, 212, ellipse: true)
        fill(CGRect(x: 86, y: 138, width: 118, height: 115), 186, 92, 73)
        guard let pixels = context.makeImage() else { throw PostMediaError.unreadableImage }
        return try PostMediaProcessing.photo(png(pixels), id: id, files: files)
    }

    /// Horizontal colour bands (the web composer previews' `stripes`), as a prepared photo.
    static func stripes(id: String, colours: [UInt32], files: PostDraftFiles) throws -> PreparedPostMedia {
        let width = 1280, height = 960, band = height / max(1, colours.count)
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            throw PostMediaError.unreadableImage
        }
        for (index, colour) in colours.enumerated() {
            context.setFillColor(red: CGFloat((colour >> 16) & 0xff) / 255, green: CGFloat((colour >> 8) & 0xff) / 255,
                                 blue: CGFloat(colour & 0xff) / 255, alpha: 1)
            // Core Graphics draws bottom-up: the first colour is the top band, as on the web.
            context.fill(CGRect(x: 0, y: height - (index + 1) * band, width: width, height: band))
        }
        guard let pixels = context.makeImage() else { throw PostMediaError.unreadableImage }
        return try PostMediaProcessing.photo(png(pixels), id: id, files: files)
    }

    private static func png(_ image: CGImage) throws -> Data {
        let bytes = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(bytes, UTType.png.identifier as CFString, 1, nil) else {
            throw PostMediaError.unreadableImage
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw PostMediaError.unreadableImage }
        return bytes as Data
    }

    static func testVideo(id: String = UUID().uuidString, files: PostDraftFiles,
                          progress: @escaping PostMediaProcessing.Progress = { _ in }) async throws -> PreparedPostMedia {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("mp4")
        defer { try? FileManager.default.removeItem(at: url) }
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let width = 120, height = 80
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
        ])
        guard writer.canAdd(input) else { throw PostMediaError.unreadableVideo }
        writer.add(input)
        guard writer.startWriting() else { throw PostMediaError.unreadableVideo }
        writer.startSession(atSourceTime: .zero)
        do {
            for frame in 0..<18 {
                while !input.isReadyForMoreMediaData {
                    guard writer.status == .writing else { throw PostMediaError.unreadableVideo }
                    try await Task.sleep(for: .milliseconds(5))
                }
                guard let pool = adaptor.pixelBufferPool else { throw PostMediaError.unreadableVideo }
                var buffer: CVPixelBuffer?
                CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
                guard let buffer else { throw PostMediaError.unreadableVideo }
                CVPixelBufferLockBaseAddress(buffer, [])
                if let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height,
                                           bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                                           space: CGColorSpaceCreateDeviceRGB(),
                                           bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) {
                    context.setFillColor(red: 0.21, green: 0.48, blue: 0.44, alpha: 1)
                    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
                    context.setFillColor(red: 0.92, green: 0.73, blue: 0.44, alpha: 1)
                    context.fill(CGRect(x: frame * 4, y: 20, width: 26, height: 40))
                }
                CVPixelBufferUnlockBaseAddress(buffer, [])
                guard adaptor.append(buffer, withPresentationTime: CMTime(value: Int64(frame), timescale: 24)) else {
                    throw PostMediaError.unreadableVideo
                }
            }
            input.markAsFinished()
            writer.endSession(atSourceTime: CMTime(value: 18, timescale: 24))
            await writer.finishWriting()
            guard writer.status == .completed else { throw PostMediaError.unreadableVideo }
            return try await PostMediaProcessing.video(url, id: id, files: files, progress: progress)
        } catch {
            if writer.status == .writing { writer.cancelWriting() }
            throw error
        }
    }
}

/// The sizes of a post attachment stored on this device.
enum LocalMediaPart: Sendable {
    /// Grid (480 px): photo, or the video's poster.
    case thumb
    /// Cards (1280 px).
    case feed
    /// The viewer: the full photo, or the video file.
    case full
    /// Videos in the viewer: the poster at full size.
    case poster
    case document
}

/// Files live beside the fixture JSON (demo posts) or in this launch's folder (live posts). The
/// caller persists metadata after the files are written and removes them if saving fails.
///
/// Own media (demo and guest posts, `SocialHubDemo|SocialHubLive/post-media`) are sealed outside
/// the temporary folder (`<id>.<ext>.sealed`, purpose `post-media`; SocialHubKit
/// PrivateWorkingFiles.swift, docs/legal/data-inventory.md): views and players get a protected
/// working copy in the temporary folder. Plaintext media of older builds are sealed and shredded
/// at launch (`migrate`).
struct LocalPostMediaStore: Sendable {
    static let purpose = "post-media"
    let directory: URL
    /// Decrypted media of live posts: a folder per launch in the temporary directory, never in
    /// backups, removed on sign-out and swept in the background at the next launch
    /// (data-inventory F5). The views read files (AVPlayer and image decoding need them), so the
    /// "cache" is this short-lived folder rather than memory.
    let liveDirectory: URL
    let liveIDs: LiveMediaIDs
    private let kept: PrivateWorkingFiles

    init(directory: URL, liveDirectory: URL = LocalPostMediaStore.liveRoot.appendingPathComponent(UUID().uuidString, isDirectory: true),
         container: String? = nil) {
        self.directory = directory
        self.liveDirectory = liveDirectory
        self.liveIDs = LiveMediaIDs()
        kept = PrivateWorkingFiles(directory: directory, purpose: Self.purpose, container: container)
    }

    /// Seals own media an older build kept in plaintext (launch, in the background).
    func migrate() { kept.migrateAll() }

    /// A decrypted copy of an own attachment's part in `folder` (the data export), complete file
    /// protection; nil when there is none. The caller removes the folder when done.
    func exportCopy(_ attachment: PostAttachment, _ part: LocalMediaPart = .full, into folder: URL) -> URL? {
        guard exists(attachment, part), let data = try? Data(contentsOf: url(attachment, part)) else { return nil }
        let target = folder.appendingPathComponent(name(attachment, part))
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: target, options: options)
        } catch {
            return nil
        }
        return target
    }

    static var liveRoot: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("SocialHubLiveMedia", isDirectory: true)
    }

    /// Earlier launches' decrypted media; run at low priority so it never delays loading.
    static func sweepEarlierLaunches(keeping current: URL) {
        let fm = FileManager.default
        guard let folders = try? fm.contentsOfDirectory(at: liveRoot, includingPropertiesForKeys: nil) else { return }
        for folder in folders where folder.lastPathComponent != current.lastPathComponent {
            try? fm.removeItem(at: folder)
        }
    }

    /// Sign-out or account deletion: this launch's decrypted media too.
    func wipeLive() {
        liveIDs.removeAll()
        try? FileManager.default.removeItem(at: liveDirectory)
    }


    func url(_ attachment: PostAttachment, thumbnail: Bool = false) -> URL {
        url(attachment, thumbnail ? .thumb : .full)
    }

    private func name(_ attachment: PostAttachment, _ part: LocalMediaPart) -> String {
        let id = attachment.id.uuidString
        switch part {
        case .thumb: return id + "-preview.png"
        case .feed: return id + "-feed.jpg"
        case .poster: return id + "-poster.jpg"
        case .document: return id + "-document"
        case .full:
            let ext = ["jpg", "png", "mp4", "mov", "webm", "m4v", "wav"].contains(attachment.fileExtension) ? attachment.fileExtension : "bin"
            return id + "." + ext
        }
    }

    /// A file URL for the part: live media in this launch's folder; own media a protected
    /// working copy, decrypted when needed.
    func url(_ attachment: PostAttachment, _ part: LocalMediaPart) -> URL {
        if liveIDs.contains(attachment.id) { return liveDirectory.appendingPathComponent(name(attachment, part)) }
        return kept.url(name(attachment, part))
    }

    func exists(_ attachment: PostAttachment, _ part: LocalMediaPart) -> Bool {
        if liveIDs.contains(attachment.id) {
            return FileManager.default.fileExists(atPath: liveDirectory.appendingPathComponent(name(attachment, part)).path)
        }
        return kept.exists(name(attachment, part))
    }

    /// The first of `parts` that is on disk.
    func available(_ attachment: PostAttachment, _ parts: [LocalMediaPart]) -> URL? {
        parts.first { exists(attachment, $0) }.map { url(attachment, $0) }
    }

    /// Writes a part: live media to this launch's folder, own media sealed.
    private func put(_ data: Data, _ attachment: PostAttachment, _ part: LocalMediaPart) throws {
        if liveIDs.contains(attachment.id) {
            try data.write(to: liveDirectory.appendingPathComponent(name(attachment, part)), options: options)
        } else {
            try kept.write(data, name(attachment, part))
        }
    }

    private var options: Data.WritingOptions {
        var options: Data.WritingOptions = [.atomic]
        #if os(iOS)
        options.insert(.completeFileProtection)
        #endif
        return options
    }

    /// Copies prepared composer media (full, feed and thumb) for a demo post saved on this device.
    func write(_ prepared: [PreparedPostMedia], from files: PostDraftFiles) throws -> [PostAttachment] {
        guard !prepared.isEmpty else { return [] }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        DeviceFiles.excludeFromBackup(directory)
        var written: [PostAttachment] = []
        do {
            for item in prepared {
                let attachment = PostAttachment(id: UUID(uuidString: item.id) ?? UUID(), fileExtension: item.fileExtension,
                                                width: item.width, height: item.height, duration: item.duration, document: item.document)
                written.append(attachment)
                try put(files.data(item, .full), attachment, .full)
                if item.isAudio { continue }
                try put(files.data(item, .thumb), attachment, .thumb)
                if files.exists(item, .feed) { try put(files.data(item, .feed), attachment, .feed) }
                if item.hasPoster { try put(files.data(item, .poster), attachment, .poster) }
                if item.document != nil { try put(files.data(item, .document), attachment, .document) }
            }
        } catch {
            remove(written)
            throw error
        }
        return written
    }

    func remove(_ attachments: [PostAttachment]) {
        for attachment in attachments {
            for part in [LocalMediaPart.full, .thumb, .feed, .poster, .document] {
                if liveIDs.contains(attachment.id) {
                    try? FileManager.default.removeItem(at: liveDirectory.appendingPathComponent(name(attachment, part)))
                } else {
                    kept.remove(name(attachment, part))
                }
            }
        }
    }

    /// Removes every own media file, its working copies and its key (reset, sign-out).
    func reset() throws {
        kept.clear()
    }

    static func fileExtension(_ mime: String, video: Bool) -> String {
        switch mime {
        case "image/jpeg": "jpg"
        case "image/png": "png"
        case "video/mp4": "mp4"
        case "video/quicktime": "mov"
        case "video/webm": "webm"
        case "video/x-m4v": "m4v"
        default: video ? "mp4" : "bin"
        }
    }

    /// The first part of a live post's media item, decrypted by the core: it creates the
    /// attachment, measured from this image (web `registerRemoteMedia`). A video's duration is
    /// unknown (0) until the viewer loaded the file.
    func storeLiveFirst(_ item: LivePostMedia, part: PostMediaPart, data: Data) throws -> PostAttachment {
        try FileManager.default.createDirectory(at: liveDirectory, withIntermediateDirectories: true)
        DeviceFiles.excludeFromBackup(Self.liveRoot)
        let size = Self.pixelSize(data) ?? (4, 3)
        let attachment = PostAttachment(fileExtension: Self.fileExtension(item.mime, video: item.isVideo), width: size.0,
                                        height: size.1, duration: item.isVideo ? 0 : nil, document: item.document)
        liveIDs.insert(attachment.id)
        // The first part also stands in for the sizes the post doesn't have.
        let parts: [LocalMediaPart] = switch part {
        case .thumb: [.thumb]
        case .feed, .poster: [.thumb, .feed]
        case .full: [.full]
        case .document: []
        }
        for local in parts { try put(data, attachment, local) }
        return attachment
    }

    /// A later part (feed for cards; poster or full for the viewer). The full video returns the
    /// attachment with its duration.
    func storeLive(_ attachment: PostAttachment, part: PostMediaPart, data: Data) async throws -> PostAttachment {
        let local: LocalMediaPart = switch part {
        case .thumb: .thumb
        case .feed: .feed
        case .poster: .poster
        case .full: .full
        case .document: .document
        }
        try put(data, attachment, local)
        guard part == .full, attachment.isVideo else { return attachment }
        let seconds = (try? await AVURLAsset(url: url(attachment, .full)).load(.duration).seconds) ?? 0
        return PostAttachment(id: attachment.id, fileExtension: attachment.fileExtension, width: attachment.width,
                              height: attachment.height, duration: seconds.isFinite && seconds > 0 ? seconds : 0)
    }

    private static func pixelSize(_ data: Data) -> (Int, Int)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let size = PostMediaProcessing.orientedSize(source) else { return nil }
        return (size.width, size.height)
    }
}

/// A post attachment's image at one size. The next smaller size stays underneath until it has
/// loaded (thumb under the feed size in cards, feed under the full photo in the viewer), and it
/// reloads when a live post's larger size arrives. Files read ahead by `prefetch` (the next
/// posts of the feed) show on the first frame.
struct LocalPostImage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let attachment: PostAttachment
    var part: LocalMediaPart = .full
    var contentMode: ContentMode = .fill
    /// A received post's author: its photos are checked when Sensitive Content Warning is on and
    /// the author isn't a close friend (SensitiveImageGuard.swift). Nil: never checked.
    var sensitiveAuthor: String?
    @State private var base: Data?
    @State private var top: Data?

    /// The same image, blurred with "Show anyway" when the system finds nudity in a photo from
    /// `author` (someone else, not a close friend, with the system setting on).
    func checkingSensitive(from author: String?) -> LocalPostImage {
        var copy = self
        copy.sensitiveAuthor = author
        return copy
    }

    init(attachment: PostAttachment, part: LocalMediaPart, contentMode: ContentMode = .fill) {
        self.attachment = attachment
        self.part = part
        self.contentMode = contentMode
    }

    init(attachment: PostAttachment, thumbnail: Bool = false, contentMode: ContentMode = .fill) {
        self.init(attachment: attachment, part: thumbnail ? .thumb : (attachment.isVideo ? .feed : .full), contentMode: contentMode)
    }

    /// The image shown when it's ready, and what stays underneath until then.
    nonisolated static func chains(_ attachment: PostAttachment, _ part: LocalMediaPart) -> (top: [LocalMediaPart], base: [LocalMediaPart]) {
        let photo = !attachment.isVideo
        switch part {
        case .thumb: return (photo ? [.thumb, .feed, .full] : [.thumb, .feed], [])
        case .feed: return (photo ? [.feed, .full] : [.feed, .poster], [.thumb])
        case .full: return (photo ? [.full] : [.poster, .feed], [.feed, .thumb])
        case .poster: return ([.poster, .feed], [.feed, .thumb])
        case .document: return ([], [])
        }
    }

    /// Reads the files (off the main thread).
    nonisolated static func load(_ store: LocalPostMediaStore, _ attachment: PostAttachment, _ part: LocalMediaPart) -> (top: Data?, base: Data?) {
        let chains = chains(attachment, part)
        let top = store.available(attachment, chains.top).flatMap { try? Data(contentsOf: $0) }
        let base = top == nil || !chains.base.isEmpty
            ? store.available(attachment, chains.base).flatMap { try? Data(contentsOf: $0) } : nil
        return (top, base)
    }

    /// Reads the next posts' images before they scroll in (web `prefetchImages`).
    nonisolated static func prefetch(_ store: LocalPostMediaStore, _ attachment: PostAttachment, _ part: LocalMediaPart) {
        guard LocalPostImageCache.shared.begin(attachment, part) else { return }
        Task.detached(priority: .utility) {
            let loaded = load(store, attachment, part)
            LocalPostImageCache.shared.store(attachment, part, top: loaded.top, base: loaded.base)
        }
    }

    var body: some View {
        let store = model.postMedia
        let part = self.part
        let attachment = self.attachment
        let cached = top == nil && base == nil ? LocalPostImageCache.shared.entry(attachment, part) : nil
        let shownBase = base ?? cached?.base
        let shownTop = top ?? cached?.top
        ZStack {
            if let image = PlatformImage.image(shownBase) {
                image.resizable().aspectRatio(contentMode: contentMode)
            } else if shownTop == nil {
                Rectangle().fill(theme.surfaceStrong)
            }
            if let image = PlatformImage.image(shownTop) {
                image.resizable().aspectRatio(contentMode: contentMode)
            }
        }
        .sensitiveImageGuard(key: attachment.id.uuidString,
                             check: sensitiveAuthor != nil && !attachment.isVideo && model.checksImages(from: sensitiveAuthor),
                             data: shownTop ?? shownBase, compact: part == .thumb)
        .task(id: "\(attachment.id)-\(part)-\(model.liveMediaRevision)") {
            let loaded = await Task.detached { Self.load(store, attachment, part) }.value
            guard !Task.isCancelled else { return }
            LocalPostImageCache.shared.store(attachment, part, top: loaded.top, base: loaded.base)
            if let lower = loaded.base { base = lower }
            if let upper = loaded.top { top = upper }
        }
    }
}

/// The bytes of recently shown or prefetched post images, by attachment and size (NSCache drops
/// them under memory pressure).
final class LocalPostImageCache: @unchecked Sendable {
    static let shared = LocalPostImageCache()

    final class Entry {
        let top: Data?
        let base: Data?
        init(top: Data?, base: Data?) { self.top = top; self.base = base }
    }

    private let cache = NSCache<NSString, Entry>()
    private let lock = NSLock()
    private var loading: Set<String> = []

    private init() {
        cache.countLimit = 120
        cache.totalCostLimit = 96 * 1024 * 1024
    }

    private static func key(_ attachment: PostAttachment, _ part: LocalMediaPart) -> String {
        "\(attachment.id.uuidString)-\(part)"
    }

    func entry(_ attachment: PostAttachment, _ part: LocalMediaPart) -> Entry? {
        cache.object(forKey: Self.key(attachment, part) as NSString)
    }

    /// False when the image is cached or already loading.
    func begin(_ attachment: PostAttachment, _ part: LocalMediaPart) -> Bool {
        let key = Self.key(attachment, part)
        guard cache.object(forKey: key as NSString) == nil else { return false }
        return lock.withLock { loading.insert(key).inserted }
    }

    func store(_ attachment: PostAttachment, _ part: LocalMediaPart, top: Data?, base: Data?) {
        let key = Self.key(attachment, part)
        lock.withLock { _ = loading.remove(key) }
        guard top != nil || base != nil else { return }
        cache.setObject(Entry(top: top, base: base), forKey: key as NSString, cost: (top?.count ?? 0) + (base?.count ?? 0))
    }
}

struct PostMediaBadge: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.lexend(12))
            .foregroundStyle(Color.white)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(.black.opacity(0.72), in: Capsule())
    }
}

/// Ids of live attachments (thread-safe; shared by copies of the store).
final class LiveMediaIDs: @unchecked Sendable {
    private let lock = NSLock()
    private var ids: Set<UUID> = []
    func insert(_ id: UUID) { lock.lock(); ids.insert(id); lock.unlock() }
    func contains(_ id: UUID) -> Bool { lock.lock(); defer { lock.unlock() }; return ids.contains(id) }
    func removeAll() { lock.lock(); ids = []; lock.unlock() }
}
