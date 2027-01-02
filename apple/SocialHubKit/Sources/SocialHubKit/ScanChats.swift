// Someone without a guest profile scanned a code (owner, 1 Jan 2027): they see the scanned profile
// at once and can write at once. Only the first message or call asks who they are ("Introduce
// yourself"), makes the connection with the scan's ticket, and then goes out in the real chat.
// Until then nothing is sent, and the server knows nothing it didn't know from the scan itself.
//
// The chat is `request:<acct:id>` with `ChatRequest.scan`, a chat on this device only. Who was
// scanned, the ticket and what was written but not sent are kept sealed on this device
// (PrivatePrefs). Without a valid ticket, sending asks to scan again, and the text stays.
//
// Web counterparts: frontend/src/lib/scan-chats.ts, frontend/src/lib/backend/real.ts
// (publishGuestPicture)
import Foundation

/// What the button of "Introduce yourself" finishes (web `ProfileAction`).
public struct ProfileAction: Hashable, Identifiable, Sendable {
    public var id: Self { self }
    public enum Kind: Hashable, Sendable { case send, call }
    public var name: String
    public var kind: Kind
    public init(name: String, kind: Kind) { self.name = name; self.kind = kind }

    public var label: String {
        let first = ProfileInfo.firstName(name.trimmingCharacters(in: .whitespacesAndNewlines))
        return kind == .call ? L10n.Profile.introduceCall(name: first) : L10n.Profile.introduceSendTo(name: first)
    }
}

/// Someone scanned and not connected yet.
public struct WaitingScan: Codable, Equatable, Sendable {
    /// What the scan returned; the server takes it for ten minutes.
    public struct Ticket: Codable, Equatable, Sendable {
        public var ticket: String
        public var token: String
        public var peer: JSONValue
        public init(ticket: String, token: String, peer: JSONValue) { self.ticket = ticket; self.token = token; self.peer = peer }
    }
    public var personId: String
    public var name: String
    public var text: String
    public var at: Date
    public var ticket: Ticket?

    public init(personId: String, name: String, text: String = "", at: Date, ticket: Ticket? = nil) {
        self.personId = personId; self.name = name; self.text = text; self.at = at; self.ticket = ticket
    }
    public var unsent: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}

public enum ScanChats {
    public static let storageKey = "socialhub-scanned-v1"
    /// Until connected, or for a month.
    public static let kept: TimeInterval = 30 * 86_400
    public static let ticketValid: TimeInterval = 10 * 60

    public static func load(_ prefs: PrivatePrefs, now: Date = Date()) -> [String: WaitingScan] {
        guard let data = prefs.data(forKey: storageKey),
              let saved = try? JSONDecoder().decode([String: WaitingScan].self, from: data) else { return [:] }
        return saved.filter { now.timeIntervalSince($0.value.at) < kept }.mapValues { entry in
            var entry = entry
            if now.timeIntervalSince(entry.at) >= ticketValid { entry.ticket = nil }
            return entry
        }
    }

    public static func save(_ waiting: [String: WaitingScan], to prefs: PrivatePrefs) {
        guard !waiting.isEmpty, let data = try? JSONEncoder().encode(waiting) else { return prefs.removeObject(forKey: storageKey) }
        prefs.set(data, forKey: storageKey)
    }

    /// A new scan of the same person keeps what was written.
    public static func remember(_ scan: ScannedConnection, in waiting: inout [String: WaitingScan], now: Date = Date()) {
        waiting[scan.personId] = WaitingScan(personId: scan.personId, name: scan.prefill.name,
                                             text: waiting[scan.personId]?.text ?? "", at: now,
                                             ticket: .init(ticket: scan.ticket, token: scan.code.token, peer: scan.peer))
    }

    /// The chat for writing to someone just scanned; out of the list until a message is sent.
    @discardableResult
    public static func open(_ scan: WaitingScan, in conversations: inout [Conversation]) -> String {
        let id = RequestChats.chatId(for: scan.personId)
        if !conversations.contains(where: { $0.id == id }) {
            var chat = Conversation(id: id, personIds: [scan.personId], title: scan.name, unread: 0, messages: [])
            chat.request = ChatRequest(personId: scan.personId, state: .draft, scan: true)
            conversations.insert(chat, at: 0)
        }
        return id
    }
}

extension LiveSession {
    /// Introduce yourself (once), connect with the scan's ticket; returns the real chat with them.
    /// Throws `profile_required` when the sheet is closed and `connection_code_expired` without a
    /// valid ticket, before anything is asked.
    public func connectScanned(_ scan: WaitingScan, _ kind: ProfileAction.Kind) async throws -> String {
        if person(scan.personId)?.connected != true {
            guard let ticket = scan.ticket, clock().timeIntervalSince(scan.at) < ScanChats.ticketValid else {
                throw CoreError("connection_code_expired")
            }
            try await requireLocalProfile(.connect, to: ProfileAction(name: scan.name, kind: kind))
            try await connectDevice(.connect)
            try await call("connection_redeem", ["ticket": .string(ticket.ticket), "token": .string(ticket.token), "peer": ticket.peer])
            _ = remember(ticket.peer)
            try? await refreshConnections()
        }
        return try await createChat(with: scan.personId)
    }

    /// The face picture just given goes into the end-to-end encrypted private profile, and from
    /// there sealed to whoever they connect with; the server has no readable picture of them.
    func storeGuestPicture() async throws {
        guard let picture = guestPicture else { return }
        guard case .object(var shared) = try await sharedProfile() else { return }
        shared["photo"] = ["mime": "image/jpeg", "data": .string(picture.base64EncodedString())]
        try await call("profile_shared_set", ["shared": .object(shared)])
        if guestPicture == picture { guestPicture = nil }
    }

    /// The encrypted private profile was saved before this device was online; the core publishes it
    /// with the next own code. Someone who only scans shows none, so publish it before connecting.
    /// Still encrypted: only people with the profile key open it.
    func publishGuestPicture() async throws {
        let profile = try await call("profile")
        guard !profile["shared"]["photo"].isNull, profile["shared_published"].bool == false else { return }
        try await call("profile_shared_set", ["shared": profile["shared"]])
    }

    /// The picture someone without an account shares, opened on this device.
    func openGuestPicture(of coreId: String) async throws -> Data? {
        do { return PrivateProfile.photo(try await call("private_profile_refresh", ["peer_id": .string(coreId)])["shared"]["photo"]) }
        catch {
            if CoreErrors.code(error) == "private_profile_missing" { return nil }
            throw error
        }
    }
}
