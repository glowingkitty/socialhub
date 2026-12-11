// Space and event mentions in chats (docs/specs/chat-mentions.md): the "@" picker above the
// composer, the compact card in bubbles and drafts, and the inline "@Name" text.
//
// Web counterparts: frontend/src/lib/components/MentionPicker.tsx, MentionPicker.css,
// MentionCard.tsx, MentionCard.css, MentionIcon.tsx, MessageBubble.tsx (mention runs).
import SwiftUI
import SocialHubKit

/// The project rocket from the web's MentionIcon.
struct ProjectRocketGlyph: View {
    var size: CGFloat = 20

    var body: some View {
        StrokeGlyph(path: "M12 16l-4-4c3-6 7-8 12-8 0 5-2 9-8 12ZM9 11H5l-2 4h5m5 0v5l-4 1v-5m-4 2-2 3M16 9c0 1.33-2 1.33-2 0s2-1.33 2 0Z",
                    size: size)
    }
}

/// Community, event and project marks, like the web's MentionIcon.
struct MentionMark: View {
    @Environment(\.theme) private var theme
    let kind: ChatMention.Kind
    var size: CGFloat = 33.6

    var body: some View {
        Group {
            if kind == .project {
                ProjectRocketGlyph(size: size * 0.5)
            } else {
                Image(systemName: kind == .space ? "house" : "calendar")
                    .font(.system(size: size * 0.5, weight: .medium))
            }
        }
            .foregroundStyle(kind == .space ? theme.accent : theme.ink)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.26, style: .continuous).fill(theme.surfaceStrong))
            .accessibilityHidden(true)
    }
}

/// The list above the composer: Spaces and Events, yours first; tap or Enter/Tab picks.
struct MentionPicker: View {
    @Environment(\.theme) private var theme
    let query: String
    let spaces: [ChatMentionCandidate]
    let events: [ChatMentionCandidate]
    /// Index into spaces + events of the highlighted row (hardware keyboards).
    let active: Int
    let onPick: (ChatMentionCandidate) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                if spaces.isEmpty && events.isEmpty {
                    let trimmed = query.trimmingCharacters(in: .whitespaces)
                    Text(trimmed.isEmpty ? "No communities, events or projects yet" : "No communities, events or projects match “\(trimmed)”")
                        .font(.lexend(13.6)).foregroundStyle(theme.muted)
                        .padding(9.6)
                        .accessibilityIdentifier("mention-empty")
                }
                let projects = events.filter { $0.mention.kind == .project }
                let gatherings = events.filter { $0.mention.kind == .event }
                section("Communities", kind: .space, items: spaces, offset: 0)
                section("Events", kind: .event, items: gatherings, offset: spaces.count)
                section("Projects", kind: .project, items: projects, offset: spaces.count + gatherings.count)
            }
            .padding(5.6)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxHeight: 288)
        .fixedSize(horizontal: false, vertical: true)
        .background(RoundedRectangle(cornerRadius: 14.4, style: .continuous).fill(theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 14.4, style: .continuous).strokeBorder(theme.line))
        .shadow(color: theme.buttonShadow, radius: 4, x: 0, y: 2)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Mention a community, event or project")
        .accessibilityIdentifier("mention-picker")
    }

    @ViewBuilder
    private func section(_ title: String, kind: ChatMention.Kind, items: [ChatMentionCandidate], offset: Int) -> some View {
        if !items.isEmpty {
            HStack(spacing: 5.6) {
                if kind == .project {
                    ProjectRocketGlyph(size: 11)
                } else {
                    Image(systemName: kind == .space ? "house" : "calendar")
                        .font(.system(size: 11, weight: .semibold))
                }
                Text(title).font(.lexend(12, .semibold))
            }
            .foregroundStyle(theme.muted)
            .padding(.horizontal, 7.2).padding(.top, 4.8).padding(.bottom, 3.2)
            .accessibilityAddTraits(.isHeader)
            ForEach(Array(items.enumerated()), id: \.element.id) { index, candidate in
                row(candidate, selected: offset + index == active)
            }
        }
    }

    private func row(_ candidate: ChatMentionCandidate, selected: Bool) -> some View {
        Button { onPick(candidate) } label: {
            HStack(spacing: 9.6) {
                MentionMark(kind: candidate.mention.kind)
                VStack(alignment: .leading, spacing: 1) {
                    Text(candidate.mention.name).font(.lexend(14.7, .semibold)).foregroundStyle(theme.ink).lineLimit(1)
                    if !candidate.detail.isEmpty {
                        Text(candidate.detail).font(.lexend(12.5)).foregroundStyle(theme.muted).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                if let badge = candidate.badge {
                    Text(badge).font(.lexend(11.5, .semibold))
                        .foregroundStyle(candidate.past ? theme.muted : theme.accent)
                        .padding(.horizontal, 8).padding(.vertical, 2.4)
                        .background(Capsule().fill(theme.surfaceStrong))
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 5.6)
            .frame(minHeight: 46.4)
            .background(RoundedRectangle(cornerRadius: 9.6, style: .continuous).fill(selected ? theme.surfaceSoft : .clear))
            .opacity(candidate.past ? 0.6 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel([candidate.mention.name, candidate.detail, candidate.badge].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("mention-option-\(candidate.mention.kind.rawValue)-\(candidate.mention.id)")
    }
}

/// A space or event named in a message: mark, name, and the date (events) or area (spaces) as
/// the sender saw them. Tapping opens the page, which says "not available" when it can't be seen.
struct MentionCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let mention: ChatMention
    var onOpen: ((ChatMention) -> Void)? = nil

    var body: some View {
        if let onOpen {
            Button { onOpen(mention) } label: { label }
                .buttonStyle(.pressable)
                .accessibilityLabel("Open \(mention.kind == .space ? "community" : mention.kind.rawValue) \(mention.name)")
                .accessibilityIdentifier("mention-card-\(mention.kind.rawValue)-\(mention.id)")
        } else {
            label.accessibilityElement(children: .combine)
        }
    }

    private var cover: String? {
        switch mention.kind {
        case .space: model.space(mention.id)?.image
        case .event: model.event(mention.id)?.image
        case .project: model.project(mention.id)?.image
        }
    }

    private var label: some View {
        HStack(spacing: 8.8) {
            if let attachment = model.itemAttachments(mention.id).first {
                LocalPostImage(attachment: attachment, thumbnail: true)
                    .frame(width: 32, height: 32).clipShape(RoundedRectangle(cornerRadius: 8))
            } else if let image = cover, !image.isEmpty {
                WebPhoto(path: image, contentMode: .fill, placeholderKey: mention.key)
                    .frame(width: 32, height: 32).clipShape(RoundedRectangle(cornerRadius: 8))
            } else {
                MentionMark(kind: mention.kind, size: 32)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(mention.name).font(.lexend(14.1, .semibold)).foregroundStyle(theme.ink).lineLimit(1)
                Text(ChatMentions.detail(mention)).font(.lexend(12.2)).foregroundStyle(theme.muted).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.leading, 6.4).padding(.trailing, 9.6).padding(.vertical, 5.6)
        .frame(minHeight: 44)
        .background(RoundedRectangle(cornerRadius: 10.4, style: .continuous).fill(theme.surfaceSoft))
        .overlay(RoundedRectangle(cornerRadius: 10.4, style: .continuous).strokeBorder(theme.line))
        .contentShape(Rectangle())
    }
}
