// Call transcription on this device (docs/specs/voice-transcription.md "D. Calls"): two Voz live
// sessions, one fed by this device's microphone (after WebRTC's echo cancellation, so the other
// side's voice from the speaker isn't heard twice) and one by the other side's decoded audio. The
// two streams give who said what. No audio and no text leaves the device here; the kit's
// CallEngine sends the finished sections end-to-end encrypted into the chat when the call ends.
//
// The consent rules live in the kit (CallTranscribe.swift): this only runs while everyone allowed.
import AVFoundation
import Foundation
import LiveKitWebRTC
import SocialHubKit

/// The microphone after WebRTC's processing (the factory's capture post-processing hook).
/// Called on WebRTC's audio thread in 10 ms frames; samples are Float in Int16 scale.
final class CallMicTap: NSObject, LKRTCAudioCustomProcessingDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var live: VozLiveTranscriber?
    private var muted = false

    func attach(_ live: VozLiveTranscriber?) { lock.withLock { self.live = live } }
    func setMuted(_ muted: Bool) { lock.withLock { self.muted = muted } }

    func audioProcessingInitialize(sampleRate sampleRateHz: Int, channels: Int) {}
    func audioProcessingProcess(audioBuffer: LKRTCAudioBuffer) {
        guard let live = lock.withLock({ muted ? nil : self.live }) else { return }
        let frames = Int(audioBuffer.frames), channels = Int(audioBuffer.channels)
        guard frames > 0, channels > 0 else { return }
        var samples = [Float](repeating: 0, count: frames)
        for channel in 0..<channels {
            let data = audioBuffer.rawBuffer(forChannel: channel)
            for i in 0..<frames { samples[i] += data[i] }
        }
        let scale = 1 / (32_768 * Float(channels))
        for i in 0..<frames { samples[i] *= scale }
        // A buffer is always 10 ms: frames × 100 is the rate.
        live.append(samples: samples, sampleRate: Double(frames * 100))
    }
    func audioProcessingRelease() {}
}

/// The other side's decoded audio (an audio renderer on the remote track).
final class CallRemoteTap: NSObject, LKRTCAudioRenderer, @unchecked Sendable {
    let live: VozLiveTranscriber
    init(_ live: VozLiveTranscriber) { self.live = live }
    func render(pcmBuffer: AVAudioPCMBuffer) { live.append(pcmBuffer) }
}

/// The app's CallTranscriber: Voz on this device, nothing leaves it.
@MainActor
final class VozCallTranscriber: CallTranscriber {
    /// One for the whole app: the factory's processing module calls it.
    static let mic = CallMicTap()
    private var local: VozLiveTranscriber?
    private var remote: VozLiveTranscriber?
    private var remoteTap: CallRemoteTap?
    private weak var remoteTrack: LKRTCAudioTrack?

    func start(media: CallMedia?) async -> Bool {
        guard let media = media as? WebRTCCallMedia,
              let local = try? await VozLiveTranscriber.start(),
              let remote = try? await VozLiveTranscriber.start() else { return false }
        self.local = local
        self.remote = remote
        Self.mic.attach(local)
        WebRTCCallMedia.audioProcessing.capturePostProcessingDelegate = Self.mic
        if let track = media.remoteAudioTrack {
            let tap = CallRemoteTap(remote)
            track.add(tap)
            remoteTap = tap
            remoteTrack = track
        }
        return true
    }

    func stop() async -> [CallHeardSegment] {
        Self.mic.attach(nil)
        WebRTCCallMedia.audioProcessing.capturePostProcessingDelegate = nil
        if let remoteTap { remoteTrack?.remove(remoteTap) }
        remoteTap = nil
        remoteTrack = nil
        let local = self.local, remote = self.remote
        self.local = nil
        self.remote = nil
        let mine = await local?.stop() ?? []
        let theirs = await remote?.stop() ?? []
        return mine.map { CallHeardSegment(speaker: .local, text: $0.text, start: $0.start, end: $0.end) }
            + theirs.map { CallHeardSegment(speaker: .remote, text: $0.text, start: $0.start, end: $0.end) }
    }

    func setMuted(_ muted: Bool) { Self.mic.setMuted(muted) }
    /// The Voz model is on this device (downloaded by Background Assets or bundled).
    var ready: Bool { SpeechModelStore.shared.vozFolder != nil }
}

/// UI tests (`-SHTestTranscriber`): fixed words at once, no model and no audio.
@MainActor
final class TestCallTranscriber: CallTranscriber {
    private var started = Date()
    func start(media: CallMedia?) async -> Bool { started = Date(); return true }
    func stop() async -> [CallHeardSegment] {
        [CallHeardSegment(speaker: .remote, text: "Are we still on for Saturday?", start: 0.2, end: 1.6), // i18n-ignore: UI-test speech
         CallHeardSegment(speaker: .local, text: "Yes, at the workshop at ten.", start: 2.4, end: 3.8)] // i18n-ignore: UI-test speech
    }
    func setMuted(_ muted: Bool) {}
    /// `-SHTranscriberNotReady`: as if the speech model were still downloading.
    var ready: Bool { !ProcessInfo.processInfo.arguments.contains("-SHTranscriberNotReady") }
}
