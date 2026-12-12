// Web counterparts: frontend/src/lib/pages/PeoplePage.tsx, PeopleFilterFields.tsx, PeopleFilterSetup.tsx
import SwiftUI
import SocialHubKit

struct PeopleFilterPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    private var profile: PeopleFilterProfile { model.ownPeopleFilterProfile }
    private var filters: PeopleFilters { model.activePeopleFilters }

    var body: some View {
        let listing = model.peopleListing(filter: model.peopleFilter, interests: model.activePeopleInterests)
        let interests = Interests.options([listing.interests, Interests.ownInterests(model.ownPerson).map(\.key)], mine: model.myInterestKeys)
        FilterPanel(section: .people, sort: model.listSortBinding(for: .people), onReset: { model.resetSectionFilters(.people) }) {
            FilterOptionGroup(hint: L10n.People.connections) {
                ForEach(CircleFilter.allCases, id: \.self) { value in
                    FilterChip(title: value.label, selected: model.peopleFilter == value,
                               identifier: "people-filter-\(value.rawValue)", audience: AudienceKind(circleFilter: value)) {
                        model.peopleFilter = value
                    }
                }
            }
            field(.interests) {
                InterestFilterGroup(options: interests, selected: model.interestsBinding(for: .people), mine: model.myInterestKeys)
            }
            field(.city) {
                FilterMenu(title: L10n.People.filterDistance, identifier: "people-filter-distance",
                           choices: [(nil, L10n.People.filterAny)] + PeopleFilters.distances.map {
                               (Optional($0), L10n.People.filterKm(distance: String($0)))
                           }, selection: binding(\.distance))
            }
            field(.birthYear) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L10n.People.filterAge).font(.lexend(13.6, .semibold)).foregroundStyle(theme.ink)
                    HStack {
                        ageField(L10n.People.filterMinAge, identifier: "people-filter-min-age", selection: binding(\.minAge))
                        ageField(L10n.People.filterMaxAge, identifier: "people-filter-max-age", selection: binding(\.maxAge))
                    }
                }
            }
            field(.gender) {
                FilterMenu(title: L10n.People.filterGender, identifier: "people-filter-gender",
                           choices: [(nil, L10n.People.filterAny)] + PeopleGender.allCases
                            .filter { $0 != .preferNotToSay }.map { (Optional($0), $0.label) }, selection: binding(\.gender))
            }
            field(.languages) {
                let languages = model.peopleFilterLanguages
                let options = languages + (filters.language.map { languages.contains($0) ? [] : [$0] } ?? [])
                FilterMenu(title: L10n.People.filterLanguages, identifier: "people-filter-language",
                           choices: [(nil, L10n.People.filterAny)] + options.map { (Optional($0), $0) }, selection: binding(\.language))
            }
            FilterMenu(title: L10n.People.filterShared, identifier: "people-filter-shared",
                       choices: [(nil, L10n.People.filterAny)] + PeopleSharedGathering.allCases.map { (Optional($0), $0.label) },
                       selection: binding(\.shared))
            FilterMenu(title: L10n.People.filterMeeting, identifier: "people-filter-meeting",
                       choices: [(nil, L10n.People.filterAny)] + PeopleMeeting.allCases.map { (Optional($0), $0.label) },
                       selection: binding(\.meeting))
        }
    }

    private func binding<Value>(_ path: WritableKeyPath<PeopleFilters, Value>) -> Binding<Value> {
        Binding(get: { filters[keyPath: path] },
                set: { model.peopleFilterPreferences.filters[keyPath: path] = $0 })
    }

    private func field<Content: View>(_ field: PeopleProfileField, @ViewBuilder content: () -> Content) -> some View {
        let ready = field == .interests ? !model.myInterestKeys.isEmpty : profile.ready(field, grouper: model.grouper)
        return VStack(alignment: .leading, spacing: 8) {
            if ready {
                content()
            } else {
                Text(field.label).font(.lexend(13.6, .semibold)).foregroundStyle(theme.ink)
            }
            FilterChip(title: ready ? L10n.People.setupEdit : field.setupPrompt, selected: false,
                       identifier: "people-setup-\(field.rawValue)") {
                model.peopleSetupField = field
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func ageField(_ title: String, identifier: String, selection: Binding<Int?>) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.lexend(12.8)).foregroundStyle(theme.ink)
            TextField(title, text: Binding(get: { selection.wrappedValue.map(String.init) ?? "" },
                                          set: { selection.wrappedValue = Int($0).flatMap { (1...150).contains($0) ? $0 : nil } }))
                .textFieldStyle(.roundedBorder)
                #if os(iOS)
                .keyboardType(.numberPad)
                #endif
                .accessibilityLabel(title)
                .accessibilityIdentifier(identifier)
        }
    }
}

struct PeopleFilterSetupSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    let field: PeopleProfileField
    @State private var audience: InterestVisibility = .public
    @State private var interests: [OwnInterest] = []
    @State private var drafts: [InterestVisibility: Draft] = [:]
    @State private var edited: Set<InterestVisibility> = []
    @State private var busy = false
    @State private var error: String?
    @FocusState private var focused: Bool

    private struct Draft {
        var text = ""
        var gender: PeopleGender?
        var city: String?

        init() {}

        init(_ field: PeopleProfileField, profile: PeopleFilterProfile?) {
            switch field {
            case .interests: break
            case .city: city = profile?.city
            case .birthYear: text = profile?.birthYear.map(String.init) ?? ""
            case .gender: gender = profile?.gender?.kind; text = profile?.gender?.description ?? ""
            case .languages: text = profile?.languages?.joined(separator: ", ") ?? ""
            }
        }
    }

    private var readOnly: Bool { audience == .public && !model.interestsPublicAllowed }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .bottom) {
                Color.black.opacity(0.28)
                    .ignoresSafeArea()
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(field.label).font(.lexend(17.6, .bold)).foregroundStyle(theme.ink)
                            .accessibilityAddTraits(.isHeader)
                        Spacer()
                        Button(action: close) {
                            Text("×").font(.lexend(24)).foregroundStyle(theme.accent)
                                .frame(width: 44, height: 44)
                                .background(Circle().fill(theme.surfaceSoft))
                        }
                        .buttonStyle(.pressable)
                        .accessibilityLabel(L10n.Shell.closeFilters)
                        .accessibilityIdentifier("people-setup-close")
                        .disabled(busy)
                    }
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            if field == .birthYear {
                                hint(L10n.People.setupOnlyFiltering)
                            } else {
                                HStack(spacing: 8) {
                                    tab(.public, label: L10n.People.setupPublic)
                                    tab(.private, label: L10n.People.setupPrivate)
                                }
                                hint(audience == .public ? L10n.People.setupPublicHint : L10n.People.setupPrivateHint)
                                if audience == .private {
                                    FilterChip(title: L10n.People.setupCopy, selected: false, identifier: "people-setup-copy", action: copy)
                                }
                            }
                            if readOnly {
                                hint(L10n.People.setupPublicAccount)
                            } else {
                                editField
                            }
                            if let error {
                                Text(error).font(.lexend(13)).foregroundStyle(theme.accent)
                                    .accessibilityIdentifier("people-setup-error")
                            }
                        }
                        .padding(3)
                    }
                    .padding(-3)
                    .scrollIndicators(.visible)
                    Rectangle().fill(theme.line).frame(height: 1)
                    HStack {
                        Spacer()
                        Button {
                            Task { await save() }
                        } label: {
                            Text(L10n.People.setupSave).font(.lexend(13, .semibold)).foregroundStyle(theme.inverse)
                                .padding(.horizontal, 18)
                                .frame(minHeight: 44)
                                .background(Capsule().fill(theme.accent))
                        }
                        .buttonStyle(.pressable)
                        .disabled(busy)
                        .accessibilityIdentifier("people-setup-save")
                    }
                }
                .padding(16)
                .frame(maxWidth: 520, maxHeight: max(0, min(proxy.size.height - 16, field == .interests ? 650 : 380)))
                .background(theme.surface, in: UnevenRoundedRectangle(topLeadingRadius: 22, topTrailingRadius: 22))
                .padding(.horizontal, 1)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("people-setup-sheet")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
        .onAppear {
            audience = field == .birthYear ? .private : .public
            interests = Interests.ownInterests(model.ownPerson)
            drafts = [
                .public: Draft(field, profile: model.ownPerson.filterProfile),
                .private: Draft(field, profile: model.ownPerson.privateFilterProfile),
            ]
        }
    }

    @ViewBuilder private var editField: some View {
        switch field {
        case .interests: interestsEditor
        case .city: cityEditor
        case .birthYear: birthYearEditor
        case .gender: genderEditor
        case .languages: textInput(L10n.People.setupLanguagesLabel, identifier: "people-setup-languages")
        }
    }

    private var interestsEditor: some View {
        let selection = Binding<[OwnInterest]>(
            get: { interests.filter { $0.visibility == audience } },
            set: { chosen in interests = interests.filter { $0.visibility != audience } + chosen }
        )
        return InterestPickerView(value: selection, allowPublic: model.interestsPublicAllowed,
                                  checkTag: publicTagCheck, audience: audience)
            .id(audience)
    }

    private var publicTagCheck: (@MainActor (String, InterestVisibility) async throws -> TagCheck)? {
        guard audience == .public else { return nil }
        return { tag, visibility in try await model.checkInterestTag(tag, visibility: visibility) }
    }

    private var cityEditor: some View {
        let cities = model.grouper.knownCities.keys.sorted()
        let choices: [(String?, String)] = [(nil, L10n.People.filterAny)]
            + cities.map { ($0.capitalized, $0.capitalized) }
        return VStack(alignment: .leading, spacing: 6) {
            hint(L10n.People.setupApproximate)
            FilterMenu(title: L10n.People.setupCityLabel, identifier: "people-setup-city",
                       choices: choices, selection: draftBinding(\.city))
        }
    }

    private var birthYearEditor: some View {
        textInput(L10n.People.setupBirthYearLabel, identifier: "people-setup-birth-year")
            #if os(iOS)
            .keyboardType(.numberPad)
            #endif
    }

    private var genderEditor: some View {
        let choices: [(PeopleGender?, String)] = [(nil, L10n.People.filterAny)]
            + PeopleGender.allCases.map { ($0, $0.label) }
        return VStack(alignment: .leading, spacing: 6) {
            FilterMenu(title: L10n.People.filterGender, identifier: "people-setup-gender",
                       choices: choices, selection: draftBinding(\.gender))
            if drafts[audience]?.gender == .selfDescribe {
                textInput(L10n.People.setupGenderDescription, identifier: "people-setup-gender-description")
            }
        }
    }

    private func textInput(_ title: String, identifier: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.lexend(13.6, .semibold)).foregroundStyle(theme.ink)
            TextField(title, text: draftBinding(\.text))
                .focused($focused)
                .textFieldStyle(.plain)
                .font(.lexend(16, .semibold))
                .padding(.horizontal, 12)
                .frame(minHeight: 46)
                .background(RoundedRectangle(cornerRadius: 12).fill(theme.page))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme.line, lineWidth: 1))
                .accessibilityLabel(title)
                .accessibilityIdentifier(identifier)
        }
    }

    private func hint(_ text: String) -> some View {
        Text(text).font(.lexend(12)).foregroundStyle(theme.muted)
    }

    private func tab(_ scope: InterestVisibility, label: String) -> some View {
        FilterChip(title: label, selected: audience == scope, identifier: "people-setup-\(scope.rawValue)") {
            focused = false
            audience = scope
            error = nil
        }
        .disabled(busy)
    }

    private func draftBinding<Value>(_ path: WritableKeyPath<Draft, Value>) -> Binding<Value> {
        Binding(get: { (drafts[audience] ?? Draft())[keyPath: path] }, set: {
            drafts[audience, default: Draft()][keyPath: path] = $0
            edited.insert(audience)
            error = nil
        })
    }

    private func copy() {
        if field == .interests {
            let publicInterests = interests.filter { $0.visibility == .public }
            var privateInterests = interests.filter { $0.visibility == .private }
            for tag in publicInterests {
                let next = Interests.add(privateInterests, key: tag.key, visibility: .private)
                if let problem = next.problem { error = problem; return }
                privateInterests = next.list
            }
            interests = publicInterests + privateInterests
        } else if field == .languages {
            let merged = [drafts[.private]?.text, drafts[.public]?.text].compactMap { $0 }.filter { !$0.isEmpty }
            drafts[.private, default: Draft()].text = merged.joined(separator: ", ")
            edited.insert(.private)
        } else {
            drafts[.private] = drafts[.public]
            edited.insert(.private)
        }
    }

    private func close() { model.peopleSetupField = nil }

    private func profile(from draft: Draft) throws -> PeopleFilterProfile {
        let input = draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch field {
        case .interests: return PeopleFilterProfile()
        case .city: return PeopleFilterProfile(city: draft.city)
        case .birthYear:
            let year = Int(input).flatMap { (1900...PeopleFilters.currentYear).contains($0) ? $0 : nil }
            if !input.isEmpty && year == nil { throw InterestError(L10n.People.setupInvalid) }
            return PeopleFilterProfile(birthYear: year)
        case .gender:
            if draft.gender == .selfDescribe && (input.isEmpty || input.count > 80) {
                throw InterestError(L10n.People.setupInvalid)
            }
            return PeopleFilterProfile(gender: draft.gender.map { .init(kind: $0, description: $0 == .selfDescribe ? input : nil) })
        case .languages:
            var found = Set<String>()
            let labels = input.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty && found.insert(Interests.fold($0)).inserted }
            if labels.count > 20 || labels.contains(where: { $0.count > 40 }) { throw InterestError(L10n.People.setupInvalid) }
            return PeopleFilterProfile(languages: labels.isEmpty ? nil : labels)
        }
    }

    private func save() async {
        busy = true
        error = nil
        defer { busy = false }
        do {
            if field == .interests {
                try await model.saveInterests(interests)
            } else {
                let changes = try [InterestVisibility.public, .private].filter { edited.contains($0) }
                    .map { ($0, try profile(from: drafts[$0] ?? Draft())) }
                for (scope, value) in changes {
                    try await model.savePeopleFilterField(field, profile: value, audience: scope)
                }
            }
            close()
        } catch {
            self.error = Interests.errorText(error, fallback: L10n.People.setupInvalid)
        }
    }
}
