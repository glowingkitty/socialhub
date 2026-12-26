// The round icon button, the main button, the row of three buttons under a person, event or project,
// and the heading of a section. An icon-only button never has text beneath it: its name is `label`,
// read by VoiceOver and shown as the pointer's hint on a Mac.
//
// Web counterparts: frontend/src/lib/components/RoundButton.tsx, ActionRow.tsx (with MainButton),
// SectionHeader.tsx (refined)
import SwiftUI
import SocialHubKit

/// What a button shows and does, for parts that draw the button themselves.
struct RefinedAction {
    let icon: LucideIcon
    let label: String
    /// Already done or switched on ("Going"); drawn soft.
    var chosen = false
    var identifier = ""
    /// For VoiceOver, when the short label doesn't say what a tap does ("Going" leaves).
    var name: String? = nil
    let action: () -> Void
}

struct RefinedRoundButton: View {
    enum Tone { case raised, surface, soft, primary }

    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var enabled
    @Environment(\.refinedField) private var field
    let icon: LucideIcon
    let label: String
    var tone = Tone.raised
    var size: CGFloat = RefinedTokens.roundButton
    var iconSize: CGFloat? = nil
    var lineWidth: CGFloat = 2
    /// A filled icon for something switched on (a saved post).
    var filled = false
    /// Over content that scrolls: with a shadow.
    var floating = false
    var identifier = ""
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            RefinedIcon(icon, size: iconSize ?? (size * 0.46).rounded(), lineWidth: lineWidth, filled: filled)
                .foregroundStyle(ink)
                .frame(width: size, height: size)
                .background(Circle().fill(fill))
                .refinedFloat(when: floating)
                // Never smaller to touch than 44 points.
                .frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(.pressableFlat)
        .opacity(enabled ? 1 : 0.45)
        .refinedTooltip(label)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }

    private var fill: Color {
        switch tone {
        case .raised: field ?? theme.surfaceStrong
        case .surface: theme.surface
        case .soft: theme.accentSoft
        case .primary: theme.accent
        }
    }

    private var ink: Color {
        switch tone {
        case .raised, .surface: theme.ink
        case .soft: theme.accent
        case .primary: theme.inverse
        }
    }
}

/// The one important button of a screen or sheet.
struct RefinedMainButton: View {
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var enabled
    @Environment(\.dynamicTypeSize) private var textSize
    let title: String
    var icon: LucideIcon? = nil
    /// A filled icon for something switched on (a saved space).
    var iconFilled = false
    /// Already done ("Going", "Following"): soft instead of filled.
    var chosen = false
    /// The full name where the short word alone says too little ("Create event" for "Create"). It contains the word.
    var name: String? = nil
    var minWidth: CGFloat = 0
    /// Large text may use the whole width.
    var maxWidth: CGFloat = 200
    var height: CGFloat = RefinedTokens.actionButton
    var identifier = ""
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                if let icon { RefinedIcon(icon, size: 21, filled: iconFilled) }
                Text(title).font(RefinedText.button).multilineTextAlignment(.center)
                    .lineLimit(textSize.isAccessibilitySize ? 3 : 1)
                    .minimumScaleFactor(0.75)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(minWidth: minWidth, maxWidth: textSize.isAccessibilitySize ? .infinity : maxWidth, minHeight: height)
            .foregroundStyle(chosen ? theme.accent : theme.inverse)
            .background(chosen ? theme.accentSoft : theme.accent, in: RoundedRectangle(cornerRadius: height / 2, style: .continuous))
        }
        .buttonStyle(.pressableFlat)
        .opacity(enabled ? 1 : 0.5)
        .accessibilityLabel(name ?? title)
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }
}

/// Two round buttons with the main button between them. Either side can be missing. With very large
/// text the main button takes a line of its own.
struct RefinedActionRow<Main: View>: View {
    @Environment(\.dynamicTypeSize) private var textSize
    var leading: RefinedAction? = nil
    var trailing: RefinedAction? = nil
    @ViewBuilder let main: () -> Main

    var body: some View {
        if textSize.isAccessibilitySize {
            VStack(spacing: 12) {
                main()
                HStack(spacing: 12) { side(leading); side(trailing) }
            }
            .frame(maxWidth: .infinity)
        } else {
            HStack(spacing: 12) {
                side(leading)
                main()
                side(trailing)
            }
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder private func side(_ item: RefinedAction?) -> some View {
        if let item {
            RefinedRoundButton(icon: item.icon, label: item.label, tone: item.chosen ? .primary : .soft,
                               size: RefinedTokens.actionButton, iconSize: 28, identifier: item.identifier, action: item.action)
                .accessibilityAddTraits(item.chosen ? .isSelected : [])
        }
    }
}

/// Icon, small line and title above a section.
struct RefinedSectionHeader: View {
    @Environment(\.theme) private var theme
    let icon: LucideIcon
    let title: String
    var kicker: String? = nil

    var body: some View {
        HStack(spacing: 12) {
            RefinedIcon(icon, size: 22)
                .foregroundStyle(theme.accent)
                .frame(width: 44, height: 44)
                .background(Circle().fill(theme.accentSoft))
            VStack(alignment: .leading, spacing: 1) {
                if let kicker { Text(kicker).font(RefinedText.kicker).foregroundStyle(theme.muted) }
                Text(title).font(RefinedText.groupTitle).foregroundStyle(theme.ink)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}
