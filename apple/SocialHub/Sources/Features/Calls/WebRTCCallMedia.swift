// The call's media on Apple (docs/specs/calls.md): LiveKit's WebRTC build (`LiveKitWebRTC`,
// BSD) with its frame cryptor on every sender and receiver, so every audio and video frame is
// AES-GCM encrypted end to end on top of DTLS-SRTP, in the same format as the web's frame worker:
//   header (Opus 1 byte, VP8 10 or 3) ‖ AES-256-GCM(payload) ‖ iv (12) ‖ 0x0C ‖ key index
// Frame keys: 256-bit HKDF-SHA256(key material from the shared Rust core, salt
// "SocialHubCallFrameKey", 128 zero bytes of info; `keySize: 256`). The material comes only from
// chats on the hybrid post-quantum suite (the core refuses others). Three transceivers in a fixed order, as on the web: audio, camera,
// screen (VP8 only); the camera and the screen swap their sender's track, never renegotiating.
// Relay only (`iceTransportPolicy = .relay`) when the person was not met in person or "Always
// relay calls" is on. Screen sharing: macOS through ScreenCaptureKit's system picker; iOS would
// need a ReplayKit broadcast extension (docs/plans/calls-video-groups.md), so it is off there.
//
// Web counterparts: frontend/src/lib/calls/engine.ts (peer connection), frontend/src/lib/calls/frame-worker.ts
import Foundation
import SocialHubKit
import LiveKitWebRTC
import AVFoundation
#if os(macOS)
import ScreenCaptureKit
#endif

@MainActor
final class WebRTCCallMedia: NSObject, CallMedia {
    /// The audio processing module, so call transcription can read the microphone after echo
    /// cancellation (`capturePostProcessingDelegate`, CallTranscription.swift).
    static let audioProcessing = LKRTCDefaultAudioProcessingModule(config: nil, capturePostProcessingDelegate: nil,
                                                                   renderPreProcessingDelegate: nil)
    static let factory: LKRTCPeerConnectionFactory = {
        _ = LKRTCInitializeSSL()
        return LKRTCPeerConnectionFactory(audioDeviceModuleType: .platformDefault, bypassVoiceProcessing: false,
                                          encoderFactory: LKRTCDefaultVideoEncoderFactory(),
                                          decoderFactory: LKRTCDefaultVideoDecoderFactory(),
                                          audioProcessingModule: audioProcessing)
    }()
    static let noConstraints = LKRTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)

    var onEvent: ((CallMediaEvent) -> Void)?
    private var pc: LKRTCPeerConnection?
    private var audioTrack: LKRTCAudioTrack?
    private var cryptors: [LKRTCFrameCryptor] = []
    private var receiving = Set<ObjectIdentifier>()
    private var me = ""
    private var peer: String?
    private var senders: (audio: LKRTCRtpSender?, camera: LKRTCRtpSender?, screen: LKRTCRtpSender?) = (nil, nil, nil)

    // Video for the views.
    private(set) var localCameraTrack: LKRTCVideoTrack?
    private(set) var remoteCameraTrack: LKRTCVideoTrack?
    private(set) var remoteScreenTrack: LKRTCVideoTrack?
    private var cameraCapturer: LKRTCCameraVideoCapturer?
    private var cameraDevice: AVCaptureDevice?
    #if os(macOS)
    private var screenCapture: ScreenCapture?
    #endif

    /// One key provider per call: a key per participant (not shared), no ratcheting, frames
    /// without a key are dropped (never sent or played in the clear).
    private let keys = LKRTCFrameCryptorKeyProvider(
        ratchetSalt: Data("SocialHubCallFrameKey".utf8), ratchetWindowSize: 0, sharedKeyMode: false, uncryptedMagicBytes: nil,
        failureTolerance: -1, keyRingSize: 16, discardFrameWhenCryptorNotReady: true, keyDerivationAlgorithm: .HKDF,
        keySize: 256)

    func requestMicrophone() async -> Bool {
        #if os(iOS)
        return await AVAudioApplication.requestRecordPermission()
        #else
        return await withCheckedContinuation { done in
            AVCaptureDevice.requestAccess(for: .audio) { done.resume(returning: $0) }
        }
        #endif
    }

    func prepare(iceServers: [CallIceServer], relayOnly: Bool, me: String) throws {
        self.me = me
        let config = LKRTCConfiguration()
        config.iceServers = iceServers.map { LKRTCIceServer(urlStrings: $0.urls, username: $0.username, credential: $0.credential) }
        config.iceTransportPolicy = relayOnly ? .relay : .all
        config.sdpSemantics = .unifiedPlan
        config.bundlePolicy = .maxBundle
        config.continualGatheringPolicy = .gatherContinually
        guard let pc = Self.factory.peerConnection(with: config, constraints: Self.noConstraints, delegate: self) else {
            throw CoreError("call_media_unavailable")
        }
        self.pc = pc
        let source = Self.factory.audioSource(with: Self.noConstraints)
        audioTrack = Self.factory.audioTrack(with: source, trackId: "audio")
    }

    /// VP8 only (and its retransmissions): the frame format's clear header is known for VP8.
    private func preferVP8(_ transceiver: LKRTCRtpTransceiver) {
        let codecs = Self.factory.rtpSenderCapabilities(forKind: "video").codecs
            .filter { ["vp8", "rtx"].contains($0.name.lowercased()) }
        if codecs.contains(where: { $0.name.lowercased() == "vp8" }) { try? transceiver.setCodecPreferences(codecs, error: ()) }
    }
    private func cryptor(sender: LKRTCRtpSender) {
        if let c = LKRTCFrameCryptor(factory: Self.factory, rtpSender: sender, participantId: me, algorithm: .aesGcm, keyProvider: keys) {
            c.keyIndex = 0
            c.enabled = true
            cryptors.append(c)
        }
    }
    /// The three senders through the frame encryption (also while camera and screen carry no track).
    private func wire(_ transceivers: [LKRTCRtpTransceiver]) {
        guard transceivers.count >= 3 else { return }
        for t in transceivers.prefix(3) {
            var error: NSError?
            t.setDirection(.sendRecv, error: &error)
        }
        preferVP8(transceivers[1])
        preferVP8(transceivers[2])
        senders = (transceivers[0].sender, transceivers[1].sender, transceivers[2].sender)
        transceivers[0].sender.track = audioTrack
        for sender in [transceivers[0].sender, transceivers[1].sender, transceivers[2].sender] { cryptor(sender: sender) }
        // Decryption from the start, before any frame arrives (as on the web: a transform added
        // to an existing receiver during negotiation can be skipped, and the ciphertext played).
        for t in transceivers.prefix(3) { attachReceiver(t.receiver) }
    }
    /// Receivers decrypt with the other participant's key under this fixed id (one-to-one calls).
    private static let remote = "remote"

    func setKey(participant: String, material: Data, index: Int) {
        keys.setKey(material, with: Int32(index), forParticipant: participant)
        if participant != me { keys.setKey(material, with: Int32(index), forParticipant: Self.remote) }
    }

    /// The other side's audio (the first transceiver), for call transcription.
    var remoteAudioTrack: LKRTCAudioTrack? { pc?.transceivers.first?.receiver.track as? LKRTCAudioTrack }

    func setPeer(_ participant: String) {

        peer = participant
        // Receivers that already exist decrypt with the peer's key from now on.
        for transceiver in pc?.transceivers ?? [] { attachReceiver(transceiver.receiver) }
    }
    private func attachReceiver(_ receiver: LKRTCRtpReceiver) {
        if !receiving.contains(ObjectIdentifier(receiver)),
           let c = LKRTCFrameCryptor(factory: Self.factory, rtpReceiver: receiver, participantId: Self.remote, algorithm: .aesGcm, keyProvider: keys) {
            c.keyIndex = 0
            c.enabled = true
            cryptors.append(c)
            receiving.insert(ObjectIdentifier(receiver))
        }
        // Fixed order: audio, camera, screen.
        guard let index = pc?.transceivers.firstIndex(where: { $0.receiver === receiver }),
              let video = receiver.track as? LKRTCVideoTrack else { return }
        if index == 2 { remoteScreenTrack = video } else { remoteCameraTrack = video }
        onEvent?(.tracks)
    }

    func offer() async throws -> String {
        guard let pc else { throw CoreError("call_media_unavailable") }
        if pc.transceivers.isEmpty {
            let initAudio = LKRTCRtpTransceiverInit()
            initAudio.direction = .sendRecv
            initAudio.streamIds = ["call"]
            let initVideo = LKRTCRtpTransceiverInit()
            initVideo.direction = .sendRecv
            initVideo.streamIds = ["call"]
            var list: [LKRTCRtpTransceiver] = []
            if let audioTrack, let t = pc.addTransceiver(with: audioTrack, init: initAudio) { list.append(t) }
            if let t = pc.addTransceiver(of: .video, init: initVideo) { list.append(t) }
            if let t = pc.addTransceiver(of: .video, init: initVideo) { list.append(t) }
            wire(list)
        }
        let offer: LKRTCSessionDescription = try await withCheckedThrowingContinuation { done in
            pc.offer(for: Self.noConstraints) { sdp, error in
                if let sdp { done.resume(returning: sdp) } else { done.resume(throwing: error ?? CoreError("call_offer_failed")) }
            }
        }
        try await setLocal(offer)
        return pc.localDescription?.sdp ?? offer.sdp
    }

    func answer(offer: String) async throws -> String {
        guard let pc else { throw CoreError("call_media_unavailable") }
        try await setRemote(LKRTCSessionDescription(type: .offer, sdp: offer))
        wire(Array(pc.transceivers.prefix(3)))
        let answer: LKRTCSessionDescription = try await withCheckedThrowingContinuation { done in
            pc.answer(for: Self.noConstraints) { sdp, error in
                if let sdp { done.resume(returning: sdp) } else { done.resume(throwing: error ?? CoreError("call_answer_failed")) }
            }
        }
        try await setLocal(answer)
        return pc.localDescription?.sdp ?? answer.sdp
    }

    func accept(answer: String) async throws {
        try await setRemote(LKRTCSessionDescription(type: .answer, sdp: answer))
    }

    private func setLocal(_ sdp: LKRTCSessionDescription) async throws {
        guard let pc else { return }
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            pc.setLocalDescription(sdp) { error in if let error { done.resume(throwing: error) } else { done.resume() } }
        }
    }
    private func setRemote(_ sdp: LKRTCSessionDescription) async throws {
        guard let pc else { return }
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            pc.setRemoteDescription(sdp) { error in if let error { done.resume(throwing: error) } else { done.resume() } }
        }
    }

    func add(candidate: CallCandidate) async {
        guard let pc else { return }
        let c = LKRTCIceCandidate(sdp: candidate.candidate, sdpMLineIndex: Int32(candidate.sdpMLineIndex ?? 0), sdpMid: candidate.sdpMid)
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            pc.add(c) { _ in done.resume() }
        }
    }

    func setMuted(_ muted: Bool) { audioTrack?.isEnabled = !muted }

    // MARK: camera

    private func device(_ facing: CameraFacing) -> AVCaptureDevice? {
        let devices = LKRTCCameraVideoCapturer.captureDevices()
        #if os(iOS)
        let position: AVCaptureDevice.Position = facing == .front ? .front : .back
        return devices.first { $0.position == position } ?? devices.first
        #else
        return devices.first
        #endif
    }
    /// About 1280×720 at up to 30 fps, the same as the web asks for.
    private func format(for device: AVCaptureDevice) -> AVCaptureDevice.Format? {
        let formats = LKRTCCameraVideoCapturer.supportedFormats(for: device)
        return formats.min { a, b in
            let da = CMVideoFormatDescriptionGetDimensions(a.formatDescription)
            let db = CMVideoFormatDescriptionGetDimensions(b.formatDescription)
            return abs(Int(da.width) - 1280) + abs(Int(da.height) - 720) < abs(Int(db.width) - 1280) + abs(Int(db.height) - 720)
        }
    }
    private func startCapture(_ device: AVCaptureDevice) async -> Bool {
        guard let capturer = cameraCapturer, let format = format(for: device) else { return false }
        let maxFps = format.videoSupportedFrameRateRanges.map(\.maxFrameRate).max() ?? 30
        let fps = Int(min(30, maxFps))
        return await withCheckedContinuation { done in
            capturer.startCapture(with: device, format: format, fps: fps) { error in done.resume(returning: error == nil) }
        }
    }
    func setCamera(_ on: Bool, facing: CameraFacing) async -> Bool {
        guard let sender = senders.camera else { return false }
        if !on {
            await stopCamera()
            sender.track = nil
            onEvent?(.tracks)
            return true
        }
        let allowed = await AVCaptureDevice.requestAccess(for: .video)
        guard allowed, let device = device(facing) else { return false }
        let source = Self.factory.videoSource()
        cameraCapturer = LKRTCCameraVideoCapturer(delegate: source)
        Self.enableBackgroundCamera(cameraCapturer)
        guard await startCapture(device) else { return false }
        cameraDevice = device
        let track = Self.factory.videoTrack(with: source, trackId: "camera")
        localCameraTrack = track
        sender.track = track
        onEvent?(.tracks)
        return true
    }
    /// Picture in Picture (CallPictureInPicture.swift): the camera may keep filming while the app
    /// is in the background. iOS 18+ allows it for apps with the `voip` background mode (no
    /// entitlement needed); elsewhere the engine pauses the camera in the background as before.
    static let backgroundCameraSupported: Bool = {
        #if os(iOS)
        AVCaptureSession().isMultitaskingCameraAccessSupported
        #else
        false
        #endif
    }()

    static func enableBackgroundCamera(_ capturer: LKRTCCameraVideoCapturer?) {
        #if os(iOS)
        guard backgroundCameraSupported, let session = capturer?.captureSession,
              session.isMultitaskingCameraAccessSupported else { return }
        session.beginConfiguration()
        session.isMultitaskingCameraAccessEnabled = true
        session.commitConfiguration()
        #endif
    }

    private func stopCamera() async {
        if let capturer = cameraCapturer {
            await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in capturer.stopCapture { done.resume() } }
        }
        cameraCapturer = nil
        cameraDevice = nil
        localCameraTrack = nil
    }
    var canSwitchCamera: Bool { LKRTCCameraVideoCapturer.captureDevices().count > 1 }
    func switchCamera() async -> CameraFacing? {
        let devices = LKRTCCameraVideoCapturer.captureDevices()
        guard devices.count > 1, let current = cameraDevice, cameraCapturer != nil else { return nil }
        #if os(iOS)
        let facing: CameraFacing = current.position == .front ? .back : .front
        guard let next = device(facing) else { return nil }
        #else
        let index = devices.firstIndex(of: current) ?? 0
        let next = devices[(index + 1) % devices.count]
        let facing: CameraFacing = .front
        #endif
        guard await startCapture(next) else { return nil }
        cameraDevice = next
        onEvent?(.tracks)
        return facing
    }

    // MARK: screen

    var supportsScreenShare: Bool {
        #if os(macOS)
        true
        #else
        false
        #endif
    }
    func setScreen(_ on: Bool) async -> Bool {
        #if os(macOS)
        guard let sender = senders.screen else { return false }
        if !on {
            await screenCapture?.stop()
            screenCapture = nil
            sender.track = nil
            return true
        }
        let source = Self.factory.videoSource(forScreenCast: true)
        let capture = ScreenCapture(source: source) { [weak self] in
            Task { @MainActor in
                self?.senders.screen?.track = nil
                self?.screenCapture = nil
                self?.onEvent?(.screenStopped)
            }
        }
        guard await capture.start() else { return false }
        screenCapture = capture
        sender.track = Self.factory.videoTrack(with: source, trackId: "screen")
        return true
        #else
        return false
        #endif
    }

    // MARK: bandwidth

    func setVideoLevel(_ level: Int) {
        apply(CallVideoLevels.camera[min(level, 2)], to: senders.camera)
        apply(CallVideoLevels.screen[min(level, 2)], to: senders.screen)
    }
    private func apply(_ limits: CallVideoLevels.Limits, to sender: LKRTCRtpSender?) {
        guard let sender, sender.track != nil else { return }
        let params = sender.parameters
        guard let encoding = params.encodings.first else { return }
        encoding.maxBitrateBps = NSNumber(value: limits.maxBitrate)
        encoding.scaleResolutionDownBy = NSNumber(value: limits.scaleResolutionDownBy)
        encoding.maxFramerate = NSNumber(value: limits.maxFramerate)
        sender.parameters = params
    }
    private func statistics() async -> [String: LKRTCStatistics] {
        guard let pc else { return [:] }
        let report: LKRTCStatisticsReport = await withCheckedContinuation { done in pc.statistics { done.resume(returning: $0) } }
        return report.statistics
    }
    private func selectedPair(_ stats: [String: LKRTCStatistics]) -> LKRTCStatistics? {
        let pairId = stats.values.first { $0.type == "transport" }?.values["selectedCandidatePairId"] as? String
        return pairId.flatMap { stats[$0] }
            ?? stats.values.first { $0.type == "candidate-pair" && ($0.values["nominated"] as? NSNumber)?.boolValue == true }
    }
    func availableOutgoingBitrate() async -> Double? {
        let stats = await statistics()
        guard let pair = selectedPair(stats) else { return nil }
        let candidate = (pair.values["localCandidateId"] as? String).flatMap { stats[$0] }
        let type = candidate?.values["candidateType"] as? String
        let rtt = (pair.values["currentRoundTripTime"] as? NSNumber)?.doubleValue ?? 0
        let sent = (pair.values["bytesSent"] as? NSNumber)?.uint64Value ?? 0
        let received = (pair.values["bytesReceived"] as? NSNumber)?.uint64Value ?? 0
        let transport = ["host", "srflx", "prflx", "relay"].firstIndex(of: type ?? "").map { UInt64($0 + 1) } ?? 0
        let milliseconds = rtt.isFinite && rtt >= 0 && rtt < 300 ? UInt64((rtt * 1000).rounded()) : 0
        Diagnostics.record(.rtc, [milliseconds, sent, received, transport])
        return (pair.values["availableOutgoingBitrate"] as? NSNumber)?.doubleValue
    }
    var localDescription: String? { pc?.localDescription?.sdp }
    var remoteDescription: String? { pc?.remoteDescription?.sdp }

    func relayed() async -> Bool? {
        let stats = await statistics()
        guard let local = selectedPair(stats)?.values["localCandidateId"] as? String,
              let type = stats[local]?.values["candidateType"] as? String else { return nil }
        return type == "relay"
    }

    func close() {
        for c in cryptors { c.enabled = false }
        cryptors = []
        audioTrack?.isEnabled = false
        Task { await stopCamera() }
        #if os(macOS)
        let capture = screenCapture
        Task { await capture?.stop() }
        screenCapture = nil
        #endif
        remoteCameraTrack = nil
        remoteScreenTrack = nil
        pc?.close()
        pc = nil
    }

    private func emit(_ event: CallMediaEvent) { onEvent?(event) }
}

extension WebRTCCallMedia: LKRTCPeerConnectionDelegate {
    nonisolated func peerConnection(_ peerConnection: LKRTCPeerConnection, didChange stateChanged: LKRTCSignalingState) {
        Diagnostics.record(.call, [2, UInt64(stateChanged.rawValue) + 1])
    }
    nonisolated func peerConnection(_ peerConnection: LKRTCPeerConnection, didAdd stream: LKRTCMediaStream) {}
    nonisolated func peerConnection(_ peerConnection: LKRTCPeerConnection, didRemove stream: LKRTCMediaStream) {}
    nonisolated func peerConnectionShouldNegotiate(_ peerConnection: LKRTCPeerConnection) {}
    nonisolated func peerConnection(_ peerConnection: LKRTCPeerConnection, didChange newState: LKRTCIceConnectionState) {
        Diagnostics.record(.call, [3, UInt64(newState.rawValue) + 1])
    }
    nonisolated func peerConnection(_ peerConnection: LKRTCPeerConnection, didChange newState: LKRTCIceGatheringState) {}
    nonisolated func peerConnection(_ peerConnection: LKRTCPeerConnection, didRemove candidates: [LKRTCIceCandidate]) {}
    nonisolated func peerConnection(_ peerConnection: LKRTCPeerConnection, didOpen dataChannel: LKRTCDataChannel) {}

    nonisolated func peerConnection(_ peerConnection: LKRTCPeerConnection, didGenerate candidate: LKRTCIceCandidate) {
        let c = CallCandidate(candidate: candidate.sdp, sdpMid: candidate.sdpMid, sdpMLineIndex: Int(candidate.sdpMLineIndex))
        Task { @MainActor in self.emit(.candidate(c)) }
    }
    nonisolated func peerConnection(_ peerConnection: LKRTCPeerConnection, didChange newState: LKRTCPeerConnectionState) {
        Diagnostics.record(.call, [4, UInt64(newState.rawValue) + 1])
        Task { @MainActor in
            switch newState {
            case .connected: self.emit(.connected)
            case .disconnected: self.emit(.disconnected)
            case .failed: self.emit(.failed)
            default: break
            }
        }
    }
    nonisolated func peerConnection(_ peerConnection: LKRTCPeerConnection, didAdd rtpReceiver: LKRTCRtpReceiver, streams mediaStreams: [LKRTCMediaStream]) {
        Task { @MainActor in self.attachReceiver(rtpReceiver) }
    }
}

#if os(macOS)
/// Screen sharing on the Mac: the system picker (screen, window or app; macOS shows its own
/// "sharing" indicator), then ScreenCaptureKit frames into the call's screen track at up to 15 fps.
final class ScreenCapture: NSObject, SCContentSharingPickerObserver, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    private let source: LKRTCVideoSource
    private let capturer: LKRTCVideoCapturer
    private let stopped: () -> Void
    private var stream: SCStream?
    private var picked: CheckedContinuation<SCContentFilter?, Never>?
    private let queue = DispatchQueue(label: "socialhub.screen-capture")

    init(source: LKRTCVideoSource, stopped: @escaping () -> Void) {
        self.source = source
        self.capturer = LKRTCVideoCapturer(delegate: source)
        self.stopped = stopped
    }

    @MainActor
    func start() async -> Bool {
        let picker = SCContentSharingPicker.shared
        picker.add(self)
        picker.isActive = true
        let filter: SCContentFilter? = await withCheckedContinuation { done in
            picked = done
            picker.present()
        }
        picker.remove(self)
        guard let filter else { return false }
        let config = SCStreamConfiguration()
        let scale = CGFloat(filter.pointPixelScale)
        config.width = max(2, Int(filter.contentRect.width * scale))
        config.height = max(2, Int(filter.contentRect.height * scale))
        config.minimumFrameInterval = CMTime(value: 1, timescale: 15)
        config.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
        config.showsCursor = true
        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        do {
            try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
            try await stream.startCapture()
        } catch {
            return false
        }
        self.stream = stream
        return true
    }
    func stop() async {
        try? await stream?.stopCapture()
        stream = nil
    }

    func contentSharingPicker(_ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter, for stream: SCStream?) {
        picked?.resume(returning: filter)
        picked = nil
    }
    func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {
        picked?.resume(returning: nil)
        picked = nil
    }
    func contentSharingPickerStartDidFailWithError(_ error: any Error) {
        picked?.resume(returning: nil)
        picked = nil
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sampleBuffer.isValid, let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        // Only complete frames (ScreenCaptureKit also delivers idle and blank ones).
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
           let raw = attachments.first?[.status] as? Int, SCFrameStatus(rawValue: raw) != .complete { return }
        let seconds = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sampleBuffer))
        let frame = LKRTCVideoFrame(buffer: LKRTCCVPixelBuffer(pixelBuffer: pixelBuffer), rotation: ._0, timeStampNs: Int64(seconds * 1_000_000_000))
        source.capturer(capturer, didCapture: frame)
    }
    func stream(_ stream: SCStream, didStopWithError error: any Error) {
        stopped()
    }
}
#endif
