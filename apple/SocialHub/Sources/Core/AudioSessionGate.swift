// Every change of the app's audio session goes through here, OFF the main thread.
//
// Marco, 5 Dec 2026: TestFlight 202612041029 hung the UI for 971 ms when a play button called
// AVAudioPlayer.play() on the main thread; the implicit session activation is a synchronous XPC
// call to the audio server (AudioSessionSetActive → mach_msg). So: callers ask for a use, this
// sets the category and activates on its own serial queue, and only then do they start playback
// or recording. The UI updates optimistically meanwhile.
//
// Uses:
// - `.voice`: voice message playback (spoken audio, plays through the silent switch like other
//   messengers).
// - `.recording`: voice message recording (play and record, speaker, Bluetooth).
// - `.video`: the full-screen viewer, with sound (like Instagram: plays through the silent switch).
// - `.feed`: muted autoplay in the feed; ambient, mixes with other apps' audio, honours the switch.
// Calls are not here: CallKit owns their session (CallKitController's didActivate/didDeactivate).
import AVFoundation
import Foundation

enum AudioSessionGate {
    enum Use: Sendable { case voice, recording, video, feed }

    private static let queue = DispatchQueue(label: "dev.socialhub.audio-session", qos: .userInitiated)

    /// Set the category for `use` and activate the session, off the main thread.
    static func activate(_ use: Use) async throws {
        #if os(iOS)
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async {
                continuation.resume(with: Result {
                    let session = AVAudioSession.sharedInstance()
                    switch use {
                    case .voice:
                        try session.setCategory(.playback, mode: .spokenAudio)
                    case .recording:
                        try session.setCategory(.playAndRecord, mode: .spokenAudio, options: [.defaultToSpeaker, .allowBluetooth])
                    case .video:
                        try session.setCategory(.playback, mode: .moviePlayback)
                    case .feed:
                        try session.setCategory(.ambient, mode: .moviePlayback, options: [.mixWithOthers])
                    }
                    try session.setActive(true)
                })
            }
        }
        #endif
    }

    /// Like `activate`, ignoring failures (playback still works with the session as it is).
    static func prepare(_ use: Use) async { try? await activate(use) }

    /// Give the audio back to other apps, off the main thread. Fire and forget.
    static func release() {
        #if os(iOS)
        queue.async {
            try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        }
        #endif
    }
}
