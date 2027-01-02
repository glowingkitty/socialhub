// Someone without a guest profile scanned a code (SocialHubKit ScanChats.swift): their profile opens
// at once, Message opens an ordinary chat, and the first message or call introduces them, connects
// and goes out in the real chat. Closing the sheet keeps the text.
//
// Web counterparts: frontend/src/lib/scan-chats.ts, frontend/src/lib/pages/ProfilePage.tsx,
// PeoplePage.tsx ("You recently met")
import SocialHubKit
import SwiftUI

extension AppModel {
    private static var scanPrefs: PrivatePrefs { .shared }

    /// Whoever was scanned before the app was closed.
    func loadWaitingScans() {
        guard !AppLockController.testing else { return }
        waitingScans = ScanChats.load(Self.scanPrefs)
    }

    private func keepWaitingScans() {
        guard !AppLockController.testing else { return }
        ScanChats.save(waitingScans, to: Self.scanPrefs)
    }

    func rememberScan(_ scan: ScannedConnection) {
        ScanChats.remember(scan, in: &waitingScans)
        keepWaitingScans()
    }

    /// The scan of a saved contact who isn't connected yet.
    func waitingScan(of contact: SavedContact) -> WaitingScan? {
        guard !waitingScans.isEmpty, let id = PrivateMessengers.linkedProfileId(contact), let scan = waitingScans[id],
              state.people.first(where: { $0.id == id })?.connected != true else { return nil }
        return scan
    }

    /// Their profile with what everyone may see and what their code shared; nobody to invite or edit.
    func scannedPerson(_ contact: SavedContact, scan: WaitingScan) -> Person {
        var person = person(scan.personId) ?? ContactBook.person(contact)
        person.id = scan.personId
        person.name = ContactBook.displayName(contact)
        person.connected = false
        return person
    }

    func openScanChat(_ scan: WaitingScan) {
        let id = ScanChats.open(scan, in: &state.conversations)
        if chatDrafts[id] == nil, scan.unsent { chatDrafts[id] = scan.text }
        push(.chat(id))
    }

    /// What is written and not sent stays sealed on this device.
    func keepScanText(_ text: String, for personId: String) {
        guard waitingScans[personId] != nil, waitingScans[personId]?.text != text else { return }
        waitingScans[personId]?.text = text
        keepWaitingScans()
    }

    /// UI tests: a code was just scanned; its profile is open.
    func seedScan(name: String) {
        let personId = "acct:just-scanned"
        var draft = ContactDraft()
        draft.name = name
        draft.homeCities = ["Leipzig"]
        draft.accounts = [PrivateMessengers.profileLinkAccount(personId)]
        let contact = ContactBook.save(draft, in: &state.contacts)
        waitingScans[personId] = WaitingScan(personId: personId, name: name, at: Date())
        select(.people)
        show(.contact(contact.id))
    }

    /// Introduce yourself (once) and connect; the real chat with them.
    private func connectScanned(_ personId: String, _ kind: ProfileAction.Kind) async throws -> String {
        guard let scan = waitingScans[personId] else { throw CoreError("connection_code_expired") }
        let id: String
        if let live = guest.live {
            id = try await live.connectScanned(scan, kind)
            mirrorLive()
        } else {
            // The demo: the same steps without a server.
            try await guest.introduce(ProfileAction(name: scan.name, kind: kind))
            id = "scanned-\(personId)"
            if !state.conversations.contains(where: { $0.id == id }) {
                state.conversations.insert(Conversation(id: id, personIds: [personId], title: scan.name, unread: 0, messages: []), at: 0)
            }
        }
        waitingScans[personId] = nil
        keepWaitingScans()
        return id
    }

    /// The first message: introduce yourself (once), connect, then send it in the real chat.
    func sendScanChat(_ chat: Conversation, text: String, preview: ChatLinkPreview?) async throws {
        guard let personId = chat.request?.personId else { return }
        keepScanText(text, for: personId)
        let id = try await connectScanned(personId, .send)
        for (section, stack) in routes {
            let next = stack.map { $0 == .chat(chat.id) ? Route.chat(id) : $0 }
            if next != stack { routes[section] = next }
        }
        chatDrafts[chat.id] = nil
        state.conversations.removeAll { $0.id == chat.id }
        sendChatMessage(text, in: id, linkPreview: preview)
    }

    /// Call before the first message: the same sheet, then the chat to call in.
    func callScanned(_ scan: WaitingScan) {
        Task { @MainActor in
            do { startCall(try await connectScanned(scan.personId, .call)) } catch { reportScan(error) }
        }
    }

    /// Closing the sheet stays silent.
    func reportScan(_ error: Error) {
        guard CoreErrors.code(error) != CoreError.profileRequired.code else { return }
        notify(CoreErrors.message(error, fallback: L10n.AddContact.connectionOpenFailedApple))
    }

    /// "You recently met": whoever was scanned and isn't connected yet comes first, listed once.
    func withWaitingScans(_ groups: [ListGroup<PeopleEntry>]) -> [ListGroup<PeopleEntry>] {
        let waiting = state.contacts.compactMap { contact in waitingScan(of: contact).map { (contact, $0) } }
            .sorted { $0.1.at > $1.1.at }
        guard !waiting.isEmpty else { return groups }
        let listed = Set(waiting.flatMap { [ContactBook.person($0.0).id, $0.1.personId] })
        let rest = groups.compactMap { group -> ListGroup<PeopleEntry>? in
            var group = group
            group.items.removeAll { listed.contains($0.person.id) }
            return group.items.isEmpty ? nil : group
        }
        return [ListGroup(key: "scanned", heading: ListHeading(title: L10n.People.recentlyMet),
                          items: waiting.map { PeopleEntry(person: ContactBook.person($0.0)) })] + rest
    }

    /// Under the name on the card: a message is written and not sent.
    func scanNote(cardId: String) -> String? {
        guard !waitingScans.isEmpty, let id = ContactBook.contactId(fromCard: cardId), let contact = savedContact(id),
              waitingScan(of: contact)?.unsent == true else { return nil }
        return L10n.People.messageNotSent
    }
}

/// The composer of a chat with someone just scanned: an ordinary one. Closing "Introduce yourself"
/// puts the text back.
struct ScanComposer: View {
    @Environment(AppModel.self) private var model
    let chat: Conversation
    let personId: String
    @State private var sending = false

    var body: some View {
        MessageComposer(onSend: send, onSticker: { _ in model.notify(L10n.Chats.attachLockedGuest) },
                        attachLockedReason: L10n.Chats.attachLockedGuest, draftChatID: chat.id, recipient: chat.title)
            .onChange(of: model.chatDrafts[chat.id] ?? "") { _, text in
                if !sending { model.keepScanText(text, for: personId) }
            }
    }

    private func send(_ text: String, preview: ChatLinkPreview?) {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty, !sending else { return }
        Haptics.tap()
        sending = true
        Task { @MainActor in
            do {
                try await model.sendScanChat(chat, text: body, preview: preview)
                Haptics.success()
            } catch {
                model.chatDrafts[chat.id] = body
                model.reportScan(error)
            }
            sending = false
        }
    }
}
