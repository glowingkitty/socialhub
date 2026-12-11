// The break after every 10 posts of the main Posts feed and grid (no infinite scroll): "Around
// you" with up to 4 people, 2 events and 2 spaces nearby, each row with a link into its section
// (a row without items is left out), and the "Show more posts" button that reveals the next 10.
// The picks come from `NearbyPicks.make` (SocialHubKit PostPaging.swift); each break rotates on
// to the next few.
//
// Web counterparts: frontend/src/lib/components/AroundYou.tsx, AroundYou.css,
// frontend/src/lib/components/PostsOverview.tsx (`pageBreak`, `moreButton`), PostsOverview.css
import SwiftUI
import SocialHubKit

struct AroundYouSection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    @Environment(\.shellMetrics) private var metrics
    let picks: NearbyPicks
    /// The width of the feed column (cards keep a fixed small size and the rows scroll sideways).
    let width: CGFloat

    var body: some View {
        if !picks.isEmpty {
            VStack(alignment: .leading, spacing: 18) {
                Text(L10n.Places.aroundYou)
                    .font(.lexend(22, .bold))
                    .foregroundStyle(theme.ink)
                    .accessibilityAddTraits(.isHeader)
                if !picks.people.isEmpty {
                    row("people", title: L10n.AddContact.peopleNearby, link: L10n.Places.seePeople, section: .people) {
                        ForEach(picks.people) { person in
                            ProfileCardButton(person: person, portraitReveal: false) { model.openPostAuthor(person.id) }
                                .frame(width: personWidth)
                        }
                    }
                }
                if !picks.events.isEmpty {
                    row("events", title: L10n.Events.nearby, link: L10n.Places.seeEvents, section: .events) {
                        ForEach(picks.events) { event in gathering(model.gatheringCard(event), route: .event(event.id)) }
                    }
                }
                if !picks.spaces.isEmpty {
                    row("spaces", title: L10n.Shell.spacesNearby, link: L10n.Places.seeSpaces, section: .spaces) {
                        ForEach(picks.spaces) { space in gathering(model.gatheringCard(space), route: .space(space.id)) }
                    }
                }
            }
            .padding(.top, 18)
            .padding(.bottom, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .top) { Rectangle().fill(theme.line).frame(height: 1) }
            .overlay(alignment: .bottom) { Rectangle().fill(theme.line).frame(height: 1) }
            .padding(.vertical, metrics.wide ? 34 : 26)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(L10n.Places.aroundYou)
            .accessibilityIdentifier("around-you")
        }
    }

    /// 4 across on wide columns (at most 140pt), never under 96pt (web `.around-cards.people`).
    private var personWidth: CGFloat { max(96, min(140, (width - 30) / 4)) }
    /// 2 across, never under 250pt (web `.around-cards.events`, `.spaces`).
    private var gatheringWidth: CGFloat { max(250, (width - 10) / 2) }

    private func row<Cards: View>(_ key: String, title: String, link: String, section: AppSection,
                                  @ViewBuilder cards: () -> Cards) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text(title)
                    .font(.lexend(16, .bold))
                    .foregroundStyle(theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Button {
                    animate(reduced, Motion.page(reduced:)) { model.select(section) }
                } label: {
                    Text(link)
                        .font(.lexend(13, .medium))
                        .foregroundStyle(theme.ink)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 36)
                        .background(Capsule().fill(theme.surface))
                        .overlay(Capsule().strokeBorder(theme.line, lineWidth: 1))
                        .shadow(color: theme.shadow, radius: 6, x: 0, y: 3)
                }
                .buttonStyle(.pressable)
                .accessibilityAddTraits(.isLink)
                .accessibilityIdentifier("around-see-\(key)")
            }
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 10) { cards() }
                    // Room for the cards' shadows inside the scroller.
                    .padding(.horizontal, 4)
                    .padding(.top, 4)
                    .padding(.bottom, 8)
            }
            .scrollIndicators(.hidden)
            .padding(.horizontal, -4)
            .padding(.top, -4)
            .padding(.bottom, -8)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(title)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("around-\(key)")
    }

    private func gathering(_ card: GatheringCardModel, route: Route) -> some View {
        Button {
            animate(reduced, Motion.page(reduced:)) { model.push(route) }
        } label: {
            GatheringCard(card: card)
        }
        .buttonStyle(.pressable)
        .frame(width: gatheringWidth)
        .onPinchOpen { animate(reduced, Motion.page(reduced:)) { model.push(route) } }
        .accessibilityLabel(L10n.Events.viewTitle(title: card.title))
        .accessibilityHint("\(card.line1), \(card.line2). \(card.label)")
        .accessibilityIdentifier("around-\(card.kind.rawValue)-\(card.id)")
    }
}

/// "Show more posts": the next page renders only after a tap ("Loading posts…" while older
/// posts load from the server).
struct ShowMorePostsButton: View {
    @Environment(\.theme) private var theme
    let loading: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(loading ? L10n.Posts.loadingPosts : L10n.Posts.showMorePosts)
                .font(.lexend(14.4, .medium))
                .foregroundStyle(theme.ink)
                .padding(.horizontal, 20)
                .frame(minWidth: 220, minHeight: 44)
                .background(Capsule().fill(theme.surface))
                .overlay(Capsule().strokeBorder(theme.line, lineWidth: 1))
                .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
        }
        .buttonStyle(.pressable)
        .disabled(loading)
        .accessibilityValue(loading ? "Loading" : "")
        .accessibilityIdentifier("show-more-posts")
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
        .padding(.bottom, 26)
    }
}
