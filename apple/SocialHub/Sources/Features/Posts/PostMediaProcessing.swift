// Post attachments are prepared on this device as soon as they are attached, before any upload.
// The sizes, limits and the remux/transcode decision come from the kit (PostMediaPolicy.swift);
// this file carries them out with ImageIO and AVFoundation and writes the files into the post
// draft folder (`PostDraftFiles`), so a draft survives the app being closed.
//
// - Photos: orientation applied and drawn into 8-bit sRGB (alpha flattened onto white, HDR and
//   wide gamut mapped to SDR), then encoded as JPEG (quality 0.82, stepped down until a variant
//   fits) in three sizes: thumb 480, feed 1280 and full 2560 px on the long edge, never upscaled.
//   A CGImage is encoded, not the source, so no EXIF, GPS or maker metadata is carried over.
//   HEIC, PNG, WebP and GIF sources all become JPEG.
// - Videos: AVAssetReader → AVAssetWriter. Within the policy the samples are copied into a fresh
//   MP4 (no re-encode); otherwise H.264 at most 1920×1080 and 30 fps with an explicit bitrate
//   (4.5 Mbps, 2.5 Mbps up to 720p, never above the source), a key frame every 2 s, HDR tone-mapped
//   to SDR BT.709 by the video composition, AAC 128 kbps. The MP4 has its index at the front and
//   no metadata (location, device, dates). Then a poster in the three sizes and four keyframes
//   (AVAssetImageGenerator). Progress is reported for the "Preparing video… N%" tile.
//
// Web counterparts: frontend/src/lib/demo-post-media.ts, frontend/src/lib/post-video.ts,
// frontend/src/lib/post-media-limits.ts
import AVFoundation
import CoreGraphics
import CoreMedia
import Foundation
import ImageIO
import SocialHubKit
import UniformTypeIdentifiers

/// Lets AVFoundation objects cross into the reader/writer callbacks (they're used from one queue at a time).
private struct Unchecked<Value>: @unchecked Sendable {
    let value: Value
}

/// Resumes a continuation once, whichever callback gets there first.
private final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Never>?
    init(_ continuation: CheckedContinuation<Void, Never>) { self.continuation = continuation }
    func resume() {
        let pending = lock.withLock { () -> CheckedContinuation<Void, Never>? in
            defer { continuation = nil }
            return continuation
        }
        pending?.resume()
    }
}

enum PostMediaProcessing {
    typealias Progress = @Sendable (Double) -> Void

    static let photoTypes: Set<String> = [UTType.jpeg.identifier, UTType.png.identifier, UTType.webP.identifier,
                                          UTType.gif.identifier, UTType.heic.identifier, UTType.heif.identifier]

    // MARK: Photos

    /// Reads the original photo locally before JPEG generation removes its metadata.
    static func photoGPS(_ data: Data) -> GeoPoint? {
        guard data.count <= PostMediaLimits.maxFileBytes,
              let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let gps = properties[kCGImagePropertyGPSDictionary] as? [CFString: Any],
              let latitude = gps[kCGImagePropertyGPSLatitude] as? Double,
              let longitude = gps[kCGImagePropertyGPSLongitude] as? Double,
              let ns = gps[kCGImagePropertyGPSLatitudeRef] as? String,
              let ew = gps[kCGImagePropertyGPSLongitudeRef] as? String,
              ["N", "S"].contains(ns), ["E", "W"].contains(ew),
              latitude.isFinite, longitude.isFinite,
              (0...90).contains(latitude), (0...180).contains(longitude) else { return nil }
        return GeoPoint(latitude: ns == "S" ? -latitude : latitude, longitude: ew == "W" ? -longitude : longitude)
    }

    /// The three JPEG variants of a photo, written to `files`.
    static func photo(_ data: Data, id: String = UUID().uuidString, files: PostDraftFiles) throws -> PreparedPostMedia {
        guard data.count <= PostMediaLimits.maxFileBytes else { throw PostMediaError.tooLarge }
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let type = CGImageSourceGetType(source) as String? else {
            throw PostMediaError.unreadableImage
        }
        guard photoTypes.contains(type) else { throw PostMediaError.unsupported }
        guard let size = orientedSize(source) else { throw PostMediaError.unreadableImage }
        let longEdge = max(size.width, size.height)
        var item = PreparedPostMedia(id: id, kind: .image, fileExtension: "jpg", width: size.width, height: size.height)
        try files.prepareFolder(id)
        do {
            for variant in [PostImageVariant.full, .feed, .thumb] {
                let image = try render(source, maxEdge: min(variant.maxEdge, longEdge))
                let jpeg = try encodeJPEG(image, maxBytes: variant.maxBytes)
                switch variant {
                case .full:
                    item.width = image.width
                    item.height = image.height
                    item.fileBytes = jpeg.count
                    try files.write(jpeg, item, .full)
                case .feed: try files.write(jpeg, item, .feed)
                case .thumb: try files.write(jpeg, item, .thumb)
                }
            }
        } catch {
            files.remove(id)
            throw error
        }
        return item
    }

    /// Pixel size with the EXIF orientation applied.
    static func orientedSize(_ source: CGImageSource) -> PixelSize? {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int, width > 0, height > 0 else { return nil }
        let orientation = properties[kCGImagePropertyOrientation] as? Int ?? 1
        return orientation >= 5 ? PixelSize(width: height, height: width) : PixelSize(width: width, height: height)
    }

    /// Decoded at most `maxEdge` long with the orientation applied, drawn into opaque sRGB.
    static func render(_ source: CGImageSource, maxEdge: Int) throws -> CGImage {
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, maxEdge),
        ] as CFDictionary
        guard let decoded = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { throw PostMediaError.unreadableImage }
        return try opaque(decoded, size: PixelSize(width: decoded.width, height: decoded.height))
    }

    /// `image` scaled to fit `maxEdge` (never up), opaque sRGB.
    static func scaled(_ image: CGImage, maxEdge: Int) throws -> CGImage {
        try opaque(image, size: PostImageVariant.size(width: image.width, height: image.height, maxEdge: maxEdge))
    }

    private static func opaque(_ image: CGImage, size: PixelSize) throws -> CGImage {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: size.width, height: size.height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            throw PostMediaError.unreadableImage
        }
        context.interpolationQuality = .high
        context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        let rect = CGRect(x: 0, y: 0, width: size.width, height: size.height)
        context.fill(rect)
        context.draw(image, in: rect)
        guard let result = context.makeImage() else { throw PostMediaError.unreadableImage }
        return result
    }

    /// JPEG without metadata; steps the quality down until it fits `maxBytes` (web renderFrame).
    static func encodeJPEG(_ image: CGImage, maxBytes: Int?) throws -> Data {
        var last = Data()
        for quality in PostMediaLimits.qualitySteps {
            let bytes = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(bytes, UTType.jpeg.identifier as CFString, 1, nil) else {
                throw PostMediaError.unreadableImage
            }
            let properties = [kCGImageDestinationLossyCompressionQuality: quality,
                              kCGImagePropertyOrientation: 1] as CFDictionary
            CGImageDestinationAddImage(destination, image, properties)
            guard CGImageDestinationFinalize(destination) else { throw PostMediaError.unreadableImage }
            last = bytes as Data
            if maxBytes.map({ last.count <= $0 }) ?? true { return last }
        }
        throw PostMediaError.tooDetailed
    }

    // MARK: Videos

    /// Transcodes or remuxes `url` to the post policy, then makes the poster sizes and keyframes.
    /// Cancelling the task stops it and removes the partial files.
    /// `maxBytes`: a smaller version for a chat (`PostVideoPolicy.smaller`).
    static func video(_ url: URL, id: String = UUID().uuidString, files: PostDraftFiles, maxBytes: Int? = nil,
                      progress: @escaping Progress = { _ in }) async throws -> PreparedPostMedia {
        let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        let asset = AVURLAsset(url: url)
        let source: PostVideoSource
        let track: AVAssetTrack
        let audio: AVAssetTrack?
        do {
            guard let first = try await asset.loadTracks(withMediaType: .video).first else { throw PostVideoError.unreadable }
            track = first
            audio = try await asset.loadTracks(withMediaType: .audio).first
            source = try await describe(asset, video: track, audio: audio, bytes: bytes)
        } catch let error as PostVideoError {
            throw error
        } catch {
            throw PostVideoError.unreadable
        }
        let plan = try maxBytes.map { try PostVideoPolicy.smallerPlan(source, maxBytes: $0) } ?? PostVideoPolicy.plan(source)
        var item = PreparedPostMedia(id: id, kind: .video, fileExtension: "mp4", width: source.width, height: source.height,
                                     duration: source.duration, hasPoster: true, keyframes: PostMediaLimits.keyframeShares.count)
        try files.prepareFolder(id)
        // The export writes a protected working copy; it is sealed once complete (PostDraftFiles).
        let output = try files.writableURL(item, .full)
        do {
            try await rewrite(asset, video: track, audio: audio, plan: plan, duration: source.duration, to: output) { share in
                progress(PostVideoPolicy.preparingShare(transcoded: share))
            }
            try Task.checkCancellation()
            let processed = AVURLAsset(url: output)
            let duration = try await processed.load(.duration).seconds
            guard duration.isFinite, duration > 0 else { throw PostVideoError.unreadable }
            if PostVideoPolicy.tooLong(duration) { throw PostVideoError.tooLong }
            item.duration = duration
            item.fileBytes = (try? output.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            let size = try await stills(processed, duration: duration, item: item, files: files)
            try files.commit(item, .full)
            item.width = size.width
            item.height = size.height
            try Task.checkCancellation()
            progress(1)
            return item
        } catch {
            files.remove(id)
            if Task.isCancelled { throw CancellationError() }
            if let error = error as? PostVideoError { throw error }
            if let error = error as? PostMediaError { throw error }
            throw PostVideoError.unreadable
        }
    }

    private static func fourCC(_ code: FourCharCode) -> String {
        let bytes = [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: code >> $0) }
        return String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .whitespaces)
    }

    private static func describe(_ asset: AVURLAsset, video: AVAssetTrack, audio: AVAssetTrack?, bytes: Int) async throws -> PostVideoSource {
        let duration = try await asset.load(.duration).seconds
        let (natural, transform, fps, rate, formats, traits) = try await video.load(
            .naturalSize, .preferredTransform, .nominalFrameRate, .estimatedDataRate, .formatDescriptions, .mediaCharacteristics)
        let oriented = CGRect(origin: .zero, size: natural).applying(transform)
        guard let width = PostVideoPolicy.displayPixels(Double(oriented.width)),
              let height = PostVideoPolicy.displayPixels(Double(oriented.height)) else { throw PostVideoError.unreadable }
        let codec = formats.first.map { fourCC(CMFormatDescriptionGetMediaSubType($0)) } ?? ""
        var audioCodec: String?
        if let audio, let format = try await audio.load(.formatDescriptions).first {
            let subtype = CMFormatDescriptionGetMediaSubType(format)
            audioCodec = subtype == kAudioFormatMPEG4AAC ? "aac" : fourCC(subtype)
        }
        return PostVideoSource(codec: codec, width: width, height: height,
                               fps: Double(fps), bitrate: Double(rate), duration: duration,
                               hdr: traits.contains(.containsHDRVideo), audioCodec: audioCodec, bytes: Int64(bytes))
    }

    /// The composition that scales, rotates, caps the frame rate and maps HDR to SDR BT.709.
    private static func composition(_ track: AVAssetTrack, target: PostVideoTarget, duration: CMTime) async throws -> AVMutableVideoComposition {
        let (natural, transform) = try await track.load(.naturalSize, .preferredTransform)
        let oriented = CGRect(origin: .zero, size: natural).applying(transform)
        let scaleX = CGFloat(target.size.width) / max(1, abs(oriented.width))
        let scaleY = CGFloat(target.size.height) / max(1, abs(oriented.height))
        let placed = transform
            .concatenating(CGAffineTransform(translationX: -oriented.minX, y: -oriented.minY))
            .concatenating(CGAffineTransform(scaleX: scaleX, y: scaleY))
        let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: track)
        layer.setTransform(placed, at: .zero)
        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = CMTimeRange(start: .zero, duration: duration)
        instruction.layerInstructions = [layer]
        let composition = AVMutableVideoComposition()
        composition.instructions = [instruction]
        composition.renderSize = CGSize(width: target.size.width, height: target.size.height)
        composition.frameDuration = CMTime(value: 1, timescale: CMTimeScale(max(1, target.fps.rounded())))
        composition.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2
        composition.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2
        composition.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2
        return composition
    }

    private static let sdr709: [String: Any] = [
        AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
        AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
        AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
    ]

    private static func rewrite(_ asset: AVURLAsset, video track: AVAssetTrack, audio: AVAssetTrack?, plan: PostVideoPlan,
                                duration seconds: Double, to url: URL, progress: @escaping Progress) async throws {
        try? FileManager.default.removeItem(at: url)
        let reader = try AVAssetReader(asset: asset)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true
        writer.metadata = []
        let duration = try await asset.load(.duration)

        let videoOutput: AVAssetReaderOutput
        let videoInput: AVAssetWriterInput
        let audioOutput: AVAssetReaderOutput?
        let audioInput: AVAssetWriterInput?
        switch plan {
        case .remux:
            videoOutput = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
            let format = try await track.load(.formatDescriptions).first
            videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: nil, sourceFormatHint: format)
            videoInput.transform = try await track.load(.preferredTransform)
            if let audio {
                audioOutput = AVAssetReaderTrackOutput(track: audio, outputSettings: nil)
                audioInput = AVAssetWriterInput(mediaType: .audio, outputSettings: nil,
                                                sourceFormatHint: try await audio.load(.formatDescriptions).first)
            } else {
                audioOutput = nil
                audioInput = nil
            }
        case .transcode(let target):
            let output = AVAssetReaderVideoCompositionOutput(videoTracks: [track], videoSettings: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            ])
            output.videoComposition = try await composition(track, target: target, duration: duration)
            videoOutput = output
            videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: target.size.width,
                AVVideoHeightKey: target.size.height,
                AVVideoColorPropertiesKey: sdr709,
                AVVideoCompressionPropertiesKey: [
                    AVVideoAverageBitRateKey: target.bitrate,
                    AVVideoMaxKeyFrameIntervalKey: target.keyframeInterval,
                    AVVideoMaxKeyFrameIntervalDurationKey: target.keyframeSeconds,
                    AVVideoExpectedSourceFrameRateKey: target.fps,
                    AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                    AVVideoH264EntropyModeKey: AVVideoH264EntropyModeCABAC,
                ] as [String: Any],
            ])
            if let audio {
                let format = try await audio.load(.formatDescriptions).first
                let description = format.flatMap { CMAudioFormatDescriptionGetStreamBasicDescription($0)?.pointee }
                let channels = min(2, max(1, Int(description?.mChannelsPerFrame ?? 2)))
                let rate = description.map { $0.mSampleRate >= 48_000 ? 48_000 : 44_100 } ?? 44_100
                audioOutput = AVAssetReaderAudioMixOutput(audioTracks: [audio], audioSettings: [
                    AVFormatIDKey: kAudioFormatLinearPCM, AVNumberOfChannelsKey: channels, AVSampleRateKey: rate,
                ])
                audioInput = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                    AVFormatIDKey: kAudioFormatMPEG4AAC, AVNumberOfChannelsKey: channels, AVSampleRateKey: rate,
                    AVEncoderBitRateKey: target.audioBitrate,
                ])
            } else {
                audioOutput = nil
                audioInput = nil
            }
        }
        videoOutput.alwaysCopiesSampleData = false
        videoInput.expectsMediaDataInRealTime = false
        guard reader.canAdd(videoOutput), writer.canAdd(videoInput) else { throw PostVideoError.unreadable }
        reader.add(videoOutput)
        writer.add(videoInput)
        if let audioOutput, let audioInput, reader.canAdd(audioOutput), writer.canAdd(audioInput) {
            audioInput.expectsMediaDataInRealTime = false
            reader.add(audioOutput)
            writer.add(audioInput)
        }
        guard reader.startReading(), writer.startWriting() else { throw PostVideoError.unreadable }
        writer.startSession(atSourceTime: .zero)

        let shared = Unchecked(value: (reader, writer))
        let videoPair = Unchecked(value: (videoOutput, videoInput))
        var audioPair: Unchecked<(AVAssetReaderOutput, AVAssetWriterInput)>?
        if let audioOutput, let audioInput, writer.inputs.contains(audioInput) {
            audioPair = Unchecked(value: (audioOutput, audioInput))
        }
        let audioPump = audioPair
        let total = max(0.001, seconds)
        try await withTaskCancellationHandler {
            await withTaskGroup(of: Void.self) { group in
                group.addTask {
                    await pump(videoPair, reader: shared) { time in
                        progress(min(1, max(0, time.seconds / total)))
                    }
                }
                if let audioPump {
                    group.addTask { await pump(audioPump, reader: shared) { _ in } }
                }
            }
            // The writer is cancelled only here, after both pumps have stopped appending, and
            // only while it is still writing (cancelWriting during an append or after
            // finishWriting raises an Objective-C exception).
            if Task.isCancelled || reader.status == .cancelled {
                if writer.status == .writing { writer.cancelWriting() }
                throw CancellationError()
            }
            guard reader.status == .completed, writer.status == .writing else {
                if writer.status == .writing { writer.cancelWriting() }
                throw PostVideoError.unreadable
            }
            await writer.finishWriting()
            guard writer.status == .completed else { throw PostVideoError.unreadable }
        } onCancel: {
            // Only stop reading: the pumps see the reader stop, mark their inputs finished and end.
            shared.value.0.cancelReading()
        }
    }

    /// Copies samples from `output` into `input` until the reader runs out (or stops).
    private static func pump(_ pair: Unchecked<(AVAssetReaderOutput, AVAssetWriterInput)>,
                             reader shared: Unchecked<(AVAssetReader, AVAssetWriter)>,
                             onSample: @escaping @Sendable (CMTime) -> Void) async {
        let queue = DispatchQueue(label: "dev.socialhub.post-video.\(UUID().uuidString)") // i18n-ignore: dispatch queue label
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let once = Once(continuation)
            let (output, input) = pair.value
            let (reader, writer) = shared.value
            input.requestMediaDataWhenReady(on: queue) {
                while input.isReadyForMoreMediaData {
                    guard reader.status == .reading, writer.status == .writing,
                          let sample = output.copyNextSampleBuffer() else {
                        input.markAsFinished()
                        once.resume()
                        return
                    }
                    onSample(CMSampleBufferGetPresentationTimeStamp(sample))
                    if !input.append(sample) {
                        reader.cancelReading()
                        input.markAsFinished()
                        once.resume()
                        return
                    }
                }
            }
        }
    }

    /// Poster in the three sizes and the keyframes of the processed video; returns its display size.
    private static func stills(_ asset: AVURLAsset, duration: Double, item: PreparedPostMedia, files: PostDraftFiles) async throws -> PixelSize {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: PostImageVariant.full.maxEdge, height: PostImageVariant.full.maxEdge)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 10)
        let frame = try await generator.image(at: .zero).image
        let poster = try scaled(frame, maxEdge: PostImageVariant.full.maxEdge)
        try files.write(try encodeJPEG(poster, maxBytes: PostMediaLimits.posterMaxBytes), item, .poster)
        try files.write(try encodeJPEG(try scaled(frame, maxEdge: PostImageVariant.feed.maxEdge), maxBytes: PostImageVariant.feed.maxBytes), item, .feed)
        try files.write(try encodeJPEG(try scaled(frame, maxEdge: PostImageVariant.thumb.maxEdge), maxBytes: PostImageVariant.thumb.maxBytes), item, .thumb)

        let stills = AVAssetImageGenerator(asset: asset)
        stills.appliesPreferredTrackTransform = true
        stills.maximumSize = CGSize(width: PostMediaLimits.keyframeMaxEdge, height: PostMediaLimits.keyframeMaxEdge)
        stills.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 10)
        stills.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 10)
        for (index, share) in PostMediaLimits.keyframeShares.enumerated() {
            try Task.checkCancellation()
            let image = try await stills.image(at: CMTime(seconds: duration * share, preferredTimescale: 600)).image
            let still = try scaled(image, maxEdge: PostMediaLimits.keyframeMaxEdge)
            try files.write(try encodeJPEG(still, maxBytes: PostMediaLimits.keyframeMaxBytes), item, .keyframe(index))
        }
        return PixelSize(width: frame.width, height: frame.height)
    }
}
