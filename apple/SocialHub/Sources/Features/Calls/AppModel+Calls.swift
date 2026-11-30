// Calls in the app model (docs/specs/calls.md): the live engine (shared Rust core + WebRTC,
// CallKit and VoIP pushes on iOS) for a live device, the simulated demo otherwise; the relay
// setting (synced end-to-end encrypted for accounts, like the web's `calls_always_relay`).
//
// Web counterparts: frontend/src/lib/calls/real.ts, frontend/src/lib/calls/state.ts,
// frontend/src/lib/components/CallLayer.tsx
import Foundation
import SocialHubKit

extension AppModel {
    static let relayPreference = "calls_always_relay"
    static let relayDefaultsKey = "socialhub-calls-always-relay"

    /// At launch: the engine and, on iOS, CallKit and PushKit (a VoIP push may have launched us).
    func setUpCalls() {
        alwaysRelayCalls = UserDefaults.standard.bool(forKey: Self.relayDefaultsKey)
        if let live = guest.live {
            let engine = CallEngine(core: live, media: { WebRTCCallMedia() })
            engine.alwaysRelay = alwaysRelayCalls
            calls = engine
            engine.startPolling()
            #if os(iOS)
            CallKitController.shared.attach(engine)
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
            }, record: { [weak self] call, record in self?.recordDemoCall(call, record) })
            demo.alwaysRelay = alwaysRelayCalls
            calls = demo
            // UI tests and screenshots: `-SHIncomingCall <chat id>` rings at launch.
            let arguments = ProcessInfo.processInfo.arguments
            if let index = arguments.firstIndex(of: "-SHIncomingCall"), arguments.indices.contains(index + 1) {
                let chat = arguments[index + 1]
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(300))
                    demo.incoming(chatId: chat)
                }
            }
        }
    }

    func startCall(_ chatId: String) {
        guard let calls else { return }
        // A voice message is being recorded: finish it first (VoiceSession).
        guard voice.callAllowed() else { return }
        Task {
            await calls.start(chatId: chatId)
            #if os(iOS)
            if let engine = calls as? CallEngine, let view = engine.current, view.phase != .ended {
                CallKitController.shared.startOutgoing(view)
            }
            #endif
        }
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
        var message = Message(id: "call-\(call.id)", authorId: call.incoming ? call.personId : "me",
                              text: CallText.line(record.outcome, seconds: record.seconds),
                              time: ChatMessages.clock(now, timeZone: .current), sentAt: now)
        message.call = record
        state.conversations[index].messages.append(message)
    }
}
