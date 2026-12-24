// The "Learn more" explainer (docs/specs/learn-more.md): its sections and privacy sheets, read from
// the one shared list frontend/src/lib/learn-more-topics.json (bundled into the app as
// `learn-more-topics.json`, never copied), the code links on the main branch and the texts the
// topics name. The view is apple/SocialHub/Sources/Features/LearnMore/LearnMoreView.swift.
//
// Web counterparts: frontend/src/lib/learn-more.ts (TOPICS, sourceUrl),
// frontend/src/lib/components/LearnMorePage.tsx (sourceLabel, the `lm`/`fp` key lookups)
import Foundation

/// One section and its privacy sheet (web `Topic`).
public struct LearnMoreTopic: Decodable, Hashable, Identifiable, Sendable {
    /// The sections in the order people meet them.
    public enum ID: String, CaseIterable, Decodable, Hashable, Sendable {
        case connect, remember, chats, posts, events, spaces, projects
    }

    /// A code link: a file or a folder (path ends in "/"), what it is, and its topic
    /// (`featurePrivacy.topic<Topic>`).
    public struct Source: Hashable, Sendable {
        /// Each kind has its own plain-words label (`featurePrivacy.see<Kind>`).
        public enum Kind: String, CaseIterable, Sendable { case code, app, table, doc, test, setup }
        public let kind: Kind
        public let path: String
        public let topic: String
        public var url: URL { LearnMoreTopics.sourceURL(path) }
    }

    public let id: ID
    /// The web `ProfileGlyph` name of the section icon (`LearnMoreGlyph.path`).
    public let glyph: String
    /// Settings group the sheet's "More privacy" row opens (`SettingsGroup` raw value), if any.
    public let setting: String?
    /// Cards of the full data list under "Technical details" (`featurePrivacy.data<Type>…`).
    public let dataTypes: [String]
    public let sources: [Source]
    /// Files the sheet's claims rest on (the web review check; not shown).
    public let depends: [String]

    private enum CodingKeys: String, CodingKey { case id, glyph, setting, dataTypes, sources, depends }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(ID.self, forKey: .id)
        glyph = try container.decode(String.self, forKey: .glyph)
        setting = try container.decodeIfPresent(String.self, forKey: .setting)
        dataTypes = try container.decode([String].self, forKey: .dataTypes)
        depends = try container.decodeIfPresent([String].self, forKey: .depends) ?? []
        // `[kind, path, topic]` rows, like the web's `sources.map(([kind, path, name]) => …)`.
        var sources: [Source] = []
        for row in try container.decode([[String]].self, forKey: .sources) {
            guard row.count == 3, let kind = Source.Kind(rawValue: row[0]) else {
                throw DecodingError.dataCorruptedError(forKey: .sources, in: container, debugDescription: "source row")
            }
            sources.append(Source(kind: kind, path: row[1], topic: row[2]))
        }
        self.sources = sources
    }

    /// The `data<Type>` key prefix of a data card (`privateProfile` → `dataPrivateProfile`).
    public static func dataKey(_ type: String) -> String {
        "data" + type.prefix(1).uppercased() + String(type.dropFirst())
    }
}

public enum LearnMoreTopics {
    /// Code links always open the current file on the main branch, never a line number or a commit
    /// (web `REPOSITORY`, `BRANCH`).
    public static let repository = "https://github.com/glowingkitty/socialhub"
    public static let branch = "main"
    /// The bundled copy of frontend/src/lib/learn-more-topics.json (apple/project.yml).
    public static let resource = "learn-more-topics"

    /// Web `sourceUrl`: `/tree/` for a folder (path ends in "/"), `/blob/` for a file.
    public static func sourceURL(_ path: String) -> URL {
        let folder = path.hasSuffix("/")
        let clean = folder ? String(path.dropLast()) : path
        let address = "\(repository)/\(folder ? "tree" : "blob")/\(branch)/\(clean)"
        return URL(string: address) ?? URL(fileURLWithPath: "/")
    }

    private struct File: Decodable { let topics: [LearnMoreTopic] }

    public static func decode(_ data: Data) throws -> [LearnMoreTopic] {
        try JSONDecoder().decode(File.self, from: data).topics
    }

    /// The sections from the app bundle (empty when the resource is missing).
    public static func bundled(_ bundle: Bundle = .main) -> [LearnMoreTopic] {
        guard let url = bundle.url(forResource: resource, withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [] }
        return (try? decode(data)) ?? []
    }
}

/// The texts of a topic, built from its id like the web's `lm(`${id}Title`)` / `fp(`${id}Process`)`,
/// through the typed accessors so the English text stays compiled in (Strings.generated.swift).
public enum LearnMoreText {
    public static func title(_ id: LearnMoreTopic.ID) -> String { text("learnMore.\(id.rawValue)Title") }
    public static func body(_ id: LearnMoreTopic.ID) -> String { text("learnMore.\(id.rawValue)Body") }
    public static func process(_ id: LearnMoreTopic.ID) -> String { text("featurePrivacy.\(id.rawValue)Process") }
    public static func who(_ id: LearnMoreTopic.ID) -> String { text("featurePrivacy.\(id.rawValue)Who") }
    public static func more(_ id: LearnMoreTopic.ID) -> String { text("featurePrivacy.\(id.rawValue)More") }
    public static func limit(_ id: LearnMoreTopic.ID) -> String { text("featurePrivacy.\(id.rawValue)Limit") }

    /// The sheet heading ("Privacy: Chat and call").
    public static func sheetTitle(_ id: LearnMoreTopic.ID) -> String { L10n.LearnMore.privacyOf(topic: title(id)) }

    /// Plain words for a code link ("See the app code for chats"; web `sourceLabel`).
    public static func sourceLabel(_ source: LearnMoreTopic.Source) -> String {
        let topic = text("featurePrivacy.topic\(source.topic)")
        switch source.kind {
        case .code: return L10n.FeaturePrivacy.seeCode(topic: topic)
        case .app: return L10n.FeaturePrivacy.seeApp(topic: topic)
        case .table: return L10n.FeaturePrivacy.seeTable(topic: topic)
        case .doc: return L10n.FeaturePrivacy.seeDoc(topic: topic)
        case .test: return L10n.FeaturePrivacy.seeTest(topic: topic)
        case .setup: return L10n.FeaturePrivacy.seeSetup(topic: topic)
        }
    }

    /// A card of the full data list: title, who can read it, where it's stored, what our server sees.
    public struct DataCard: Hashable, Sendable {
        public let title: String
        public let readers: String
        public let storage: String
        public let server: String
    }

    public static func dataCard(_ type: String) -> DataCard {
        let key = "featurePrivacy." + LearnMoreTopic.dataKey(type)
        return DataCard(title: text(key + "Title"), readers: text(key + "Who"), storage: text(key + "Where"), server: text(key + "Server"))
    }

    /// Every catalog key a topic needs (tests check them in English and German).
    public static func keys(for topic: LearnMoreTopic) -> [String] {
        let id = topic.id.rawValue
        let data = topic.dataTypes.flatMap { type in
            ["Title", "Who", "Where", "Server"].map { "featurePrivacy." + LearnMoreTopic.dataKey(type) + $0 }
        }
        return ["learnMore.\(id)Title", "learnMore.\(id)Body"] // i18n-ignore: catalog keys
            + ["Process", "Who", "More", "Limit"].map { "featurePrivacy.\(id)\($0)" }
            + topic.sources.map { "featurePrivacy.topic\($0.topic)" }
            + data
    }

    /// The text of a key built at run time; empty for a key the catalog doesn't have.
    public static func text(_ key: String) -> String { lookup(key) ?? "" }

    /// Catalog key → its typed accessor (texts without placeholders that topics can name).
    public static func lookup(_ key: String) -> String? {
        switch key {
        case "learnMore.connectTitle": return L10n.LearnMore.connectTitle
        case "learnMore.connectBody": return L10n.LearnMore.connectBody
        case "learnMore.rememberTitle": return L10n.LearnMore.rememberTitle
        case "learnMore.rememberBody": return L10n.LearnMore.rememberBody
        case "learnMore.chatsTitle": return L10n.LearnMore.chatsTitle
        case "learnMore.chatsBody": return L10n.LearnMore.chatsBody
        case "learnMore.postsTitle": return L10n.LearnMore.postsTitle
        case "learnMore.postsBody": return L10n.LearnMore.postsBody
        case "learnMore.eventsTitle": return L10n.LearnMore.eventsTitle
        case "learnMore.eventsBody": return L10n.LearnMore.eventsBody
        case "learnMore.spacesTitle": return L10n.LearnMore.spacesTitle
        case "learnMore.spacesBody": return L10n.LearnMore.spacesBody
        case "learnMore.projectsTitle": return L10n.LearnMore.projectsTitle
        case "learnMore.projectsBody": return L10n.LearnMore.projectsBody
        case "featurePrivacy.topicChats": return L10n.FeaturePrivacy.topicChats
        case "featurePrivacy.topicCalls": return L10n.FeaturePrivacy.topicCalls
        case "featurePrivacy.topicContacts": return L10n.FeaturePrivacy.topicContacts
        case "featurePrivacy.topicMet": return L10n.FeaturePrivacy.topicMet
        case "featurePrivacy.topicNotes": return L10n.FeaturePrivacy.topicNotes
        case "featurePrivacy.topicPrivatePhoto": return L10n.FeaturePrivacy.topicPrivatePhoto
        case "featurePrivacy.topicPrivateProfile": return L10n.FeaturePrivacy.topicPrivateProfile
        case "featurePrivacy.topicPublicProfile": return L10n.FeaturePrivacy.topicPublicProfile
        case "featurePrivacy.topicSeen": return L10n.FeaturePrivacy.topicSeen
        case "featurePrivacy.topicEvents": return L10n.FeaturePrivacy.topicEvents
        case "featurePrivacy.topicPosts": return L10n.FeaturePrivacy.topicPosts
        case "featurePrivacy.topicEmail": return L10n.FeaturePrivacy.topicEmail
        case "featurePrivacy.topicKeys": return L10n.FeaturePrivacy.topicKeys
        case "featurePrivacy.topicPush": return L10n.FeaturePrivacy.topicPush
        case "featurePrivacy.topicTech": return L10n.FeaturePrivacy.topicTech
        case "featurePrivacy.topicModeration": return L10n.FeaturePrivacy.topicModeration
        case "featurePrivacy.topicHiding": return L10n.FeaturePrivacy.topicHiding
        case "featurePrivacy.topicPlans": return L10n.FeaturePrivacy.topicPlans
        case "featurePrivacy.topicQr": return L10n.FeaturePrivacy.topicQr
        case "featurePrivacy.topicAppLock": return L10n.FeaturePrivacy.topicAppLock
        case "featurePrivacy.topicNearby": return L10n.FeaturePrivacy.topicNearby
        case "featurePrivacy.topicImport": return L10n.FeaturePrivacy.topicImport
        case "featurePrivacy.topicRequests": return L10n.FeaturePrivacy.topicRequests
        case "featurePrivacy.topicBlocking": return L10n.FeaturePrivacy.topicBlocking
        case "featurePrivacy.topicDiscovery": return L10n.FeaturePrivacy.topicDiscovery
        case "featurePrivacy.dataContactsTitle": return L10n.FeaturePrivacy.dataContactsTitle
        case "featurePrivacy.dataContactsWho": return L10n.FeaturePrivacy.dataContactsWho
        case "featurePrivacy.dataContactsWhere": return L10n.FeaturePrivacy.dataContactsWhere
        case "featurePrivacy.dataContactsServer": return L10n.FeaturePrivacy.dataContactsServer
        case "featurePrivacy.dataMetTitle": return L10n.FeaturePrivacy.dataMetTitle
        case "featurePrivacy.dataMetWho": return L10n.FeaturePrivacy.dataMetWho
        case "featurePrivacy.dataMetWhere": return L10n.FeaturePrivacy.dataMetWhere
        case "featurePrivacy.dataMetServer": return L10n.FeaturePrivacy.dataMetServer
        case "featurePrivacy.dataNotesTitle": return L10n.FeaturePrivacy.dataNotesTitle
        case "featurePrivacy.dataNotesWho": return L10n.FeaturePrivacy.dataNotesWho
        case "featurePrivacy.dataNotesWhere": return L10n.FeaturePrivacy.dataNotesWhere
        case "featurePrivacy.dataNotesServer": return L10n.FeaturePrivacy.dataNotesServer
        case "featurePrivacy.dataPrivatePhotoTitle": return L10n.FeaturePrivacy.dataPrivatePhotoTitle
        case "featurePrivacy.dataPrivatePhotoWho": return L10n.FeaturePrivacy.dataPrivatePhotoWho
        case "featurePrivacy.dataPrivatePhotoWhere": return L10n.FeaturePrivacy.dataPrivatePhotoWhere
        case "featurePrivacy.dataPrivatePhotoServer": return L10n.FeaturePrivacy.dataPrivatePhotoServer
        case "featurePrivacy.dataPrivateProfileTitle": return L10n.FeaturePrivacy.dataPrivateProfileTitle
        case "featurePrivacy.dataPrivateProfileWho": return L10n.FeaturePrivacy.dataPrivateProfileWho
        case "featurePrivacy.dataPrivateProfileWhere": return L10n.FeaturePrivacy.dataPrivateProfileWhere
        case "featurePrivacy.dataPrivateProfileServer": return L10n.FeaturePrivacy.dataPrivateProfileServer
        case "featurePrivacy.dataPublicProfileTitle": return L10n.FeaturePrivacy.dataPublicProfileTitle
        case "featurePrivacy.dataPublicProfileWho": return L10n.FeaturePrivacy.dataPublicProfileWho
        case "featurePrivacy.dataPublicProfileWhere": return L10n.FeaturePrivacy.dataPublicProfileWhere
        case "featurePrivacy.dataPublicProfileServer": return L10n.FeaturePrivacy.dataPublicProfileServer
        case "featurePrivacy.dataChatsTitle": return L10n.FeaturePrivacy.dataChatsTitle
        case "featurePrivacy.dataChatsWho": return L10n.FeaturePrivacy.dataChatsWho
        case "featurePrivacy.dataChatsWhere": return L10n.FeaturePrivacy.dataChatsWhere
        case "featurePrivacy.dataChatsServer": return L10n.FeaturePrivacy.dataChatsServer
        case "featurePrivacy.dataCallsTitle": return L10n.FeaturePrivacy.dataCallsTitle
        case "featurePrivacy.dataCallsWho": return L10n.FeaturePrivacy.dataCallsWho
        case "featurePrivacy.dataCallsWhere": return L10n.FeaturePrivacy.dataCallsWhere
        case "featurePrivacy.dataCallsServer": return L10n.FeaturePrivacy.dataCallsServer
        case "featurePrivacy.dataSeenTitle": return L10n.FeaturePrivacy.dataSeenTitle
        case "featurePrivacy.dataSeenWho": return L10n.FeaturePrivacy.dataSeenWho
        case "featurePrivacy.dataSeenWhere": return L10n.FeaturePrivacy.dataSeenWhere
        case "featurePrivacy.dataSeenServer": return L10n.FeaturePrivacy.dataSeenServer
        case "featurePrivacy.dataPostsTitle": return L10n.FeaturePrivacy.dataPostsTitle
        case "featurePrivacy.dataPostsWho": return L10n.FeaturePrivacy.dataPostsWho
        case "featurePrivacy.dataPostsWhere": return L10n.FeaturePrivacy.dataPostsWhere
        case "featurePrivacy.dataPostsServer": return L10n.FeaturePrivacy.dataPostsServer
        case "featurePrivacy.dataEventsTitle": return L10n.FeaturePrivacy.dataEventsTitle
        case "featurePrivacy.dataEventsWho": return L10n.FeaturePrivacy.dataEventsWho
        case "featurePrivacy.dataEventsWhere": return L10n.FeaturePrivacy.dataEventsWhere
        case "featurePrivacy.dataEventsServer": return L10n.FeaturePrivacy.dataEventsServer
        case "featurePrivacy.connectProcess": return L10n.FeaturePrivacy.connectProcess
        case "featurePrivacy.connectWho": return L10n.FeaturePrivacy.connectWho
        case "featurePrivacy.connectMore": return L10n.FeaturePrivacy.connectMore
        case "featurePrivacy.connectLimit": return L10n.FeaturePrivacy.connectLimit
        case "featurePrivacy.rememberProcess": return L10n.FeaturePrivacy.rememberProcess
        case "featurePrivacy.rememberWho": return L10n.FeaturePrivacy.rememberWho
        case "featurePrivacy.rememberMore": return L10n.FeaturePrivacy.rememberMore
        case "featurePrivacy.rememberLimit": return L10n.FeaturePrivacy.rememberLimit
        case "featurePrivacy.chatsProcess": return L10n.FeaturePrivacy.chatsProcess
        case "featurePrivacy.chatsWho": return L10n.FeaturePrivacy.chatsWho
        case "featurePrivacy.chatsMore": return L10n.FeaturePrivacy.chatsMore
        case "featurePrivacy.chatsLimit": return L10n.FeaturePrivacy.chatsLimit
        case "featurePrivacy.postsProcess": return L10n.FeaturePrivacy.postsProcess
        case "featurePrivacy.postsWho": return L10n.FeaturePrivacy.postsWho
        case "featurePrivacy.postsMore": return L10n.FeaturePrivacy.postsMore
        case "featurePrivacy.postsLimit": return L10n.FeaturePrivacy.postsLimit
        case "featurePrivacy.eventsProcess": return L10n.FeaturePrivacy.eventsProcess
        case "featurePrivacy.eventsWho": return L10n.FeaturePrivacy.eventsWho
        case "featurePrivacy.eventsMore": return L10n.FeaturePrivacy.eventsMore
        case "featurePrivacy.eventsLimit": return L10n.FeaturePrivacy.eventsLimit
        case "featurePrivacy.spacesProcess": return L10n.FeaturePrivacy.spacesProcess
        case "featurePrivacy.spacesWho": return L10n.FeaturePrivacy.spacesWho
        case "featurePrivacy.spacesMore": return L10n.FeaturePrivacy.spacesMore
        case "featurePrivacy.spacesLimit": return L10n.FeaturePrivacy.spacesLimit
        case "featurePrivacy.projectsProcess": return L10n.FeaturePrivacy.projectsProcess
        case "featurePrivacy.projectsWho": return L10n.FeaturePrivacy.projectsWho
        case "featurePrivacy.projectsMore": return L10n.FeaturePrivacy.projectsMore
        case "featurePrivacy.projectsLimit": return L10n.FeaturePrivacy.projectsLimit
        case "featurePrivacy.topicSpaces": return L10n.FeaturePrivacy.topicSpaces
        case "featurePrivacy.topicProjects": return L10n.FeaturePrivacy.topicProjects
        default: return nil
        }
    }
}

/// The explainer's 24-box stroke icons, the same drawings as the web's `ProfileGlyphs.tsx`
/// (circles written as two arcs): section icons by the topic's `glyph` name, and the sheet rows.
public enum LearnMoreGlyph {
    public static let process = path("server")
    public static let who = path("eye")
    public static let more = path("lock")
    public static let limit = path("alert")
    public static let technical = path("code")
    public static let privacy = path("lock")
    /// The top bar's info button (web AppShell `more-info`).
    public static let info = "M3 12a9 9 0 1 0 18 0a9 9 0 1 0-18 0M12 11v5.5M12 7.6h.01"

    public static func path(_ name: String) -> String {
        switch name {
        case "qr": return "M4 4h6v6H4ZM14 4h6v6h-6ZM4 14h6v6H4ZM14 14h3v3h-3ZM20 14v3M14 20h3M20 20h.01"
        case "met": return "M12 20s-7-4.4-7-10a4 4 0 0 1 7-2.5A4 4 0 0 1 19 10c0 5.6-7 10-7 10Z"
        case "chat": return "M4 5h16v11H9l-5 4Z"
        case "posts": return "M4 5h16v14H4ZM4 15l4-4 4 4 3-3 5 5M7.7 9.5a1.3 1.3 0 1 0 2.6 0a1.3 1.3 0 1 0-2.6 0"
        case "events": return "M4 6h16v14H4ZM4 10h16M8 3v5M16 3v5"
        case "community":
            return "M9 7a3 3 0 1 0 6 0a3 3 0 1 0-6 0M3.3 10a2.2 2.2 0 1 0 4.4 0a2.2 2.2 0 1 0-4.4 0"
                + "M16.3 10a2.2 2.2 0 1 0 4.4 0a2.2 2.2 0 1 0-4.4 0M6.5 20c.4-3.4 2.6-5.2 5.5-5.2s5.1 1.8 5.5 5.2"
                + "M2.5 17c.3-2 1.5-3.2 3-3.4M21.5 17c-.3-2-1.5-3.2-3-3.4"
        case "projects": return "M3 8h18v12H3ZM9 8V5h6v3M3 13h18"
        case "server": return "M4 4h16v7H4ZM4 13h16v7H4ZM8 7.5h.01M8 16.5h.01"
        case "eye": return "M2 12s3.6-7 10-7 10 7 10 7-3.6 7-10 7S2 12 2 12ZM9 12a3 3 0 1 0 6 0a3 3 0 1 0-6 0"
        case "lock": return "M5 11h14v10H5ZM8 11V8a4 4 0 0 1 8 0v3M12 15v2"
        case "alert": return "M12 3 2 20h20ZM12 10v4M12 17h.01"
        case "code": return "M8 7l-5 5 5 5M16 7l5 5-5 5M14 4l-4 16"
        default: return ""
        }
    }
}
