// The About me story (owner request, 5 Dec 2026; docs/specs/private-profile.md "About me story"):
// prompt cards, a linked project and highlighted photos in one free order.
//
// Every item is for "People you've met" (default; the end-to-end encrypted private profile's
// `story`, sealed by the core) or for "Everyone" (the public profile's `story`, each answer
// checked against the community guidelines by the server). The public list is stored in order; a
// private item stores `after`, the id of the public item it follows (none: at the start), so the
// public list never shows gaps. The owner and connections see both merged; everyone else the
// public list. Projects and photos are ids only; each viewer resolves them through the normal
// access path, so only what that viewer may see appears.
//
// Web counterparts: frontend/src/lib/about-story.ts (mergeStory, splitStory, moveStoryItem),
// frontend/src/lib/story-prompts.json (the catalog; AboutStoryTests compares it),
// frontend/src/lib/components/OwnStory.tsx (wording, saveStory), StoryView.tsx
import Foundation

public enum StoryVisibility: String, Codable, Hashable, Sendable {
    case met
    case everyone = "public"
}

public enum StoryContent: Hashable, Sendable {
    case prompt(prompt: String, answer: String)
    case project(String)
    case photos([String])

    public var kind: String {
        switch self {
        case .prompt: "prompt"
        case .project: "project"
        case .photos: "photos"
        }
    }
}

/// One item in the owner's single order. `after`: a stored private item's anchor (the public
/// item it follows), only while merging.
public struct StoryItem: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var visibility: StoryVisibility
    public var content: StoryContent
    public var after: String? = nil

    public init(id: String = AboutStory.newId(), visibility: StoryVisibility = .met, content: StoryContent) {
        self.id = id; self.visibility = visibility; self.content = content
    }

    /// Stored items from the server or the private profile, skipping unknown shapes.
    public static func list(_ json: JSONValue?, visibility: StoryVisibility) -> [StoryItem] {
        (json?.array ?? []).compactMap { StoryItem(wire: $0, visibility: visibility) }
    }

    public init(from decoder: Decoder) throws {
        let json = try JSONValue(from: decoder)
        let visibility = json["visibility"].string.flatMap(StoryVisibility.init(rawValue:)) ?? .met
        guard let item = StoryItem(wire: json, visibility: visibility) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "story item"))
        }
        self = item
    }

    public func encode(to encoder: Encoder) throws {
        var json = wire(after: after)
        if case var .object(object) = json {
            object["visibility"] = .string(visibility.rawValue)
            json = .object(object)
        }
        try json.encode(to: encoder)
    }

    /// The stored shape (`after` only for private items).
    func wire(after: String?) -> JSONValue {
        var object: [String: JSONValue] = ["id": .string(id), "kind": .string(content.kind)]
        switch content {
        case let .prompt(prompt, answer):
            object["prompt"] = .string(prompt); object["answer"] = .string(answer)
        case let .project(project):
            object["project"] = .string(project)
        case let .photos(posts):
            object["posts"] = .array(posts.map(JSONValue.string))
        }
        if let after { object["after"] = .string(after) }
        return .object(object)
    }

    /// One stored item; nil for an unknown shape (or a prompt this app doesn't know).
    init?(wire: JSONValue, visibility: StoryVisibility) {
        guard let id = wire["id"].string else { return nil }
        switch wire["kind"].string {
        case "prompt":
            guard let prompt = wire["prompt"].string, let answer = wire["answer"].string,
                  AboutStory.promptText(prompt) != nil else { return nil }
            content = .prompt(prompt: prompt, answer: answer)
        case "project":
            guard let project = wire["project"].string else { return nil }
            content = .project(project)
        case "photos":
            guard let posts = wire["posts"].array?.compactMap(\.string), !posts.isEmpty else { return nil }
            content = .photos(posts)
        default:
            return nil
        }
        self.id = id
        self.visibility = visibility
        after = visibility == .met ? wire["after"].string : nil
    }
}

public struct StoryPrompt: Hashable, Sendable {
    public let id: String
    public let text: String
}

public enum AboutStory {
    /// Items in the whole story; characters per answer; posts per photo item (server and core agree).
    public static let maxItems = 12
    public static let answerMax = 250
    public static let photosMax = 6

    /// The curated prompts (web `story-prompts.json`, same order; never rename an id).
    public static let prompts: [StoryPrompt] = [
        ("happiest_when", "I’m happiest when…"), // i18n-ignore: English source (story.prompt<Id>)
        ("ask_me_about", "Ask me about…"), // i18n-ignore: English source (story.prompt<Id>)
        ("project_i_care_about", "A project I care about…"), // i18n-ignore: English source (story.prompt<Id>)
        ("find_me_at", "You’ll find me at…"), // i18n-ignore: English source (story.prompt<Id>)
        ("learning_lately", "Lately I’ve been learning…"), // i18n-ignore: English source (story.prompt<Id>)
        ("ideal_sunday", "My ideal Sunday…"), // i18n-ignore: English source (story.prompt<Id>)
        ("lets_meet_for", "Let’s meet for…"), // i18n-ignore: English source (story.prompt<Id>)
        ("i_could_teach_you", "I could teach you…"), // i18n-ignore: English source (story.prompt<Id>)
        ("teach_me", "I’d love someone to teach me…"), // i18n-ignore: English source (story.prompt<Id>)
        ("favourite_spot", "My favourite spot in town…"), // i18n-ignore: English source (story.prompt<Id>)
        ("good_conversation", "A good conversation for me is…"), // i18n-ignore: English source (story.prompt<Id>)
        ("friends_would_say", "My friends would say I’m…"), // i18n-ignore: English source (story.prompt<Id>)
        ("looking_for_people", "I’m looking for people who…"), // i18n-ignore: English source (story.prompt<Id>)
        ("small_joy", "A small thing that makes my day…"), // i18n-ignore: English source (story.prompt<Id>)
        ("last_great_event", "The last great event I went to…"), // i18n-ignore: English source (story.prompt<Id>)
        ("always_up_for", "I’m always up for…"), // i18n-ignore: English source (story.prompt<Id>)
        ("want_to_try", "Something I’ve never tried but want to…"), // i18n-ignore: English source (story.prompt<Id>)
        ("cook_for_you", "What I’d cook for you…"), // i18n-ignore: English source (story.prompt<Id>)
        ("keep_recommending", "A book, film or album I keep recommending…"), // i18n-ignore: English source (story.prompt<Id>)
        ("where_i_grew_up", "Where I grew up…"), // i18n-ignore: English source (story.prompt<Id>)
        ("unexpected_skill", "A skill people don’t expect from me…"), // i18n-ignore: English source (story.prompt<Id>)
        ("cause_i_give_time", "A cause I give my time to…"), // i18n-ignore: English source (story.prompt<Id>)
        ("best_time_of_day", "My best time of day…"), // i18n-ignore: English source (story.prompt<Id>)
        ("trip_id_love", "A trip I’d love to take…"), // i18n-ignore: English source (story.prompt<Id>)
        ("ask_me_for_help", "You can ask me for help with…"), // i18n-ignore: English source (story.prompt<Id>)
        ("first_meetup", "For a first meet-up I suggest…"), // i18n-ignore: English source (story.prompt<Id>)
        ("get_along_if", "I know we’ll get along if…"), // i18n-ignore: English source (story.prompt<Id>)
        ("proud_of", "Something I’m proud of…"), // i18n-ignore: English source (story.prompt<Id>)
        ("changed_my_mind", "I recently changed my mind about…"), // i18n-ignore: English source (story.prompt<Id>)
        ("my_neighbourhood", "In my neighbourhood I love…"), // i18n-ignore: English source (story.prompt<Id>)
        ("current_obsession", "My current obsession…"), // i18n-ignore: English source (story.prompt<Id>)
        ("in_a_group", "In a group I’m usually the one who…"), // i18n-ignore: English source (story.prompt<Id>)
        ("starting_soon", "Something I’m starting soon…"), // i18n-ignore: English source (story.prompt<Id>)
        ("perfect_evening", "My perfect evening…"), // i18n-ignore: English source (story.prompt<Id>)
        ("say_hi_and", "If you see me around, say hi and…"), // i18n-ignore: English source (story.prompt<Id>)
        ("made_with_hands", "Something I made with my own hands…"), // i18n-ignore: English source (story.prompt<Id>)
    ].map { StoryPrompt(id: $0.0, text: $0.1) }

    /// The message key of a prompt (`story.prompt<Id>`, web `promptMessageKey`).
    public static func promptMessageKey(_ id: String) -> String {
        "story.prompt" + id.split(separator: "_").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined()
    }

    /// A prompt in the UI language; the English above is the source and the fallback.
    public static func promptText(_ id: String) -> String? {
        prompts.first { $0.id == id }.map { L10n.string(promptMessageKey($0.id), $0.text) }
    }

    /// A new item id: 12 characters of `[a-z0-9]`.
    public static func newId() -> String {
        let alphabet = Array("abcdefghijklmnopqrstuvwxyz0123456789")
        return String((0..<12).map { _ in alphabet.randomElement()! })
    }

    // MARK: Wording (web OwnStory.tsx)

    public static var heading: String { L10n.Story.storyHeading }
    public static var hint: String { L10n.Story.storyHint }
    public static var addPrompt: String { L10n.Story.addPrompt }
    public static var addProject: String { L10n.Story.addProject }
    public static var addPhotos: String { L10n.Story.addPhotos }
    public static var pickPrompt: String { L10n.Story.pickPrompt }
    public static var whoCanSee: String { L10n.Story.whoCanSee }
    public static var projectLabel: String { L10n.Story.projectLabel }
    public static func full() -> String { L10n.Story.storyFull(count: maxItems) }
    public static func visibilityHint(_ visibility: StoryVisibility, prompt: Bool) -> String {
        switch visibility {
        case .met: L10n.Story.visibilityMet
        case .everyone: prompt ? L10n.Story.visibilityPublicPrompt : L10n.Story.visibilityPublicOther
        }
    }
    public static func formHeading(_ kind: String, editing: Bool) -> String {
        if editing { return L10n.Common.edit }
        return kind == "prompt" ? L10n.Story.formAddPrompt : kind == "project" ? L10n.Story.formLinkProject : L10n.Story.formAddPhotos
    }
    public static var noProjects: String { L10n.Story.noProjects }
    public static var noPhotos: String { L10n.Story.noPhotos }
    public static var projectGone: String { L10n.Story.projectGone }
    public static var photosGone: String { L10n.Story.photosGone }
    public static func photosPicked(_ count: Int) -> String { L10n.Story.photosPick(max: photosMax, count: count) }

    /// The accessibility title of an item (web OwnStory `itemTitle`): "Move up <title>", …
    public static func title(_ item: StoryItem, projectTitle: String?) -> String {
        switch item.content {
        case let .prompt(prompt, _): promptText(prompt) ?? ""
        case .project: projectItemTitle(projectTitle?.trimmingCharacters(in: .whitespaces) ?? "")
        case let .photos(posts): L10n.Story.itemPhotos(count: posts.count)
        }
    }

    static func projectItemTitle(_ title: String) -> String {
        title.isEmpty ? L10n.Story.itemProjectUntitled : L10n.Story.itemProject(title: title)
    }

    // MARK: Order

    /// The owner's order → the public list (in order) and the private list (anchored).
    public static func split(_ items: [StoryItem]) -> (public: [JSONValue], private: [JSONValue]) {
        var pub: [JSONValue] = []
        var priv: [JSONValue] = []
        var anchor: String?
        for item in items {
            if item.visibility == .everyone {
                pub.append(item.wire(after: nil))
                anchor = item.id
            } else {
                priv.append(item.wire(after: anchor))
            }
        }
        return (pub, priv)
    }

    /// The single order from both lists: private items without an anchor first, then each public
    /// item followed by the private items anchored to it; a private item whose anchor is gone (or
    /// that this viewer can't see) goes to the end.
    public static func merge(public pub: [StoryItem], private priv: [StoryItem]) -> [StoryItem] {
        let ids = Set(pub.map(\.id))
        var seen = Set<String>()
        var out: [StoryItem] = []
        func add(_ item: StoryItem) {
            guard seen.insert(item.id).inserted else { return }
            var shown = item
            shown.after = nil
            out.append(shown)
        }
        priv.filter { $0.after == nil }.forEach(add)
        for item in pub {
            add(item)
            priv.filter { $0.after == item.id }.forEach(add)
        }
        priv.filter { $0.after.map { !ids.contains($0) } ?? false }.forEach(add)
        return Array(out.prefix(maxItems))
    }

    public static func merge(public publicItems: JSONValue?, private privateItems: JSONValue?) -> [StoryItem] {
        merge(public: StoryItem.list(publicItems, visibility: .everyone), private: StoryItem.list(privateItems, visibility: .met))
    }

    /// Move one item from `from` to `to` (both indexes in the current list).
    public static func move(_ items: [StoryItem], from: Int, to: Int) -> [StoryItem] {
        guard from != to, items.indices.contains(from), items.indices.contains(to) else { return items }
        var next = items
        let moved = next.remove(at: from)
        next.insert(moved, at: to)
        return next
    }

    /// The private profile with a new private story (empty clears it); everything else kept.
    public static func withStory(_ shared: JSONValue, _ items: [JSONValue]) -> JSONValue {
        var object = shared.object ?? [:]
        object["story"] = items.isEmpty ? .null : .array(items)
        return .object(object)
    }

    /// Where a drag ends: the number of other rows whose middle is above the dragged row's middle
    /// (web OwnStory `onPointerMove`).
    public static func dropIndex(mids: [Double], from: Int, offset: Double) -> Int {
        guard mids.indices.contains(from) else { return from }
        let centre = mids[from] + offset
        return mids.enumerated().filter { $0.offset != from && $0.element < centre }.count
    }
}

/// Saving a new order through the own profile's store: the public list and/or the private list,
/// whichever changed (public first; web OwnStory `saveStory`).
public enum OwnStoryStore {
    @MainActor
    public static func save(_ store: OwnProfileStore, next: [StoryItem], before: [StoryItem]) async throws -> OwnPublicProfile? {
        let a = AboutStory.split(next)
        let b = AboutStory.split(before)
        var saved: OwnPublicProfile?
        if a.public != b.public {
            saved = try await store.updatePublic(.story(a.public))
        }
        if a.private != b.private {
            let list = a.private
            _ = try await store.updateShared { AboutStory.withStory($0, list) }
        }
        return saved
    }
}
