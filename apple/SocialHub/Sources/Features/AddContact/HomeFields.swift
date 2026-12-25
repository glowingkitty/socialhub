// Optional home address or city, with suggestions and a map of the selected result.
// Web counterpart: frontend/src/lib/components/HomeAddressInput.tsx.
import SwiftUI
import SocialHubKit

struct HomeAddressField: View {
    @Environment(\.theme) private var theme
    let value: HomeAddress?
    let onChange: (HomeAddress?) -> Void
    /// Bias suggestions towards the contact's home city.
    var near: GeoPoint?

    @State private var query = ""
    @State private var results: [HomeAddress] = []
    @State private var status: Status = .idle
    @State private var editing = false

    enum Status { case idle, searching, failed }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 6.4) {
                Text(L10n.People.homeAddress).font(.lexend(16))
                Text(L10n.People.optional).font(.lexend(12))
            }
            .foregroundStyle(theme.muted)
            .padding(.horizontal, 15.2).padding(.top, 11.2).padding(.bottom, 3.2)
            .accessibilityElement(children: .combine)
            if let value, !editing {
                VStack(alignment: .leading, spacing: 7.2) {
                    if let point = value.point {
                        MapPreviewView(point: point, small: true, span: 400)
                    }
                    Text(value.label).font(.lexend(15.2)).foregroundStyle(theme.ink).padding(.horizontal, 4.8)
                    HStack(spacing: 12.8) {
                        TextLink(title: L10n.People.changeAddress) { editing = true }
                        TextLink(title: L10n.People.removeAddress) { onChange(nil) }
                    }
                }
                .padding(8)
            }
            if value == nil || editing { controls }
        }
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(theme.surfaceStrong))
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField(L10n.People.homeAddress, text: $query, prompt: fieldPrompt(L10n.People.addressPlaceholder, theme))
                .fieldBox(fill: theme.page)
                .submitLabel(.done)
                .autocorrectionDisabled()
                .onSubmit(submit)
                .accessibilityIdentifier("home-address")
            if !results.isEmpty {
                VStack(spacing: 5.6) {
                    ForEach(results, id: \.label) { address in
                        Button { choose(address) } label: {
                            Text(address.label)
                                .font(.lexend(14.4))
                                .foregroundStyle(theme.ink)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 12.8).padding(.vertical, 9.6)
                                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(theme.page))
                        }
                        .buttonStyle(.pressableFlat)
                    }
                }
                // A container: without it a single suggestion's button took this label instead of its own.
                .accessibilityElement(children: .contain)
                .accessibilityLabel(L10n.People.addressSuggestions)
            } else if status == .searching {
                Text(L10n.People.searching).font(.lexend(12.8)).foregroundStyle(theme.muted).padding(.horizontal, 4.8)
            } else if status == .failed {
                Text(L10n.People.addressSearchUnavailable)
                    .font(.lexend(12.8)).foregroundStyle(theme.muted).padding(.horizontal, 4.8)
            }
            if results.isEmpty, status != .searching, !typed.isEmpty {
                TextLink(title: L10n.People.useTypedAddress) { choose(HomeAddress(label: typed, source: "typed")) }
            }
            if editing {
                TextLink(title: L10n.People.keepAddress) { editing = false; query = "" }
            }
        }
        .padding(8)
        .task(id: query) { await lookUp() }
    }

    private func choose(_ address: HomeAddress) {
        onChange(address)
        query = ""
        results = []
        editing = false
    }

    private var typed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func submit() {
        guard !typed.isEmpty else { return }
        choose(results.first ?? HomeAddress(label: typed, source: "typed"))
    }

    private func lookUp() async {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= 3 else { results = []; status = .idle; return }
        status = .searching
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        do {
            async let addresses = PlaceLookup.addresses(text, near: near)
            async let cities = PlaceLookup.cities(text)
            let places = (try? await cities) ?? []
            let found = try await addresses
            let cityAddresses = places.map { option in
                let parts = option.label.components(separatedBy: ", ")
                return HomeAddress(label: option.label, city: parts.first, country: parts.dropFirst().first,
                                   latitude: option.point.latitude, longitude: option.point.longitude, source: "search")
            }
            guard !Task.isCancelled else { return }
            let known = Set(cityAddresses.map(\.label))
            results = cityAddresses + found.filter { !known.contains($0.label) }
            status = .idle
        } catch {
            guard !Task.isCancelled else { return }
            results = []
            status = .failed
        }
    }
}
