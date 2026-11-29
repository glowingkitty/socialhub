// The call's media on Apple (docs/specs/calls.md): LiveKit's WebRTC build (`LiveKitWebRTC`,
// BSD) with its frame cryptor on the sender and the receiver, so every audio frame is AES-GCM
// encrypted end to end on top of DTLS-SRTP, in the same format as the web's frame worker:
//   header (1 byte for Opus) ‖ AES-128-GCM(payload) ‖ iv (12) ‖ 0x0C ‖ key index
// Frame keys: HKDF-SHA256(key material from the shared Rust core, salt "SocialHubCallFrameKey",
// 128 zero bytes of info). Relay only (`iceTransportPolicy = .relay`) when the person was not
// met in person or "Always relay calls" is on.
//
// Web counterparts: frontend/src/lib/calls/engine.ts (peer connection), frontend/src/lib/calls/frame-worker.ts
import Foundation
import SocialHubKit
import LiveKitWebRTC
import AVFoundation

@MainActor
final class WebRTCCallMedia: NSObject, CallMedia {
    private static let factory: LKRTCPeerConnectionFactory = {
        _ = LKRTCInitializeSSL()
        return LKRTCPeerConnectionFactory()
    }()

    var onEvent: ((CallMediaEvent) -> Void)?
    private var pc: LKRTCPeerConnection?
    private var track: LKRTCAudioTrack?
    private var cryptors: [LKRTCFrameCryptor] = []
    private var me = ""
    private var peer: String?
    /// One key provider per call: a key per participant (not shared), no ratcheting, frames
    /// without a key are dropped (never sent or played in the clear).
    private let keys = LKRTCFrameCryptorKeyProvider(
        ratchetSalt: Data("SocialHubCallFrameKey".utf8), ratchetWindowSize: 0, sharedKeyMode: false, uncryptedMagicBytes: nil,
        failureTolerance: -1, keyRingSize: 16, discardFrameWhenCryptorNotReady: true, keyDerivationAlgorithm: .HKDF)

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
        let constraints = LKRTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
        guard let pc = Self.factory.peerConnection(with: config, constraints: constraints, delegate: self) else {
            throw CoreError("call_media_unavailable")
        }
        self.pc = pc
        let source = Self.factory.audioSource(with: constraints)
        let track = Self.factory.audioTrack(with: source, trackId: "audio")
        self.track = track
        guard let sender = pc.add(track, streamIds: ["call"]) else { throw CoreError("call_media_unavailable") }
        if let cryptor = LKRTCFrameCryptor(factory: Self.factory, rtpSender: sender, participantId: me, algorithm: .aesGcm, keyProvider: keys) {
            cryptor.keyIndex = 0
            cryptor.enabled = true
            cryptors.append(cryptor)
        }
    }

    func setKey(participant: String, material: Data, index: Int) {
        keys.setKey(material, with: Int32(index), forParticipant: participant)
    }

    func setPeer(_ participant: String) {
        peer = participant
        // Receivers that already exist decrypt with the peer's key from now on.
        for transceiver in pc?.transceivers ?? [] where transceiver.mediaType == .audio {
            attachReceiver(transceiver.receiver)
        }
    }

    private var receiving = Set<ObjectIdentifier>()
    private func attachReceiver(_ receiver: LKRTCRtpReceiver) {
        guard let peer, !receiving.contains(ObjectIdentifier(receiver)) else { return }
        if let cryptor = LKRTCFrameCryptor(factory: Self.factory, rtpReceiver: receiver, participantId: peer, algorithm: .aesGcm, keyProvider: keys) {
            cryptor.keyIndex = 0
            cryptor.enabled = true
            cryptors.append(cryptor)
            receiving.insert(ObjectIdentifier(receiver))
        }
    }

    private static let noConstraints = LKRTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)

    func offer() async throws -> String {
        guard let pc else { throw CoreError("call_media_unavailable") }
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

    func setMuted(_ muted: Bool) { track?.isEnabled = !muted }
    var localDescription: String? { pc?.localDescription?.sdp }
    var remoteDescription: String? { pc?.remoteDescription?.sdp }

    func relayed() async -> Bool? {
        guard let pc else { return nil }
        let report: LKRTCStatisticsReport = await withCheckedContinuation { done in
            pc.statistics { done.resume(returning: $0) }
        }
        let stats = report.statistics
        let pairId = stats.values.first { $0.type == "transport" }?.values["selectedCandidatePairId"] as? String
        let pair = pairId.flatMap { stats[$0] }
            ?? stats.values.first { $0.type == "candidate-pair" && ($0.values["nominated"] as? NSNumber)?.boolValue == true }
        guard let local = pair?.values["localCandidateId"] as? String,
              let type = stats[local]?.values["candidateType"] as? String else { return nil }
        return type == "relay"
    }

    func close() {
        for cryptor in cryptors { cryptor.enabled = false }
        cryptors = []
        track?.isEnabled = false
        pc?.close()
        pc = nil
    }

    private func emit(_ event: CallMediaEvent) { onEvent?(event) }
}

extension WebRTCCallMedia: LKRTCPeerConnectionDelegate {
    nonisolated func peerConnection(_ peerConnection: LKRTCPeerConnection, didChange stateChanged: LKRTCSignalingState) {}
    nonisolated func peerConnection(_ peerConnection: LKRTCPeerConnection, didAdd stream: LKRTCMediaStream) {}
    nonisolated func peerConnection(_ peerConnection: LKRTCPeerConnection, didRemove stream: LKRTCMediaStream) {}
    nonisolated func peerConnectionShouldNegotiate(_ peerConnection: LKRTCPeerConnection) {}
    nonisolated func peerConnection(_ peerConnection: LKRTCPeerConnection, didChange newState: LKRTCIceConnectionState) {}
    nonisolated func peerConnection(_ peerConnection: LKRTCPeerConnection, didChange newState: LKRTCIceGatheringState) {}
    nonisolated func peerConnection(_ peerConnection: LKRTCPeerConnection, didRemove candidates: [LKRTCIceCandidate]) {}
    nonisolated func peerConnection(_ peerConnection: LKRTCPeerConnection, didOpen dataChannel: LKRTCDataChannel) {}

    nonisolated func peerConnection(_ peerConnection: LKRTCPeerConnection, didGenerate candidate: LKRTCIceCandidate) {
        let c = CallCandidate(candidate: candidate.sdp, sdpMid: candidate.sdpMid, sdpMLineIndex: Int(candidate.sdpMLineIndex))
        Task { @MainActor in self.emit(.candidate(c)) }
    }
    nonisolated func peerConnection(_ peerConnection: LKRTCPeerConnection, didChange newState: LKRTCPeerConnectionState) {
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
