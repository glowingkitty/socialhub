// "Shown around Berlin Mitte" at the very top of People (docs/specs/people-location.md), in the
// section-caption (kicker) style. Tapping it, or pulling the list down past its top (PeopleScreen,
// SectionScroll `onPull`), reveals a map with the area where people you've met see you, and lets
// you pick another city or area, use this device's (reduced-accuracy) location, or go back to
// your home city. A small hint teaches the pull the first couple of times.
//
// Web counterpart: frontend/src/lib/components/PeopleLocation.tsx
import SwiftUI
import MapKit
import SocialHubKit

struct PeopleLocationView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    @Binding var open: Bool
    /// Pull distance past the top (0 when not pulling), from the list.
    var pull: CGFloat
    @State private var hint = false
    @State private var status: Status = .idle
    @State private var query = ""
    @State private var options: [Option] = []

    enum Status { case idle, detecting, failed }
    struct Option: Hashable {
        var city: String
        var area: String?
        var country: String?
        var point: GeoPoint
        var label: String { area.map { L10n.People.placeWithArea(city: city, area: $0) } ?? city }
    }

    var body: some View {
        if let place = model.shownPlace {
            VStack(alignment: .leading, spacing: 0) {
                if pull > 0 {
                    Text(L10n.People.locationPullHint)
                        .font(TextRole.kicker)
                        .foregroundStyle(theme.muted)
                        .frame(maxWidth: .infinity)
                        .frame(height: min(pull, PeopleLocationView.pullOpen * 1.5), alignment: .bottom)
                        .accessibilityHidden(true)
                }
                Button {
                    reveal(!open)
                } label: {
                    HStack(spacing: 6) {
                        Text(L10n.People.shownAround(place: place))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .rotationEffect(.degrees(open ? 180 : 0))
                    }
                    .font(TextRole.kicker)
                    .foregroundStyle(theme.muted)
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("people-location-line")
                .accessibilityValue(open ? "expanded" : "collapsed")
                if hint && !open {
                    Text(L10n.People.locationPullHint)
                        .font(.lexend(12))
                        .foregroundStyle(theme.muted.opacity(0.8))
                        .padding(.top, 2)
                        .accessibilityIdentifier("people-location-hint")
                }
                if open {
                    panel(place: place)
                        .padding(.top, 10)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            .padding(.top, 14)
            .padding(.bottom, 6)
            .animation(Motion.small(reduced: reduced), value: open)
            .onAppear { hint = model.takeLocationHint() }
            .task { await model.autoCheckLocation() }
            .task(id: query) { await search() }
            .onChange(of: open) { _, now in if now { model.locationHintDone() } }
        }
    }

    /// Pull distance (pt) past the top that opens the panel.
    static let pullOpen: CGFloat = 72

    private func reveal(_ next: Bool) {
        open = next
    }

    @ViewBuilder
    private func panel(place: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.People.locationTitle)
                .font(TextRole.groupTitle)
                .foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
            if let point = model.shownPoint {
                areaMap(point: point, place: place)
            }
            Text(L10n.People.locationPrivacy)
                .font(.lexend(13))
                .foregroundStyle(theme.muted)
                .accessibilityIdentifier("people-location-privacy")
            HStack(spacing: 8) {
                pill(status == .detecting ? L10n.People.locationDetecting : L10n.People.locationUseDevice, id: "people-location-device") {
                    Task { await detect() }
                }
                .disabled(status == .detecting)
                if model.ownLocation.current != nil, let home = model.ownHomeCity {
                    pill(L10n.People.locationBackHome(city: home), id: "people-location-home") {
                        Task { await model.backHome() }
                    }
                }
            }
            if status == .failed {
                Text(L10n.People.locationFailed).font(.lexend(13)).foregroundStyle(theme.ink)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.People.locationChoose).font(.lexend(13)).foregroundStyle(theme.muted)
                TextField(L10n.People.locationCityPlaceholder, text: $query)
                    .textFieldStyle(.plain)
                    .font(.lexend(15))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 11).fill(theme.page))
                    .accessibilityIdentifier("people-location-search")
                    .onSubmit { Task { await pick(options.first) } }
                    #if os(iOS)
                    .textInputAutocapitalization(.words)
                    #endif
            }
            if !options.isEmpty {
                VStack(spacing: 2) {
                    ForEach(options, id: \.self) { option in
                        Button {
                            Task { await pick(option) }
                        } label: {
                            HStack {
                                Text(option.label).foregroundStyle(theme.ink)
                                Spacer()
                                if let country = option.country { Text(country).foregroundStyle(theme.muted) }
                            }
                            .font(.lexend(15))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(RoundedRectangle(cornerRadius: 8).fill(theme.page))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("people-location-option-\(option.label)")
                    }
                }
            }
            Toggle(isOn: Binding(get: { model.ownLocation.auto }, set: { model.setLocationAuto($0) })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.People.locationAuto).font(.lexend(15)).foregroundStyle(theme.ink)
                    Text(L10n.People.locationAutoHint).font(.lexend(12)).foregroundStyle(theme.muted)
                }
            }
            .tint(theme.accent)
            .accessibilityIdentifier("people-location-auto")
            HStack(spacing: 4) {
                Text(model.ownHomeCity.map { L10n.People.locationHome(city: $0) } ?? L10n.People.locationNoHome)
                    .foregroundStyle(theme.muted)
                Button(model.ownHomeCity == nil ? L10n.People.locationSetHome : L10n.People.locationChangeHome) {
                    model.openOwnProfile()
                }
                .buttonStyle(.plain)
                .foregroundStyle(theme.accent)
            }
            .font(.lexend(13))
            Button {
                open = false
            } label: {
                PrimaryPill(title: L10n.People.locationDone).frame(maxWidth: .infinity)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("people-location-done")
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(theme.surfaceSoft))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("people-location-panel")
    }

    /// Apple Maps with the anonymised circle (allowed difference: MapKit tiles instead of OSM).
    private func areaMap(point: GeoPoint, place: String) -> some View {
        let centre = CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude)
        let radius = OwnLocation.radius(model.ownLocation.current)
        let region = MKCoordinateRegion(center: centre, latitudinalMeters: radius * 3, longitudinalMeters: radius * 3)
        return Map(initialPosition: .region(region), interactionModes: []) {
            MapCircle(center: centre, radius: radius)
                .foregroundStyle(theme.accent.opacity(0.18))
                .stroke(theme.accent, lineWidth: 2)
        }
        .id("\(point.latitude),\(point.longitude),\(radius)")
        .frame(height: 180)
        .clipShape(RoundedRectangle(cornerRadius: 11))
        .overlay(alignment: .bottom) {
            Text(place)
                .font(.lexend(14, .medium))
                .foregroundStyle(theme.ink)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(RoundedRectangle(cornerRadius: 11).fill(theme.page))
                .padding(.bottom, 8)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.People.locationArea(place: place))
        .accessibilityIdentifier("people-location-map")
    }

    private func pill(_ title: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.lexend(DesignTokens.buttonLabelSize, LexendWeight(cssWeight: DesignTokens.buttonLabelWeight)))
                .foregroundStyle(theme.ink)
                .padding(.horizontal, DesignTokens.buttonPaddingInline)
                .padding(.vertical, DesignTokens.buttonPaddingBlock)
                .frame(minHeight: DesignTokens.touchTarget)
                .background(Capsule().fill(theme.page))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    private func detect() async {
        status = .detecting
        do {
            try await model.useDeviceLocation()
            status = .idle
        } catch {
            status = .failed
        }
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

    private func pick(_ option: Option?) async {
        if let option {
            await model.chooseLocation(city: option.city, area: option.area, point: option.point, country: option.country)
        } else {
            let text = query.trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty else { return }
            await model.chooseLocation(city: text)
        }
        query = ""
        options = []
    }
}
