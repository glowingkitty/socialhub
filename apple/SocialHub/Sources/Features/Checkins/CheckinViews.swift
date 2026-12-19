// Check-ins at the very top of People (docs/specs/check-ins.md), above the location line: the
// banner ("did you arrive?"), "At 40C3 now" while checked in to an event, "At <space> now" for your
// own space check-in and for people you've met checked in at spaces you saved, and the check-in
// bottom sheet (first space check-in asks who to tell, Nobody preselected).
//
// Web counterparts: frontend/src/lib/components/PeopleCheckins.tsx, CheckinBanner.tsx,
// HereNow.tsx, CheckinSheet.tsx, Checkins.css
import SwiftUI
import SocialHubKit

struct PeopleCheckinsView: View {
    @Environment(AppModel.self) private var model
    let columns: [GridItem]
    let open: (String) -> Void
    /// "Who's here" refreshes this often while People shows.
    private static let refresh: Duration = .seconds(60)

    var body: some View {
        let received = model.spaceCheckinPeople
        let ownSpace = model.checkedInSpace
        let spaceIds = Array(Set((ownSpace.map { [$0.id] } ?? []) + received.keys)).sorted()
        VStack(alignment: .leading, spacing: 0) {
            if let banner = model.checkinBanner {
                CheckinBannerView(banner: banner) {
                    switch banner {
                    case .event(let event): model.openCheckin(.event(event))
                    case .space(let space): model.openCheckin(.space(space))
                    }
                } notNow: {
                    model.dismissCheckin(banner.id)
                }
            }
            if let event = model.checkedInEvent, let own = model.checkins.event {
                HereNowView(kind: .event, place: event.title, until: own.endsAt,
                            people: model.herePeople, count: model.checkins.here?.count ?? 0, columns: columns,
                            leave: { Task { await model.checkOutEvent() } }, open: open)
            }
            ForEach(spaceIds, id: \.self) { id in
                if let space = model.space(id) {
                    let mine = ownSpace?.id == id
                    HereNowView(kind: .space, place: space.title, until: mine ? model.checkins.space?.until : nil,
                                people: (received[id] ?? []).map { HerePerson(person: $0, met: true) }, count: nil, columns: columns,
                                leave: mine ? { Task { await model.checkOutSpace() } } : nil, open: open)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("people-checkins")
        .task {
            await model.loadCheckins()
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.refresh)
                guard !Task.isCancelled else { return }
                if model.checkins.event != nil { await model.refreshHere() }
                model.afterCheckinChange()
            }
        }
    }
}

/// "Your event is on now – did you arrive?" with Not now and Check in.
struct CheckinBannerView: View {
    @Environment(\.theme) private var theme
    let banner: Checkins.Banner
    let checkIn: () -> Void
    let notNow: () -> Void

    private var text: String {
        switch banner {
        case .event: L10n.Checkins.bannerEvent
        case .space(let space): L10n.Checkins.bannerSpace(space: space.title)
        }
    }

    private var place: String {
        switch banner {
        case .event(let event): event.title
        case .space(let space): space.title
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                StrokeGlyph(path: MenuActionIcon.here.path, size: 22)
                    .foregroundStyle(theme.inverse)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(theme.accent))
                VStack(alignment: .leading, spacing: 2) {
                    Text(text).font(.lexend(15.2, .semibold)).foregroundStyle(theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(place).font(.lexend(13.6)).foregroundStyle(theme.muted).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                Button(action: notNow) {
                    Text(L10n.Checkins.notNow).font(.lexend(15, .semibold)).foregroundStyle(theme.ink)
                        .padding(.horizontal, 16).frame(minHeight: 44)
                        .overlay(Capsule().strokeBorder(theme.line, lineWidth: 1))
                }
                .buttonStyle(.pressableFlat)
                .accessibilityIdentifier("checkin-not-now")
                Button(action: checkIn) {
                    HStack(spacing: 6) {
                        StrokeGlyph(path: MenuActionIcon.here.path, size: 18)
                        Text(L10n.Checkins.checkIn).font(.lexend(15, .semibold))
                    }
                    .foregroundStyle(theme.inverse)
                    .padding(.horizontal, 16).frame(minHeight: 44)
                    .background(Capsule().fill(theme.accent))
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("checkin-check-in")
            }
        }
        .padding(.vertical, 14).padding(.horizontal, 16)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(theme.accentSoft))
        .padding(.top, TopBar.height + 12).padding(.bottom, 10)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(text)
        .accessibilityIdentifier("checkin-banner")
    }
}

/// "At 40C3 now": your own check-in with "I left", then the people here as profile cards.
struct HereNowView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    enum Kind { case event, space }
    let kind: Kind
    let place: String
    let until: Date?
    let people: [HerePerson]
    /// Everyone checked in here besides you (event only; includes people without a public profile).
    let count: Int?
    let columns: [GridItem]
    let leave: (() -> Void)?
    let open: (String) -> Void

    var body: some View {
        let hidden = max(0, (count ?? people.count) - people.count)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                StrokeGlyph(path: MenuActionIcon.here.path, size: 18)
                Text(L10n.Checkins.hereNow(place: place)).font(TextRole.groupTitle)
            }
            .foregroundStyle(theme.ink)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            if let until, let leave {
                HStack(spacing: 10) {
                    Text(L10n.Checkins.youreHereUntil(time: L10nFormat.time(until)))
                        .font(.lexend(14.4)).foregroundStyle(theme.ink)
                    Spacer(minLength: 0)
                    Button(action: leave) {
                        HStack(spacing: 6) {
                            StrokeGlyph(path: MenuActionIcon.leave.path, size: 16)
                            Text(L10n.Checkins.iLeft).font(.lexend(14, .semibold))
                        }
                        .foregroundStyle(theme.ink)
                        .padding(.horizontal, 14).frame(minHeight: 44)
                        .overlay(Capsule().strokeBorder(theme.line, lineWidth: 1))
                    }
                    .buttonStyle(.pressableFlat)
                    .disabled(model.checkins.busy)
                    .accessibilityIdentifier("checkin-leave")
                }
                .padding(.vertical, 10).padding(.horizontal, 14)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.surfaceSoft))
            }
            if !people.isEmpty {
                LazyVGrid(columns: columns, alignment: .leading, spacing: CollectionLayout.gap) {
                    ForEach(people, id: \.person.id) { entry in
                        VStack(alignment: .leading, spacing: 4) {
                            ProfileCardButton(person: entry.person, portraitReveal: false, firstNameOnly: true, compact: true) { open(entry.person.id) }
                            HStack(spacing: 4) {
                                if entry.met { AudienceIconView(kind: .met, size: 13) }
                                Text(kind == .event ? L10n.Checkins.atTheEvent : L10n.Checkins.atTheSpace)
                            }
                            .font(.lexend(12)).foregroundStyle(theme.muted)
                        }
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("here-person-\(entry.person.id)")
                    }
                }
            } else if kind == .event {
                Text(L10n.Checkins.nobodyElse).font(.lexend(13.6)).foregroundStyle(theme.muted)
                    .accessibilityIdentifier("here-empty")
            }
            if kind == .event && hidden > 0 {
                Text(L10n.Checkins.othersHidden(count: hidden)).font(.lexend(13.6)).foregroundStyle(theme.muted)
                    .accessibilityIdentifier("here-hidden")
            }
        }
        .padding(.top, 12).padding(.bottom, 18)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Checkins.hereNow(place: place))
        .accessibilityIdentifier(kind == .event ? "here-now-event" : "here-now-space")
    }
}

/// The check-in bottom sheet: what, where, who sees it, and "I'm here".
struct CheckinSheetView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let target: CheckinSheetTarget
    @State private var audience: Checkins.Audience = Checkins.firstAskAudience
    @State private var notify = false
    @State private var ready = false

    private var ask: Bool {
        if case .space = target { return !model.checkins.settings.asked }
        return false
    }

    private var title: String {
        switch target {
        case .event(let event): event.title
        case .space(let space): space.title
        }
    }

    private var place: String {
        switch target {
        case .event(let event): [event.date, event.time, event.venue].filter { !$0.isEmpty }.joined(separator: " · ")
        case .space(let space): space.address
        }
    }

    var body: some View {
        BottomSheet(title: title, closeIdentifier: "checkin-sheet-close", identifier: "checkin-sheet",
                    footer: AnyView(goButton), close: { model.closeCheckinSheet() }) {
            VStack(alignment: .leading, spacing: 0) {
                if !place.isEmpty {
                    Text(place).font(.lexend(14.4)).foregroundStyle(theme.muted).padding(.bottom, 8)
                }
                Text(explain).font(.lexend(15)).foregroundStyle(theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 14)
                if ask {
                    Text(L10n.Checkins.whoToTell).font(.lexend(15, .semibold)).foregroundStyle(theme.ink)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.bottom, 8)
                    VStack(spacing: 8) {
                        option(.nobody, L10n.Checkins.audienceNobody, L10n.Checkins.audienceNobodyHint)
                        option(.met, L10n.Checkins.audienceMet, L10n.Checkins.audienceMetHint)
                        option(.close, L10n.Checkins.audienceClose, L10n.Checkins.audienceCloseHint)
                        SettingsCheckbox(title: L10n.Checkins.alsoNotify, on: notify && audience != .nobody,
                                         disabled: audience == .nobody, identifier: "checkin-also-notify") { notify = $0 }
                        Text(L10n.Checkins.alsoNotifyHint).font(.lexend(12.8)).foregroundStyle(theme.muted)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
        .onAppear {
            guard !ready else { return }
            ready = true
            let settings = model.checkins.settings
            audience = ask ? Checkins.firstAskAudience : settings.audience
            notify = ask ? false : settings.notify
        }
    }

    private var explain: String {
        if case .event = target { return L10n.Checkins.eventExplain }
        return L10n.Checkins.spaceExplain
    }

    private var goButton: some View {
        Button {
            Task {
                switch target {
                case .event(let event): await model.checkIn(event: event)
                case .space(let space): await model.checkIn(space: space, audience: audience, notify: audience != .nobody && notify)
                }
            }
        } label: {
            HStack(spacing: 6) {
                StrokeGlyph(path: MenuActionIcon.here.path, size: 18)
                Text(L10n.Checkins.imHere).font(.lexend(16, .semibold))
            }
            .foregroundStyle(theme.inverse)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(Capsule().fill(theme.accent))
        }
        .buttonStyle(.pressable)
        .disabled(model.checkins.busy)
        .accessibilityIdentifier("checkin-im-here")
    }

    private func option(_ value: Checkins.Audience, _ label: String, _ hint: String) -> some View {
        let selected = audience == value
        return Button { audience = value } label: {
            HStack(spacing: 10) {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(selected ? theme.accent : theme.muted)
                    .accessibilityHidden(true)
                Group {
                    switch value {
                    case .nobody: StrokeGlyph(path: MenuActionIcon.lock.path, size: 18)
                    case .met: AudienceIconView(kind: .met, size: 18)
                    case .close: AudienceIconView(kind: .close, size: 18)
                    }
                }
                .foregroundStyle(theme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(label).font(.lexend(15, .semibold)).foregroundStyle(theme.ink)
                    Text(hint).font(.lexend(12.8)).foregroundStyle(theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 10).padding(.horizontal, 12)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(selected ? theme.accentSoft : theme.surface))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(selected ? theme.accent : theme.line, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .accessibilityIdentifier("checkin-audience-\(value.rawValue)")
    }
}
