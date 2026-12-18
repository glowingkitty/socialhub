// Plays the call sounds (SocialHubKit CallTones.swift; docs/specs/calls.md "Call sounds"): the
// ringback while your call rings, the connect chime, and the busy/declined/ended tones, all
// generated in code. CallLayer hands it every change of the current call.
// - iPhone and iPad, real calls: through the call's audio session, which CallKit activates (the
//   call route: earpiece, speaker, Bluetooth, CarPlay). A tone asked for before CallKit has
//   activated the session waits for `sessionActivated()`. Incoming calls ring with the system
//   ringtone through CallKit, which follows the silent switch and Focus like any call.
// - The demo on iPhone and iPad (no CallKit): ambient audio that honours the silent switch.
// - The Mac (no CallKit): through the default output; incoming calls ring in the app.
// Audio engine work runs on its own queue (a session or engine start is a synchronous call to the
// audio server; AudioSessionGate.swift).
// Web counterpart: frontend/src/lib/calls/ringtone.ts
import AVFoundation
import SocialHubKit

final class CallTonePlayer: @unchecked Sendable {
    static let shared = CallTonePlayer()

    private let queue = DispatchQueue(label: "dev.socialhub.call-tones", qos: .userInitiated)
    private lazy var node = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!
    /// Only on `queue`: the tone that should be playing and whether the engine runs.
    private var wanted: CallToneCue?
    private var playbackID = 0
    private var buffers: [CallTone: AVAudioPCMBuffer] = [:]
    /// Real calls on iPhone and iPad: CallKit owns the session (false: the demo, the Mac).
    private var callSession = false
    private var sessionActive = false
    /// The voice recorder owns the audio session: no tone may start (see `suspend`).
    private var suspended = false

    private lazy var engine: AVAudioEngine = {
        let engine = AVAudioEngine()
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        // The route changed (WebRTC's audio unit started, headphones, Bluetooth): the engine
        // stopped itself; start the wanted tone again on the new route.
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
            guard let self else { return }
            self.queue.async {
                if let cue = self.wanted { self.apply(cue) }
            }
        }
        return engine
    }()

    private init() {}

    /// Whether CallKit owns the audio session (real calls on iPhone and iPad).
    func useCallSession(_ on: Bool) { queue.async { self.callSession = on } }

    /// CallKit activated or released the call's audio session.
    /// Crash 17 Dec 2026 (TestFlight 202612161848, "Leave voice message" after an unanswered call):
    /// the recorder switched the audio session while the end tone was starting, the engine
    /// stopped between `prepare()` and `node.play()`, and `AVAudioPlayerNode.play` raised an
    /// Objective-C exception that Swift cannot catch (abort in `CallTonePlayer.apply`). The
    /// recorder now suspends the tones first (waiting for the tone queue), so no tone starts or
    /// restarts while it owns the session, and `apply` checks the engine right before playing.
    func suspend(_ on: Bool) {
        queue.sync {
            self.suspended = on
            if on {
                self.wanted = nil
                self.halt()
            }
        }
    }

    func sessionActivated() {
        queue.async {
            self.sessionActive = true
            if let cue = self.wanted { self.apply(cue) }
        }
    }
    func sessionDeactivated() {
        queue.async {
            self.sessionActive = false
            self.halt()
        }
    }

    /// A change of the current call (CallLayer).
    func update(from old: CallView?, to new: CallView?, systemRings: Bool) {
        guard let cue = CallTone.cue(from: old, to: new, systemRings: systemRings) else { return }
        queue.async {
            guard !self.suspended else { return }
            self.wanted = cue
            self.apply(cue)
        }
    }

    private func buffer(_ tone: CallTone) -> AVAudioPCMBuffer? {
        if let ready = buffers[tone] { return ready }
        let samples = tone.samples(sampleRate: format.sampleRate)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let channel = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { channel.update(from: $0.baseAddress!, count: samples.count) }
        buffers[tone] = buffer
        return buffer
    }

    private func apply(_ cue: CallToneCue, retries: Int = 8) {
        guard !suspended else { return }
        playbackID += 1
        let playbackID = self.playbackID
        if engine.isRunning { node.stop() }
        let tone: CallTone
        let loops: Bool
        switch cue {
        case .stop:
            wanted = nil
            halt()
            return
        case .loop(let t):
            tone = t
            loops = true
        case .play(let t):
            tone = t
            loops = false
        }
        #if os(iOS)
        guard !callSession || sessionActive else { return }
        #endif
        guard let buffer = buffer(tone) else { return }
        guard prepare() else {
            // CallKit hands off to WebRTC, which can still be opening the hardware route.
            guard retries > 0 else { return }
            queue.asyncAfter(deadline: .now() + .milliseconds(150)) { [weak self] in
                guard let self, self.playbackID == playbackID, self.wanted == cue else { return }
                self.apply(cue, retries: retries - 1)
            }
            return
        }
        node.scheduleBuffer(buffer, at: nil, options: loops ? .loops : [], completionCallbackType: .dataPlayedBack) { [weak self] _ in
            guard !loops, let self else { return }
            self.queue.async {
                guard self.playbackID == playbackID, self.engine.isRunning else { return }
                self.wanted = nil
                self.halt()
            }
        }
        // The session can change under the engine at any moment (the recorder, an interruption):
        // playing a node of a stopped engine raises an exception, so never do.
        guard engine.isRunning, node.engine === engine else {
            guard retries > 0 else { return }
            queue.asyncAfter(deadline: .now() + .milliseconds(150)) { [weak self] in
                guard let self, self.playbackID == playbackID, self.wanted == cue else { return }
                self.apply(cue, retries: retries - 1)
            }
            return
        }
        node.play()
    }

    /// Start the engine in the right session; false: not yet (CallKit hasn't activated it).
    private func prepare() -> Bool {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        if !callSession, session.category != .playAndRecord {
            // The demo: ambient (silent switch honoured), mixed with other audio.
            if session.category != .ambient { try? session.setCategory(.ambient, options: [.mixWithOthers]) }
            try? session.setActive(true)
        }
        #endif
        if engine.isRunning { return true }
        engine.prepare()
        do { try engine.start() } catch { return false }
        return true
    }

    private func halt() {
        playbackID += 1
        node.stop()
        engine.stop()
    }
}
