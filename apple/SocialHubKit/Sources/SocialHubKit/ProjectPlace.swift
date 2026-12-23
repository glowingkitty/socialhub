// The place of a project (owner, 23 Dec 2026): a space picked by hand, a space named with "@" in
// the description (suggested automatically, removable, and a removal sticks), or a place typed as
// text. Web counterpart: frontend/src/lib/project-place.ts. Privacy: the space is part of the
// project body, sealed for met and close-friends projects (privacy-architecture.md PA-34).
import Foundation

public struct ProjectPlace: Hashable, Sendable {
    /// The linked space, picked by hand or taken from the description.
    public private(set) var space: ChatMention?
    /// True when the person chose the space (or typed a place) themselves.
    public private(set) var byHand = false
    /// A place typed as text instead of a space.
    public private(set) var text = ""
    /// Spaces the person removed: never suggested again from the description.
    public private(set) var dismissed: Set<String> = []

    public init() {}

    /// An existing project: what was saved stays as it is. Spaces named in its description but not
    /// saved as the place were removed before (or never wanted), so they aren't suggested again.
    public init(body: ProjectBody?) {
        if let saved = body?.space {
            let named = body?.mentions?.first { $0.kind == .space && $0.id == saved.id }
            space = named?.mention ?? ChatMention(kind: .space, id: saved.id, name: saved.name ?? "")
            byHand = true
        } else if let location = body?.location, !location.isEmpty {
            text = location
            byHand = true
        }
        for mention in body?.mentions ?? [] where mention.kind == .space && mention.id != space?.id {
            dismissed.insert(mention.id)
        }
    }

    public var isEmpty: Bool { space == nil && text.isEmpty }

    /// The description changed: the first space named in it becomes the place, unless the person
    /// chose one by hand or removed that space before. A suggestion whose mention left the text
    /// goes too.
    public mutating func follow(_ mentions: [ChatMention]) {
        guard !byHand else { return }
        let named = mentions.first { $0.kind == .space && !dismissed.contains($0.id) }
        space = named
    }

    public mutating func pick(_ mention: ChatMention) {
        space = mention; text = ""; byHand = true
        dismissed.remove(mention.id)
    }

    public mutating func pickText(_ value: String) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return remove() }
        space = nil; text = String(trimmed.prefix(300)); byHand = true
    }

    /// The X on the card. A space taken from the description is not suggested again.
    public mutating func remove() {
        if let space { dismissed.insert(space.id) }
        space = nil; text = ""; byHand = false
    }

    /// The fields this writes into the project body.
    public var body: (space: ProjectSpace?, location: String?) {
        (space.map { ProjectSpace(id: $0.id, name: $0.name.isEmpty ? nil : $0.name) }, text.isEmpty ? nil : text)
    }
}

extension ProjectPlace {
    /// The project page's space card: the saved space, with the area from its mention snapshot.
    public static func linkedSpace(_ project: Project) -> ChatMention? {
        guard let space = project.body?.space else { return nil }
        let named = project.body?.mentions?.first { $0.kind == .space && $0.id == space.id }?.mention
        return named ?? ChatMention(kind: .space, id: space.id, name: space.name ?? "")
    }

    /// The project page's line under the title: the date, and a place typed as text (a linked
    /// space has its own card).
    public static func infoLine(_ project: Project) -> String {
        let area = project.body?.space == nil ? project.body?.location : nil
        return ChatMentions.detail(ChatMention(kind: .project, id: project.id, name: project.title,
                                               startsAt: project.body?.startsAt, area: area))
    }
}

public enum ProjectsAtSpace {
    /// The space page's Projects section: public projects the server listed for this space plus
    /// the projects this device already holds and can read (met, close friends) whose sealed body
    /// links them here. Never asks the server about non-public projects of a space (PA-34).
    public static func list(spaceId: String, listed: [Project], known: [Project]) -> [Project] {
        var seen = Set<String>()
        var out: [Project] = []
        for project in listed + known where !seen.contains(project.id) && project.body?.space?.id == spaceId {
            seen.insert(project.id)
            out.append(project)
        }
        return out
    }
}
