// The one request stack at the top of People (web PeopleRequests.tsx, docs/specs/message-requests.md,
// docs/specs/invite-links.md): message requests ("Wants to message you" + their first message) and
// connection requests ("Says you've met" + where and when) share one stack, one card at a time with
// "1 of N". Report and Block sit in the card's "…" menu and are offered once more right after a
// decline. Pure logic and wording; the view is PeopleRequestsView.swift.
import Foundation

/// One card of the stack.
public enum PeopleRequestItem: Identifiable, Equatable, Sendable {
    case message(MessageRequest)
    case meet(PendingRequest)

    public enum Kind: String, Equatable, Sendable { case message, meet }

    public var kind: Kind {
        switch self {
        case .message: .message
        case .meet: .meet
        }
    }

    public var id: String {
        switch self {
        case .message(let request): "message:\(request.id)" // i18n-ignore: identifier
        case .meet(let request): "meet:\(request.id)" // i18n-ignore: identifier
        }
    }
}

public enum PeopleRequestStack {
    /// Message requests first (as before), then "says you've met", each in arrival order.
    public static func items(messages: [MessageRequest], meet: [PendingRequest]) -> [PeopleRequestItem] {
        messages.map(PeopleRequestItem.message) + meet.map(PeopleRequestItem.meet)
    }

    /// The stack's name for VoiceOver.
    public static var label: String { L10n.Requests.stackLabel }

    /// Under the card: "1 of N" while more than one request waits; nil otherwise.
    public static func position(count: Int) -> String? {
        count > 1 ? L10n.Requests.position(index: L10nFormat.number(1), count: L10nFormat.number(count)) : nil
    }

    /// The spoken position, "Request 1 of N".
    public static func positionLabel(count: Int) -> String {
        L10n.Requests.a11yPosition(index: L10nFormat.number(1), count: L10nFormat.number(count))
    }

    /// The card's kind above it.
    public static func title(_ kind: PeopleRequestItem.Kind) -> String {
        kind == .message ? MessageRequestCopy.title : RequestCopy.title
    }

    /// "Met at Mauerpark flea market · 2 days ago"; nil when the request names neither.
    public static func metWhereWhen(_ request: PendingRequest, now: Date = Date()) -> String? {
        let parts = [request.place.map { L10n.Requests.metAt(place: $0) }, request.sentAt.map { L10nFormat.relative($0, to: now) }]
            .compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ") // i18n-ignore: separator
    }

    /// The "…" button on the card.
    public static func optionsLabel(_ name: String) -> String { L10n.Requests.a11yOptions(name: name) }

    /// Right after a decline: the status line, then Report and Block for that person.
    public static func followUp(_ item: PeopleRequestItem) -> String {
        let declined: String
        switch item {
        case .message(let request): declined = MessageRequestCopy.declined(request.name)
        case .meet(let request): declined = RequestCopy.rejected(request.name)
        }
        return "\(declined) \(L10n.Requests.followUpHint)" // i18n-ignore: two sentences
    }
    public static func followUpLabel(_ name: String) -> String { L10n.Requests.followUpLabel(name: name) }
    public static var swipeHint: String { L10n.Requests.stackSwipeHint }
}
