// "Where are you" of the refined design: the whole map with the area where people you've met see you, and
// one card to change it. It opens from the pill at the top of People, or when the list is pulled past its top.
//
// Everything chosen here is a draft: nothing changes or is shared before "Show me here". Only "Update when I
// travel" applies at once, as a preference of this device.
//
// Web counterparts: frontend/src/lib/components/PeopleWhere.tsx, PeopleWhere.css, PeopleLocation.tsx (the pill)
import SwiftUI
import MapKit
import SocialHubKit

/// "Shown around Berlin Mitte" at the top of People.
struct PeopleWherePill: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    var body: some View {
        if let place = model.shownPlace {
            Button { model.peopleWhereOpen = true } label: {
                HStack(spacing: 8) {
                    RefinedIcon(.mapPin, size: 18).foregroundStyle(theme.accent)
                    Text(L10n.People.shownAround(place: place)).font(RefinedText.caption).foregroundStyle(theme.ink).lineLimit(1)
                    RefinedIcon(.chevronDown, size: 18).foregroundStyle(theme.accent)
                }
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .background(Capsule().fill(theme.surface))
                .contentShape(Capsule())
            }
            .buttonStyle(.pressableFlat)
            .accessibilityIdentifier("people-location-line")
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .task { await model.autoCheckLocation() }
        }
    }
}

struct PeopleWhereView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    @State private var visible = false
    @State private var drag: CGFloat = 0
    @State private var draft = Draft.current
    @State private var status = Status.idle
    @State private var query = ""
    @State private var options: [Option] = []
    @FocusState private var searching: Bool
    @AccessibilityFocusState private var titleFocused: Bool

    private enum Status { case idle, detecting, failed, saving }
    private enum Draft {
        case current, home
        case device(OwnLocation.Shown?)
        case manual(Option)
    }
    private struct Option: Hashable {
        var city: String
        var area: String? = nil
        var country: String? = nil
        var point: GeoPoint? = nil
        var label: String { area.map { L10n.People.placeWithArea(city: city, area: $0) } ?? city }
    }

    private var shown: OwnLocation.Shown? {
        switch draft {
        case .current: model.ownLocation.current
        case .home: nil
        case .device(let found): found
        case .manual(let option): .init(city: option.city, area: option.area, country: option.country, source: .manual, at: 0, point: option.point)
        }
    }
    private var name: String { OwnLocation.place(shown, home: model.ownHomeCity) ?? model.state.me.currentCity ?? "" }

    var body: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width >= 700
            ZStack(alignment: .top) {
                map(height: proxy.size.height + proxy.safeAreaInsets.top + proxy.safeAreaInsets.bottom, wide: wide)
                    .ignoresSafeArea()
                    .gesture(swipe(proxy.size.height))
                VStack(spacing: 16) {
                    Spacer()
                    HStack {
                        Spacer()
                        locate(wide: wide)
                    }
                    card
                }
                .frame(maxWidth: wide ? 420 : .infinity)
                .padding(.horizontal, 16)
                .padding(.bottom, max(8, 24 - proxy.safeAreaInsets.bottom))
                top
                    .frame(maxWidth: wide ? 520 : .infinity)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .offset(y: reduced ? 0 : visible ? min(0, drag) : -(proxy.size.height + 120))
            .opacity(visible || !reduced ? 1 : 0)
        }
        .onAppear {
            model.locationHintDone()
            withAnimation(slide) { visible = true }
            titleFocused = true
        }
        .task(id: query) { await search() }
        .onKeyPress(.escape) {
            leave()
            return .handled
        }
        .accessibilityAction(.escape, leave)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityIdentifier("people-location-panel")
        .holdsShellControls()
    }

    // MARK: Map

    /// The area sits above the card. The map moves with it, not by hand: a swipe up closes it.
    private func map(height: CGFloat, wide: Bool) -> some View {
        let centre: CGFloat = wide ? 360 : 300
        let radius = OwnLocation.radius(shown)
        return ZStack(alignment: .top) {
            theme.surfaceStrong
            if let point = model.point(of: shown) {
                let place = CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude)
                Map(initialPosition: .region(MKCoordinateRegion(center: place, latitudinalMeters: radius * 3, longitudinalMeters: radius * 3)),
                    interactionModes: []) {
                    MapCircle(center: place, radius: radius)
                        .foregroundStyle(theme.accent.opacity(0.18))
                        .stroke(theme.accent, lineWidth: 2)
                }
                .safeAreaPadding(.bottom, max(0, height - 2 * centre))
                .id("\(point.latitude),\(point.longitude),\(radius)")
                HStack(spacing: 8) {
                    RefinedIcon(.mapPin, size: wide ? 24 : 20)
                    Text(name).font(.lexend(wide ? 20 : 17, .semibold)).lineLimit(1)
                }
                .foregroundStyle(theme.inverse)
                .padding(.leading, 12)
                .padding(.trailing, 18)
                .frame(height: wide ? 52 : 44)
                .background(Capsule().fill(theme.accent))
                .padding(.horizontal, 24)
                .padding(.top, centre - (wide ? 26 : 22))
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { searching = false }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.People.locationArea(place: name))
        .accessibilityIdentifier("people-location-map")
    }

    private func locate(wide: Bool) -> some View {
        RefinedRoundButton(icon: .navigation, label: status == .detecting ? L10n.People.locationDetecting : L10n.People.locationUseDevice,
                           tone: .surface, size: wide ? 52 : 56, iconSize: wide ? 24 : 26, identifier: "people-location-device") {
            Task { await detect() }
        }
        .disabled(status == .detecting)
    }

    // MARK: Search

    private var top: some View {
        HStack(alignment: .top, spacing: 10) {
            RefinedRoundButton(icon: .x, label: L10n.Common.close, tone: .surface, size: 52, iconSize: 24, identifier: "people-location-done",
                               action: close)
            VStack(spacing: 8) {
                HStack(spacing: 12) {
                    RefinedIcon(.search, size: 20).foregroundStyle(theme.muted)
                    TextField("", text: $query, prompt: Text(L10n.People.locationCityPlaceholder).foregroundStyle(theme.muted))
                        .textFieldStyle(.plain)
                        .font(RefinedText.body)
                        .foregroundStyle(theme.ink)
                        .focused($searching)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.words)
                        #endif
                        .submitLabel(.search)
                        .onSubmit {
                            let typed = query.trimmingCharacters(in: .whitespaces)
                            if !typed.isEmpty { choose(options.first ?? Option(city: typed)) }
                        }
                        .accessibilityLabel(L10n.People.locationChoose)
                        .accessibilityIdentifier("people-location-search")
                }
                .padding(.horizontal, 18)
                .frame(minHeight: 52)
                .background(Capsule().fill(theme.surface))
                if searching { found }
            }
        }
    }

    @ViewBuilder private var found: some View {
        if !options.isEmpty {
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(options, id: \.self) { option in
                        Button { choose(option) } label: {
                            HStack(spacing: 12) {
                                Text(option.label).font(RefinedText.bodyMedium).foregroundStyle(theme.ink)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                if let country = option.country { Text(country).font(RefinedText.small).foregroundStyle(theme.muted) }
                            }
                            .multilineTextAlignment(.leading)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .frame(minHeight: 48)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.pressableFlat)
                        .accessibilityIdentifier("people-location-option-\(option.label)")
                    }
                }
                .padding(8)
            }
            .scrollBounceBehavior(.basedOnSize)
            .fixedSize(horizontal: false, vertical: options.count < 6)
            .frame(maxHeight: 320)
            .modifier(WherePanel())
        } else if query.trimmingCharacters(in: .whitespaces).isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text(L10n.People.locationPrivacy).accessibilityIdentifier("people-location-privacy")
                Text(model.ownHomeCity.map { L10n.People.locationHome(city: $0) } ?? L10n.People.locationNoHome)
                Button(model.ownHomeCity == nil ? L10n.People.locationSetHome : L10n.People.locationChangeHome) {
                    close()
                    model.openOwnProfile()
                }
                .buttonStyle(.plain)
                .foregroundStyle(theme.accent)
                .frame(minHeight: 44)
            }
            .font(RefinedText.value)
            .foregroundStyle(theme.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
            .modifier(WherePanel())
        }
    }

    // MARK: Card

    private var card: some View {
        VStack(spacing: 14) {
            VStack(spacing: 0) {
                Text(L10n.People.locationSeenIn).font(RefinedText.value).foregroundStyle(theme.muted)
                Text(name).font(.lexend(28, .semibold, relativeTo: .title)).foregroundStyle(theme.ink)
            }
            .multilineTextAlignment(.center)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .accessibilityFocused($titleFocused)
            if status == .failed || status == .detecting {
                Text(status == .failed ? L10n.People.locationFailed : L10n.People.locationDetecting)
                    .font(RefinedText.value).foregroundStyle(theme.muted).multilineTextAlignment(.center)
            }
            cities
            travel
            RefinedMainButton(title: L10n.People.locationShowHere, icon: .check, maxWidth: .infinity, height: 56,
                              identifier: "people-location-confirm") { Task { await confirm() } }
                .disabled(status == .saving || status == .detecting)
        }
        .padding(.horizontal, 16)
        .padding(.top, 18)
        .padding(.bottom, 16)
        .background { RoundedRectangle(cornerRadius: 32, style: .continuous).fill(theme.surface).refinedFloat() }
    }

    @ViewBuilder private var cities: some View {
        let current = model.ownLocation.current
        if model.ownHomeCity != nil || current != nil {
            HStack(spacing: 8) {
                if model.ownHomeCity != nil {
                    city(.house, L10n.People.locationHomeShort, on: shown == nil, id: "people-location-home") { draft = .home }
                }
                if let current, let place = OwnLocation.place(current, home: nil) {
                    city(.history, place, on: shown != nil && name == place, id: "people-location-current") { draft = .current }
                }
            }
        }
    }

    private func city(_ icon: LucideIcon, _ title: String, on: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button {
            status = .idle
            action()
        } label: {
            HStack(spacing: 8) {
                RefinedIcon(icon, size: 18)
                Text(title).font(RefinedText.caption).lineLimit(1)
            }
            .foregroundStyle(on ? theme.accent : theme.ink)
            .padding(.leading, 12)
            .padding(.trailing, 14)
            .frame(minHeight: 44)
            .background(Capsule().fill(on ? theme.accentSoft : theme.surfaceStrong))
            .contentShape(Capsule())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier(id)
    }

    private var travel: some View {
        let on = model.ownLocation.auto
        return Button { model.setLocationAuto(!on) } label: {
            HStack(spacing: 14) {
                RefinedIcon(.plane, size: 21).foregroundStyle(theme.accent)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(theme.surfaceStrong))
                Text(L10n.People.locationAuto).font(RefinedText.bodyMedium).foregroundStyle(theme.ink)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                RefinedSwitch(isOn: on)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.People.locationAuto)
        .accessibilityHint(L10n.People.locationAutoHint)
        .accessibilityValue(on ? L10n.Common.on : L10n.Common.off)
        .accessibilityAddTraits([.isButton, .isToggle])
        .accessibilityAction { model.setLocationAuto(!on) }
        .accessibilityIdentifier("people-location-auto")
    }

    // MARK: Actions

    private var slide: Animation { reduced ? .easeOut(duration: 0.14) : .easeInOut(duration: 0.42) }

    private func close() {
        searching = false
        withAnimation(slide) { visible = false } completion: { model.peopleWhereOpen = false }
    }

    private func leave() {
        if searching { searching = false; query = "" } else { close() }
    }

    /// The map goes back up with a swipe, as it came down.
    private func swipe(_ height: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 10)
            .onChanged { drag = $0.translation.height }
            .onEnded { value in
                if value.translation.height < -136 {
                    close()
                } else {
                    withAnimation(slide) { drag = 0 }
                }
            }
    }

    private func choose(_ option: Option) {
        draft = .manual(option)
        status = .idle
        query = ""
        options = []
        searching = false
    }

    private func detect() async {
        status = .detecting
        do {
            draft = .device(try await model.detectLocation())
            status = .idle
        } catch {
            status = .failed
        }
    }

    private func confirm() async {
        status = .saving
        switch draft {
        case .current: break
        case .home: await model.backHome()
        case .device(let found): await model.showDetected(found)
        case .manual(let option): await model.chooseLocation(city: option.city, area: option.area, point: option.point, country: option.country)
        }
        status = .idle
        close()
    }

    private func search() async {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard text.count >= 2 else { options = []; return }
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        let found = (try? await PlaceLookup.shownPlaces(text)) ?? []
        guard !Task.isCancelled else { return }
        options = found.map { Option(city: $0.city, area: $0.area, country: $0.country, point: $0.point) }
    }
}

private struct WherePanel: ViewModifier {
    @Environment(\.theme) private var theme
    func body(content: Content) -> some View {
        content.background { RoundedRectangle(cornerRadius: 26, style: .continuous).fill(theme.surface).refinedFloat() }
    }
}
