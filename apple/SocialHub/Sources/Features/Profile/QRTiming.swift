import Foundation
import os
import SocialHubKit

/// Time from opening Share to the first frame with the live QR (docs/specs/offline-qr.md: under
/// 100 ms). Logged with a signpost and a log line ("time to QR …") for Instruments and device
/// logs. With the launch argument `-SocialHubQRTiming` the last value is also on screen for UI
/// tests (`ShareQRTimingUITests`), invisible and silent otherwise.
@MainActor
final class QRTiming {
    static let shared = QRTiming()
    static let enabled = ProcessInfo.processInfo.arguments.contains("-SocialHubQRTiming")

    private let log = Logger(subsystem: "dev.socialhub.app", category: "qr")
    private let signposter = OSSignposter(subsystem: "dev.socialhub.app", category: .pointsOfInterest)
    private var started: ContinuousClock.Instant?
    private var interval: OSSignpostIntervalState?
    /// The last measured time to QR in milliseconds.
    private(set) var lastMs: Int?

    func opened() {
        started = .now
        interval = signposter.beginInterval("TimeToQR")
    }

    /// The live QR image is on screen.
    func shown() {
        guard let started else { return }
        let elapsed = started.duration(to: .now).components
        let ms = Int(elapsed.seconds * 1_000 + elapsed.attoseconds / 1_000_000_000_000_000)
        if let interval { signposter.endInterval("TimeToQR", interval) }
        self.started = nil
        interval = nil
        lastMs = ms
        log.notice("time to QR \(ms, privacy: .public) ms")
        // Numbers only, in the consented diagnostics a problem report can carry.
        Diagnostics.record(.startup, [StartupStage.qrShown.rawValue, UInt64(max(0, ms)), 0])
    }
}
