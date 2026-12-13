// Web counterparts: frontend/src/lib/components/ChatPhotoProtection.tsx and community-video-review.ts.
import AVFoundation
import CryptoKit
import Foundation
import ImageIO

/// Protect UI responsiveness when a remote sender supplies decodable media in a burst.
@MainActor
final class CommunityReviewBudget {
    static let shared = CommunityReviewBudget()
    private var running = false
    private var verdicts: [SHA256.Digest: Bool] = [:]
    private var ordered: [SHA256.Digest] = []
    private var recent: [String: [Date]] = [:]

    private func reserve(_ sender: String) -> Bool {
        let now = Date()
        let info = ProcessInfo.processInfo
        guard !running, !info.isLowPowerModeEnabled,
              info.thermalState != .serious, info.thermalState != .critical else { return false }
        for key in Array(recent.keys) {
            recent[key] = recent[key]?.filter { now.timeIntervalSince($0) < 60 }
            if recent[key]?.isEmpty == true { recent.removeValue(forKey: key) }
        }
        guard recent[sender, default: []].count < 2 else { return false }
        recent[sender, default: []].append(now)
        running = true
        return true
    }

    func still(_ bytes: Data, sender: String) async -> Bool? {
        guard bytes.count <= 8_000_000 else { return nil }
        let digest = SHA256.hash(data: bytes)
        if let result = verdicts[digest] { return result }
        guard reserve(sender) else { return nil }
        defer { running = false }
        let result = try? await PrivatePhotoChecks.shared.communitySensitivity(bytes)
        if let result {
            if ordered.count >= 300 { verdicts.removeValue(forKey: ordered.removeFirst()) }
            verdicts[digest] = result
            ordered.append(digest)
        }
        return result
    }

    func video(_ url: URL, sender: String) async -> Bool? {
        guard reserve(sender) else { return nil }
        defer { running = false }
        let deadline = Date().addingTimeInterval(2)
        let asset = AVURLAsset(url: url)
        guard let mediaDuration = try? await asset.load(.duration) else { return nil }
        let duration = mediaDuration.seconds
        guard duration.isFinite, 0 < duration, duration <= 30 else { return nil }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 384, height: 384)
        defer { generator.cancelAllCGImageGeneration() }
        let fractions = [0.02] + (0..<6).map { (Double($0) + Double.random(in: 0..<1)) / 6 } + [0.98]
        for fraction in fractions {
            guard !Task.isCancelled, Date() < deadline,
                  let frame = try? await generator.image(at: CMTime(seconds: max(0.001, duration * fraction), preferredTimescale: 600)),
                  let jpeg = Self.jpeg(frame.image),
                  let sensitive = try? await PrivatePhotoChecks.shared.communitySensitivity(jpeg, frame: true)
            else { return nil }
            if sensitive { return true }
        }
        return false
    }

    private static func jpeg(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let writer = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(writer, image, nil)
        return CGImageDestinationFinalize(writer) ? data as Data : nil
    }
}
