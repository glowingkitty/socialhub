// Home cities (removable chips with "City, Country" suggestions; free text allowed) and the
// optional home address (street-level suggestions, a small map once chosen) of the contact form.
//
// Web counterparts: frontend/src/lib/components/HomeCitiesInput.tsx, HomeCitiesInput.css,
// frontend/src/lib/components/HomeAddressInput.tsx, HomeAddressInput.css
import SwiftUI
import SocialHubKit

struct HomeCitiesField: View {
    @Environment(\.theme) private var theme
    let value: [String]
    /// New list plus the picked suggestion (its centre goes on the People map).
    let onChange: ([String], CityOption?) -> Void

    @State private var query = ""
    @State private var suggestions: [CityOption] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 6.4) {
            if !value.isEmpty {
                ChipFlow(spacing: 6.4, lineSpacing: 6.4) {
                    ForEach(value, id: \.self) { city in chip(city) }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Home cities")
            }
            TextField(value.isEmpty ? "Home cities" : "Add another home city", text: $query,
                      prompt: fieldPrompt(value.isEmpty ? "Home cities" : "Add another home city", theme))
                .fieldBox()
                .submitLabel(.done)
                .autocorrectionDisabled()
                .onSubmit(submit)
                .accessibilityIdentifier("home-cities")
            if !suggestions.isEmpty {
                VStack(spacing: 4.8) {
                    ForEach(suggestions, id: \.label) { option in
                        Button { add(option.label, option) } label: {
                            Text(option.label)
                                .font(.lexend(15.2))
                                .foregroundStyle(theme.ink)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 12.8).padding(.vertical, 9.6)
                                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(theme.surfaceSoft))
                        }
                        .buttonStyle(.pressableFlat)
                    }
                }
                .padding(5.6)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(theme.page))
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
                .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
                .accessibilityLabel("City suggestions")
            }
        }
        .task(id: query) { await lookUp() }
    }

    private func chip(_ city: String) -> some View {
        HStack(spacing: 3.2) {
            Text(city).font(.lexend(14.4, .medium))
            Button { onChange(value.filter { $0 != city }, nil) } label: {
                Text("×").font(.lexend(17.6)).frame(width: 30.4, height: 30.4)
            }
            .buttonStyle(.pressableFlat)
            .accessibilityLabel("Remove \(city)")
        }
        .foregroundStyle(theme.accent)
        .padding(.leading, 12.8).padding(.trailing, 4.8).padding(.vertical, 4.8)
        .background(Capsule().fill(theme.accentSoft))
    }

    private func add(_ text: String, _ option: CityOption?) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !clean.isEmpty && !value.contains(where: { $0.lowercased() == clean.lowercased() }) {
            onChange(value + [clean], option)
        }
        query = ""
        suggestions = []
    }

    private func submit() {
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        if let first = suggestions.first { add(first.label, first) } else { add(query, nil) }
    }

    private func lookUp() async {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= 2 else { suggestions = []; return }
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        let found = (try? await PlaceLookup.cities(text)) ?? []
        guard !Task.isCancelled else { return }
        suggestions = found.filter { !value.contains($0.label) }
    }
}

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
                Text("Home address").font(.lexend(16))
                Text("optional").font(.lexend(12))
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
                        TextLink(title: "Change address") { editing = true }
                        TextLink(title: "Remove address") { onChange(nil) }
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
            TextField("Home address", text: $query, prompt: fieldPrompt("Street and number", theme))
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
                .accessibilityLabel("Address suggestions")
            } else if status == .searching {
                Text("Searching…").font(.lexend(12.8)).foregroundStyle(theme.muted).padding(.horizontal, 4.8)
            } else if status == .failed {
                Text("Address search isn't available. Type the address and press Return.")
                    .font(.lexend(12.8)).foregroundStyle(theme.muted).padding(.horizontal, 4.8)
            }
            if editing {
                TextLink(title: "Keep current address") { editing = false; query = "" }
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

    private func submit() {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        choose(results.first ?? HomeAddress(label: text, source: "typed"))
    }

    private func lookUp() async {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= 3 else { results = []; status = .idle; return }
        status = .searching
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        do {
            let found = try await PlaceLookup.addresses(text, near: near)
            guard !Task.isCancelled else { return }
            results = found
            status = .idle
        } catch {
            guard !Task.isCancelled else { return }
            results = []
            status = .failed
        }
    }
}
