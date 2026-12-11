// Incoming and outgoing calls in the system (docs/specs/calls.md), iOS only: CallKit shows the
// system call screen, also on the lock screen and while the app is closed; PushKit wakes the
// app for an incoming call with a VoIP push `{"c": call id, "k": chat id, "m": "voice"|"video",
// "s": sealed preview}` (docs/specs/push-notifications.md "Content notifications").
// iOS requires a CallKit call for every VoIP push, so the call is reported at once: named after
// the caller from the preview sealed to this device (opened with the notification key,
// NotificationKeychain), else "SocialHub call", and with video when `m` says so. A push without
// a call id, or for a call that is gone (cancelled, answered elsewhere) by the time the app
// polled, is reported and ended at once. Missed calls come as a separate `missed_call` alert from
// the server (AlertPushes); CallKit keeps no recents, so nothing shows twice.
// WebRTC's audio runs in manual mode: CallKit activates the audio session.
//
// Calls are not added to the phone's recent calls (`includesCallsInRecents = false`): the
// person stays inside SocialHub's end-to-end encrypted history.
//
// Web counterparts: frontend/static/reminder-sw.js (call pushes), frontend/src/lib/calls/ringtone.ts
#if os(iOS)
import Foundation
import CallKit
import PushKit
import AVFoundation
import LiveKitWebRTC
import SocialHubKit

@MainActor
final class CallKitController: NSObject {
    static let shared = CallKitController()

    private let provider: CXProvider
    private let controller = CXCallController()
    private let registry = PKPushRegistry(queue: .main)
    private var uuids: [String: UUID] = [:]
    private var reported = Set<String>()
    private weak var engine: CallEngine?
    private var token: String?

    private override init() {
        let config = CXProviderConfiguration()
        config.supportsVideo = true
        config.maximumCallGroups = 1
        config.maximumCallsPerCallGroup = 1
        config.supportedHandleTypes = [.generic]
        config.includesCallsInRecents = false
        provider = CXProvider(configuration: config)
        super.init()
        provider.setDelegate(self, queue: nil)
        // CallKit owns the audio session: WebRTC starts audio when CallKit activates it.
        let session = LKRTCAudioSession.sharedInstance()
        session.useManualAudio = true
        session.isAudioEnabled = false
    }

    /// Called at launch: register for VoIP pushes (a push may be why the app was launched).
    func start() {
        registry.delegate = self
        registry.desiredPushTypes = [.voIP]
    }

    func attach(_ engine: CallEngine) {
        self.engine = engine
        engine.onIncoming = { [weak self] view in self?.reportIncoming(view) }
        engine.onConnected = { [weak self] view in
            guard let self, let uuid = self.uuids[view.id], !view.incoming else { return }
            self.provider.reportOutgoingCall(with: uuid, connectedAt: Date())
        }
        engine.onRinging = { [weak self] in
            guard let self, let view = self.engine?.current else { return }
            self.provider.reportOutgoingCall(with: self.uuid(view.id), startedConnectingAt: Date())
        }
        engine.onEnded = { [weak self] view in self?.ended(view) }
        if let token { Task { await engine.registerVoipToken(token, environment: Self.environment) } }
    }

    /// Starting a call from the app: tell CallKit (audio routing, the green bar).
    func startOutgoing(_ view: CallView) {
        let uuid = uuid(view.id)
        let action = CXStartCallAction(call: uuid, handle: CXHandle(type: .generic, value: view.title))
        action.isVideo = view.media == .video
        controller.request(CXTransaction(action: action)) { _ in }
    }

    /// Joining a running group call from the app (docs/specs/calls.md "Group calls"): tell CallKit
    /// and report it connected at once (nobody rings; the others are already talking).
    func startJoined(_ view: CallView) {
        let uuid = uuid(view.id)
        let action = CXStartCallAction(call: uuid, handle: CXHandle(type: .generic, value: view.title))
        action.isVideo = view.media == .video
        controller.request(CXTransaction(action: action)) { [weak self] error in
            guard error == nil else { return }
            Task { @MainActor in self?.provider.reportOutgoingCall(with: uuid, connectedAt: Date()) }
        }
    }

    private func uuid(_ callId: String) -> UUID {
        if let existing = uuids[callId] { return existing }
        let uuid = UUID()
        uuids[callId] = uuid
        return uuid
    }

    private func reportIncoming(_ view: CallView) {
        let uuid = uuid(view.id)
        let update = CXCallUpdate()
        update.remoteHandle = CXHandle(type: .generic, value: view.title)
        update.localizedCallerName = view.title
        update.hasVideo = view.media == .video
        // Holding: a phone call (or another app's call) interrupts this one.
        update.supportsHolding = true
        update.supportsGrouping = false
        update.supportsUngrouping = false
        update.supportsDTMF = false
        if reported.contains(view.id) {
            provider.reportCall(with: uuid, updated: update)
        } else {
            reported.insert(view.id)
            provider.reportNewIncomingCall(with: uuid, update: update) { _ in }
        }
    }

    private var heldState: (muted: Bool, camera: Bool)?
    func hold(_ on: Bool) async {
        guard let engine, let current = engine.current, current.phase != .ended else { return }
        if on {
            guard heldState == nil else { return }
            heldState = (current.muted, current.camera)
            if !current.muted { engine.toggleMute() }
            if current.camera { await engine.setCamera(false) }
        } else if let held = heldState {
            heldState = nil
            if engine.current?.muted != held.muted { engine.toggleMute() }
            if held.camera { await engine.setCamera(true) }
        }
    }

    private func ended(_ view: CallView) {
        guard let uuid = uuids[view.id] else { return }
        let reason: CXCallEndedReason = switch view.ended {
        case .answeredElsewhere: .answeredElsewhere
        case .declined where view.incoming: .declinedElsewhere
        case .missed, .cancelled: .unanswered
        case .failed: .failed
        default: .remoteEnded
        }
        provider.reportCall(with: uuid, endedAt: Date(), reason: reason)
        uuids[view.id] = nil
        reported.remove(view.id)
    }

    private func callId(_ uuid: UUID) -> String? { uuids.first { $0.value == uuid }?.key }

    /// A reported call the engine doesn't know: ended right away.
    private func endUnknown(_ callId: String, reason: CXCallEndedReason) {
        guard let uuid = uuids[callId] else { return }
        provider.reportCall(with: uuid, endedAt: Date(), reason: reason)
        uuids[callId] = nil
        reported.remove(callId)
    }

    /// Pushes to TestFlight and App Store builds use the production APNs environment.
    static var environment: String {
        #if DEBUG
        "sandbox"
        #else
        "production"
        #endif
    }
}

extension CallKitController: PKPushRegistryDelegate {
    nonisolated func pushRegistry(_ registry: PKPushRegistry, didUpdate pushCredentials: PKPushCredentials, for type: PKPushType) {
        let hex = pushCredentials.token.map { String(format: "%02x", $0) }.joined()
        Task { @MainActor in
            self.token = hex
            await self.engine?.registerVoipToken(hex, environment: Self.environment)
        }
    }

    nonisolated func pushRegistry(_ registry: PKPushRegistry, didReceiveIncomingPushWith payload: PKPushPayload,
                                  for type: PKPushType, completion: @escaping () -> Void) {
        var fields: [String: JSONValue] = [:]
        for (key, value) in payload.dictionaryPayload {
            guard let key = key as? String else { continue }
            if let value = value as? String { fields[key] = .string(value) }
            // `"g": 1`: a group call (the caller's name and the group come from the sealed preview).
            else if let value = value as? NSNumber { fields[key] = .number(value.doubleValue) }
        }
        fields["kind"] = "call"
        let info = NotificationPayload(.object(fields))
        let known = payload.dictionaryPayload["c"] as? String
        let callId = known ?? UUID().uuidString
        MainActor.assumeIsolated {
            // Report at once (iOS requirement), then fetch and open the call's signals. The caller's
            // name comes from the preview sealed to this device, when it opens.
            let preview = info.sealed.flatMap(NotificationKeychain.open).flatMap { NotificationPreview(data: $0) }
            let title = preview.map { $0.group ?? $0.from } ?? L10n.Calls.callKitFallbackTitle
            let placeholder = CallView(id: callId, chatId: payload.dictionaryPayload["k"] as? String ?? "",
                                       personId: "", title: title, incoming: true, phase: .incoming,
                                       media: info.video ? .video : .audio)
            if !reported.contains(callId) { reportIncoming(placeholder) }
            completion()
            // No call id, or no live session to ring with: nothing can be answered; end it now.
            guard known != nil, let engine = self.engine else {
                endUnknown(callId, reason: .failed)
                return
            }
            Task {
                await engine.poll()
                // The call ended (cancelled, missed, answered elsewhere) before this device could
                // fetch it: stop the system ringing.
                if engine.current?.id != callId { self.endUnknown(callId, reason: .unanswered) }
            }
        }
    }
}

extension CallKitController: CXProviderDelegate {
    nonisolated func providerDidReset(_ provider: CXProvider) {
        Task { @MainActor in await self.engine?.hangUp() }
    }
    nonisolated func provider(_ provider: CXProvider, perform action: CXStartCallAction) {
        action.fulfill()
    }
    nonisolated func provider(_ provider: CXProvider, perform action: CXAnswerCallAction) {
        Task { @MainActor in
            await self.engine?.accept(video: true)
            action.fulfill()
        }
    }
    nonisolated func provider(_ provider: CXProvider, perform action: CXEndCallAction) {
        Task { @MainActor in
            if let engine = self.engine, let current = engine.current, self.callId(action.callUUID) == current.id {
                if current.phase == .incoming { await engine.decline() } else { await engine.hangUp() }
            }
            action.fulfill()
        }
    }
    /// Interruptions: on hold (a phone call came in) the microphone and the camera pause; taking
    /// the call back restores them.
    nonisolated func provider(_ provider: CXProvider, perform action: CXSetHeldCallAction) {
        Task { @MainActor in
            await self.hold(action.isOnHold)
            action.fulfill()
        }
    }

    nonisolated func provider(_ provider: CXProvider, perform action: CXSetMutedCallAction) {
        Task { @MainActor in
            if let engine = self.engine, engine.current?.muted != action.isMuted { engine.toggleMute() }
            action.fulfill()
        }
    }
    nonisolated func provider(_ provider: CXProvider, didActivate audioSession: AVAudioSession) {
        let session = LKRTCAudioSession.sharedInstance()
        session.audioSessionDidActivate(audioSession)
        session.isAudioEnabled = true
    }
    nonisolated func provider(_ provider: CXProvider, didDeactivate audioSession: AVAudioSession) {
        let session = LKRTCAudioSession.sharedInstance()
        session.audioSessionDidDeactivate(audioSession)
        session.isAudioEnabled = false
    }
}
#endif
