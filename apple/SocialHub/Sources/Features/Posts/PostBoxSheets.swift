// The small sheets of the refined post box: "Add to your post" and "Who can see it?", and the row of
// large choices they share with "Post later".
//
// Web counterparts: frontend/src/lib/components/PostBox.tsx (PostBoxAddSheet, PostBoxChoices),
// PostBoxAudienceSheet.tsx
import SwiftUI
import SocialHubKit

enum PostBoxCopy {
    /// "Sat 27 Dec, 20:00"
    static func time(_ date: Date) -> String { L10nFormat.date(date, template: "EEEdMMMjjmm") }
}

/// Filled heart, the bottom bar's people, globe: who can see a post.
enum PostBoxIcon: Hashable {
    case lucide(LucideIcon)
    case reach(String)
}

struct PostBoxIconView: View {
    let icon: PostBoxIcon
    let size: CGFloat

    var body: some View {
        switch icon {
        case .lucide(let name): RefinedIcon(name, size: size)
        case .reach("met"): IconView(icon: .people, size: size)
        case .reach("close"): RefinedIcon(.heart, size: size, filled: true)
        case .reach: RefinedIcon(.globe, size: size)
        }
    }
}

struct PostBoxChoice: Identifiable {
    let id: String
    let icon: PostBoxIcon
    let label: String
    let on: Bool
    var disabled = false
    let choose: () -> Void
}

/// Two or three large choices side by side; the chosen one is filled.
struct PostBoxChoices: View {
    @Environment(\.dynamicTypeSize) private var textSize
    let label: String
    let choices: [PostBoxChoice]

    var body: some View {
        Group {
            if textSize.isAccessibilitySize {
                VStack(spacing: 8) { cards }
            } else {
                HStack(spacing: 8) { cards }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }

    private var cards: some View {
        ForEach(choices) { PostBoxChoiceCard(choice: $0) }
    }
}

private struct PostBoxChoiceCard: View {
    @Environment(\.theme) private var theme
    @Environment(\.refinedField) private var field
    let choice: PostBoxChoice

    var body: some View {
        Button(action: choice.choose) {
            VStack(spacing: 8) {
                PostBoxIconView(icon: choice.icon, size: 28)
                    .foregroundStyle(choice.on ? theme.inverse : theme.accent)
                Text(choice.label).font(.lexend(15, .semibold))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(choice.on ? theme.inverse : theme.ink)
            }
            .padding(.top, 18).padding(.bottom, 15).padding(.horizontal, 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(choice.on ? theme.accent : field ?? theme.surface))
        }
        .buttonStyle(.pressableFlat)
        .disabled(choice.disabled)
        .opacity(choice.disabled ? 0.45 : 1)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityLabel(choice.label)
        .accessibilityAddTraits(choice.on ? .isSelected : [])
        .accessibilityIdentifier("post-choice-\(choice.id)")
    }
}

/// "Who can see it?": opened where the box has no room for its audience buttons.
struct PostBoxAudienceSheet: View {
    @Environment(\.theme) private var theme
    let audiences: [PostBoxAudience]
    let audience: String
    var note: String? = nil
    let choose: (String) -> Void
    let close: () -> Void

    var body: some View {
        RefinedSheet(title: L10n.Composer.audienceQuestion, art: .stripes, identifier: "composer-audience-sheet", close: close) {
            VStack(spacing: 14) {
                PostBoxChoices(label: L10n.Composer.audienceQuestion, choices: audiences.map(card))
                if let note {
                    Text(note).font(RefinedText.small).foregroundStyle(theme.ink)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("post-paused-note")
                }
            }
        }
    }

    private func card(_ item: PostBoxAudience) -> PostBoxChoice {
        PostBoxChoice(id: item.value, icon: .reach(item.value), label: item.label, on: item.value == audience, disabled: item.paused) {
            choose(item.value)
            close()
        }
    }
}

struct PostBoxTile: Identifiable {
    let id: String
    let icon: LucideIcon
    let label: String
    var disabled = false
    let run: () -> Void
}

/// "Add to your post": eight large tiles; anything else is a quiet line below. The sheet closes
/// first, then the tile's own sheet, camera or picker opens.
struct PostBoxAddSheet: View {
    @Environment(\.dynamicTypeSize) private var textSize
    let tiles: [PostBoxTile]
    var more: [PostBoxTile] = []
    let pick: (PostBoxTile) -> Void
    let close: () -> Void

    var body: some View {
        RefinedSheet(title: L10n.Composer.addToPost, tint: .hex(0x6b3a26), identifier: "post-add-sheet", close: close) {
            VStack(spacing: 8) {
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(tiles) { tile in
                        PostBoxTileButton(tile: tile) { pick(tile) }
                    }
                }
                ForEach(more) { tile in
                    PostBoxMoreButton(tile: tile) { pick(tile) }
                }
            }
        }
    }

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 8), count: textSize.isAccessibilitySize ? 2 : 4)
    }
}

private struct PostBoxTileButton: View {
    @Environment(\.theme) private var theme
    @Environment(\.refinedField) private var field
    let tile: PostBoxTile
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 9) {
                RefinedIcon(tile.icon, size: 27).foregroundStyle(theme.accent)
                Text(tile.label).font(.lexend(14, .semibold)).foregroundStyle(theme.ink)
                    .lineLimit(1).minimumScaleFactor(0.75)
            }
            .padding(.top, 16).padding(.bottom, 13).padding(.horizontal, 2)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(field ?? theme.surface))
        }
        .buttonStyle(.pressableFlat)
        .disabled(tile.disabled)
        .opacity(tile.disabled ? 0.45 : 1)
        .accessibilityLabel(tile.label)
        .accessibilityIdentifier(tile.id)
    }
}

private struct PostBoxMoreButton: View {
    @Environment(\.theme) private var theme
    @Environment(\.refinedField) private var field
    let tile: PostBoxTile
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                RefinedIcon(tile.icon, size: 18).foregroundStyle(theme.accent)
                Text(tile.label).font(.lexend(15, .semibold)).foregroundStyle(theme.ink)
            }
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(field ?? theme.surface))
        }
        .buttonStyle(.pressableFlat)
        .disabled(tile.disabled)
        .accessibilityIdentifier(tile.id)
    }
}
