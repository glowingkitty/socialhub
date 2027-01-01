// The top of Moderation status while the account is frozen for a verified threat (owner, 1 Jan 2027;
// docs/specs/posting.md "Freeze"): what happened, what still works, and "This is wrong", the one
// request for a human review per freeze. Web counterpart: frontend/src/lib/components/AccountFreeze.tsx
import SwiftUI
import SocialHubKit

struct AccountFreezeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let freeze: AccountFreeze
    @State private var open = false
    @State private var note = ""
    @State private var busy = false
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.Moderation.frozenTitle).font(.lexend(16, .bold)).accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("freeze-title")
            paragraph(L10n.Moderation.frozenBody)
            if let review = freeze.review {
                Text(review == "open" ? L10n.Moderation.frozenAsked : L10n.Moderation.frozenKept)
                    .font(.lexend(15, .bold)).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("freeze-review-state")
            } else {
                paragraph(L10n.Moderation.frozenAskOnce)
                if open {
                    Text(L10n.Moderation.frozenNote).font(.lexend(14)).accessibilityHidden(true)
                    TextField("", text: $note, axis: .vertical)
                        .textFieldStyle(.plain)
                        .font(.lexend(15))
                        .lineLimit(3...8)
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 12).fill(theme.surface))
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme.line, lineWidth: 1))
                        .disabled(busy)
                        .accessibilityLabel(L10n.Moderation.frozenNote)
                        .accessibilityIdentifier("freeze-note")
                    ItemButton(title: L10n.Moderation.frozenSend, kind: .primary, identifier: "freeze-send") { send() }
                        .disabled(busy)
                } else {
                    ItemButton(title: L10n.Moderation.frozenWrong, identifier: "freeze-wrong") { open = true }
                }
                if failed {
                    Text(L10n.Moderation.frozenSendError).font(.lexend(14)).foregroundStyle(theme.error)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("freeze-error")
                }
            }
        }
        .foregroundStyle(theme.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.surfaceSoft))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("moderation-freeze")
    }

    private func paragraph(_ text: String) -> some View {
        Text(text).font(.lexend(15)).fixedSize(horizontal: false, vertical: true)
    }

    private func send() {
        guard !busy else { return }
        busy = true
        failed = false
        let text = String(note.trimmingCharacters(in: .whitespacesAndNewlines).prefix(2000))
        Task { @MainActor in
            do { try await model.requestFreezeReview(note: text) } catch { failed = true }
            busy = false
        }
    }
}
