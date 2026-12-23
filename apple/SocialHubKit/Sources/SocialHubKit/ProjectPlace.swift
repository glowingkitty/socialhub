// The place of a project (owner, 23 Dec 2026): a space or an event (a hackathon) picked by hand,
// one named with "@" in the description (suggested automatically, an event before a space,
// removable, and a removal sticks), or a place typed as text. Web counterpart:
// frontend/src/lib/project-place.ts. Privacy: the link is part of the project body, sealed for met
// and close-friends projects (privacy-architecture.md PA-34).
import Foundation

public struct ProjectPlace: Hashable, Sendable {
    /// The linked space or event, picked by hand or taken from the description.
    public private(set) var linked: ChatMention?
    /// True when the person chose the place (or typed one) themselves.
    public private(set) var byHand = false
    /// A place typed as text instead of a space or event.
    public private(set) var text = ""
    /// Spaces and events the person removed (`ChatMention.key`): never suggested again.
    public private(set) var dismissed: Set<String> = []

    public init() {}

    /// An existing project: what was saved stays as it is. Spaces and events named in its
    /// description but not saved as the place were removed before, so they aren't suggested again.
    public init(body: ProjectBody?) {
        if let saved = body?.event ?? body?.space {
            let kind: ChatMention.Kind = body?.event != nil ? .event : .space
            let named = body?.mentions?.first { $0.kind == kind && $0.id == saved.id }
            linked = named?.mention ?? ChatMention(kind: kind, id: saved.id, name: saved.name ?? "")
            byHand = true
        } else if let location = body?.location, !location.isEmpty {
            text = location
            byHand = true
        }
        for mention in (body?.mentions ?? []).map(\.mention) where Self.isPlace(mention) && mention.key != linked?.key {
            dismissed.insert(mention.key)
        }
    }

    static func isPlace(_ mention: ChatMention) -> Bool { mention.kind == .space || mention.kind == .event }

    /// The linked space (nil when it is an event or text).
    public var space: ChatMention? { linked?.kind == .space ? linked : nil }
    public var event: ChatMention? { linked?.kind == .event ? linked : nil }
    public var isEmpty: Bool { linked == nil && text.isEmpty }

    /// The description changed: the first event named in it, else the first space, becomes the
    /// place, unless the person chose one by hand or removed it before. A suggestion whose mention
    /// left the text goes too.
    public mutating func follow(_ mentions: [ChatMention]) {
        guard !byHand else { return }
        let open = mentions.filter { Self.isPlace($0) && !dismissed.contains($0.key) }
        linked = open.first { $0.kind == .event } ?? open.first { $0.kind == .space }
    }

    public mutating func pick(_ mention: ChatMention) {
        guard Self.isPlace(mention) else { return }
        linked = mention; text = ""; byHand = true
        dismissed.remove(mention.key)
    }

    public mutating func pickText(_ value: String) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return remove() }
        linked = nil; text = String(trimmed.prefix(300)); byHand = true
    }

    /// The X on the card. A space or event taken from the description is not suggested again.
    public mutating func remove() {
        if let linked { dismissed.insert(linked.key) }
        linked = nil; text = ""; byHand = false
    }

    /// The fields this writes into the project body. A non-public event's name stays out: readers
    /// who can't open the event must learn nothing from the link (PA-34); devices that can, look the
    /// event up themselves.
    public func body(privateEvent: Bool = false) -> (space: ProjectSpace?, event: ProjectSpace?, location: String?) {
        let named = !(privateEvent && linked?.kind == .event)
        let ref = linked.map { ProjectSpace(id: $0.id, name: $0.name.isEmpty || !named ? nil : $0.name) }
        return (linked?.kind == .space ? ref : nil, linked?.kind == .event ? ref : nil, text.isEmpty ? nil : text)
    }
}

extension ProjectPlace {
    /// The project page's place card: the saved space or event, with details from its mention.
    /// An event this device can open is shown as it knows it (`resolve`); a private event it can't
    /// open is not shown at all, not even its id.
    public static func linked(_ project: Project, resolve: (String) -> ChatMention? = { _ in nil }) -> ChatMention? {
        guard let linked = ProjectPlace(body: project.body).linked else { return nil }
        if linked.kind == .event {
            if let known = resolve(linked.id) { return known }
            return project.body?.event?.name == nil ? nil : linked
        }
        return linked
    }

    /// The project page's line under the title: the date, and a place typed as text (a linked
    /// space or event has its own card).
    public static func infoLine(_ project: Project) -> String {
        let linked = project.body?.space != nil || project.body?.event != nil
        return ChatMentions.detail(ChatMention(kind: .project, id: project.id, name: project.title,
                                               startsAt: project.body?.startsAt, area: linked ? nil : project.body?.location))
    }
}

public enum ProjectsAt {
    /// A space or event page's Projects section: public projects the server listed for it plus the
    /// projects this device already holds and can read (met, close friends) whose sealed body links
    /// them here. Never asks the server about non-public projects of a place (PA-34).
    public static func list(_ place: ChatMention.Kind, id: String, listed: [Project], known: [Project]) -> [Project] {
        var seen = Set<String>()
        var out: [Project] = []
        for project in listed + known where !seen.contains(project.id) {
            let ref = place == .event ? project.body?.event : place == .space ? project.body?.space : nil
            guard ref?.id == id else { continue }
            seen.insert(project.id)
            out.append(project)
        }
        return out
    }
}

public enum ProjectsAtSpace {
    public static func list(spaceId: String, listed: [Project], known: [Project]) -> [Project] {
        ProjectsAt.list(.space, id: spaceId, listed: listed, known: known)
    }
}
