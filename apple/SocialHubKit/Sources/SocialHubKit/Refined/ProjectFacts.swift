// What the refined design's card and page of a project say, and which sections the page has.
// Web counterparts: frontend/src/lib/project-look.ts, frontend/src/lib/components/ProjectCard.tsx, ProjectOpen.tsx
import Foundation

public enum ProjectSection: String, CaseIterable, Sendable {
    case posts, about, events

    public var title: String {
        switch self {
        case .posts: L10n.Common.posts
        case .about: L10n.Events.projectAbout
        case .events: L10n.Common.events
        }
    }

    public var icon: LucideIcon {
        switch self {
        case .posts: .layoutGrid
        case .about: .sparkles
        case .events: .calendar
        }
    }

    public static func of(events: Bool) -> [ProjectSection] {
        allCases.filter { $0 != .events || events }
    }
}

public enum ProjectFacts {
    /// Who makes it: its members, else whoever made it.
    public static func peopleIds(_ project: Project) -> [String] {
        if !project.memberIds.isEmpty { return project.memberIds }
        if project.own == true { return ["me"] }
        return [project.ownerId].compactMap { $0 }
    }

    /// "Lena" or "Lena +2".
    public static func people(_ names: [String]) -> String {
        guard let first = names.first else { return "" }
        let name = Gatherings.firstName(first)
        return names.count > 1 ? "\(name) +\(names.count - 1)" : name // i18n-ignore: name and number
    }

    /// Its date and place, where it has any.
    public static func detail(_ project: Project) -> String? {
        guard project.body?.startsAt != nil || project.body?.location != nil else { return nil }
        return ChatMentions.detail(ChatMentions.mention(project))
    }

    /// The card's line under the title.
    public static func meta(_ project: Project) -> String? {
        detail(project) ?? (project.description.isEmpty ? nil : project.description)
    }

    /// Everything the card shows, for VoiceOver.
    public static func spoken(_ project: Project, names: [String]) -> String {
        let parts: [String?] = [L10n.Events.viewProject(title: project.title), meta(project), people(names), project.audience.map(ItemCopy.badge)]
        return parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    /// A link's name with its site below it, or only the site.
    public static func link(_ link: ItemLink) -> (title: String, site: String?) {
        let site = ItemLinks.host(link.url) ?? link.url
        guard let label = link.label, !label.isEmpty else { return (site, nil) }
        return (label, site)
    }
}
