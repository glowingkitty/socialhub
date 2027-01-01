// Optional pairing and call handoff. Watch data and messages use the watch's own connection.
#if os(iOS)
import Foundation
import SwiftUI
import UIKit
import WatchConnectivity
import SocialHubKit

@MainActor
final class WatchCompanion: NSObject, WCSessionDelegate {
    static let shared = WatchCompanion()
    private weak var model: AppModel?
    private var languageObserver: NSObjectProtocol?

    func start(_ model: AppModel) {
        guard WCSession.isSupported() else { return }
        self.model = model
        WCSession.default.delegate = self
        WCSession.default.activate()
        // The watch follows this app's language choice (docs/i18n.md); sent again when it changes.
        if languageObserver == nil {
            languageObserver = NotificationCenter.default.addObserver(forName: L10n.didChange, object: nil, queue: .main) { _ in
                Task { @MainActor in WatchCompanion.shared.sendPreferences() }
            }
        }
    }

    /// Display preferences and the current People tie breaker, shared with the paired watch.
    func sendPreferences() {
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return }
        guard let model else { return }
        var context = ["language": L10n.preference ?? "", "circleSeed": model.circleSeed]
        for section in [AppSection.people, .posts, .events, .spaces] {
            context[section.rawValue] = model.listSort(for: section).rawValue
        }
        try? session.updateApplicationContext(context)
    }

    // MARK: People on the watch (SocialHubKit WatchPeopleSync.swift)

    private var peopleTask: Task<Void, Never>?
    private var sentPeople: Data?

    /// Called after every live update: the snapshot goes out a few seconds later, only when it
    /// changed. Sent as a file (queued by the system, delivered when the watch can take it).
    func peopleChanged() {
        peopleTask?.cancel()
        peopleTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            self?.sendPeople()
        }
    }

    func sendPeople() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled,
              let model, let live = model.guest.live, live.isSignedIn, let account = live.status?.accountId else { return }
        let relation = model.peopleFilterPreferences.relation
        let ordered = model.peopleListing(filter: relation, interests: model.peopleFilterPreferences.interests)
            .groups.flatMap(\.items).map(\.person)
        // Real people the list doesn't show right now (another filter) come after, so every
        // filter works on the watch too.
        let shown = Set(ordered.map(\.id))
        let people = ordered + model.state.people.filter { !shown.contains($0.id) }
        let snapshot = WatchPeopleSnapshot.make(account: account, people: people, filters: model.peopleFilterPreferences) { person in
            if let drawing = DrawnPictures.shared.picture(person.id) { return Self.thumbnail(drawing) }
            return ProfileImageStore.shared.data(person.avatar).flatMap(Self.thumbnail)
        }
        guard let data = try? snapshot.encoded() else { return }
        // Unchanged except for the time: nothing to send.
        var unchanged = snapshot
        unchanged.sentAt = .distantPast
        let key = try? unchanged.encoded()
        guard key != sentPeople else { return }
        sentPeople = key
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("watch-people-\(UUID().uuidString).json")
        do {
            try data.write(to: url, options: [.atomic, .completeFileProtection])
        } catch { return }
        for transfer in session.outstandingFileTransfers where transfer.file.metadata?["kind"] as? String == "people" {
            transfer.cancel()
            // A cancelled transfer never finishes: its temporary copy goes now (the launch sweep
            // removes any other left-over, PrivateTemporaryFiles).
            try? FileManager.default.removeItem(at: transfer.file.fileURL)
        }
        session.transferFile(url, metadata: ["kind": "people"])
    }

    /// The same for somebody shown as a drawing.
    static func thumbnail(_ drawing: DrawnPicture) -> Data? {
        let edge = CGFloat(WatchPeopleSnapshot.thumbSize)
        let renderer = ImageRenderer(content: DrawnPictureFill(picture: drawing).frame(width: edge, height: edge))
        renderer.scale = 1
        return renderer.uiImage?.jpegData(compressionQuality: 0.7)
    }

    /// A small JPEG of an already decrypted profile picture (longest edge `thumbSize` px).
    static func thumbnail(_ data: Data) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let edge = CGFloat(WatchPeopleSnapshot.thumbSize)
        let scale = min(1, edge / max(image.size.width, image.size.height, 1))
        let size = CGSize(width: max(1, image.size.width * scale), height: max(1, image.size.height * scale))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let small = UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        return small.jpegData(compressionQuality: 0.7)
    }

    nonisolated func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: Error?) {
        try? FileManager.default.removeItem(at: fileTransfer.file.fileURL)
        if error != nil { Task { @MainActor in self.sentPeople = nil } }
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        guard activationState == .activated else { return }
        Task { @MainActor in
            self.sendPreferences()
            self.sendPeople()
        }
    }
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }

    /// A voice message recorded on the watch, to transcribe here (the watch has no speech API):
    /// Apple's recognition or Voz/WhisperKit, whichever this phone uses. Only the text goes back.
    nonisolated func session(_ session: WCSession, didReceive file: WCSessionFile) {
        guard let id = WatchVoiceHandoff.requestId(file.metadata) else { return }
        let copy = URL.temporaryDirectory.appendingPathComponent("watch-voice-\(id).m4a")
        try? FileManager.default.removeItem(at: copy)
        guard (try? FileManager.default.copyItem(at: file.fileURL, to: copy)) != nil else { return }
        try? FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: copy.path)
        Task { @MainActor in await WatchCompanion.shared.transcribeWatchVoice(id: id, audio: copy) }
    }

    private func transcribeWatchVoice(id: String, audio: URL) async {
        defer { try? FileManager.default.removeItem(at: audio) }
        let store = SpeechModelStore.shared
        store.prepare()
        // Started in the background by the transfer: give the engine a moment to be ready.
        var waited = 0
        while store.speech == nil, waited < 6 { try? await Task.sleep(for: .milliseconds(500)); waited += 1 }
        var text: String?
        var language: String?
        if let speech = store.speech, let result = try? await speech.transcribe(audio: audio),
           let transcript = SenderTranscriptRule.transcript(text: result.text, language: result.language) {
            text = transcript.text
            language = transcript.lang
        }
        WCSession.default.transferUserInfo(WatchVoiceHandoff.answer(id: id, text: text, language: language))
    }

    nonisolated func session(_ session: WCSession, didReceiveMessageData data: Data, replyHandler: @escaping (Data) -> Void) {
        let command = try? JSONDecoder().decode(WatchCommand.self, from: data)
        Task { @MainActor in
            if case .history(let id, let account) = command {
                replyHandler(self.history(id, account: account))
                return
            }
            let note = self.handle(command)
            replyHandler(Data(note.utf8))
        }
    }

    /// The watch reads a chat's earlier messages from this phone (docs/specs/chat-history.md):
    /// JSON `[WatchChatMessage]`, empty when signed out or the chat isn't here.
    private func history(_ id: String, account: String) -> Data {
        guard let live = model?.guest.live, live.isSignedIn else { return Data("[]".utf8) }
        let messages = WatchPhoneHistory.messages(live.chat(id), phoneAccount: live.status?.accountId, watchAccount: account)
        return (try? JSONEncoder().encode(messages)) ?? Data("[]".utf8)
    }

    private func handle(_ command: WatchCommand?) -> String {
        guard let model, let live = model.guest.live, live.isSignedIn else {
            return L10n.Watch.phoneSignIn
        }
        switch command {
        case .pair(let code):
            model.deviceApprovalCode = code
            return L10n.Watch.phoneConfirmCodes
        case .callOnPhone(let id):
            guard UIApplication.shared.applicationState == .active else {
                return L10n.Watch.phoneOpenToCall
            }
            guard let chat = live.chat(id), chat.group == nil else { return L10n.Watch.phoneOpenChatToCall }
            model.openCallChat(id)
            model.startCall(id, media: .audio)
            return L10n.Watch.phoneContinueCall
        case .history:
            return ""
        case nil:
            return L10n.Watch.phoneUpdate
        }
    }
}
#endif
