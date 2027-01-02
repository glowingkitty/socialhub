// Settings → Account and profile → Moderation status (owner decision, 30 Nov 2026): the only place
// that lists strikes. Active strikes with where they came from, when they were given and when they
// stop counting, and their statements of reasons (Appeal); the next step; restrictions with their
// end dates; hidden posts of the last 30 days ("See the post and appeal" opens the post pinned on
// your own profile); and the rules in plain words. Strikes are private: the composer, posts and
// the profile never show them. Wording: SocialHubKit ModerationStatus.swift `ModerationCopy`.
//
// Web counterparts: frontend/src/lib/components/ModerationStatus.tsx, ModerationStatus.css,
// frontend/src/lib/components/AppShell.tsx (the Account and profile subpage),
// frontend/src/lib/components/SettingsMenu.tsx (SettingsSubpage)
import SwiftUI
import SocialHubKit

struct ModerationStatusView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    /// Opening a hidden post closes the settings first.
    let onNavigate: () -> Void
    /// UI tests and previews: a fixed standing (nil loads the account's or the demo's).
    var fixed: ModerationStanding? = nil

    private enum Load: Equatable { case loading, failed, loaded(ModerationStanding?) }
    @State private var load: Load = .loading

    var body: some View {
        Group {
            switch load {
            case .loading:
                empty(ModerationCopy.loading).accessibilityIdentifier("moderation-loading")
            case .failed:
                empty(ModerationCopy.loadFailed).accessibilityIdentifier("moderation-failed")
            case .loaded(let standing):
                content(standing)
            }
        }
        .task { await reload() }
        .onChange(of: model.standingRevision) { _, _ in Task { await reload() } }
    }

    private func reload() async {
        if let fixed {
            load = .loaded(fixed)
            return
        }
        do {
            load = .loaded(try await model.loadModerationStanding())
        } catch {
            load = .failed
        }
    }

    private func empty(_ text: String) -> some View {
        Text(text).font(.lexend(15)).foregroundStyle(theme.muted)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.lexend(16, .bold)).foregroundStyle(theme.ink).accessibilityAddTraits(.isHeader)
    }

    /// Web `.moderation-strikes > li` / `.moderation-notices > li`.
    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) { content() }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.surfaceSoft))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
    }

    @ViewBuilder
    private func content(_ standing: ModerationStanding?) -> some View {
        let strikes = standing?.strikes ?? []
        let next = ModerationCopy.nextStep(standing)
        let restriction = ModerationCopy.restriction(standing)
        let notices = standing?.notices ?? []
        VStack(alignment: .leading, spacing: 20) {
            if let freeze = standing?.freeze { AccountFreezeView(freeze: freeze) }
            VStack(alignment: .leading, spacing: 8) {
                heading(ModerationCopy.strikesHeading)
                if strikes.isEmpty {
                    empty(ModerationCopy.noStrikes).accessibilityIdentifier("moderation-no-strikes")
                } else {
                    Text(ModerationCopy.count(strikes.count)).font(.lexend(15))
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(Array(strikes.enumerated()), id: \.offset) { index, strike in strikeCard(strike, index: index, frozen: standing?.freeze != nil) }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(L10n.Moderation.a11yActiveStrikes)
                    .accessibilityIdentifier("moderation-strikes")
                }
                if !next.isEmpty {
                    Text(next)
                        .font(.lexend(15))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, 10).padding(.horizontal, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 8).fill(theme.surfaceSoft)
                                .overlay(alignment: .leading) { Rectangle().fill(theme.accent).frame(width: 3) }
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                        .accessibilityIdentifier("moderation-next-step")
                }
            }
            if !restriction.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    heading(ModerationCopy.restrictionsHeading)
                    Text(restriction).font(.lexend(15)).fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("moderation-restriction-text")
                    ForEach(Array((standing?.restrictions ?? []).enumerated()), id: \.offset) { index, statement in
                        StatementOfReasonsView(statement: statement, noun: .account, identifier: "moderation-restriction-\(index)")
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("moderation-restriction")
            }
            if !notices.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    heading(ModerationCopy.noticesHeading)
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(notices) { notice in noticeCard(notice) }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(L10n.Moderation.a11yHiddenPostsComments)
                    .accessibilityIdentifier("moderation-notices")
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                heading(ModerationCopy.rulesHeading)
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(ModerationCopy.rules, id: \.self) { rule in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text("•").accessibilityHidden(true)
                            Text(rule).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .font(.lexend(15))
                .accessibilityIdentifier("moderation-rules")
                Text(ModerationCopy.privateNote).font(.lexend(13)).foregroundStyle(theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(theme.ink)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("moderation-status")
    }

    private func strikeCard(_ strike: ModerationStrike, index: Int, frozen: Bool) -> some View {
        let source = ModerationCopy.source(strike.source, attempts: strike.attemptsCounted)
        return card {
            FlowLayout(spacing: 4) {
                Text(StatementCopy.categoryLabel(strike.category)).font(.lexend(15, .bold))
                Text(ModerationCopy.dates(strike)).font(.lexend(13)).foregroundStyle(theme.muted)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("moderation-strike-\(index)-head")
            if !source.isEmpty {
                Text(source).font(.lexend(13)).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("moderation-strike-\(index)-source")
            }
            if let statement = strike.statement {
                StatementOfReasonsView(statement: statement, noun: .account, appeal: strike.appeal, appealDecidedAt: strike.appealDecidedAt,
                                       onAppeal: frozen && strike.category == "threat" ? nil : appeal(strike),
                                       title: ModerationCopy.why, identifier: "moderation-strike-\(index)")
            } else {
                Text(StrikesCopy.plain(strike)).font(.lexend(15)).fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("moderation-strike-\(index)")
    }

    private func appeal(_ strike: ModerationStrike) -> (() async throws -> Void)? {
        guard let id = strike.postId else { return nil }
        return { try await model.appealPost(id) }
    }

    private func noticeCard(_ notice: ModerationNotice) -> some View {
        card {
            (Text(ModerationCopy.noticeTitle(notice)).bold() + Text(" · \(ComposerCopy.date(notice.createdAt))"))
                .font(.lexend(15))
            Text(ModerationCopy.noticeDetail(notice)).font(.lexend(15)).fixedSize(horizontal: false, vertical: true)
            if !notice.isComment && !notice.isFreeze && !notice.isMessage {
                Button {
                    onNavigate()
                    model.openModerationLink(notice.link, notice: notice.seen ? nil : notice.id)
                } label: {
                    Text(ModerationCopy.seePost)
                        .font(.lexend(14, .semibold))
                        .foregroundStyle(theme.ink)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 44)
                        .background(Capsule().fill(theme.surface))
                        .shadow(color: theme.shadow, radius: 4, x: 0, y: 3)
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("moderation-notice-open-\(notice.id)")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("moderation-notice-\(notice.id)")
    }
}
