import Foundation

/// Which on-device model summarises here (Marco, 16 Dec 2026): Apple's AFM 3 Core Advanced where
/// the device has it, else the downloaded Gemma 4 E2B on devices with enough memory, else none.
public enum LocalSummaries {
    public enum Engine: Sendable, Equatable { case apple, gemma, none }

    public static let gemmaModel = "gemma-4-e2b"
    public static let appleModel = "afm-core-advanced"
    /// 8 GB devices and up (they report a little less than 8·10⁹ bytes). Gemma's weights are 3.35 GB
    /// and loading asks for 3.75 GB of free app memory, which a 6 GB iPhone does not give an app.
    /// Provisional until the peak is measured on a device.
    public static let gemmaMinimumMemory: UInt64 = 7_000_000_000

    public static func engine(coreAdvanced: Bool, memory: UInt64, gpu: Bool) -> Engine {
        if coreAdvanced { return .apple }
        return gpu && memory >= gemmaMinimumMemory ? .gemma : .none
    }

    /// `choice` is nil until the person decided: Apple's model is on by itself, a download never is.
    public static func isOn(_ choice: Bool?, engine: Engine) -> Bool {
        engine != .none && (choice ?? (engine == .apple))
    }

    /// The one-time "Turn on local AI summaries?" card under a long received voice message.
    public static func offers(engine: Engine, choice: Bool?, installed: Bool, received: Bool, text: String) -> Bool {
        engine == .gemma && choice == nil && !installed && received && VoiceSummary.isEligible(text: text)
    }
}
