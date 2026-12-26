// Incoming and outgoing calls in the system (docs/specs/calls.md "The system call screen"), iOS
// and iPadOS only: CallKit shows the system call screen ("SocialHub Audio" / "SocialHub Video"),
// also on the lock screen and while the app is closed, keeps the call running in the background,
// and lets AirPods, Bluetooth, CarPlay and the Watch answer, end and mute. PushKit wakes the app
// for an incoming call with a VoIP push in which Apple sees only the call id and ciphertext:
// `{"c": call id, "r": routing, "s": preview}` (docs/specs/push-notifications.md). `r` (chat id,
// voice or video, group) is sealed by the server and `s` (the caller's name, the group's name) by
// the caller's device, both to this device's notification key (NotificationKeychain). A device
// without a notification key still gets `"k"`/`"m"`/`"g"` in the clear.
// iOS requires a CallKit call for every VoIP push, so the call is reported at once: named after
// the caller from the opened preview, else "SocialHub call", and with video when the routing says
// so. A push without a call id, or for a call that is gone (cancelled, answered elsewhere) by the
// time the app polled, is reported and ended at once. Missed calls come as a separate
// `missed_call` alert from the server (AlertPushes).
// WebRTC's audio runs in manual mode: CallKit activates the audio session.
//
// Other calls: a phone call (or another app's call) can put this one on hold (Hold & Accept): the
// microphone and the camera pause and come back when the person takes it back (Swap, or unmute in
// the app). End & Accept ends it. Focus and Do Not Disturb are applied by iOS to the system call.
// The in-app mute button and the system's stay in step (`onMuteChanged`, CXSetMutedCallAction).
//
// Recents: off by default (like Signal), so calls stay inside SocialHub's end-to-end encrypted
// history. Settings → Privacy and security → "Show calls in iPhone Recents" turns them on; iOS then
// syncs that history to iCloud. A call's CallKit handle is its chat id (never a name or number),
// so calling back from Recents opens that chat and calls (`startFromRecents`).
//
// Web counterparts: frontend/static/reminder-sw.js (call pushes), frontend/src/lib/calls/ringtone.ts
#if os(iOS)
import Foundation
import UIKit
import CallKit
import PushKit
import AVFoundation
import LiveKitWebRTC
import SocialHubKit

@MainActor
final class CallKitController: NSObject {
    static let shared = CallKitController()
    /// Settings → Privacy and security: this device's calls in the Phone app's Recents.
    static let recentsDefaultsKey = "socialhub-calls-in-recents"

    private let provider: CXProvider
    private let controller = CXCallController()
    private let registry = PKPushRegistry(queue: .main)
    private var uuids: [String: UUID] = [:]
    private var reported = Set<String>()
    private var outgoingConnecting = Set<UUID>()
    private var joinedGroupCalls = Set<UUID>()
    private weak var engine: CallEngine?
    private var token: String?
    /// The system changed mute or hold: the engine's echo isn't sent back to CallKit.
    private var applyingSystem = false
    /// Calling back from Recents: the app opens the chat and calls (AppModel+Calls).
    var onCallBack: ((_ chatId: String, _ video: Bool) -> Void)?

    static var includesInRecents: Bool { UserDefaults.standard.bool(forKey: recentsDefaultsKey) }

    private static func configuration() -> CXProviderConfiguration {
        let config = CXProviderConfiguration()
        config.supportsVideo = true
        config.maximumCallGroups = 1
        config.maximumCallsPerCallGroup = 1
        config.supportedHandleTypes = [.generic]
        config.includesCallsInRecents = includesInRecents
        config.iconTemplateImageData = icon
        return config
    }

    /// The app's mark on the system call screen's button: the chats symbol as a template image.
    private static let icon: Data? = {
        let symbol = UIImage(systemName: "bubble.left.and.bubble.right.fill",
                             withConfiguration: UIImage.SymbolConfiguration(pointSize: 40, weight: .regular))
        return symbol?.withRenderingMode(.alwaysTemplate).pngData()
    }()

    private override init() {
        provider = CXProvider(configuration: Self.configuration())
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

    /// Sends the VoIP token for the signed-in account (owner, 12 Dec 2026: PushKit hands the token
    /// over at launch, before a new install has signed in, so that first upload failed and the
    /// phone never rang until the app was opened). Called again whenever an account signs in.
    func syncToken() async {
        guard let token, let engine else { return }
        await engine.registerVoipToken(token, environment: Self.environment)
    }

    /// Settings → "Show calls in iPhone Recents" (off by default). Applies to the next call.
    func setIncludesInRecents(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: Self.recentsDefaultsKey)
        provider.configuration = Self.configuration()
    }

    func attach(_ engine: CallEngine) {
        self.engine = engine
        engine.onIncoming = { [weak self] view in self?.reportIncoming(view) }
        engine.onConnected = { [weak self] view in
            guard let self, let uuid = self.uuids[view.id], self.outgoingConnecting.contains(uuid) else { return }
            self.provider.reportOutgoingCall(with: uuid, connectedAt: Date())
        }
        engine.onOutgoing = { [weak self] view in self?.startOutgoing(view) }
        engine.onEnded = { [weak self] view in
            CallPictureInPicture.shared.stop()
            self?.ended(view)
        }
        engine.onMuteChanged = { [weak self] muted in self?.inAppMute(muted) }
        if let token { Task { await engine.registerVoipToken(token, environment: Self.environment) } }
    }

    /// The handle CallKit (and, when on, Recents) keeps: the chat id, never a name or number.
    private static func handle(_ view: CallView) -> CXHandle {
        CXHandle(type: .generic, value: view.chatId.isEmpty ? view.id : view.chatId)
    }

    /// Starting or joining from the app: tell CallKit before setting up media.
    func startOutgoing(_ view: CallView, joining: Bool = false) {
        guard uuids[view.id] == nil else { return }
        let uuid = uuid(view.id)
        if joining { joinedGroupCalls.insert(uuid) }
        let action = CXStartCallAction(call: uuid, handle: Self.handle(view))
        action.isVideo = view.media == .video
        controller.request(CXTransaction(action: action)) { [weak self] error in
            Task { @MainActor in
                guard let self, self.uuids[view.id] == uuid else { return }
                if error == nil { self.named(uuid, view) }
                else {
                    self.uuids[view.id] = nil
                    self.joinedGroupCalls.remove(uuid)
                }
            }
        }
    }

    /// The name the system screen (and Recents, when on) shows for an outgoing call.
    private func named(_ uuid: UUID, _ view: CallView) {
        let update = CXCallUpdate()
        update.remoteHandle = Self.handle(view)
        update.localizedCallerName = Self.callerName(view)
        update.hasVideo = view.media == .video
        Self.capabilities(update)
        provider.reportCall(with: uuid, updated: update)
    }

    private static func capabilities(_ update: CXCallUpdate) {
        // Holding: a phone call (or another app's call) interrupts this one.
        update.supportsHolding = true
        update.supportsGrouping = false
        update.supportsUngrouping = false
        update.supportsDTMF = false
    }

    private func uuid(_ callId: String) -> UUID {
        if let existing = uuids[callId] { return existing }
        let uuid = UUID()
        uuids[callId] = uuid
        return uuid
    }

    /// A call rings in or is answered: a voice message being recorded pauses (AppModel sets it).
    var beforeCall: (() -> Void)?

    /// Lockdown (docs/specs/lockdown.md LD-12): the call stays answerable, but the system screen
    /// (and Recents) shows only "SocialHub call", never who calls.
    private static func callerName(_ view: CallView) -> String {
        AppLockController.quietStored ? L10n.Calls.callKitFallbackTitle : view.title
    }

    private func reportIncoming(_ view: CallView) {
        beforeCall?()
        let uuid = uuid(view.id)
        let update = CXCallUpdate()
        update.remoteHandle = Self.handle(view)
        update.localizedCallerName = Self.callerName(view)
        update.hasVideo = view.media == .video
        Self.capabilities(update)
        if reported.contains(view.id) {
            provider.reportCall(with: uuid, updated: update)
        } else {
            reported.insert(view.id)
            provider.reportNewIncomingCall(with: uuid, update: update) { [weak self] error in
                // Do Not Disturb or a blocked caller: iOS refuses the call; nothing rings in the app.
                guard error != nil else { return }
                Task { @MainActor in
                    guard let self else { return }
                    self.uuids[view.id] = nil
                    self.reported.remove(view.id)
                }
            }
        }
    }

    // MARK: mute and hold

    private var heldState: (muted: Bool, camera: Bool)?

    /// In-app mute: the system call screen follows; unmuting a held call takes it back.
    private func inAppMute(_ muted: Bool) {
        guard !applyingSystem, let current = engine?.current, let uuid = uuids[current.id] else { return }
        if heldState != nil, !muted {
            controller.request(CXTransaction(action: CXSetHeldCallAction(call: uuid, onHold: false))) { _ in }
            return
        }
        controller.request(CXTransaction(action: CXSetMutedCallAction(call: uuid, muted: muted))) { _ in }
    }

    func hold(_ on: Bool) async {
        guard let engine, let current = engine.current, current.phase != .ended else { return }
        applyingSystem = true
        defer { applyingSystem = false }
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
        outgoingConnecting.remove(uuid)
        joinedGroupCalls.remove(uuid)
        reported.remove(view.id)
        heldState = nil
        // Declined, missed or failed before CallKit activated the audio: give the session back.
        AudioSessionGate.setCallPending(false)
    }

    private func callId(_ uuid: UUID) -> String? { uuids.first { $0.value == uuid }?.key }

    /// A reported call the engine doesn't know: ended right away.
    private func endUnknown(_ callId: String, reason: CXCallEndedReason) {
        guard let uuid = uuids[callId] else { return }
        provider.reportCall(with: uuid, endedAt: Date(), reason: reason)
        uuids[callId] = nil
        reported.remove(callId)
    }

    /// Answering from the system screen (lock screen, AirPods, CarPlay, Watch). The push may have
    /// come before this device fetched the call: fetch it first.
    private func answer(_ callId: String?) async {
        guard let engine else { return }
        if let callId, engine.current?.id != callId { await engine.poll() }
        guard let callId, engine.current?.id == callId else {
            if let callId { endUnknown(callId, reason: .unanswered) }
            return
        }
        // Never blocked by a voice recording (owner, 13 Dec 2026: two calls answered during a
        // recording ended "failed"): it pauses and keeps its draft.
        beforeCall?()
        await engine.accept(video: true)
    }

    /// Recents (when on): calling back a SocialHub entry opens that chat and calls.
    func startFromRecents(handle: String, video: Bool) {
        guard !handle.isEmpty else { return }
        onCallBack?(handle, video)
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
            // `"g": 1` (a device without a notification key): a group call.
            else if let value = value as? NSNumber { fields[key] = .number(value.doubleValue) }
        }
        fields["kind"] = "call"
        let received = NotificationPayload(.object(fields))
        let known = received.call
        let callId = known ?? UUID().uuidString
        MainActor.assumeIsolated {
            // Report at once (iOS requirement), then fetch and open the call's signals. The chat,
            // voice or video and the caller's name come from what was sealed to this device.
            var info = received
            info.applyRouting(received.routing.flatMap(NotificationKeychain.open))
            let preview = info.sealed.flatMap(NotificationKeychain.open).flatMap { NotificationPreview(data: $0) }
            let title = preview.map { $0.group ?? $0.from } ?? L10n.Calls.callKitFallbackTitle
            let placeholder = CallView(id: callId, chatId: info.chat ?? "",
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
                // fetch it: stop the system ringing. A call already answered from the lock screen
                // while this poll ran is the engine's (`answer`).
                if engine.current?.id != callId { self.endUnknown(callId, reason: .unanswered) }
            }
        }
    }
}

extension CallKitController {
    /// The call's audio session: play and record, voice chat (echo cancellation, the receiver,
    /// Bluetooth headsets), set before CallKit activates it and never activated by the app.
    ///
    /// Owner, 13 Dec 2026 (TestFlight, answered on the lock screen through CallKit: nobody heard
    /// anything): a phone woken by the VoIP push launches the app in the background, and at launch
    /// the app sets the ambient category (AudioSessionGate.configureAtLaunch). Nothing set the call
    /// category, so CallKit activated an ambient session: no microphone, and silent while locked.
    nonisolated static func configureCallAudio() {
        AudioSessionGate.setCallPending(true)
        let rtc = LKRTCAudioSession.sharedInstance()
        rtc.lockForConfiguration()
        defer { rtc.unlockForConfiguration() }
        let session = AVAudioSession.sharedInstance()
        guard session.category != .playAndRecord || session.mode != .voiceChat else { return }
        do {
            try session.setCategory(.playAndRecord, mode: .voiceChat, options: [.allowBluetooth, .allowBluetoothA2DP])
        } catch {
            print("call audio: setCategory failed: \(error)") // i18n-ignore: log line
        }
    }
}

extension CallKitController: CXProviderDelegate {
    nonisolated func providerDidReset(_ provider: CXProvider) {
        Task { @MainActor in
            self.uuids = [:]
            self.reported = []
            self.outgoingConnecting = []
            self.joinedGroupCalls = []
            CallTonePlayer.shared.sessionDeactivated()
            AudioSessionGate.setCallActive(false)
            AudioSessionGate.setCallPending(false)
            self.heldState = nil
            await self.engine?.hangUp()
        }
    }
    nonisolated func provider(_ provider: CXProvider, perform action: CXStartCallAction) {
        Task { @MainActor in
            guard let current = self.engine?.current, current.phase != .ended,
                  self.uuids[current.id] == action.callUUID else { action.fail(); return }
            Self.configureCallAudio()
            action.fulfill()
            self.provider.reportOutgoingCall(with: action.callUUID, startedConnectingAt: Date())
            self.outgoingConnecting.insert(action.callUUID)
            if current.phase == .active || self.joinedGroupCalls.contains(action.callUUID) {
                self.provider.reportOutgoingCall(with: action.callUUID, connectedAt: Date())
            }
        }
    }
    /// Fulfilled at once, so CallKit activates the audio session while the call connects. The
    /// session is set up for a call first (CallKit activates it, never the app).
    nonisolated func provider(_ provider: CXProvider, perform action: CXAnswerCallAction) {
        Self.configureCallAudio()
        action.fulfill()
        Task { @MainActor in await self.answer(self.callId(action.callUUID)) }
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
            if let engine = self.engine, engine.current?.muted != action.isMuted {
                self.applyingSystem = true
                engine.toggleMute()
                self.applyingSystem = false
            }
            action.fulfill()
        }
    }
    nonisolated func provider(_ provider: CXProvider, didActivate audioSession: AVAudioSession) {
        let session = LKRTCAudioSession.sharedInstance()
        AudioSessionGate.setCallActive(true)
        // Activated in anything but a call's category (another part of the app changed it in
        // between): set it again before WebRTC starts its audio.
        if audioSession.category != .playAndRecord || audioSession.mode != .voiceChat { Self.configureCallAudio() }
        session.audioSessionDidActivate(audioSession)
        session.isAudioEnabled = true
        CallTonePlayer.shared.sessionActivated()
    }
    nonisolated func provider(_ provider: CXProvider, didDeactivate audioSession: AVAudioSession) {
        let session = LKRTCAudioSession.sharedInstance()
        session.audioSessionDidDeactivate(audioSession)
        session.isAudioEnabled = false
        AudioSessionGate.setCallPending(false)
        AudioSessionGate.setCallActive(false)
        CallTonePlayer.shared.sessionDeactivated()
    }
}
#endif
