import Foundation

/// How a chat or call describes its encryption (owner, 6 Dec 2026; docs/reports/post-quantum.md
/// §8 "Showing the state"). The flag comes from the shared core (`post_quantum` in the chat list,
/// derived from this device's MLS group: hybrid X25519 + ML-KEM-768 for every member; `call_keys`
/// for calls), never from a fixed string. A chat still on the classical suite (someone on an
/// outdated app) says "End-to-end encrypted" and upgrades by itself once everyone has updated.
/// Web: frontend/src/lib/encryption-label.ts (same wording).
public enum EncryptionLabel {
    public enum Thing: String, Sendable { case chat, call }

    /// Short label: "Post-quantum end-to-end encrypted" or "End-to-end encrypted".
    public static func label(postQuantum: Bool) -> String {
        postQuantum ? "Post-quantum end-to-end encrypted" : "End-to-end encrypted"
    }

    /// Lower-case form for use after "·" or inside a sentence.
    public static func phrase(postQuantum: Bool) -> String {
        postQuantum ? "post-quantum end-to-end encrypted" : "end-to-end encrypted"
    }

    /// "This chat is post-quantum end-to-end encrypted." / "This call is end-to-end encrypted."
    public static func sentence(_ thing: Thing, postQuantum: Bool) -> String {
        "This \(thing.rawValue) is \(phrase(postQuantum: postQuantum))."
    }

    /// Shown under a classical chat: it moves to the hybrid suite on its own.
    public static let upgradeHint = "It becomes post-quantum end-to-end encrypted automatically once everyone in it has updated the app."

    /// Accessibility identifier value for UI tests (web `data-encryption`).
    public static func state(postQuantum: Bool) -> String { postQuantum ? "post-quantum" : "classical" }
}
