// Nude image blurring that follows the system setting (owner decision 6 Dec 2026, fix 7;
// docs/specs/removal-requests.md "Nude image blurring"): no switch of our own and no scanning by
// us. When the person turned on Sensitive Content Warning (or Communication Safety is on), images
// received in chats and posts from people who are not close friends are checked by Apple's
// SensitiveContentAnalysis on this device; a sensitive one is blurred with "Show anyway". Nothing
// leaves the device: no image, no hash, no result. While a check runs the image stays blurred, so
// it never flashes. With the setting off, nothing is checked and nothing changes.
//
// Web counterpart: none (an allowed platform difference: browsers have no on-device system
// classifier). Policy and words: Kit RemovalRequests.swift (`SensitiveContentPolicy`).
import ImageIO
import SensitiveContentAnalysis
import SocialHubKit
import SwiftUI

/// The on-device check and what the person chose to show (this run of the app only).
@MainActor
final class SensitiveContent {
    static let shared = SensitiveContent()
    private var results: [String: Bool] = [:]
    private(set) var revealed: Set<String> = []

    /// The person turned on Sensitive Content Warning (or Communication Safety applies).
    var systemEnabled: Bool { SCSensitivityAnalyzer().analysisPolicy != .disabled }

    func reveal(_ key: String) { revealed.insert(key) }

    /// Whether the image is sensitive, asked once per key. False when the check isn't available.
    func isSensitive(_ key: String, image: CGImage) async -> Bool {
        if let known = results[key] { return known }
        let analyzer = SCSensitivityAnalyzer()
        guard analyzer.analysisPolicy != .disabled else { return false }
        let sensitive = (try? await analyzer.analyzeImage(image))?.isSensitive ?? false
        results[key] = sensitive
        return sensitive
    }

    func isSensitive(_ key: String, data: Data) async -> Bool {
        if let known = results[key] { return known }
        let image = await Task.detached(priority: .userInitiated) { Self.decode(data) }.value
        guard let image else { return false }
        return await isSensitive(key, image: image.image)
    }

    private struct Decoded: @unchecked Sendable { let image: CGImage }

    /// A downscaled copy for the check (the classifier doesn't need full resolution).
    nonisolated private static func decode(_ data: Data) -> Decoded? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1024,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).map(Decoded.init)
    }
}

extension AppModel {
    /// Whether images from `authorId` are checked: the system setting is on, and they come from
    /// someone else who isn't a close friend.
    func checksImages(from authorId: String?) -> Bool {
        guard let authorId else { return false }
        return SensitiveContentPolicy.shouldAnalyze(systemEnabled: SensitiveContent.shared.systemEnabled, own: authorId == "me",
                                                    closeFriend: person(authorId)?.closeFriend == true)
    }
}

private enum Sensitivity { case unchecked, checking, sensitive, clear }

/// Blurs the content while the check runs, and with "Show anyway" when it is sensitive.
struct SensitiveImageGuard: ViewModifier {
    let key: String
    let check: Bool
    let image: CGImage?
    let data: Data?
    var compact = false
    @State private var state: Sensitivity = .unchecked
    @State private var revealed = false

    func body(content: Content) -> some View {
        let hidden = check && !revealed && (state == .checking || state == .sensitive || (state == .unchecked && (image != nil || data != nil)))
        content
            .blur(radius: hidden ? 36 : 0, opaque: true)
            .overlay { if hidden && state == .sensitive { notice } }
            .task(id: "\(key)-\(check)-\(image != nil)-\(data?.count ?? 0)") { await run() }
    }

    private var notice: some View {
        VStack(spacing: compact ? 6 : 10) {
            if !compact {
                Text(SensitiveContentPolicy.blurred)
                    .font(.lexend(13.6, .semibold)).foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button {
                SensitiveContent.shared.reveal(key)
                revealed = true
            } label: {
                Text(SensitiveContentPolicy.showAnyway)
                    .font(.lexend(compact ? 11.2 : 13.6, .bold)).foregroundStyle(.white)
                    .padding(.horizontal, compact ? 10 : 14).frame(minHeight: compact ? 30 : 36)
                    .background(Capsule().fill(.black.opacity(0.55)))
                    .overlay(Capsule().strokeBorder(.white.opacity(0.7), lineWidth: 1))
                    .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
            }
            .buttonStyle(.pressable)
            // Inside a card's or tile's own button: this tap wins over opening the viewer.
            .highPriorityGesture(TapGesture().onEnded {
                SensitiveContent.shared.reveal(key)
                revealed = true
            })
            .accessibilityHint(SensitiveContentPolicy.blurred)
            .accessibilityIdentifier("sensitive-show-anyway")
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.opacity(0.2))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sensitive-image")
    }

    private func run() async {
        guard check else { state = .clear; return }
        if SensitiveContent.shared.revealed.contains(key) { revealed = true }
        if revealed { return }
        if let image {
            state = .checking
            state = await SensitiveContent.shared.isSensitive(key, image: image) ? .sensitive : .clear
        } else if let data {
            state = .checking
            state = await SensitiveContent.shared.isSensitive(key, data: data) ? .sensitive : .clear
        }
    }
}

extension View {
    /// Blurs a received image with "Show anyway" when the system's Sensitive Content Warning finds
    /// nudity (see `SensitiveImageGuard`). `check` false: nothing happens.
    func sensitiveImageGuard(key: String, check: Bool, image: CGImage? = nil, data: Data? = nil, compact: Bool = false) -> some View {
        modifier(SensitiveImageGuard(key: key, check: check, image: image, data: data, compact: compact))
    }
}
