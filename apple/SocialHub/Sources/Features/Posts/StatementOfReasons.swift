// A statement of reasons (docs/specs/posting.md "Strikes"), shown to the person a decision is
// about: what was decided, why (category and the guideline section, which opens the Community
// Guidelines there), that automated means were used, and how to appeal, with an Appeal button
// that sends `post_appeal` (demo: kept on this device). Used on removed posts, in Edit post, on
// stopped comments, in the composer for a rejected post, each strike and the suspended notice.
// Wording: SocialHubKit Moderation.swift `StatementCopy`.
//
// Web counterparts: frontend/src/lib/components/StatementOfReasons.tsx, StatementOfReasons.css
import SwiftUI
import SocialHubKit

struct StatementOfReasonsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let statement: ModerationStatement
    /// What it is about (wording only).
    var noun: StatementNoun = .post
    /// Sends the appeal; nil when this decision is appealed elsewhere (account restrictions).
    var onAppeal: (() async throws -> Void)? = nil
    /// Replaces the decision line (strikes: "Spam or ads · counts until …").
    var title: String? = nil
    var identifier = "statement"
    @State private var sending = false
    /// The appeal's state ("pending", "upheld", "rejected"), if one was sent.
    @State private var sent: String?
    /// The state given by the server and when a person decided it (web `appealDecidedAt`).
    private var initialAppeal: String?
    private var appealDecidedAt: Date?
    @State private var error = ""

    init(statement: ModerationStatement, noun: StatementNoun = .post, appeal: String? = nil, appealDecidedAt: Date? = nil,
         onAppeal: (() async throws -> Void)? = nil, title: String? = nil, identifier: String = "statement") {
        self.statement = statement
        self.initialAppeal = appeal
        self.appealDecidedAt = appealDecidedAt
        self.noun = noun
        self.onAppeal = onAppeal
        self.title = title
        self.identifier = identifier
        _sent = State(initialValue: appeal)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title ?? StatementCopy.decided(statement, noun: noun))
                .font(.lexend(14, .bold))
                .foregroundStyle(theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("\(identifier)-decision")
            VStack(alignment: .leading, spacing: 2) {
                if StatementCopy.hasWhy(statement) {
                    term(StatementCopy.why)
                    Text(whyText)
                        .accessibilityIdentifier("\(identifier)-why")
                }
                term(StatementCopy.howDecided)
                Text(StatementCopy.howItWasDecided(statement))
                    .accessibilityIdentifier("\(identifier)-how")
                if let how = statement.appeal?.how {
                    term(StatementCopy.mistake)
                    Text(sent.map { StatementCopy.appealState($0, decidedAt: $0 == initialAppeal ? appealDecidedAt : nil) } ?? how)
                        .accessibilityIdentifier("\(identifier)-appeal-how")
                }
            }
            .font(.lexend(14))
            .foregroundStyle(theme.ink)
            .lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
            if StatementCopy.appealable(statement, canAppeal: onAppeal != nil, sent: sent) {
                ChatDialogButton(title: sending ? StatementCopy.sending : StatementCopy.appeal, identifier: "\(identifier)-appeal") {
                    send()
                }
                .disabled(sending)
                .opacity(sending ? 0.6 : 1)
            }
            if !error.isEmpty {
                Text(error).font(.lexend(14)).foregroundStyle(Color.hex(0xc62f2f))
                    .accessibilityIdentifier("\(identifier)-error")
            }
            if sent == "pending" {
                Text(StatementCopy.sent).font(.lexend(14)).foregroundStyle(theme.ink)
                    .accessibilityIdentifier("\(identifier)-sent")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .tint(theme.accent)
        .environment(\.openURL, LegalLinkRun.action(model))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(StatementCopy.region)
        .accessibilityIdentifier(identifier)
    }

    /// "Why": the category and reason, then "Read the guideline: …" opening that section.
    private var whyText: AttributedString {
        var text = AttributedString(StatementCopy.why(statement))
        var link = AttributedString(StatementCopy.guidelineLink(statement))
        link.link = LegalLink.url(.guidelines, section: StatementCopy.guidelineSection(statement))
        link.underlineStyle = Text.LineStyle.single
        link.foregroundColor = theme.accent
        text.append(link)
        return text
    }

    private func term(_ text: String) -> some View {
        Text(text)
            .font(.lexend(13, .semibold))
            .foregroundStyle(theme.muted)
            .padding(.top, 4)
    }

    private func send() {
        guard let onAppeal, !sending else { return }
        sending = true
        error = ""
        Task { @MainActor in
            do {
                try await onAppeal()
                sent = "pending"
            } catch {
                self.error = StatementCopy.appealFailure(error)
            }
            sending = false
        }
    }
}
