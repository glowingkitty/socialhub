// Detail screens of the watch's sections (NavigationStack values).
import SocialHubKit

enum WatchRoute: Hashable {
    case person(String)
    case contact(String)
    case share
    /// QR code and text link of a post, event or space: "post:<id>", "event:<id>", "space:<id>".
    case shareItem(String)
    case addContact
    case contactForm
    case requests
    case filter(WatchTab)
    case compose(WatchTab)
    case comments(String)
    case event(String)
    case space(String)
    case chat(String)
    case menu
    case login
    /// Your own profile (the picture next to Share in the switcher).
    case profile
    case newGroup
    /// Where a post was shared, on the in-app map (iOS posts map dialog).
    case postPlace(String)
    case legal(String)

    /// `-SHRoute person:marco`, `share`, `chat:christopher` … (UI tests and screenshots).
    init?(argument: String) {
        let parts = argument.split(separator: ":", maxSplits: 1).map(String.init)
        let value = parts.count > 1 ? parts[1] : ""
        switch parts.first ?? "" {
        case "person": self = .person(value)
        case "contact": self = .contact(value)
        case "share": self = .share
        case "shareitem": self = .shareItem(value)
        case "add": self = .addContact
        case "form": self = .contactForm
        case "requests": self = .requests
        case "filter": self = .filter(WatchTab(rawValue: value) ?? .people)
        case "compose": self = .compose(WatchTab(rawValue: value) ?? .posts)
        case "comments": self = .comments(value)
        case "event": self = .event(value)
        case "space": self = .space(value)
        case "chat": self = .chat(value)
        case "menu": self = .menu
        case "login": self = .login
        case "profile": self = .profile
        case "group": self = .newGroup
        case "place": self = .postPlace(value)
        default: return nil
        }
    }
}

/// The full-screen viewer: which post it opened at.
struct ViewerState: Equatable {
    var start: String
}
