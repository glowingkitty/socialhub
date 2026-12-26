// Building blocks of the event and space detail pages: the page frame (sticky "‹ Events"
// breadcrumb at 70pt, content from 134pt with 15pt gutters), the hero photo, the centred
// "Christopher and 2 others are going" row, the info box and the familiar-face chips.
//
// Web counterparts: frontend/src/lib/pages/EventsPage.tsx/.css and SpacesPage.tsx/.css
// (.back, .hero, .attending/.visitors, .venue/.location, .people)
import SwiftUI
import SocialHubKit

/// Detail page frame: scrolls under the shell's top bar; the breadcrumb stays at the top.
struct GatheringDetailPage<Content: View>: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    @Environment(\.scrollChrome) private var chrome
    var identifier: String
    var breadcrumb: String? = nil
    @ViewBuilder var content: () -> Content

    var body: some View {
        ScrollView {
            // Full width with 15pt gutters, no cap (web .detail below 900px wide).
            content()
                .padding(.horizontal, 15)
                .frame(maxWidth: .infinity)
                .padding(.top, 134)
                .padding(.bottom, 130)
        }
        .collapsesViewOptions(onCollapse: chrome.collapse)
        .scrollIndicators(.hidden)
        .overlay(alignment: .topLeading) {
            Breadcrumb(title: breadcrumb ?? model.breadcrumbTitle) {
                animate(reduced, Motion.page(reduced:)) { model.pop() }
            }
            .padding(.leading, 6)
            .padding(.top, chrome.breadcrumbTop(70))
            .animation(reduced ? nil : Motion.chrome, value: chrome.hidden)
        }
        .background(theme.page)
        .onPinchClose(enabled: true) {
            animate(reduced, Motion.page(reduced:)) { model.pop() }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(identifier)
    }
}

/// 200pt photo with 22.4pt corners (web .hero); at most 45% of a short landscape screen
/// (LandscapeLayout.coverHeight; web landscape.css).
struct GatheringHero: View {
    @Environment(\.screenLayout) private var screen
    let image: String
    let title: String
    let placeholderKey: String
    var body: some View {
        if !image.isEmpty {
            WebPhoto(path: image, placeholderKey: placeholderKey)
                .frame(maxWidth: .infinity)
                .frame(height: CGFloat(LandscapeLayout.coverHeight(regular: 200, screenHeight: Double(screen.height), short: screen.shortLandscape)))
                .clipShape(RoundedRectangle(cornerRadius: 22.4, style: .continuous))
                .accessibilityElement()
                .accessibilityLabel(title)
                .accessibilityAddTraits(.isImage)
        }
    }
}

/// Up to three overlapping 22.4pt faces (each opens the profile) and the sentence.
struct FamiliarRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    let personIds: [String]
    let text: String

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: -8) {
                ForEach(Array(personIds.prefix(3)), id: \.self) { id in
                    Button {
                        animate(reduced, Motion.page(reduced:)) { model.push(.person(id)) }
                    } label: {
                        Avatar(path: model.person(id)?.avatar, size: 22.4, id: id, name: model.person(id)?.name)
                            .overlay(Circle().strokeBorder(theme.page, lineWidth: 1))
                    }
                    .buttonStyle(.pressableFlat)
                    .accessibilityLabel(L10n.Events.viewProfile(name: model.person(id)?.name ?? id))
                }
            }
            Text(text)
                .font(.lexend(13.6))
                .foregroundStyle(theme.muted)
                .multilineTextAlignment(.center)
                .padding(.leading, personIds.isEmpty ? 0 : 7.2)
        }
        .frame(maxWidth: .infinity)
    }
}

/// Rounded info box (surface-soft, 16pt radius and padding, 8pt gaps).
struct GatheringInfoBox<Content: View>: View {
    @Environment(\.theme) private var theme
    @ViewBuilder var content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: 8) { content() }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.surfaceSoft))
    }
}

/// Small muted line (12pt): eyebrows (`paragraph: false`, web span, 15pt line) and the
/// address/hours paragraphs (web p, 18.6pt line).
struct GatheringInfoLine: View {
    @Environment(\.theme) private var theme
    let text: String
    var paragraph = true
    var query = ""
    var body: some View {
        Text(SearchHighlight.text(text, query: query, theme: theme)).font(.lexend(12)).foregroundStyle(theme.muted)
            .padding(.vertical, paragraph ? 1.8 : 0)
    }
}

/// "People you know who are going" / "Familiar faces": a heading and wrapping person chips.
struct FamiliarPeople: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    let title: String
    let personIds: [String]
    let empty: String

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text(title)
                .font(.lexend(16, .bold))
                .foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
            if personIds.isEmpty {
                Text(empty).font(.lexend(12.8)).foregroundStyle(theme.muted)
            } else {
                FlowLayout(spacing: 16) {
                    ForEach(personIds, id: \.self) { id in chip(id) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func chip(_ id: String) -> some View {
        let person = model.person(id)
        return Button {
            animate(reduced, Motion.page(reduced:)) { model.push(.person(id)) }
        } label: {
            HStack(spacing: 9.6) {
                Avatar(path: person?.avatar, size: 32, id: person?.id, name: person?.name)
                Text(person?.name ?? id)
                    .font(.lexend(12.8))
                    .foregroundStyle(theme.ink)
                    .padding(.trailing, 6)
            }
            .padding(8)
            .background(Capsule().fill(theme.surfaceSoft))
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(person?.name ?? id)
        .accessibilityHint(L10n.Events.a11yOpensProfile)
        .accessibilityIdentifier("familiar-\(id)")
    }
}

/// Shown when a detail route points at something that no longer exists (e.g. after reset).
struct GatheringMissing: View {
    @Environment(\.theme) private var theme
    let text: String
    var body: some View {
        Text(text).font(.lexend(16)).foregroundStyle(theme.muted)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 44)
    }
}

/// A space or event opened by id (a chat mention) that this account can't see: a private event,
/// a removed space. The list loads once first, in case it simply wasn't yet
/// (docs/specs/chat-mentions.md; web GatheringUnavailable.tsx, GatheringUnavailable.css).
struct GatheringUnavailable: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    let kind: GatheringKind
    /// The id that was opened; an event nobody lists (over, old notice) is asked from the server.
    var id: String? = nil
    @State private var loading = true

    var body: some View {
        Group {
            if loading {
                Text(kind == .event ? L10n.Events.loadingEvent : L10n.Spaces.loadingSpace).font(.lexend(16)).foregroundStyle(theme.muted)
                    .frame(maxWidth: .infinity).padding(.vertical, 44)
            } else {
                VStack(spacing: 6.4) {
                    Text(kind == .event ? L10n.Events.unavailableTitle : L10n.Spaces.unavailableTitle).font(.lexend(17.6, .semibold)).foregroundStyle(theme.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text(kind == .event ? L10n.Events.unavailableBody : L10n.Spaces.unavailableBody)
                        .font(.lexend(14.4)).foregroundStyle(theme.muted).multilineTextAlignment(.center)
                }
                .padding(20)
                .frame(maxWidth: .infinity)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.surfaceSoft))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(theme.line, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                .padding(16)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("gathering-unavailable")
            }
        }
        .task {
            if kind == .event { model.refreshEvents() } else { model.refreshSpaces() }
            if kind == .event, let id { await model.openUnlisted(id) }
            // The refresh runs in its own task; give it a moment before saying it isn't there.
            try? await Task.sleep(for: .seconds(model.guest.isLive ? 2.5 : 0))
            loading = false
        }
    }

}

// Web counterpart: GatheringAction.tsx and GatheringAction.css.
struct GatheringRoundAction: View {
    @Environment(\.theme) private var theme
    let title: String
    let symbol: String
    let identifier: String
    var selected = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Group {
                    if symbol == "share" { IconView(.share, size: 22) }
                    else { Image(systemName: symbol).font(.system(size: 21, weight: .medium)) }
                }
                .foregroundStyle(selected ? theme.inverse : theme.ink)
                .frame(width: 48, height: 48)
                .background(selected ? theme.accent : theme.surfaceStrong, in: Circle())
                .shadow(color: theme.shadow, radius: 5, x: 0, y: 3)
                Text(title)
                    .font(.lexend(12))
                    .foregroundStyle(theme.ink)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(width: 68)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }
}

func gatheringMapsURL(point: GeoPoint, label: String) -> URL? {
    var url = URLComponents(string: "https://maps.apple.com/")
    url?.queryItems = [
        URLQueryItem(name: "ll", value: "\(point.latitude),\(point.longitude)"),
        URLQueryItem(name: "q", value: label)
    ]
    return url?.url
}
