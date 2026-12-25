// Parts of the refined create and edit sheets: fields, rows that open a further page, switches, round
// buttons for the optional things, who can see it, and hints. They take the colour of their sheet.
//
// Web counterparts: frontend/src/lib/components/FormSheet.tsx, FormSheet.css
import SwiftUI
import SocialHubKit

struct RefinedFormField: View {
    enum Kind { case line, title, text, url }

    @Environment(\.theme) private var theme
    @Environment(\.refinedField) private var field
    @FocusState private var focused: Bool
    /// Its name, also shown while it is empty unless there is a `placeholder`.
    let label: String
    var placeholder: String? = nil
    @Binding var text: String
    var limit = 200
    var kind = Kind.line
    var icon: LucideIcon? = nil
    /// What the text means, at the end of the field.
    var trailing: AnyView? = nil
    var identifier = ""

    var body: some View {
        HStack(spacing: 10) {
            if let icon { RefinedIcon(icon, size: 20).foregroundStyle(theme.accent) }
            input
                .font(kind == .title ? .lexend(18, .semibold) : RefinedText.body)
                .foregroundStyle(theme.ink)
                .focused($focused)
                .onSubmit { focused = false }
                .onChange(of: text) { _, value in if value.count > limit { text = String(value.prefix(limit)) } }
                .accessibilityLabel(label)
                .accessibilityIdentifier(identifier)
            if let trailing { trailing }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, trailing == nil ? 14 : 8)
        .frame(maxWidth: .infinity, minHeight: kind == .text ? 76 : 54, alignment: kind == .text ? .topLeading : .leading)
        .background(field ?? theme.surface, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .contentShape(Rectangle())
        .simultaneousGesture(TapGesture().onEnded { focused = true })
    }

    private var prompt: Text {
        Text(placeholder ?? label).foregroundStyle(theme.ink.opacity(0.74))
    }

    @ViewBuilder private var input: some View {
        if kind == .text {
            TextField("", text: $text, prompt: prompt, axis: .vertical).lineLimit(2...8).textFieldStyle(.plain)
        } else {
            TextField("", text: $text, prompt: prompt)
                .textFieldStyle(.plain)
                #if os(iOS)
                .keyboardType(kind == .url ? .URL : .default)
                .textInputAutocapitalization(kind == .url ? .never : .sentences)
                #endif
                .autocorrectionDisabled(kind == .url)
        }
    }
}

/// Opens a further page of the sheet, or is one choice of a list (`selected`).
struct RefinedFormRow<Picture: View>: View {
    @Environment(\.theme) private var theme
    @Environment(\.refinedField) private var field
    @Environment(\.isEnabled) private var enabled
    let title: String
    var note = ""
    var end: LucideIcon? = .pencil
    /// Nil where nothing is chosen.
    var selected: Bool? = nil
    /// The full name where the title alone says too little.
    var name: String? = nil
    var identifier = ""
    let action: () -> Void
    @ViewBuilder let picture: () -> Picture

    var body: some View {
        let on = selected == true
        Button(action: action) {
            HStack(spacing: 13) {
                picture()
                    .frame(width: 56, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(RefinedText.bodyStrong).foregroundStyle(theme.ink)
                    if !note.isEmpty { Text(note).font(RefinedText.small).foregroundStyle(theme.ink.opacity(0.8)) }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                if on {
                    RefinedIcon(.check, size: 24, lineWidth: 2.6).foregroundStyle(theme.accent)
                } else if let end {
                    RefinedIcon(end, size: 20).foregroundStyle(theme.accent)
                }
            }
            .padding(.vertical, 7)
            .padding(.leading, 7)
            .padding(.trailing, 14)
            .frame(minHeight: 70)
            .background(on ? theme.accentSoft : field ?? theme.surface, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .opacity(enabled ? 1 : 0.5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name ?? title)
        .accessibilityValue(note)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, action)
        .accessibilityIdentifier(identifier)
    }
}

/// The picture of a row that has only an icon.
struct RefinedFormIconPicture: View {
    @Environment(\.theme) private var theme
    let icon: LucideIcon

    var body: some View {
        RefinedIcon(icon, size: 26)
            .foregroundStyle(theme.accent)
            .frame(width: 56, height: 56)
            .background(theme.accentSoft)
    }
}

extension RefinedFormRow where Picture == RefinedFormIconPicture {
    init(icon: LucideIcon, title: String, note: String = "", end: LucideIcon? = .pencil, selected: Bool? = nil, identifier: String = "",
         action: @escaping () -> Void) {
        self.init(title: title, note: note, end: end, selected: selected, identifier: identifier, action: action) {
            RefinedFormIconPicture(icon: icon)
        }
    }
}

/// Several switches in one rounded group.
struct RefinedFormGroup<Content: View>: View {
    @Environment(\.theme) private var theme
    @Environment(\.refinedField) private var field
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 0) { content() }
            .background(field ?? theme.surface, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }
}

struct RefinedFormSwitch: View {
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    let icon: LucideIcon
    let title: String
    var note = ""
    /// The line above every switch but the first of a group.
    var line = false
    var identifier = ""
    let isOn: Bool
    let change: (Bool) -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 10) {
                RefinedIcon(icon, size: 20).foregroundStyle(theme.accent)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(RefinedText.body).foregroundStyle(theme.ink)
                    if !note.isEmpty { Text(note).font(RefinedText.small).foregroundStyle(theme.ink.opacity(0.8)) }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                RefinedSwitch(isOn: isOn)
            }
            .padding(.vertical, 6)
            .padding(.leading, 16)
            .padding(.trailing, 14)
            .frame(minHeight: 54)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .overlay(alignment: .top) {
            if line { Rectangle().fill(theme.line).frame(height: 1) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(isOn ? L10n.Common.on : L10n.Common.off)
        .accessibilityHint(note)
        .accessibilityAddTraits([.isButton, .isToggle])
        .accessibilityAction(.default, toggle)
        .accessibilityIdentifier(identifier)
    }

    private func toggle() {
        animate(reduced, Motion.small(reduced:)) { change(!isOn) }
    }
}

/// A round button for something optional; filled while it is in use, with a number where one helps.
struct RefinedFormOption: View {
    @Environment(\.theme) private var theme
    let icon: LucideIcon
    let label: String
    var on = false
    var count = 0
    var identifier = ""
    let action: () -> Void

    var body: some View {
        RefinedRoundButton(icon: icon, label: label, tone: on ? .primary : .raised, iconSize: 20, identifier: identifier, action: action)
            .overlay(alignment: .topTrailing) {
                if count > 0 { number }
            }
            .accessibilityValue(count > 0 ? L10nFormat.number(count) : "")
            .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var number: some View {
        Text(L10nFormat.number(count))
            .font(.lexendFixed(11, .semibold))
            .foregroundStyle(theme.page)
            .padding(.horizontal, 5)
            .frame(minWidth: 18, minHeight: 18)
            .background(theme.ink, in: Capsule())
            .offset(x: 4, y: -4)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Close friends, people you've met, everyone: from the smallest circle to the largest.
struct RefinedFormAudience: View {
    @Environment(\.theme) private var theme
    @Environment(\.refinedField) private var field
    let label: String
    let options: [AudienceOption]
    let selection: ItemAudience
    /// Who can see it can't change afterwards.
    var fixed = false
    let choose: (ItemAudience) -> Void

    private var ordered: [AudienceOption] {
        let order: [ItemAudience] = [.close, .met, .everyone]
        return order.compactMap { audience in options.first { $0.audience == audience } }
    }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(ordered, id: \.audience) { option in button(option) }
        }
        .padding(3)
        .background(field ?? theme.surface, in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }

    private func button(_ option: AudienceOption) -> some View {
        let on = option.audience == selection
        let off = fixed && !on
        return Button { choose(option.audience) } label: {
            glyph(option.audience)
                .foregroundStyle(on ? theme.inverse : theme.ink)
                .frame(width: 38, height: 38)
                .background(on ? theme.accent : .clear, in: Circle())
                .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .disabled(off)
        .opacity(off ? 0.4 : 1)
        .refinedTooltip(option.label)
        .accessibilityLabel(option.label)
        .accessibilityHint(option.hint)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("audience-\(option.audience.rawValue)")
    }

    @ViewBuilder private func glyph(_ audience: ItemAudience) -> some View {
        switch audience {
        case .close: RefinedIcon(.heart, size: 20, filled: true)
        case .met: IconView(.people, size: 22)
        default: RefinedIcon(.globe, size: 20)
        }
    }
}

/// "Ask a question", "Find on the map": adds something or acts at once.
struct RefinedFormAdd: View {
    @Environment(\.theme) private var theme
    @Environment(\.refinedField) private var field
    @Environment(\.isEnabled) private var enabled
    let icon: LucideIcon
    let title: String
    var identifier = ""
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                RefinedIcon(icon, size: 20).foregroundStyle(theme.accent)
                Text(title).font(RefinedText.bodyStrong).foregroundStyle(theme.ink).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(minHeight: 52)
            .background(field ?? theme.surface, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .opacity(enabled ? 1 : 0.5)
        .accessibilityIdentifier(identifier)
    }
}

struct RefinedFormHint: View {
    @Environment(\.theme) private var theme
    let text: Text
    var identifier = "item-hint"

    init(_ text: String, identifier: String = "item-hint") {
        self.init(Text(text), identifier: identifier)
    }

    init(_ text: Text, identifier: String = "item-hint") {
        self.text = text
        self.identifier = identifier
    }

    var body: some View {
        text.font(RefinedText.small).foregroundStyle(theme.ink.opacity(0.8))
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
            .accessibilityIdentifier(identifier)
    }
}

/// What is wrong or needs an answer, above the sheet's buttons where it is always in view.
struct RefinedFormNotice: View {
    @Environment(\.theme) private var theme
    @Environment(\.refinedField) private var field
    let text: String
    var identifier = "item-error"

    var body: some View {
        Text(text).font(.lexend(15, .semibold)).foregroundStyle(theme.ink)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 12)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity)
            .background(field ?? theme.surfaceStrong, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .accessibilityAddTraits(.updatesFrequently)
            .accessibilityIdentifier(identifier)
    }
}
