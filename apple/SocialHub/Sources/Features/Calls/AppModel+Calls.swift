// Calls in the app model (docs/specs/calls.md): the live engine (shared Rust core + WebRTC,
// CallKit and VoIP pushes on iOS) for a live device, the simulated demo otherwise; the relay
// setting (synced end-to-end encrypted for accounts, like the web's `calls_always_relay`).
//
// Web counterparts: frontend/src/lib/calls/real.ts, frontend/src/lib/calls/state.ts,
// frontend/src/lib/components/CallLayer.tsx
import Foundation
import SocialHubKit
#if os(iOS)
import UIKit
#endif

extension AppModel {
    static let relayPreference = "calls_always_relay"
    static let relayDefaultsKey = "socialhub-calls-always-relay"

    /// At launch: the engine and, on iOS, CallKit and PushKit (a VoIP push may have launched us).
    func setUpCalls() {
        alwaysRelayCalls = UserDefaults.standard.bool(forKey: Self.relayDefaultsKey)
        #if os(iOS)
        callsInRecents = CallKitController.includesInRecents
        #endif
        if let live = guest.live {
            let engine = CallEngine(core: live, media: { WebRTCCallMedia() })
            // Group calls: a peer-to-peer mesh (docs/specs/calls.md "Group calls"; WebRTCGroupMedia.swift).
            engine.makeGroupMedia = { WebRTCGroupMedia() }
            engine.groupDevice = { WebRTCGroupMedia.deviceState() }
            engine.onDiagnosticEvent = { Diagnostics.record($0, $1) }
            engine.onNotice = { [weak self] text in self?.notify(text) }
            engine.alwaysRelay = alwaysRelayCalls
            // Call transcription on this device (CallTranscription.swift); a fake one in UI tests.
            engine.transcriber = ProcessInfo.processInfo.arguments.contains("-SHTestTranscriber")
                ? TestCallTranscriber() : VozCallTranscriber()
            // Summaries at call end, on device (when a downloaded summary model is selected).
            engine.summarizer = LocalCallSummarizer()
            #if os(macOS)
            engine.pausesCameraInBackground = false
            #endif
            calls = engine
            engine.startPolling()
            #if os(iOS)
            CallKitController.shared.attach(engine)
            // Call sounds go through the call's session, which CallKit activates.
            CallTonePlayer.shared.useCallSession(true)
            CallKitController.shared.onCallBack = { [weak self] chatId, video in
                guard let self, self.state.conversations.contains(where: { $0.id == chatId }) else { return }
                self.openCallChat(chatId)
                self.startCall(chatId, media: video ? .video : .audio)
            }
            // A call ringing in or answered on the system screen pauses a voice recording.
            CallKitController.shared.beforeCall = { [weak self] in self?.voice.pauseForCall() }
            CallKitController.shared.start()
            #endif
            Task { [weak self] in
                guard let synced = try? await live.loadPreferences()?[Self.relayPreference].bool else { return }
                self?.setAlwaysRelayCalls(synced, sync: false)
            }
        } else {
            let demo = DemoCallEngine(chat: { [weak self] id in
                guard let chat = self?.state.conversations.first(where: { $0.id == id }), !GroupChats.isGroup(chat),
                      let person = chat.personIds.first else { return nil }
                return (chat.title, person)
            }, record: { [weak self] call, record in self?.recordDemoCall(call, record) }, supportsScreenShare: Self.screenShareSupported)
            demo.groupChat = { [weak self] id in
                guard let self, let chat = self.state.conversations.first(where: { $0.id == id }), GroupChats.isGroup(chat) else { return nil }
                let members: [(id: String, name: String)] = chat.personIds.filter { $0 != "me" }.map { (id: $0, name: self.person($0)?.name ?? L10n.Calls.someone) }
                return (title: chat.title, members: members)
            }
            demo.alwaysRelay = alwaysRelayCalls
            demo.recordTranscript = { [weak self] call, record in self?.recordDemoTranscript(call, record) }
            demo.recordSummary = { [weak self] call, record in self?.recordDemoSummary(call, record) }
            calls = demo
            // UI tests and screenshots: `-SHIncomingCall <chat id>` rings at launch.
            let arguments = ProcessInfo.processInfo.arguments
            // `-SHTranscribeCall <n>`: the simulated person asks to transcribe n times (web `?transcribe=n`).
            if let index = arguments.firstIndex(of: "-SHTranscribeCall"), arguments.indices.contains(index + 1) {
                demo.peerAsks = Int(arguments[index + 1]) ?? 1
            }
            // `-SHPeerTranscribeCap <0-4>`: what the simulated person's device can do (web `&peercap=`).
            if let index = arguments.firstIndex(of: "-SHPeerTranscribeCap"), arguments.indices.contains(index + 1) {
                demo.peerCap = Int(arguments[index + 1]) ?? 4
            }
            // `-SHPostQuantumCall`: the screenshot/UI-test state of a call on the hybrid suite.
            demo.postQuantum = arguments.contains("-SHPostQuantumCall")
            // `-SHCallAnswer never|decline|busy|unreachable`: nobody answers, or the network fails (web `?callAnswer=`; "Leave a message").
            if let index = arguments.firstIndex(of: "-SHCallAnswer"), arguments.indices.contains(index + 1) {
                demo.answer = DemoCallEngine.Answer(rawValue: arguments[index + 1]) ?? .answer
            }
            if let index = arguments.firstIndex(of: "-SHIncomingCall"), arguments.indices.contains(index + 1) {
                let chat = arguments[index + 1]
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(300))
                    demo.incoming(chatId: chat, video: arguments.contains("-SHIncomingVideo"), screen: arguments.contains("-SHIncomingScreen"))
                }
            }
        }
    }

    /// Screen sharing: the Mac (ScreenCaptureKit); iPhone and iPad would need a broadcast extension.
    static var screenShareSupported: Bool {
        #if os(macOS)
        true
        #else
        false
        #endif
    }

    /// The chat is on screen (the top pill hides; web `useVoice().shown`).
    func isChatOnScreen(_ chatId: String) -> Bool { voice.shown.contains(chatId) }

    /// The top pill: open the call's chat (the header shows the compact call control there).
    func openCallChat(_ chatId: String) {
        if !isChatOnScreen(chatId) { openChat(chatId) }
    }

    /// "Leave a voice message" / "Leave a video message" on an unanswered outgoing call
    /// (docs/specs/calls.md "Leave a message"; web lib/calls/leave-message.ts): end the attempt,
    /// open the chat and record there right away. The call's microphone and camera are already
    /// allowed, so the recorder and the camera start without asking again.
    /// The call ended, was cancelled, declined or went unanswered: the call UI closes at once
    /// (owner, 16 Dec 2026) and what is left of the teardown (CallKit, WebRTC, the audio session)
    /// runs in the background. An unreached outgoing call leaves the compact prompt in its chat
    /// instead of keeping the call screen open.
    func callEnded(_ call: CallView) {
        guard call.phase == .ended, let calls else { return }
        let kind = leaveMessages.offer(call)
        calls.dismiss()
        guard let kind, !call.chatId.isEmpty else { return }
        leaveOffer = LeaveOffer(chatId: call.chatId, kind: kind)
        leaveMessages.forget(call)
        openCallChat(call.chatId)
    }

    /// "Leave a voice/video message" from the prompt in the chat (or from the ringing call
    /// screen, which closes at once): opens the chat's normal recorder.
    func leaveMessage(chatId: String, kind: LeaveMessageKind) {
        leaveOffer = nil
        let chat = state.conversations.first { $0.id == chatId }
        openCallChat(chatId)
        if guest.active { guest.signupForChatFiles(); return }
        if kind == .video {
            pendingVideoMessage = chatId
        } else {
            // The recorder waits for the call's audio teardown (AudioSessionGate.startRecorder).
            voice.start(chatId: chatId, title: chat?.title ?? "")
        }
    }

    func leaveMessage(_ call: CallView) {
        guard let calls else { return }
        let kind: LeaveMessageKind = call.media == .video ? .video : .voice
        leaveMessages.forget(call)
        // Hang up in the background: the screen closes when the call is `.ended` (at once), and
        // the recorder starts after the teardown, never in the middle of it.
        Task {
            if let demo = calls as? DemoCallEngine { await demo.leaveMessage() }
            else if call.phase != .ended { await calls.hangUp() }
        }
        leaveMessage(chatId: call.chatId, kind: kind)
    }

    func startCall(_ chatId: String, media: CallMediaKind = .audio) {
        guard let calls, calls.current == nil || calls.current?.phase == .ended else { return }
        Self.callImpact()
        // A voice message being recorded pauses and keeps its draft (VoiceSession).
        voice.pauseForCall()
        donateContactInteraction(chatId: chatId, call: media)
        Task {
            await calls.start(chatId: chatId, media: media)
            #if os(iOS)
            if let engine = calls as? CallEngine, let view = engine.current, view.phase != .ended {
                // A concurrent group dial can turn this attempt into a join without an outgoing callback.
                CallKitController.shared.startOutgoing(view, joining: view.group != nil && view.phase != .calling)
            }
            #endif
        }
    }

    private static func callImpact() {
        #if os(iOS)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        #endif
    }

    func toggleCallCamera(_ call: CallView, using calls: any CallSurface) {
        if !call.camera { Self.callImpact() }
        Task { await calls.setCamera(!call.camera) }
    }

    /// Join the group call running in a chat (its Join button; web `joinCall`).
    func joinCall(_ chatId: String, media: CallMediaKind = .audio) {
        guard let calls else { return }
        Self.callImpact()
        voice.pauseForCall()
        Task {
            await calls.join(chatId: chatId, media: media)
            #if os(iOS)
            if let engine = calls as? CallEngine, let view = engine.current, view.phase != .ended {
                CallKitController.shared.startOutgoing(view, joining: true)
            }
            #endif
        }
    }

    /// Settings → Privacy and security → "Show calls in iPhone Recents" (this device only; off by
    /// default). iOS syncs Recents to iCloud, so the setting explains that.
    func setCallsInRecents(_ value: Bool) {
        callsInRecents = value
        #if os(iOS)
        CallKitController.shared.setIncludesInRecents(value)
        #endif
    }

    func setAlwaysRelayCalls(_ value: Bool, sync: Bool = true) {
        alwaysRelayCalls = value
        calls?.alwaysRelay = value
        UserDefaults.standard.set(value, forKey: Self.relayDefaultsKey)
        guard sync, let live = guest.live else { return }
        Task { try? await live.setPreference(Self.relayPreference, .bool(value)) }
    }

    /// The demo writes the same history line a live call leaves.
    private func recordDemoCall(_ call: CallView, _ record: CallRecord) {
        guard let index = state.conversations.firstIndex(where: { $0.id == call.chatId }) else { return }
        let now = Date()
        var message = Message(id: "call-\(call.id)-\(record.outcome.rawValue)", authorId: call.incoming ? call.personId : "me",
                              text: CallText.line(record),
                              time: ChatMessages.clock(now, timeZone: .current), sentAt: now)
        message.call = record
        state.conversations[index].messages.append(message)
    }

    /// The demo's call transcript: one item in the chat with the sections (web demo.ts).
    private func recordDemoTranscript(_ call: CallView, _ record: CallTranscriptRecord) {
        guard let index = state.conversations.firstIndex(where: { $0.id == call.chatId }) else { return }
        let now = Date()
        // The simulated person's app was elected and transcribed it (web demo.ts).
        var message = Message(id: "transcript-\(call.id)", authorId: call.personId, text: record.title,
                              time: ChatMessages.clock(now, timeZone: .current), sentAt: now)
        message.callTranscript = record
        state.conversations[index].messages.append(message)
    }

    /// A live chat opened on a device that can summarize (with a downloaded model): calls this account
    /// took part in whose transcript has no summary yet get one, written on this device and sent
    /// end-to-end encrypted (CallSummaries.swift).
    func summarizeMissingCalls(_ chatId: String) async {
        guard let live = guest.live, let chat = state.conversations.first(where: { $0.id == chatId }) else { return }
        let messages = chat.messages.map { (authorId: $0.authorId, transcript: $0.callTranscript, summary: $0.callSummary) }
        guard !CallSummaryWriter.missing(messages).isEmpty else { return }
        await CallSummaryWriter.catchUp(core: live, summarizer: LocalCallSummarizer(), chatId: chatId, messages: messages)
    }

    /// The demo's call summary, made "on device" by the simulated person's app (web demo.ts).
    private func recordDemoSummary(_ call: CallView, _ record: CallSummaryRecord) {
        guard let index = state.conversations.firstIndex(where: { $0.id == call.chatId }) else { return }
        let now = Date()
        var message = Message(id: "summary-\(call.id)", authorId: call.personId, text: L10n.Calls.summaryTitle,
                              time: ChatMessages.clock(now, timeZone: .current), sentAt: now)
        message.callSummary = record
        state.conversations[index].messages.append(message)
    }

}
