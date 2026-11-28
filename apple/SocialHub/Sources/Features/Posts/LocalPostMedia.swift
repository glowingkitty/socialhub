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
        case .tooLarge: "Each photo can be up to 40 MB."
        case .unsupported: "Choose a JPEG, PNG, WebP, GIF, HEIC, MP4, WebM or MOV file."
        case .unreadableImage: "This image couldn’t be opened on this device."
        case .unreadableVideo: "This video couldn’t be played on this device."
        case .selection: ComposerCopy.selection
        case .tooManyPhotos: ComposerCopy.tooManyPhotos
        case .tooDetailed: "This picture is too detailed to prepare. Try another one."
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
               size > PostMediaLimits.maxVideoSourceBytes {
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
}

/// Files live beside the fixture JSON (demo posts) or in this launch's folder (live posts). The
/// caller persists metadata after the files are written and removes them if saving fails.
struct LocalPostMediaStore: Sendable {
    let directory: URL

    func url(_ attachment: PostAttachment, thumbnail: Bool = false) -> URL {
        url(attachment, thumbnail ? .thumb : .full)
    }

    func url(_ attachment: PostAttachment, _ part: LocalMediaPart) -> URL {
        let id = attachment.id.uuidString
        switch part {
        case .thumb: return directory.appendingPathComponent(id + "-preview.png")
        case .feed: return directory.appendingPathComponent(id + "-feed.jpg")
        case .poster: return directory.appendingPathComponent(id + "-poster.jpg")
        case .full:
            let ext = ["jpg", "png", "mp4", "mov", "webm", "m4v"].contains(attachment.fileExtension) ? attachment.fileExtension : "bin"
            return directory.appendingPathComponent(id + "." + ext)
        }
    }

    func exists(_ attachment: PostAttachment, _ part: LocalMediaPart) -> Bool {
        FileManager.default.fileExists(atPath: url(attachment, part).path)
    }

    /// The first of `parts` that is on disk.
    func available(_ attachment: PostAttachment, _ parts: [LocalMediaPart]) -> URL? {
        parts.lazy.map { url(attachment, $0) }.first { FileManager.default.fileExists(atPath: $0.path) }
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
        var written: [PostAttachment] = []
        do {
            for item in prepared {
                let attachment = PostAttachment(id: UUID(uuidString: item.id) ?? UUID(), fileExtension: item.fileExtension,
                                                width: item.width, height: item.height, duration: item.duration)
                written.append(attachment)
                try files.data(item, .full).write(to: url(attachment, .full), options: options)
                try files.data(item, .thumb).write(to: url(attachment, .thumb), options: options)
                if files.exists(item, .feed) { try files.data(item, .feed).write(to: url(attachment, .feed), options: options) }
                if item.hasPoster { try files.data(item, .poster).write(to: url(attachment, .poster), options: options) }
            }
        } catch {
            remove(written)
            throw error
        }
        return written
    }

    func remove(_ attachments: [PostAttachment]) {
        for attachment in attachments {
            for part in [LocalMediaPart.full, .thumb, .feed, .poster] { try? FileManager.default.removeItem(at: url(attachment, part)) }
        }
    }

    func reset() throws {
        if FileManager.default.fileExists(atPath: directory.path) { try FileManager.default.removeItem(at: directory) }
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
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let size = Self.pixelSize(data) ?? (4, 3)
        let attachment = PostAttachment(fileExtension: Self.fileExtension(item.mime, video: item.isVideo), width: size.0,
                                        height: size.1, duration: item.isVideo ? 0 : nil)
        // The first part also stands in for the sizes the post doesn't have.
        let parts: [LocalMediaPart] = switch part {
        case .thumb: [.thumb]
        case .feed, .poster: [.thumb, .feed]
        case .full: [.full]
        }
        for local in parts { try data.write(to: url(attachment, local), options: options) }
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
        }
        try data.write(to: url(attachment, local), options: options)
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
/// reloads when a live post's larger size arrives.
struct LocalPostImage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let attachment: PostAttachment
    var part: LocalMediaPart = .full
    var contentMode: ContentMode = .fill
    @State private var base: Data?
    @State private var top: Data?

    init(attachment: PostAttachment, part: LocalMediaPart, contentMode: ContentMode = .fill) {
        self.attachment = attachment
        self.part = part
        self.contentMode = contentMode
    }

    init(attachment: PostAttachment, thumbnail: Bool = false, contentMode: ContentMode = .fill) {
        self.init(attachment: attachment, part: thumbnail ? .thumb : (attachment.isVideo ? .feed : .full), contentMode: contentMode)
    }

    /// The image shown when it's ready, and what stays underneath until then.
    private var chains: (top: [LocalMediaPart], base: [LocalMediaPart]) {
        let photo = !attachment.isVideo
        switch part {
        case .thumb: return (photo ? [.thumb, .feed, .full] : [.thumb, .feed], [])
        case .feed: return (photo ? [.feed, .full] : [.feed, .poster], [.thumb])
        case .full: return (photo ? [.full] : [.poster, .feed], [.feed, .thumb])
        case .poster: return ([.poster, .feed], [.feed, .thumb])
        }
    }

    var body: some View {
        let store = model.postMedia
        let chains = self.chains
        ZStack {
            if let image = PlatformImage.image(base) {
                image.resizable().aspectRatio(contentMode: contentMode)
            } else if top == nil {
                Rectangle().fill(theme.surfaceStrong)
            }
            if let image = PlatformImage.image(top) {
                image.resizable().aspectRatio(contentMode: contentMode)
            }
        }
        .task(id: "\(attachment.id)-\(part)-\(model.liveMediaRevision)") {
            let loaded = await Task.detached { () -> (Data?, Data?) in
                let top = store.available(attachment, chains.top).flatMap { try? Data(contentsOf: $0) }
                let base = top == nil || !chains.base.isEmpty
                    ? store.available(attachment, chains.base).flatMap { try? Data(contentsOf: $0) } : nil
                return (top, base)
            }.value
            guard !Task.isCancelled else { return }
            if let lower = loaded.1 { base = lower }
            if let upper = loaded.0 { top = upper }
        }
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
