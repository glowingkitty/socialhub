// Web counterparts: demo-post-media.ts, demo-post-store.ts.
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
    case tooLarge, unsupported, unreadableImage, unreadableVideo, selection

    var errorDescription: String? {
        switch self {
        case .tooLarge: "Each file can be up to 40 MB."
        case .unsupported: "Choose a JPEG, PNG, WebP, GIF, HEIC, MP4, WebM or MOV file."
        case .unreadableImage: "This image couldn’t be opened on this device."
        case .unreadableVideo: "This video couldn’t be played on this device."
        case .selection: "Choose up to eight photos or one video per post."
        }
    }
}

struct DraftPostAttachment: Identifiable, Sendable {
    let media: PostAttachment
    let file: Data
    let thumbnail: Data
    /// Videos: JPEG stills at 15/40/65/90 % so a public video can be checked without decoding it.
    var keyframes: [Data] = []
    var id: UUID { media.id }

    /// What the live core uploads for this attachment.
    var upload: PostUpload { PostUpload(file: file, thumbnail: thumbnail, keyframes: keyframes) }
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
            try PostMediaPreparation.checkSize(received.file)
            let ext = try PostMediaPreparation.videoExtension(received.file)
            let copy = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                .appendingPathExtension(ext)
            try FileManager.default.copyItem(at: received.file, to: copy)
            return PickerPostVideo(url: copy)
        }
    }
}

enum PostMediaPreparation {
    static let byteLimit = 40 * 1024 * 1024
    static let imageLimit = 8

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

    static func image(_ data: Data) throws -> DraftPostAttachment {
        guard data.count <= byteLimit else { throw PostMediaError.tooLarge }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let sourceType = CGImageSourceGetType(source).map({ $0 as String }) else {
            throw PostMediaError.unreadableImage
        }
        let allowed = [UTType.jpeg.identifier, UTType.png.identifier, UTType.webP.identifier,
                       UTType.gif.identifier, UTType.heic.identifier, "public.heif"]
        guard allowed.contains(sourceType) else { throw PostMediaError.unsupported }
        let type: UTType = sourceType == UTType.jpeg.identifier ? .jpeg : .png
        let clean = try thumbnail(source, maxEdge: 2048)
        let grid = try thumbnail(source, maxEdge: 480)
        // Rendered pixels carry the applied orientation without EXIF or GPS.
        return DraftPostAttachment(
            media: PostAttachment(fileExtension: type == .jpeg ? "jpg" : "png", width: clean.width, height: clean.height),
            file: try encode(clean, type: type), thumbnail: try encode(grid, type: .png)
        )
    }

    static func video(_ url: URL) async throws -> DraftPostAttachment {
        try checkSize(url)
        let ext = try videoExtension(url)
        let asset = AVURLAsset(url: url)
        do {
            let duration = try await asset.load(.duration).seconds
            guard duration.isFinite, duration > 0, try await asset.load(.isPlayable),
                  let track = try await asset.loadTracks(withMediaType: .video).first else {
                throw PostMediaError.unreadableVideo
            }
            let size = try await track.load(.naturalSize)
            let transform = try await track.load(.preferredTransform)
            let oriented = CGRect(origin: .zero, size: size).applying(transform)
            let width = Int(abs(oriented.width).rounded())
            let height = Int(abs(oriented.height).rounded())
            guard width > 0, height > 0 else { throw PostMediaError.unreadableVideo }
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 480, height: 480)
            let frame = try await generator.image(at: .zero).image
            // Keyframes (web demo-post-media.ts): JPEG, longest edge 1024.
            let stills = AVAssetImageGenerator(asset: asset)
            stills.appliesPreferredTrackTransform = true
            stills.maximumSize = CGSize(width: LivePosts.keyframeMaxEdge, height: LivePosts.keyframeMaxEdge)
            stills.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 10)
            stills.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 10)
            var keyframes: [Data] = []
            for share in LivePosts.keyframeShares {
                let time = CMTime(seconds: duration * share, preferredTimescale: 600)
                keyframes.append(try encode(try await stills.image(at: time).image, type: .jpeg))
            }
            return DraftPostAttachment(media: PostAttachment(fileExtension: ext, width: width, height: height, duration: duration),
                                       file: try Data(contentsOf: url), thumbnail: try encode(frame, type: .png),
                                       keyframes: keyframes)
        } catch {
            throw PostMediaError.unreadableVideo
        }
    }

    private static func thumbnail(_ source: CGImageSource, maxEdge: Int) throws -> CGImage {
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxEdge,
        ] as CFDictionary
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else {
            throw PostMediaError.unreadableImage
        }
        return image
    }

    private static func encode(_ image: CGImage, type: UTType) throws -> Data {
        let bytes = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(bytes, type.identifier as CFString, 1, nil) else {
            throw PostMediaError.unreadableImage
        }
        let attributes = [kCGImageDestinationLossyCompressionQuality: 0.88] as CFDictionary
        CGImageDestinationAddImage(destination, image, type == .jpeg ? attributes : nil)
        guard CGImageDestinationFinalize(destination) else { throw PostMediaError.unreadableImage }
        return bytes as Data
    }

    static func durationLabel(_ seconds: Double) -> String {
        let rounded = max(1, Int(seconds.rounded()))
        return String(format: "%d:%02d", rounded / 60, rounded % 60)
    }

    /// Synthetic screenshot fixture. The web reference draws the same shapes at run time.
    static func testPhoto() throws -> DraftPostAttachment {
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
        return try image(encode(pixels, type: .png))
    }

    static func testVideo() async throws -> DraftPostAttachment {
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
            return try await video(url)
        } catch {
            if writer.status == .writing { writer.cancelWriting() }
            throw error
        }
    }
}

/// Files live beside the fixture JSON. The caller persists metadata after both files are
/// written and removes them if saving the post fails.
struct LocalPostMediaStore: Sendable {
    let directory: URL

    func url(_ attachment: PostAttachment, thumbnail: Bool = false) -> URL {
        let ext = ["jpg", "png", "mp4", "mov", "webm", "m4v"].contains(attachment.fileExtension)
            ? attachment.fileExtension : "bin"
        let suffix = thumbnail ? "-preview.png" : "." + ext
        return directory.appendingPathComponent(attachment.id.uuidString + suffix)
    }

    func write(_ drafts: [DraftPostAttachment]) throws {
        guard !drafts.isEmpty else { return }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var options: Data.WritingOptions = [.atomic]
        #if os(iOS)
        options.insert(.completeFileProtection)
        #endif
        do {
            for draft in drafts {
                try draft.file.write(to: url(draft.media), options: options)
                try draft.thumbnail.write(to: url(draft.media, thumbnail: true), options: options)
            }
        } catch {
            remove(drafts.map(\.media))
            throw error
        }
    }

    func remove(_ attachments: [PostAttachment]) {
        for attachment in attachments {
            try? FileManager.default.removeItem(at: url(attachment))
            try? FileManager.default.removeItem(at: url(attachment, thumbnail: true))
        }
    }

    func reset() throws {
        if FileManager.default.fileExists(atPath: directory.path) { try FileManager.default.removeItem(at: directory) }
    }

    /// A live post's media, decrypted by the core and kept beside the demo media for this launch
    /// (web demo-post-store.ts `registerRemoteMedia`). Measures images and video posters.
    func storeLive(_ item: LivePostMedia, full: Data, preview: Data?) async throws -> PostAttachment {
        let ext: String = switch item.mime {
        case "image/jpeg": "jpg"
        case "image/png": "png"
        case "video/mp4": "mp4"
        case "video/quicktime": "mov"
        case "video/webm": "webm"
        case "video/x-m4v": "m4v"
        default: item.isVideo ? "mp4" : "bin"
        }
        let poster = preview ?? full
        let size = Self.pixelSize(item.isVideo ? poster : full) ?? (4, 3)
        var attachment = PostAttachment(fileExtension: ext, width: size.0, height: size.1)
        try write([DraftPostAttachment(media: attachment, file: full, thumbnail: poster)])
        if item.isVideo {
            let seconds = (try? await AVURLAsset(url: url(attachment)).load(.duration).seconds) ?? 0
            attachment = PostAttachment(id: attachment.id, fileExtension: ext, width: size.0, height: size.1,
                                        duration: seconds.isFinite && seconds > 0 ? seconds : 1)
        }
        return attachment
    }

    private static func pixelSize(_ data: Data) -> (Int, Int)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int, width > 0, height > 0 else { return nil }
        let orientation = properties[kCGImagePropertyOrientation] as? Int ?? 1
        return orientation >= 5 ? (height, width) : (width, height)
    }
}

struct LocalPostImage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let attachment: PostAttachment
    var thumbnail = false
    var contentMode: ContentMode = .fill
    @State private var data: Data?

    var body: some View {
        let url = model.postMedia.url(attachment, thumbnail: thumbnail)
        Group {
            if let image = PlatformImage.image(data) {
                image.resizable().aspectRatio(contentMode: contentMode)
            } else {
                Rectangle().fill(theme.surfaceStrong)
            }
        }
        .task(id: url) {
            data = nil
            let bytes = await Task.detached { try? Data(contentsOf: url) }.value
            if !Task.isCancelled { data = bytes }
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
