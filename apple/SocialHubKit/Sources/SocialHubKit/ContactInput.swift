// Classifies the one add-contact field ("Search SocialHub username"): a platform link, a
// SocialHub profile link, a bare username or phone number (platform unclear), or free text
// that only searches SocialHub people. UI prototype logic; production parsing belongs in the
// shared Rust core.
//
// Web counterparts: frontend/src/lib/contact-input.ts (tests: frontend/tests/unit/contact-input.spec.ts)
import Foundation

public enum ContactInput: Hashable, Sendable {
    case empty
    case socialHubLink(Person)
    case link(ParsedContactLink)
    case phone(value: String, phone: String, matches: [Person])
    case handle(value: String, matches: [Person])
    case text(value: String, matches: [Person])

    /// SocialHub people matching the text (phone/handle/text only).
    public var matches: [Person] {
        switch self {
        case .phone(_, _, let matches), .handle(_, let matches), .text(_, let matches): matches
        default: []
        }
    }

    /// "empty", "socialhub-link", "link", "phone", "handle" or "text" (web `kind`).
    public var kind: String {
        switch self {
        case .empty: "empty"
        case .socialHubLink: "socialhub-link"
        case .link: "link"
        case .phone: "phone"
        case .handle: "handle"
        case .text: "text"
        }
    }
}

public enum ContactInputClassifier {
    static let socialHubHosts: Set<String> = ["socialhub-ui-demo.vercel.app", "127.0.0.1", "localhost"]

    /// SocialHub people whose name or username contains the query (case-insensitive).
    public static func searchSocialHub(_ query: String, people: [Person], limit: Int = 5) -> [Person] {
        var needle = ContactLinks.trimmed(query)
        if needle.hasPrefix("@") { needle.removeFirst() }
        needle = needle.lowercased()
        if needle.count < 2 { return [] }
        return Array(people.filter { $0.id != "me" && "\($0.name) \($0.handle)".lowercased().contains(needle) }.prefix(limit)) // i18n-ignore: identifier
    }

    /// A person from a SocialHub profile link (the demo's `?person=<id>` share links).
    public static func socialHubPerson(_ text: String, people: [Person], origin: String? = nil) -> Person? {
        guard let url = WebURL.parse(ContactLinks.trimmed(text)) else { return nil }
        let known = socialHubHosts.contains(url.hostname) || (origin != nil && url.origin == origin)
        guard known, let id = url.queryValue("person"), !id.isEmpty else { return nil }
        return people.first { $0.id == id }
    }

    public static func phoneFrom(_ text: String) -> String? {
        var compact = ContactLinks.trimmed(text).replacingOccurrences(of: "[\\s().-]", with: "", options: .regularExpression)
        if compact.hasPrefix("00") { compact = "+" + compact.dropFirst(2) }
        return ContactLinks.matches("^\\+[0-9]{6,15}$", compact) ? compact : nil
    }

    public static func classify(_ text: String, people: [Person], origin: String? = nil) -> ContactInput {
        let value = ContactLinks.trimmed(text)
        if value.isEmpty { return .empty }
        if let person = socialHubPerson(value, people: people, origin: origin) { return .socialHubLink(person) }
        if ContactLinks.looksTyped(value) {
            if let phone = phoneFrom(value) { return .phone(value: value, phone: phone, matches: []) }
            // Local numbers without a country code still offer the app buttons (which explain the format).
            if !ContactLinks.hasWhitespace(value) || ContactLinks.matches("^[0-9\\s()-]{5,}$", value) {
                return .handle(value: value, matches: searchSocialHub(value, people: people))
            }
            return .text(value: value, matches: searchSocialHub(value, people: people))
        }
        if let parsed = ContactLinks.parse(value), parsed.platform != .text { return .link(parsed) }
        return .text(value: value, matches: searchSocialHub(value, people: people))
    }
}
