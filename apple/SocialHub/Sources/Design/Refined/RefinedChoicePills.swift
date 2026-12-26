// A row of pills that scrolls sideways: pick one, or several. The row fades out where it goes on.
//
// Web counterpart: frontend/src/lib/components/ChoicePills.tsx
import SwiftUI
import SocialHubKit

struct RefinedChoicePills<Value: Hashable>: View {
    @Environment(\.theme) private var theme
    @Environment(\.refinedField) private var field
    @Environment(\.reducedMotion) private var reduced
    @State private var fades = Fades()
    let label: String
    let choices: [RefinedChoice<Value>]
    /// Room before the first pill, so the row can run to the edge of the screen.
    var inset: CGFloat = 0
    private let isOn: (Value) -> Bool
    private let toggle: (Value) -> Void

    private struct Fades: Equatable {
        var leading = false
        var trailing = false
    }

    /// Exactly one.
    init(label: String, choices: [RefinedChoice<Value>], inset: CGFloat = 0, selection: Binding<Value>) {
        self.label = label
        self.choices = choices
        self.inset = inset
        isOn = { selection.wrappedValue == $0 }
        toggle = { selection.wrappedValue = $0 }
    }

    /// Any number.
    init(label: String, choices: [RefinedChoice<Value>], inset: CGFloat = 0, selections: Binding<Set<Value>>) {
        self.label = label
        self.choices = choices
        self.inset = inset
        isOn = { selections.wrappedValue.contains($0) }
        toggle = { selections.wrappedValue.formSymmetricDifference([$0]) }
    }

    var body: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(choices) { pill($0) }
                }
                .padding(.leading, inset)
                .padding(.trailing, max(24, inset))
            }
            .scrollIndicators(.hidden)
            .onScrollGeometryChange(for: Fades.self) { geometry in
                Fades(leading: geometry.contentOffset.x > 2,
                      trailing: geometry.contentOffset.x + geometry.containerSize.width < geometry.contentSize.width - 2)
            } action: { _, now in
                fades = now
            }
            .mask { mask }
            .onAppear {
                if let first = choices.first(where: { isOn($0.value) }), first.value != choices.first?.value {
                    reader.scrollTo(first.value, anchor: .center)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }

    private var mask: some View {
        HStack(spacing: 0) {
            LinearGradient(colors: [.black.opacity(fades.leading ? 0 : 1), .black], startPoint: .leading, endPoint: .trailing).frame(width: 16)
            Color.black
            LinearGradient(colors: [.black, .black.opacity(fades.trailing ? 0 : 1)], startPoint: .leading, endPoint: .trailing).frame(width: 40)
        }
    }

    private func pill(_ choice: RefinedChoice<Value>) -> some View {
        let on = isOn(choice.value)
        return Button { animate(reduced, Motion.small(reduced:)) { toggle(choice.value) } } label: {
            HStack(spacing: 8) {
                if let icon = choice.icon { RefinedIcon(icon, size: 18).foregroundStyle(on ? theme.inverse : theme.accent) }
                Text(choice.title).font(on ? RefinedText.choiceOn : RefinedText.choice).lineLimit(1)
            }
            .padding(.leading, choice.icon == nil ? 16 : 12)
            .padding(.trailing, 16)
            .frame(minHeight: RefinedTokens.choiceHeight)
            .foregroundStyle(on ? theme.inverse : theme.ink)
            .background(on ? theme.accent : field ?? theme.surface, in: Capsule())
            .frame(minHeight: 44)
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(choice.name ?? choice.title)
        .accessibilityHint(choice.detail ?? "")
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier(choice.identifier)
        .id(choice.value)
    }
}
