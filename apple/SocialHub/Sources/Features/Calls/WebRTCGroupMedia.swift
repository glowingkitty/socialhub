// A group call's media on Apple (docs/specs/calls.md "Group calls"): the peer-to-peer mesh with
// LiveKit's WebRTC build. One microphone track and one camera capture are shared by every
// connection; each connection (`Link`) has two transceivers in the web's order (audio, camera; VP8
// only) and the frame cryptor on every sender and receiver: this device's frames are encrypted with
// its own key, each receiver decrypts with the key of the one device on the other end (the same
// frame format and key derivation as WebRTCCallMedia and the web's frame worker). One certificate
// for every connection, so this device has one fingerprint and everyone's security code matches.
//
// Capture is 640×360 at up to 24 fps; each connection's encoder steps down to 240p, 180p and 120p
// with the uplink, a CPU that can't keep up, heat and a low battery (`GroupVideoLevels`). Video is
// VP8 because the frame format's clear header is defined for VP8; VP8 encodes in software here
// (hardware encoding needs H.264 and an H.264-aware clear header in the frame format: see
// docs/plans/calls-video-groups.md).
//
// Web counterparts: frontend/src/lib/calls/group.ts (connection, wire, applyVideo, tune, monitor)
import Foundation
import SocialHubKit
import LiveKitWebRTC
import AVFoundation
#if os(iOS)
import UIKit
#endif

@MainActor
final class WebRTCGroupMedia: NSObject, GroupCallMedia {
    private var factory: LKRTCPeerConnectionFactory { WebRTCCallMedia.factory }
    private var me = ""
    private var iceServers: [CallIceServer] = []
    private var certificate: LKRTCCertificate?
    private var audioTrack: LKRTCAudioTrack?
    private(set) var localCameraTrack: LKRTCVideoTrack?
    private var cameraCapturer: LKRTCCameraVideoCapturer?
    private var cameraDevice: AVCaptureDevice?
    private var links: [String: Link] = [:]

    /// One key provider per call: a key per participant, no ratcheting, frames without a key dropped.
    let keys = LKRTCFrameCryptorKeyProvider(
        ratchetSalt: Data("SocialHubCallFrameKey".utf8), ratchetWindowSize: 0, sharedKeyMode: false, uncryptedMagicBytes: nil,
        failureTolerance: -1, keyRingSize: 16, discardFrameWhenCryptorNotReady: true, keyDerivationAlgorithm: .HKDF,
        keySize: 256)

    /// Heat, Low Power Mode and (iOS) the battery under 20 % and not charging.
    static func deviceState() -> GroupDeviceState {
        var state = GroupDeviceState.current()
        #if os(iOS)
        let device = UIDevice.current
        device.isBatteryMonitoringEnabled = true
        if device.batteryLevel >= 0, device.batteryLevel < 0.2, device.batteryState == .unplugged { state.batteryLow = true }
        #endif
        return state
    }

    func requestMicrophone() async -> Bool {
        #if os(iOS)
        return await AVAudioApplication.requestRecordPermission()
        #else
        return await withCheckedContinuation { done in AVCaptureDevice.requestAccess(for: .audio) { done.resume(returning: $0) } }
        #endif
    }

    func prepare(iceServers: [CallIceServer], me: String) throws {
        self.me = me
        self.iceServers = iceServers
        certificate = LKRTCCertificate.generate(withParams: ["expires": NSNumber(value: 86_400_000), "name": "ECDSA"])
        let source = factory.audioSource(with: WebRTCCallMedia.noConstraints)
        audioTrack = factory.audioTrack(with: source, trackId: "audio")
    }

    /// This device's fingerprint: every connection uses the one certificate, so any local SDP says it.
    var fingerprint: String? { links.values.lazy.compactMap { callFingerprint($0.localDescription) }.first }

    func link(peer: String, relayOnly: Bool) throws -> GroupCallLink {
        let config = LKRTCConfiguration()
        config.iceServers = iceServers.map { LKRTCIceServer(urlStrings: $0.urls, username: $0.username, credential: $0.credential) }
        // Only relay candidates leave this device for people you haven't met in person.
        config.iceTransportPolicy = relayOnly ? .relay : .all
        config.sdpSemantics = .unifiedPlan
        config.bundlePolicy = .maxBundle
        config.continualGatheringPolicy = .gatherContinually
        if let certificate { config.certificate = certificate }
        let link = Link(media: self, peer: peer)
        guard let pc = factory.peerConnection(with: config, constraints: WebRTCCallMedia.noConstraints, delegate: link) else {
            throw CoreError("call_media_unavailable")
        }
        link.pc = pc
        links[peer]?.close()
        links[peer] = link
        return link
    }
    func forget(_ link: Link) { if links[link.peer] === link { links[link.peer] = nil } }

    func setKey(participant: String, material: Data) {
        keys.setKey(material, with: 0, forParticipant: participant)
    }
    func setMuted(_ muted: Bool) { audioTrack?.isEnabled = !muted }

    /// The other device's camera on its connection (the views draw it).
    func remoteCameraTrack(_ participant: String) -> LKRTCVideoTrack? { links[participant]?.remoteCamera }
    /// Every other participant's decoded audio, by participant id (call transcription hears each
    /// person as their own stream; CallTranscription.swift).
    var remoteAudioTracks: [String: LKRTCAudioTrack] {
        links.compactMapValues { $0.pc?.transceivers.first?.receiver.track as? LKRTCAudioTrack }
    }

    fileprivate var sharedAudio: LKRTCAudioTrack? { audioTrack }
    fileprivate var participant: String { me }

    // MARK: camera (640×360, up to 24 fps)

    private func device(_ facing: CameraFacing) -> AVCaptureDevice? {
        let devices = LKRTCCameraVideoCapturer.captureDevices()
        #if os(iOS)
        let position: AVCaptureDevice.Position = facing == .front ? .front : .back
        return devices.first { $0.position == position } ?? devices.first
        #else
        return devices.first
        #endif
    }
    private func format(for device: AVCaptureDevice) -> AVCaptureDevice.Format? {
        let want = GroupVideoLevels.capture
        return LKRTCCameraVideoCapturer.supportedFormats(for: device).min { a, b in
            let da = CMVideoFormatDescriptionGetDimensions(a.formatDescription)
            let db = CMVideoFormatDescriptionGetDimensions(b.formatDescription)
            return abs(Int(da.width) - want.width) + abs(Int(da.height) - want.height)
                < abs(Int(db.width) - want.width) + abs(Int(db.height) - want.height)
        }
    }
    private func startCapture(_ device: AVCaptureDevice) async -> Bool {
        guard let capturer = cameraCapturer, let format = format(for: device) else { return false }
        let maxFps = format.videoSupportedFrameRateRanges.map(\.maxFrameRate).max() ?? 24
        let fps = Int(min(Double(GroupVideoLevels.capture.frameRate), maxFps))
        return await withCheckedContinuation { done in
            capturer.startCapture(with: device, format: format, fps: fps) { error in done.resume(returning: error == nil) }
        }
    }
    func setCamera(_ on: Bool, facing: CameraFacing) async -> Bool {
        if !on {
            await stopCamera()
            for link in links.values { link.refreshVideo() }
            return true
        }
        guard await AVCaptureDevice.requestAccess(for: .video), let device = device(facing) else { return false }
        await stopCamera()
        let source = factory.videoSource()
        cameraCapturer = LKRTCCameraVideoCapturer(delegate: source)
        WebRTCCallMedia.enableBackgroundCamera(cameraCapturer)
        guard await startCapture(device) else { return false }
        cameraDevice = device
        localCameraTrack = factory.videoTrack(with: source, trackId: "camera")
        for link in links.values { link.refreshVideo() }
        return true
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
        let next = devices[((devices.firstIndex(of: current) ?? 0) + 1) % devices.count]
        let facing: CameraFacing = .front
        #endif
        guard await startCapture(next) else { return nil }
        cameraDevice = next
        return facing
    }

    func close() {
        for link in Array(links.values) { link.close() }
        links = [:]
        audioTrack?.isEnabled = false
        Task { await stopCamera() }
    }

    // MARK: one connection

    @MainActor
    final class Link: NSObject, GroupCallLink {
        weak var media: WebRTCGroupMedia?
        let peer: String
        var pc: LKRTCPeerConnection?
        var onEvent: ((CallMediaEvent) -> Void)?
        private var senders: (audio: LKRTCRtpSender?, camera: LKRTCRtpSender?) = (nil, nil)
        private var cryptors: [LKRTCFrameCryptor] = []
        private var receiving = Set<ObjectIdentifier>()
        private var wantVideo = false
        private var level = 0
        private(set) var remoteCamera: LKRTCVideoTrack?

        init(media: WebRTCGroupMedia, peer: String) {
            self.media = media
            self.peer = peer
        }

        var localDescription: String? { pc?.localDescription?.sdp }
        var remoteDescription: String? { pc?.remoteDescription?.sdp }
        var hasRemoteDescription: Bool { pc?.remoteDescription != nil }
        var sendingVideo: Bool { wantVideo }

        private func preferVP8(_ transceiver: LKRTCRtpTransceiver) {
            let codecs = WebRTCCallMedia.factory.rtpSenderCapabilities(forKind: "video").codecs.filter { ["vp8", "rtx"].contains($0.name.lowercased()) }
            if codecs.contains(where: { $0.name.lowercased() == "vp8" }) { try? transceiver.setCodecPreferences(codecs, error: ()) }
        }
        /// Audio and camera through the frame encryption, receivers decrypting with the peer's key.
        private func wire(_ transceivers: [LKRTCRtpTransceiver]) {
            guard transceivers.count >= 2, let media else { return }
            for t in transceivers.prefix(2) {
                var error: NSError?
                t.setDirection(.sendRecv, error: &error)
            }
            preferVP8(transceivers[1])
            senders = (transceivers[0].sender, transceivers[1].sender)
            transceivers[0].sender.track = media.sharedAudio
            for sender in [transceivers[0].sender, transceivers[1].sender] {
                if let c = LKRTCFrameCryptor(factory: WebRTCCallMedia.factory, rtpSender: sender, participantId: media.participant,
                                             algorithm: .aesGcm, keyProvider: media.keys) {
                    c.keyIndex = 0
                    c.enabled = true
                    cryptors.append(c)
                }
            }
            for t in transceivers.prefix(2) { attachReceiver(t.receiver) }
            refreshVideo()
        }
        func attachReceiver(_ receiver: LKRTCRtpReceiver) {
            guard let media else { return }
            if !receiving.contains(ObjectIdentifier(receiver)),
               let c = LKRTCFrameCryptor(factory: WebRTCCallMedia.factory, rtpReceiver: receiver, participantId: peer,
                                         algorithm: .aesGcm, keyProvider: media.keys) {
                c.keyIndex = 0
                c.enabled = true
                cryptors.append(c)
                receiving.insert(ObjectIdentifier(receiver))
            }
            if let video = receiver.track as? LKRTCVideoTrack, pc?.transceivers.firstIndex(where: { $0.receiver === receiver }) == 1 {
                remoteCamera = video
                onEvent?(.tracks)
            }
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
                if let t = pc.addTransceiver(of: .audio, init: initAudio) { list.append(t) }
                if let t = pc.addTransceiver(of: .video, init: initVideo) { list.append(t) }
                wire(list)
            }
            let offer: LKRTCSessionDescription = try await withCheckedThrowingContinuation { done in
                pc.offer(for: WebRTCCallMedia.noConstraints) { sdp, error in
                    if let sdp { done.resume(returning: sdp) } else { done.resume(throwing: error ?? CoreError("call_offer_failed")) }
                }
            }
            try await set(local: offer)
            return pc.localDescription?.sdp ?? offer.sdp
        }
        func answer(offer: String) async throws -> String {
            guard let pc else { throw CoreError("call_media_unavailable") }
            try await set(remote: LKRTCSessionDescription(type: .offer, sdp: offer))
            wire(Array(pc.transceivers.prefix(2)))
            let answer: LKRTCSessionDescription = try await withCheckedThrowingContinuation { done in
                pc.answer(for: WebRTCCallMedia.noConstraints) { sdp, error in
                    if let sdp { done.resume(returning: sdp) } else { done.resume(throwing: error ?? CoreError("call_answer_failed")) }
                }
            }
            try await set(local: answer)
            return pc.localDescription?.sdp ?? answer.sdp
        }
        func accept(answer: String) async throws {
            try await set(remote: LKRTCSessionDescription(type: .answer, sdp: answer))
        }
        private func set(local sdp: LKRTCSessionDescription) async throws {
            guard let pc else { return }
            try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
                pc.setLocalDescription(sdp) { error in if let error { done.resume(throwing: error) } else { done.resume() } }
            }
        }
        private func set(remote sdp: LKRTCSessionDescription) async throws {
            guard let pc else { return }
            try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
                pc.setRemoteDescription(sdp) { error in if let error { done.resume(throwing: error) } else { done.resume() } }
            }
        }
        func add(candidate: CallCandidate) async {
            guard let pc else { return }
            let c = LKRTCIceCandidate(sdp: candidate.candidate, sdpMLineIndex: Int32(candidate.sdpMLineIndex ?? 0), sdpMid: candidate.sdpMid)
            await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in pc.add(c) { _ in done.resume() } }
        }

        // MARK: video

        func sendVideo(_ on: Bool) {
            wantVideo = on
            refreshVideo()
        }
        /// The camera goes out while both hold a video seat and the camera is on (no renegotiation).
        func refreshVideo() {
            guard let sender = senders.camera else { return }
            let track = wantVideo ? media?.localCameraTrack : nil
            if sender.track !== track {
                sender.track = track
                if track != nil { setVideoLevel(level) }
            }
        }
        func setVideoLevel(_ level: Int) {
            self.level = level
            guard let sender = senders.camera, sender.track != nil else { return }
            let limits = GroupVideoLevels.levels[min(max(level, 0), GroupVideoLevels.levels.count - 1)]
            let params = sender.parameters
            guard let encoding = params.encodings.first else { return }
            encoding.maxBitrateBps = NSNumber(value: limits.maxBitrate)
            encoding.scaleResolutionDownBy = NSNumber(value: limits.scaleResolutionDownBy)
            encoding.maxFramerate = NSNumber(value: limits.maxFramerate)
            sender.parameters = params
        }

        // MARK: stats

        func stats() async -> GroupLinkStats {
            guard let pc else { return GroupLinkStats() }
            let report: LKRTCStatisticsReport = await withCheckedContinuation { done in pc.statistics { done.resume(returning: $0) } }
            let all = report.statistics
            var out = GroupLinkStats()
            for s in all.values {
                if s.type == "inbound-rtp", s.values["kind"] as? String == "audio" { out.audioLevel = (s.values["audioLevel"] as? NSNumber)?.doubleValue }
                if s.type == "outbound-rtp", s.values["kind"] as? String == "video", s.values["qualityLimitationReason"] as? String == "cpu" { out.cpuLimited = true }
            }
            let pairId = all.values.first { $0.type == "transport" }?.values["selectedCandidatePairId"] as? String
            let pair = pairId.flatMap { all[$0] }
                ?? all.values.first { $0.type == "candidate-pair" && ($0.values["nominated"] as? NSNumber)?.boolValue == true }
            out.available = (pair?.values["availableOutgoingBitrate"] as? NSNumber)?.doubleValue
            if let pair {
                let local = (pair.values["localCandidateId"] as? String).flatMap { all[$0] }
                let type = local?.values["candidateType"] as? String
                out.relayed = type.map { $0 == "relay" }
                Diagnostics.recordRTC(
                    rtt: (pair.values["currentRoundTripTime"] as? NSNumber)?.doubleValue ?? 0,
                    sent: (pair.values["bytesSent"] as? NSNumber)?.uint64Value ?? 0,
                    received: (pair.values["bytesReceived"] as? NSNumber)?.uint64Value ?? 0,
                    candidate: type
                )
            }
            return out
        }

        func close() {
            for c in cryptors { c.enabled = false }
            cryptors = []
            remoteCamera = nil
            pc?.close()
            pc = nil
            media?.forget(self)
        }
    }
}

extension WebRTCGroupMedia.Link: LKRTCPeerConnectionDelegate {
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
        Task { @MainActor in self.onEvent?(.candidate(c)) }
    }
    nonisolated func peerConnection(_ peerConnection: LKRTCPeerConnection, didChange newState: LKRTCPeerConnectionState) {
        Diagnostics.record(.call, [4, UInt64(newState.rawValue) + 1])
        Task { @MainActor in
            switch newState {
            case .connected: self.onEvent?(.connected)
            case .disconnected: self.onEvent?(.disconnected)
            case .failed: self.onEvent?(.failed)
            default: break
            }
        }
    }
    nonisolated func peerConnection(_ peerConnection: LKRTCPeerConnection, didAdd rtpReceiver: LKRTCRtpReceiver, streams mediaStreams: [LKRTCMediaStream]) {
        Task { @MainActor in self.attachReceiver(rtpReceiver) }
    }
}
