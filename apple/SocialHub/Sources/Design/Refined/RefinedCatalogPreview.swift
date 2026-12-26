// The "Refined design" section of the design catalog (`-SHDesign`): every shared part in its states, in
// the catalog's palette and appearance, whether the switch is on or off. All names are made up.
//
// Web counterpart: the component previews of the parts (`/dev/preview/<Component>`)
import SwiftUI
import SocialHubKit

struct RefinedCatalogPreview: View {
    let palette: String
    let dark: Bool
    let paired: Bool

    @State private var remembered = RefinedDesign.stored
    @State private var alerts = true
    @State private var quiet = false
    @State private var audience = "friends"
    @State private var topic = "all"
    @State private var topics: Set<String> = ["art"]
    @State private var tab = AppSection.people.rawValue
    @State private var folded = false
    @State private var grid = true
    @State private var map = false
    @State private var going = false
    @State private var sheet: Sample?

    private struct Sample: Identifiable {
        let id: String
        var art: RefinedSheetArt?
        var tint: Color?
    }

    private var theme: Theme { .refined(palette: palette, dark: dark) }

    var body: some View {
        VStack(alignment: .leading, spacing: 32) {
            choice
            icons
            buttons
            settings
            pills
            people
            cards
            opened
            sheets
            shell
        }
        .padding(RefinedTokens.gutter)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(theme.ink)
        .background(theme.page, in: RoundedRectangle(cornerRadius: RefinedTokens.radius, style: .continuous))
        .environment(\.theme, theme)
        .refinedSheet(item: $sheet) { sample in
            RefinedSheet(title: "Who sees this?", note: "Only people you know.", art: sample.art, tint: sample.tint,
                         footer: AnyView(RefinedMainButton(title: "Done", icon: .check, minWidth: 200, height: 56, identifier: "refined-sheet-done") { sheet = nil }),
                         identifier: "refined-sheet", close: { sheet = nil }) {
                RefinedChoiceRows(choices: audiences, selection: $audience)
            }
        }
    }

    // MARK: Parts

    /// Remembered on this device and used from the next start.
    private var choice: some View {
        part("Switch", note: RefinedDesign.isOn ? "The app runs in the refined design." : "The app runs in today's design.") {
            RefinedCard {
                RefinedSwitchRow(icon: .palette, title: "Refined design", detail: "From the next start of the app", hue: .app,
                                 identifier: "refined-remember", isOn: Binding(get: { remembered == .refined }, set: { on in
                    remembered = on ? .refined : .current
                    RefinedDesign.remember(remembered)
                }))
            }
        }
    }

    private var icons: some View {
        part("Icons", note: "Lucide, 24-unit box, line width 2") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 36))], spacing: 12) {
                ForEach(LucideIcon.allCases, id: \.self) { RefinedIcon($0) }
            }
        }
    }

    private var buttons: some View {
        part("Buttons", note: "Round, main, three in a row, section heading") {
            HStack(spacing: 12) {
                RefinedRoundButton(icon: .search, label: "Search") {}
                RefinedRoundButton(icon: .share2, label: "Share", tone: .surface, floating: true) {}
                RefinedRoundButton(icon: .bookmark, label: "Save", tone: .soft, filled: true) {}
                RefinedRoundButton(icon: .plus, label: "Add", tone: .primary) {}
                RefinedRoundButton(icon: .ellipsis, label: "More") {}.disabled(true)
            }
            RefinedActionRow(leading: .init(icon: .share2, label: "Share") {}, trailing: .init(icon: .bell, label: "Remind me", chosen: going) { going.toggle() }) {
                RefinedMainButton(title: going ? "Going" : "Join", icon: going ? .check : .calendarPlus, chosen: going, identifier: "refined-main") { going.toggle() }
            }
            RefinedMainButton(title: "Not possible", icon: .ban) {}.disabled(true)
            RefinedSectionHeader(icon: .calendar, title: "Events", kicker: "This week")
        }
    }

    private var settings: some View {
        part("Settings", note: "Switch, value, arrow, choices; four colours") {
            RefinedSettingsSection(title: "Notifications") {
                RefinedCard {
                    RefinedSwitchRow(icon: .bell, title: "Messages", detail: "New messages and replies", identifier: "refined-switch", isOn: $alerts)
                    RefinedSwitchRow(icon: .volume2, title: "Sounds", isOn: $quiet)
                    RefinedLinkRow(icon: .sunset, title: "Quiet hours", value: "22:00 to 07:00") {}
                }
            }
            .refinedHue(.app)
            RefinedCard {
                RefinedLinkRow(icon: .userRound, title: "Account", detail: "Name, picture, link", hue: .you, menu: true) {}
                RefinedLinkRow(icon: .lock, title: "Privacy", hue: .safety, menu: true) {}
                RefinedLinkRow(icon: .scale, title: "Legal", hue: .help, external: true, menu: true) {}
                RefinedValueRow(icon: .circleHelp, title: "Version", value: "2.0", hue: .help)
                RefinedCommandRow(icon: .trash2, title: "Delete account", hue: .danger) {}
            }
            RefinedChoiceRows(choices: audiences, selection: $audience)
            RefinedNotice(icon: .circleHelp, text: "Changes count from now on.")
        }
    }

    private var pills: some View {
        part("Choice pills", note: "One, and several") {
            RefinedChoicePills(label: "Topic", choices: topicChoices, selection: $topic)
            RefinedChoicePills(label: "Topics", choices: Array(topicChoices.dropFirst()), selections: $topics)
        }
    }

    private var people: some View {
        part("Person tiles") {
            RefinedTileGrid {
                ForEach(["Rowan", "Alexandria Montgomery", "Kim"], id: \.self) { name in
                    RefinedPersonTile(name: name, note: "Likes climbing", label: name) {} picture: { DemoPicture(key: name, shape: .square) }
                }
            }
            HStack(spacing: 8) {
                ForEach(["Robin", "Noor", "Sasha", "Jules"], id: \.self) { name in
                    RefinedPersonTile(name: name, compact: true, label: name) {} picture: { DemoPicture(key: name, shape: .square) }
                }
            }
            .frame(maxWidth: 420)
        }
    }

    private var cards: some View {
        part("Item cards") {
            let layout = paired ? AnyLayout(HStackLayout(alignment: .top, spacing: 16)) : AnyLayout(VStackLayout(spacing: 16))
            layout {
                RefinedItemCard(title: "Sunday drawing circle", meta: "15:00 · Open studio", tile: .date(small: "Oct", large: "25"),
                                badges: ["Online"], faces: faces, people: "Rowan and 2 others",
                                action: .init(icon: going ? .check : .calendarPlus, label: going ? "Going" : "Join", chosen: going) { going.toggle() },
                                openLabel: "Sunday drawing circle, 25 October, 15:00", open: {}) { DemoPicture(key: "refined-card") }
                RefinedItemCard(title: "A garden for the whole street, with a shed that everybody can use", meta: "Project · 1.8 km",
                                tile: .icon(.sprout), people: "4 people", openLabel: "A garden for the whole street", open: {})
            }
        }
    }

    private var opened: some View {
        part("Back pill and section titles", note: "Open, half way, closed") {
            RefinedBackPill(title: "Events") {}
            RefinedBackPill(title: "Events") {}.environment(\.inContextPane, true)
            HStack(spacing: 0) {
                RefinedTabLabel(title: "About", icon: .sparkles, distance: 0)
                RefinedTabLabel(title: "People", icon: .users, distance: 0.5)
                RefinedTabLabel(title: "Place", distance: 1)
            }
        }
    }

    private var sheets: some View {
        part("Sheets", note: "Drawn picture, only a colour, plain") {
            FlowLayout(spacing: 12) {
                ForEach(RefinedSheetArt.allCases, id: \.self) { art in
                    Button { sheet = Sample(id: art.rawValue, art: art) } label: {
                        RefinedSheetArtView(art: art).frame(width: 148, height: 84)
                            .clipShape(RoundedRectangle(cornerRadius: RefinedTokens.radiusTile, style: .continuous))
                    }
                    .buttonStyle(.pressableFlat)
                    .accessibilityLabel(art.rawValue)
                    .accessibilityIdentifier("refined-sheet-\(art.rawValue)")
                }
                RefinedMainButton(title: "Colour", height: 44) { sheet = Sample(id: "tint", tint: .rgba(RefinedTokens.settingsApp)) }
                RefinedMainButton(title: "Plain", height: 44, identifier: "refined-sheet-plain") { sheet = Sample(id: "plain") }
            }
        }
    }

    private var shell: some View {
        part("Bottom bar and view buttons") {
            RefinedBottomBar(items: AppSection.tabs.map { RefinedBarItem(id: $0.rawValue, icon: barIcon($0), title: $0.title, badge: $0 == .people ? "3" : nil) },
                             current: tab) { tab = $0 }
            HStack(alignment: .bottom, spacing: 16) {
                RefinedViewButtons(buttons: viewButtons, collapsed: folded, expand: { folded = false })
                RefinedRoundButton(icon: .chevronDown, label: "Fold") { folded.toggle() }
                Spacer(minLength: 0)
                RefinedAddButton(label: "Add", identifier: "refined-add") {}
            }
        }
    }

    // MARK: Samples

    private var viewButtons: [RefinedViewButton] {
        [
            .init(id: "search", icon: .search, label: "Search", identifier: "refined-search") {},
            .init(id: "grid", icon: grid ? .text : .layoutGrid, label: "Grid", identifier: "refined-grid") { grid.toggle() },
            .init(id: "map", icon: .map, label: "Map", active: map, identifier: "refined-map") { map.toggle() },
            .init(id: "filter", icon: .funnel, label: "Filter", count: 2, marked: true, identifier: "refined-filter") {},
        ]
    }

    private var audiences: [RefinedChoice<String>] {
        [
            .init(value: "friends", title: "Friends", detail: "People you have met", icon: .users),
            .init(value: "everyone", title: "Everyone", icon: .globe),
        ]
    }

    private var topicChoices: [RefinedChoice<String>] {
        [
            .init(value: "all", title: "All"),
            .init(value: "art", title: "Art", icon: .palette),
            .init(value: "outdoors", title: "Outdoors", icon: .trees),
            .init(value: "music", title: "Music", icon: .music),
            .init(value: "food", title: "Food", icon: .utensils),
            .init(value: "repair", title: "Repairs", icon: .wrench),
        ]
    }

    private var faces: [RefinedFace] {
        ["Rowan", "Robin", "Noor"].map { RefinedFace(id: PeopleDirectory.contactPrefix + $0, name: $0, avatar: "") }
    }

    private func barIcon(_ section: AppSection) -> ShIcon {
        switch section {
        case .people: .people
        case .posts: .posts
        case .events: .events
        case .spaces: .spaces
        default: .chats
        }
    }

    private func part<Content: View>(_ title: String, note: String? = nil, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(RefinedText.bodyStrong).accessibilityAddTraits(.isHeader)
                if let note { Text(note).font(RefinedText.small).foregroundStyle(theme.muted) }
            }
            content()
        }
    }
}
