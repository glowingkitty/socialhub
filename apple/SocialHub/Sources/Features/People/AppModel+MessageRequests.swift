// Message requests in the app model (docs/specs/message-requests.md "Message requests"): the
// "Wants to message you" cards' source (live: the core's polled requests; the fixture demo:
// `DemoMessageRequests`), accept → the chat that starts with their message, silent decline and
// undo, block and report, sending one from a profile's request chat, and the settings (discovery, email, your
// public name and city). Sealing and opening the messages, the chat and its first message run
// in the shared Rust core (SocialHubKit LiveMessageRequests.swift); the demo stays on this device.
//
// Web counterparts: frontend/src/lib/components/PeopleRequests.tsx (accept, decline, block),
// frontend/src/lib/demo-message-requests.ts, frontend/src/lib/pages/ProfilePage.tsx (message()),
// frontend/src/lib/request-chats.ts, frontend/src/lib/components/MessageRequestSettings.tsx,
// PublicProfileForm.tsx, ConnectionSettings.tsx (email), frontend/src/lib/backend/real.ts
import SwiftUI
import SocialHubKit

extension AppModel {
    /// Accounts (live) and the fixture demo (which plays an account); guests can't receive them.
    var messageRequestsAvailable: Bool { guest.live?.isSignedIn ?? !guest.active }

    /// The message request cards of People's one request stack (web `REAL_BACKEND ? social.messageIncoming : demoMessageRequests()`).
    var messageRequestCards: [MessageRequest] {
        guard messageRequestsAvailable else { return [] }
        if let live = guest.live { return live.messageIncoming.filter { !isBlocked($0.personId) } }
        return DemoMessageRequests.pending(people: state.people, dismissed: state.dismissedMessageRequests,
                                           accepted: acceptedDemoMessageRequests).filter { !isBlocked($0.personId) }
    }

    /// Demo requests already accepted: their chat starts with the request message.
    var acceptedDemoMessageRequests: [String] {
        DemoMessageRequests.requesters.map(\.personId).filter { id in
            state.conversations.contains { chat in chat.messages.contains { $0.id == Self.demoRequestMessageId(id) } }
        }
    }

    static func demoRequestMessageId(_ personId: String) -> String { "request-\(personId)" } // i18n-ignore: identifier

    /// Accept: the chat opens with their message first (it does not make you "met"). Returns its id.
    func acceptMessageRequest(_ request: MessageRequest) async throws -> String {
        if let live = guest.live {
            let chat = try await live.acceptMessageRequest(request.id)
            mirrorLive()
            return chat
        }
        let id = DemoMessageRequests.personId(ofRequest: request.id)
        guard let person = person(id) else { return id }
        let existed = state.conversations.contains { $0.group == nil && $0.personIds == [id] }
        let chatId = ProfileChat.start(with: person, in: &state.conversations)
        // Not met: they can write, but not call (CallMet; web demo-message-requests.ts).
        if !existed, let index = state.conversations.firstIndex(where: { $0.id == chatId }) {
            state.conversations[index].met = false
        }
        if let index = state.conversations.firstIndex(where: { $0.id == chatId }),
           !state.conversations[index].messages.contains(where: { $0.id == Self.demoRequestMessageId(id) }) {
            let now = Date()
            var first = Message(id: Self.demoRequestMessageId(id), authorId: id, text: request.text ?? "",
                                time: ChatMessages.clock(now), sentAt: now)
            var details = ChatMessageDetails()
            details.messageRequest = true
            first.details = details
            state.conversations[index].messages.insert(first, at: 0)
        }
        return chatId
    }

    /// After the card left: Chats, with the new chat open (web `goto(chats, panel chat:<id>)`).
    func openAcceptedMessageRequest(chatId: String, reduced: Bool) {
        openBannerTarget(.chat(chatId), reduced: reduced)
    }

    /// Silent: the sender keeps seeing "Request sent"; Settings lists it to undo.
    func declineMessageRequest(_ request: MessageRequest) async throws {
        if let live = guest.live {
            try await live.declineMessageRequest(request.id)
            return
        }
        let id = DemoMessageRequests.personId(ofRequest: request.id)
        var dismissed = state.dismissedMessageRequests ?? []
        if !dismissed.contains(id) { dismissed.append(id) }
        state.dismissedMessageRequests = dismissed
    }

    /// Undo a decline: the card is back in People.
    func restoreMessageRequest(_ request: MessageRequest) async throws {
        if let live = guest.live {
            try await live.restoreMessageRequest(request.id)
            return
        }
        let id = DemoMessageRequests.personId(ofRequest: request.id)
        state.dismissedMessageRequests?.removeAll { $0 == id }
    }

    /// Declined requests for Settings.
    func declinedMessageRequests() async throws -> [MessageRequest] {
        if let live = guest.live { return try await live.messageRequests(declined: true).incoming }
        return DemoMessageRequests.declined(people: state.people, dismissed: state.dismissedMessageRequests)
    }

    /// Block from a request card: a server-side block (they can't send requests or see you in
    /// People), this device's list (posts and comments), and the request goes.
    func blockMessageRequester(_ request: MessageRequest) async throws {
        if let live = guest.live {
            try await live.blockAccount(request.personId)
            blockPerson(request.personId)
            return
        }
        blockPerson(request.personId)
        try? await declineMessageRequest(request)
    }

    /// Report a request's first message (the reporter discloses the text; kind `message_request`).
    func reportMessageRequest(_ request: MessageRequest, reason: ReportReason, note: String) async throws {
        let report = ReportRequest(kind: .messageRequest, id: request.id, reason: reason, note: note, text: request.text ?? "")
        if let live = guest.live {
            _ = try await live.report(report)
        } else {
            _ = try backend.posts.report(report)
        }
    }

    // MARK: Sending (a profile's Message button opens a request chat, RequestChats.swift)

    /// The requests you sent (live: the core's; demo: kept in this session).
    var messageOutgoing: [MessageRequest] { guest.live?.messageOutgoing ?? demoMessageOutgoing }

    /// The request you sent to this person, pending or accepted.
    func sentMessageRequest(to personId: String) -> MessageRequest? {
        if let live = guest.live { return live.sentMessageRequest(to: personId) }
        return demoMessageOutgoing.first { $0.personId == personId }
    }

    /// Whether Message on this profile writes a request (someone you haven't met, with no chat
    /// yet; their request chat does not count as one).
    func messageRequestApplies(to person: Person) -> Bool {
        guard !person.connected, !CircleOrder.isMet(person), !isFiller(person: person) else { return false }
        let chat = state.conversations.contains { $0.group == nil && $0.request == nil && $0.personIds == [person.id] }
        guard !chat else { return false }
        return person.id.hasPrefix(LiveMirror.personPrefix) || person.publicDirectory == true
            || person.id.hasPrefix(PublicPreviewAPI.personPrefix)
    }

    /// The chat for writing to this person (web `requestChatFor`): the accepted request's chat,
    /// the waiting request's chat, or a new empty one. Returns its id.
    func openRequestChat(with person: Person) -> String {
        RequestChats.open(personId: person.id, name: person.name, outgoing: messageOutgoing, in: &state.conversations)
    }

    /// Sends a request chat's first message as the message request (web `sendRequestChat`);
    /// throws the core's refusal for `MessageRequestCopy.error`.
    func sendRequestChat(_ chatId: String, text: String, pictureReply: PictureReply? = nil) async throws {
        guard let personId = conversation(chatId)?.request?.personId else { return }
        if let live = guest.live {
            try await live.sendMessageRequest(to: personId, text: text, pictureReply: pictureReply)
        } else {
            if lockdownOn { throw CoreError("lockdown_message_request") }
            let checked: String
            switch MessageRequestText.checked(text) {
            case .success(let value): checked = value
            case .failure(let problem): throw CoreError(problem.rawValue)
            }
            let who = person(personId)
            let request = MessageRequest(id: "demo-sent-\(personId)", createdAt: SharedFormatters.isoSeconds(Date()),
                                         text: checked,
                                         person: .init(id: personId, username: who?.handle ?? "", name: who?.name ?? ""),
                                         personId: personId)
            var sent = request
            sent.pictureReply = pictureReply
            demoMessageOutgoing.removeAll { $0.personId == personId }
            demoMessageOutgoing.append(sent)
        }
        syncRequestChats()
    }

    /// Keeps the request chats in step with the sent requests (web `syncRequestChats`); an open
    /// request chat whose request was accepted switches to the real chat.
    func syncRequestChats() {
        guard messageRequestsAvailable else { return }
        var chats = state.conversations
        let handovers = RequestChats.sync(outgoing: messageOutgoing, names: { self.person($0)?.name },
                                          conversations: &chats)
        if chats != state.conversations { state.conversations = chats }
        guard !handovers.isEmpty else { return }
        for (section, stack) in routes {
            let next = stack.map { route -> Route in
                if case .chat(let id) = route, let real = handovers[id] { return .chat(real) }
                return route
            }
            if next != stack { routes[section] = next }
        }
    }

    // MARK: Settings

    func discoverySettings() async throws -> DiscoverySettings {
        if let live = guest.live { return try await live.discoverySettings() }
        return demoDiscovery
    }

    func setDiscoverySettings(listed: Bool? = nil, messageRequests: Bool? = nil) async throws -> DiscoverySettings {
        if let live = guest.live { return try await live.setDiscoverySettings(listed: listed, messageRequests: messageRequests) }
        if let listed { demoDiscovery.listed = listed }
        if let messageRequests { demoDiscovery.messageRequests = messageRequests }
        return demoDiscovery
    }


    /// Edit profile → Public profile: the public name and city (the city's centre from the
    /// device's city lookup; the server keeps it at about 1 km). People re-sorts around it.
    func savePublicProfile(name: String, city: String, point: GeoPoint?) async throws {
        guard let live = guest.live else { return }
        ownPublicProfile = try await live.setPublicProfile(name: name.isEmpty ? nil : name, city: city.isEmpty ? nil : city,
                                                           cityPoint: city.isEmpty ? nil : point)
        directoryKey = ""
    }
}
