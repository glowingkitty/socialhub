// Limits and decisions for post attachments prepared on this device before anything is
// uploaded: photo variant sizes (thumb 480, feed 1280, full 2560 long edge, never upscaled,
// JPEG quality stepped down until a variant fits its byte limit) and the video policy (at most
// 1920×1080 and 30 fps, H.264 at 4.5 Mbps, 2.5 Mbps up to 720p and never above the source, a key
// frame every 2 s, AAC 128 kbps, MP4 without metadata, 3 minutes). The app's ImageIO and
// AVFoundation pipeline (SocialHub/Sources/Features/Posts/PostMediaProcessing.swift) only
// carries these decisions out.
//
// Web counterparts: frontend/src/lib/post-media-limits.ts, frontend/src/lib/post-video.ts,
// frontend/src/lib/demo-post-media.ts (dimensions, renderFrame)
import Foundation

public enum PostMediaLimits {
    public static let maxImages = 8
    /// Photos as chosen (before they are scaled down on this device).
    public static let maxFileBytes = 40 * 1024 * 1024
    /// Longest video a post can carry (one constant for the whole app).
    public static let maxVideoSeconds: Double = 3 * 60
    /// Videos as chosen: they are transcoded on this device, so the source may be large.
    public static let maxVideoSourceBytes: Int64 = 4 * 1024 * 1024 * 1024
    public static let photoQuality = 0.82
    /// Byte limits of the small variants (core contract; the feed size stays below the core's 3 MiB).
    public static let thumbMaxBytes = 1024 * 1024
    public static let feedMaxBytes = 2 * 1024 * 1024
    public static let posterMaxBytes = 6 * 1024 * 1024
    public static let keyframeMaxBytes = 1024 * 1024
    public static let keyframeMaxEdge = 1024
    public static let maxKeyframes = 8
    /// Video stills for the public check, as shares of the duration.
    public static let keyframeShares: [Double] = [0.15, 0.4, 0.65, 0.9]
    /// Chunk size of `media_upload_part` (1 MiB).
    public static let chunkBytes = 1024 * 1024

    /// JPEG qualities tried in order until a variant fits (web renderFrame: 0.82, minus 0.12
    /// while above 0.4).
    public static let qualitySteps: [Double] = {
        var steps = [photoQuality]
        while let last = steps.last, last > 0.4 { steps.append(((last - 0.12) * 100).rounded() / 100) }
        return steps
    }()
}

/// The 2,200-character text limit per post (owner decision, 29 Nov 2026: Instagram's caption
/// limit; web post-media-limits.ts `POST_TEXT_LIMIT`). The core refuses longer text too
/// (`post_text_too_long`); the composer counts from 2,000 and blocks Post above the limit.
public enum PostTextLimit {
    public static let limit = 2200
    /// The composer shows its counter from here (web `POST_TEXT_COUNTER_FROM`).
    public static let counterFrom = 2000

    /// Characters as the web and the core count them (Unicode scalars: `[...text].length`,
    /// Rust `chars().count()`), not grapheme clusters.
    public static func characters(_ text: String) -> Int { text.unicodeScalars.count }

    public static func isOver(_ text: String) -> Bool { characters(text) > limit }

    /// UTF-16 offset where the post's own limit is passed; nil within it.
    public static func overflowStart(_ text: String) -> Int? {
        let scalars = text.unicodeScalars
        guard let end = scalars.index(scalars.startIndex, offsetBy: limit, limitedBy: scalars.endIndex), end < scalars.endIndex else { return nil }
        return text.utf16.distance(from: text.utf16.startIndex, to: end)
    }

    /// "2,000 / 2,200" from 2,000 characters; above the limit "5 characters over the limit of
    /// 2,200. Shorten your post to share it."; nil below 2,000.
    public static func counter(_ text: String) -> String? {
        let count = characters(text)
        guard count >= counterFrom else { return nil }
        if count > limit {
            return L10n.Composer.overLimit(count: count - limit, limit: grouped(limit))
        }
        return "\(grouped(count)) / \(grouped(limit))"
    }

    /// English digit grouping ("2,200"; web `toLocaleString("en")`).
    public static func grouped(_ value: Int) -> String {
        let digits = String(abs(value))
        var out = ""
        for (index, digit) in digits.enumerated() {
            if index > 0 && (digits.count - index) % 3 == 0 { out.append(",") }
            out.append(digit)
        }
        return value < 0 ? "-" + out : out
    }
}

public struct PixelSize: Equatable, Hashable, Sendable {
    public var width: Int
    public var height: Int
    public init(width: Int, height: Int) { self.width = width; self.height = height }
}

/// The three sizes of a photo (and of a video's poster).
public enum PostImageVariant: String, CaseIterable, Sendable {
    case thumb, feed, full

    public var maxEdge: Int {
        switch self {
        case .thumb: 480
        case .feed: 1280
        case .full: 2560
        }
    }

    /// Byte limit of this variant; the full photo has none on this side.
    public var maxBytes: Int? {
        switch self {
        case .thumb: PostMediaLimits.thumbMaxBytes
        case .feed: PostMediaLimits.feedMaxBytes
        case .full: nil
        }
    }

    /// At most `maxEdge` on the long edge, never upscaled, at least 1 px (web `dimensions`).
    public static func size(width: Int, height: Int, maxEdge: Int) -> PixelSize {
        let long = max(1, max(width, height))
        let scale = min(1, Double(maxEdge) / Double(long))
        return PixelSize(width: max(1, Int((Double(width) * scale).rounded())),
                         height: max(1, Int((Double(height) * scale).rounded())))
    }

    public func size(width: Int, height: Int) -> PixelSize { Self.size(width: width, height: height, maxEdge: maxEdge) }
}

/// Why a video can't be attached (exact web wording where the web has one).
public enum PostVideoError: Error, Equatable, Sendable, LocalizedError {
    case tooLong, tooLarge, unreadable

    public var errorDescription: String? {
        switch self {
        case .tooLong: L10n.Composer.videoTooLong(minutes: Int((PostMediaLimits.maxVideoSeconds / 60).rounded()))
        case .tooLarge: L10n.Composer.videoTooLarge
        case .unreadable: L10n.Composer.videoUnreadable
        }
    }
}

/// What the device knows about a chosen video before it is prepared.
public struct PostVideoSource: Equatable, Sendable {
    /// Four-character codec ("avc1", "hvc1", …).
    public var codec: String
    /// Display size (rotation applied).
    public var width: Int
    public var height: Int
    public var fps: Double
    /// Bits per second (0 when unknown).
    public var bitrate: Double
    public var duration: Double
    /// HDR transfer (HLG / PQ) or a wide-gamut 10-bit source: it is tone-mapped to SDR BT.709.
    public var hdr: Bool
    /// Audio codec ("aac", "alac", …), nil without audio.
    public var audioCodec: String?
    public var bytes: Int64

    public init(codec: String, width: Int, height: Int, fps: Double, bitrate: Double, duration: Double,
                hdr: Bool = false, audioCodec: String? = nil, bytes: Int64 = 0) {
        self.codec = codec; self.width = width; self.height = height; self.fps = fps; self.bitrate = bitrate
        self.duration = duration; self.hdr = hdr; self.audioCodec = audioCodec; self.bytes = bytes
    }
}

/// The output of the video pipeline.
public enum PostVideoPlan: Equatable, Sendable {
    /// Already within the policy: copied into a fresh MP4 without metadata (no re-encode).
    case remux
    case transcode(PostVideoTarget)
}

public struct PostVideoTarget: Equatable, Sendable {
    public var size: PixelSize
    public var bitrate: Int
    public var fps: Double
    public var keyframeSeconds: Double { PostVideoPolicy.keyframeSeconds }
    public var keyframeInterval: Int { max(1, Int((fps * keyframeSeconds).rounded())) }
    public var audioBitrate = PostVideoPolicy.audioBitrate
}

public enum PostVideoPolicy {
    public static let longEdge = 1920
    public static let shortEdge = 1080
    public static let maxFPS: Double = 30
    public static let bitrate = 4_500_000
    public static let bitrate720p = 2_500_000
    public static let keyframeSeconds: Double = 2
    public static let audioBitrate = 128_000

    /// The output size for a source of this display size: never upscaled, even dimensions
    /// (web `targetVideoSize`).
    public static func targetSize(width: Int, height: Int, shortEdge: Int = shortEdge) -> (size: PixelSize, scaled: Bool) {
        let long = Double(max(width, height)), short = Double(max(1, min(width, height)))
        let scale = min(1, Double(longEdge) / max(1, long), Double(shortEdge) / short)
        guard scale < 1 else { return (PixelSize(width: width, height: height), false) }
        func even(_ value: Int) -> Int { max(2, Int((Double(value) * scale / 2).rounded(.down)) * 2) }
        return (PixelSize(width: even(width), height: even(height)), true)
    }

    /// The policy bitrate for this output size.
    public static func policyBitrate(width: Int, height: Int) -> Int {
        min(width, height) <= 720 ? bitrate720p : bitrate
    }

    /// The bitrate for this output size, never above the source's (web `targetVideoBitrate`).
    public static func targetBitrate(width: Int, height: Int, sourceBitrate: Double?) -> Int {
        let target = policyBitrate(width: width, height: height)
        guard let sourceBitrate, sourceBitrate.isFinite, sourceBitrate > 0 else { return target }
        return min(target, Int(sourceBitrate.rounded()))
    }

    /// A track's display edge (natural size with the preferred transform applied) in whole
    /// pixels, or nil when it is zero, negative, NaN, infinite or absurdly large, so a
    /// malformed file is reported as unreadable instead of trapping in `Int(_:)`.
    public static func displayPixels(_ value: Double) -> Int? {
        let edge = abs(value).rounded()
        guard edge.isFinite, edge >= 1, edge <= 1_000_000 else { return nil }
        return Int(edge)
    }

    /// Longer than the limit (with the web's half-second grace).
    public static func tooLong(_ duration: Double) -> Bool {
        duration.isFinite && duration > PostMediaLimits.maxVideoSeconds + 0.5
    }

    /// Less than this looks bad at any size.
    static let smallestBitrate = 500_000
    static let smallAudio = 96_000
    /// Size and bitrate of a version of at most `maxBytes`; nil: too long to look good in that
    /// (web `smallerVideo`).
    public static func smaller(_ maxBytes: Int, seconds: Double?) -> (bitrate: Int, shortEdge: Int)? {
        guard let seconds, seconds.isFinite, seconds > 0 else { return nil }
        let rate = Int((Double(maxBytes) * 8 * 0.94 / seconds).rounded(.down)) - smallAudio
        guard rate >= smallestBitrate else { return nil }
        return (min(rate, bitrate), rate >= 2_500_000 ? 1080 : rate >= 1_200_000 ? 720 : 480)
    }
    public static func smallerPlan(_ source: PostVideoSource, maxBytes: Int) throws -> PostVideoPlan {
        guard source.width > 0, source.height > 0, let small = smaller(maxBytes, seconds: source.duration) else { throw PostVideoError.unreadable }
        return .transcode(PostVideoTarget(size: targetSize(width: source.width, height: source.height, shortEdge: small.shortEdge).size,
                                          bitrate: small.bitrate, fps: source.fps > 0 ? min(source.fps, maxFPS) : maxFPS, audioBitrate: smallAudio))
    }

    /// Remux or transcode, or why the video can't be used.
    public static func plan(_ source: PostVideoSource) throws -> PostVideoPlan {
        if source.bytes > PostMediaLimits.maxVideoSourceBytes { throw PostVideoError.tooLarge }
        guard source.duration.isFinite, source.duration > 0, source.width > 0, source.height > 0 else {
            throw PostVideoError.unreadable
        }
        if tooLong(source.duration) { throw PostVideoError.tooLong }
        let (size, scaled) = targetSize(width: source.width, height: source.height)
        let tooFast = source.fps > maxFPS + 0.5
        let avc = ["avc1", "avc3", "avc"].contains(source.codec.lowercased())
        let audioOK = source.audioCodec == nil || source.audioCodec?.lowercased() == "aac"
        let withinBitrate = source.bitrate > 0
            && source.bitrate <= Double(policyBitrate(width: size.width, height: size.height)) * 1.15
        if avc && !scaled && !tooFast && withinBitrate && !source.hdr && audioOK { return .remux }
        let fps = source.fps > 0 ? min(source.fps, maxFPS) : maxFPS
        return .transcode(PostVideoTarget(size: size,
                                          bitrate: targetBitrate(width: size.width, height: size.height, sourceBitrate: source.bitrate),
                                          fps: fps))
    }

    /// Share of the "Preparing video…" bar: the transcode is 92 %, the stills the rest (web).
    public static func preparingShare(transcoded: Double) -> Double { max(0, min(1, transcoded)) * 0.92 }
}
