// The refined post box's text field: it grows with the text, marks what is too long while typing, and
// has the × that closes the box and keeps the draft.
//
// Web counterpart: frontend/src/lib/components/PostBox.tsx (PostBoxField)
import SwiftUI
import SocialHubKit

struct PostBoxField: View {
    @Environment(\.theme) private var theme
    @Bindable var composer: PostComposerModel
    let open: Bool
    let focused: FocusState<Bool>.Binding
    /// The box is open: closing keeps the text as it is.
    var close: (() -> Void)? = nil

    /// A written text keeps its size without the cursor; only the frame closes (owner, build 14).
    private var font: Font { .lexend(open || !composer.text.isEmpty ? 18 : 17) }

    private var hint: String {
        if composer.overText { return PostTextLimit.counter(composer.text) ?? "" }
        guard composer.textFlagged, let flag = composer.flaggedText else { return "" }
        return ComposerCopy.textFlagNote(category: flag.category, reason: flag.reason).heading
    }

    var body: some View {
        field
            .padding(.horizontal, open ? 6 : 12)
            .padding(.vertical, open ? 0 : 13)
            .padding(.trailing, close == nil ? 0 : 40)
            .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .topLeading)
            .contentShape(Rectangle())
            .onTapGesture { focused.wrappedValue = true }
            .overlay(alignment: .topTrailing) { closeButton }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("post-text-field")
    }

    private var minHeight: CGFloat { !open ? 50 : composer.text.isEmpty ? 78 : 27 }

    private var field: some View {
        TextField("", text: $composer.text, prompt: Text(ComposerCopy.placeholder).foregroundStyle(theme.muted), axis: .vertical)
            .textFieldStyle(.plain)
            .font(font)
            .lineSpacing(3)
            .foregroundStyle(theme.ink)
            // It shows all of its text and never scrolls inside (owner, build 14).
            .lineLimit(1...)
            .scrollDisabled(true)
            .focused(focused)
            .accessibilityLabel(L10n.Composer.labelYourPost)
            .accessibilityHint(hint)
            .accessibilityIdentifier("post-text-input")
            .onScrollVisibilityChange(threshold: 0.01) { visible in
                if !visible, focused.wrappedValue, composer.picker == nil { focused.wrappedValue = false }
            }
            .disabled(composer.suspended || composer.publishing)
            .opacity(composer.suspended ? 0.6 : 1)
            .background(alignment: .topLeading) {
                OverLimitBackdrop(text: composer.text, from: composer.overflowStart, font: font, lineSpacing: 3)
            }
    }

    @ViewBuilder private var closeButton: some View {
        if let close {
            RefinedRoundButton(icon: .x, label: L10n.Composer.closeKeepsDraft, size: 34, iconSize: 16,
                               identifier: "post-box-close", action: close)
                .offset(x: 6, y: -10)
        }
    }
}
