// The live side of public profiles in People and message requests: the shared Rust core's ops
// (`crates/socialhub-web-core/src/lib.rs`, docs/specs/message-requests.md "API"). Sealing and
// opening the first message (HPKE to the recipient's and the sender's receiving keys), the
// accepted request's 1:1 chat and its first message all happen in the core; Swift only calls
// the ops and maps their JSON.
//
// Web counterparts: frontend/src/lib/public-directory.ts (directory, requests, settings calls),
// frontend/src/lib/components/MessageRequestCards.tsx (accept/decline/block),
// frontend/src/lib/request-chats.ts (send), MessageRequestSettings.tsx,
// PublicProfileForm.tsx, frontend/src/lib/components/EmailSettings.tsx (New message requests),
// frontend/src/lib/own-profile.ts (updatePublic: only the keys passed)
import Foundation

extension LiveSession {
    var directoryAPI: URL? { URL(string: client.apiURL) }

    // MARK: Directory

    /// One page of the public People directory (`near`: `PublicDirectory.near(…)`).
    public func directory(near: String?, offset: Int = 0) async throws -> DirectoryPage {
        var args: [String: JSONValue] = ["offset": .number(Double(max(0, offset)))]
        if let near, !near.isEmpty { args["near"] = .string(near) }
        return try DirectoryPage(try await call("directory", .object(args)))
    }

    /// One listed person (their public profile); `id` may carry a card prefix.
    public func directoryPerson(_ id: String) async throws -> DirectoryPerson {
        let json = try await call("directory_person", ["id": .string(PublicDirectory.accountId(id))])
        return try JSONDecoder().decode(DirectoryPerson.self, from: JSONEncoder().encode(json))
    }

    // MARK: Own public profile and discovery settings

    public func publicProfile() async throws -> OwnPublicProfile {
        OwnPublicProfile(try await call("public_profile"))
    }

    /// Public display name and city (both optional; empty clears). `cityPoint` is the city's
    /// centre from the device's city lookup; the server rounds it to two decimals.
    public func setPublicProfile(name: String?, city: String?, cityPoint: GeoPoint?) async throws -> OwnPublicProfile {
        func value(_ text: String?) -> JSONValue {
            let clean = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return clean.isEmpty ? .null : .string(clean)
        }
        let point: JSONValue = cityPoint.map { .array([.number($0.latitude), .number($0.longitude)]) } ?? .null
        return OwnPublicProfile(try await call("public_profile_set", ["name": value(name), "city": value(city), "city_point": point]))
    }

    /// Changes only the fields in `change` (name, city and its centre, "about me", public links);
    /// the others keep their value. The public text is checked against the community guidelines
    /// first (`about_guidelines`, `about_check_unavailable`).
    public func setPublicProfile(_ change: PublicProfileChange) async throws -> OwnPublicProfile {
        OwnPublicProfile(try await call("public_profile_set", .object(change.args)))
    }

    public func discoverySettings() async throws -> DiscoverySettings {
        DiscoverySettings(try await call("discovery_settings"))
    }

    /// Change only the settings given.
    public func setDiscoverySettings(listed: Bool? = nil, messageRequests: Bool? = nil) async throws -> DiscoverySettings {
        var args: [String: JSONValue] = [:]
        if let listed { args["listed"] = .bool(listed) }
        if let messageRequests { args["message_requests"] = .bool(messageRequests) }
        return DiscoverySettings(try await call("discovery_settings_set", .object(args)))
    }

    /// Settings → Notifications → Email → New message requests.
    public func setEmailSettings(messageRequests: Bool) async throws -> EmailSettings {
        EmailSettings(try await call("email_settings_set", ["message_requests": .bool(messageRequests)]))
    }

    // MARK: Message requests

    /// The request you sent to this person (`acct:<id>`, `public-preview:<id>` or the id).
    public func sentMessageRequest(to personId: String) -> MessageRequest? {
        let account = PublicDirectory.accountId(personId)
        return messageOutgoing.first { $0.person.id == account }
    }

    /// Incoming and outgoing requests, text opened on this device; `declined`: only the
    /// declined incoming ones (Settings → Declined message requests).
    public func messageRequests(declined: Bool = false) async throws -> MessageRequestList {
        let args: JSONValue = declined ? ["declined": .bool(true)] : [:]
        let list = MessageRequestList(try await call("message_requests", args), api: directoryAPI)
        // Their public name names the chat once accepted (web real.ts `requestNames`).
        for request in list.incoming + list.outgoing where !request.person.name.isEmpty {
            requestNames[request.person.id] = request.person.name
        }
        return list
    }

    /// Re-reads the requests into `messageIncoming` / `messageOutgoing` (after an answer).
    public func refreshMessageRequests() async throws {
        guard isSignedIn else { return }
        let list = try await messageRequests()
        messageIncoming = list.pendingIncoming
        messageOutgoing = list.outgoing
    }

    /// Send a first message (checked here like the core does). Sending again returns the same
    /// request. Returns its id.
    @discardableResult
    public func sendMessageRequest(to recipient: String, text: String) async throws -> String {
        let checked: String
        switch MessageRequestText.checked(text) {
        case .success(let value): checked = value
        case .failure(let problem): throw CoreError(problem.rawValue)
        }
        let result = try await call("message_request_send", ["recipient_id": .string(PublicDirectory.accountId(recipient)),
                                                             "text": .string(checked)])
        try? await refreshMessageRequests()
        return result["id"].string ?? ""
    }

    /// Accept: the core opens the 1:1 chat (its first message is the request). Returns the chat id.
    public func acceptMessageRequest(_ id: String) async throws -> String {
        let result = try await call("message_request_accept", ["id": .string(id)])
        guard let chat = result["chat_id"].text else { throw CoreError("invalid_message_request") }
        messageIncoming.removeAll { $0.id == id }
        try? await refreshChats()
        return chat
    }

    /// Silent decline; the sender keeps seeing "Request sent".
    public func declineMessageRequest(_ id: String) async throws {
        try await call("message_request_decline", ["id": .string(id)])
        messageIncoming.removeAll { $0.id == id }
    }

    /// Undo a decline: the card comes back in People.
    public func restoreMessageRequest(_ id: String) async throws {
        try await call("message_request_restore", ["id": .string(id)])
        try? await refreshMessageRequests()
    }

    // MARK: Blocks (server side; the app also keeps its list in the encrypted preferences)

    public func blockAccount(_ id: String) async throws {
        let account = PublicDirectory.accountId(id)
        try await call("block", ["id": .string(account)])
        messageIncoming.removeAll { $0.person.id == account }
    }

    public func unblockAccount(_ id: String) async throws {
        try await call("unblock", ["id": .string(PublicDirectory.accountId(id))])
    }
}
