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
        ("happiest_when", "I’m happiest when…"),
        ("ask_me_about", "Ask me about…"),
        ("project_i_care_about", "A project I care about…"),
        ("find_me_at", "You’ll find me at…"),
        ("learning_lately", "Lately I’ve been learning…"),
        ("ideal_sunday", "My ideal Sunday…"),
        ("lets_meet_for", "Let’s meet for…"),
        ("i_could_teach_you", "I could teach you…"),
        ("teach_me", "I’d love someone to teach me…"),
        ("favourite_spot", "My favourite spot in town…"),
        ("good_conversation", "A good conversation for me is…"),
        ("friends_would_say", "My friends would say I’m…"),
        ("looking_for_people", "I’m looking for people who…"),
        ("small_joy", "A small thing that makes my day…"),
        ("last_great_event", "The last great event I went to…"),
        ("always_up_for", "I’m always up for…"),
        ("want_to_try", "Something I’ve never tried but want to…"),
        ("cook_for_you", "What I’d cook for you…"),
        ("keep_recommending", "A book, film or album I keep recommending…"),
        ("where_i_grew_up", "Where I grew up…"),
        ("unexpected_skill", "A skill people don’t expect from me…"),
        ("cause_i_give_time", "A cause I give my time to…"),
        ("best_time_of_day", "My best time of day…"),
        ("trip_id_love", "A trip I’d love to take…"),
        ("ask_me_for_help", "You can ask me for help with…"),
        ("first_meetup", "For a first meet-up I suggest…"),
        ("get_along_if", "I know we’ll get along if…"),
        ("proud_of", "Something I’m proud of…"),
        ("changed_my_mind", "I recently changed my mind about…"),
        ("my_neighbourhood", "In my neighbourhood I love…"),
        ("current_obsession", "My current obsession…"),
        ("in_a_group", "In a group I’m usually the one who…"),
        ("starting_soon", "Something I’m starting soon…"),
        ("perfect_evening", "My perfect evening…"),
        ("say_hi_and", "If you see me around, say hi and…"),
        ("made_with_hands", "Something I made with my own hands…"),
    ].map { StoryPrompt(id: $0.0, text: $0.1) }

    public static func promptText(_ id: String) -> String? {
        prompts.first { $0.id == id }?.text
    }

    /// A new item id: 12 characters of `[a-z0-9]`.
    public static func newId() -> String {
        let alphabet = Array("abcdefghijklmnopqrstuvwxyz0123456789")
        return String((0..<12).map { _ in alphabet.randomElement()! })
    }

    // MARK: Wording (web OwnStory.tsx)

    public static let heading = "My story"
    public static let hint = "A few cards about you: answer a prompt, link a project or show some of your photos. Drag to put them in order."
    public static let addPrompt = "+ Prompt"
    public static let addProject = "+ Project"
    public static let addPhotos = "+ Photos"
    public static let pickPrompt = "Pick a starting phrase"
    public static let whoCanSee = "Who can see this"
    public static let projectLabel = "A project I’m part of"
    public static func full() -> String { "Your story has \(maxItems) items, the most it can hold." }
    public static func visibilityHint(_ visibility: StoryVisibility, prompt: Bool) -> String {
        switch visibility {
        case .met: "End-to-end encrypted. Only people you’ve met can see it."
        case .everyone: prompt ? "On your public profile. Checked against the community guidelines before it’s saved."
                               : "On your public profile. Only public projects and posts can be shown to everyone."
        }
    }
    public static func formHeading(_ kind: String, editing: Bool) -> String {
        if editing { return "Edit" }
        return kind == "prompt" ? "Add a prompt" : kind == "project" ? "Link a project" : "Add photos"
    }
    public static let noProjects = "You aren’t part of any project yet. Create one in the Projects tab."
    public static let noPhotos = "Post a photo first, then pick it here."
    public static let projectGone = "This project isn’t available any more."
    public static let photosGone = "These photos aren’t available any more."
    public static func photosPicked(_ count: Int) -> String { "Pick up to \(photosMax) of your photo posts (\(count)/\(photosMax))" }

    /// The accessibility title of an item (web OwnStory `itemTitle`): "Move up <title>", …
    public static func title(_ item: StoryItem, projectTitle: String?) -> String {
        switch item.content {
        case let .prompt(prompt, _): promptText(prompt) ?? ""
        case .project: "Project \(projectTitle ?? "")".trimmingCharacters(in: .whitespaces)
        case let .photos(posts): "\(posts.count) \(posts.count == 1 ? "photo" : "photos")"
        }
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
