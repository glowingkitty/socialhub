// Web counterparts: frontend/src/lib/components/PeopleFilterFields.tsx, PeopleFilterSetup.tsx
import SwiftUI
import SocialHubKit

struct WatchPeopleFilters: View {
    @Environment(WatchModel.self) private var model
    @State private var setup: PeopleProfileField?

    var body: some View {
        @Bindable var model = model
        let mine = Interests.ownMatchKeys(model.me)
        let profile = PeopleFilterProfile.allowed(model.me, met: true)
        let candidates = model.peopleFilterCandidates
        let languages = Set(candidates.flatMap { person in
            PeopleFilterProfile.allowed(person, met: person.connected &&
                PeopleDirectory.meetingKind(person, contacts: model.state.contacts) == .inPerson).languages ?? []
        }).sorted()
        Picker(L10n.Shell.sort, selection: $model.peopleFilters.sort) {
            ForEach(Sorts.options(for: .people), id: \.id) { Text($0.label).tag($0.id) }
        }
        Picker(L10n.People.connections, selection: $model.peopleFilters.relation) {
            ForEach(CircleFilter.allCases, id: \.self) { Text($0.label).tag($0) }
        }
        field(.city, ready: profile.ready(.city, grouper: model.grouper)) {
            Picker(L10n.People.filterDistance, selection: $model.peopleFilters.filters.distance) {
                Text(L10n.People.filterAny).tag(nil as Int?)
                ForEach(PeopleFilters.distances, id: \.self) { Text(L10n.People.filterKm(distance: String($0))).tag(Optional($0)) }
            }
        }
        field(.birthYear, ready: profile.ready(.birthYear, grouper: model.grouper)) {
            ageInput(L10n.People.filterMinAge, age: $model.peopleFilters.filters.minAge)
            ageInput(L10n.People.filterMaxAge, age: $model.peopleFilters.filters.maxAge)
        }
        field(.gender, ready: profile.ready(.gender, grouper: model.grouper)) {
            Picker(L10n.People.filterGender, selection: $model.peopleFilters.filters.gender) {
                Text(L10n.People.filterAny).tag(nil as PeopleGender?)
                ForEach(PeopleGender.allCases.filter { $0 != .preferNotToSay }, id: \.self) { Text($0.label).tag(Optional($0)) }
            }
        }
        field(.languages, ready: profile.ready(.languages, grouper: model.grouper)) {
            Picker(L10n.People.filterLanguages, selection: $model.peopleFilters.filters.language) {
                Text(L10n.People.filterAny).tag(nil as String?)
                ForEach(languages, id: \.self) { Text($0).tag(Optional($0)) }
            }
        }
        Picker(L10n.People.filterShared, selection: $model.peopleFilters.filters.shared) {
            Text(L10n.People.filterAny).tag(nil as PeopleSharedGathering?)
            ForEach(PeopleSharedGathering.allCases, id: \.self) { Text($0.label).tag(Optional($0)) }
        }
        Picker(L10n.People.filterMeeting, selection: $model.peopleFilters.filters.meeting) {
            Text(L10n.People.filterAny).tag(nil as PeopleMeeting?)
            ForEach(PeopleMeeting.allCases, id: \.self) { Text($0.label).tag(Optional($0)) }
        }
        field(.interests, ready: !mine.isEmpty) {
            let options = Interests.options([Interests.ownInterests(model.me).map(\.key)] + candidates.map { person in
                Interests.keys(of: person, met: person.connected && PeopleDirectory.meetingKind(person, contacts: model.state.contacts) == .inPerson)
            }, mine: mine)
            NavigationLink(L10n.Interests.title) {
                List(options, id: \.self) { key in
                    let selected = model.peopleFilters.interests.contains(key)
                    Button {
                        if selected { model.peopleFilters.interests.removeAll { $0 == key } }
                        else { model.peopleFilters.interests.append(key) }
                    } label: {
                        Label(Interests.label(key), systemImage: selected ? "checkmark.circle.fill" : "circle")
                    }
                }
            }
        }
        .sheet(item: $setup) { field in WatchPeopleFilterSetup(field: field) }
        Button(L10n.Shell.resetFilters) {
            model.peopleFilters = PeopleFilterPreferences()
            model.searches[.people] = nil
        }
    }

    private func field<Content: View>(_ field: PeopleProfileField, ready: Bool, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading) {
            if ready { content() }
            Button(ready ? L10n.People.setupEdit : field.setupPrompt) { setup = field }
                .font(WatchFont.body)
        }
    }

    private func ageInput(_ prompt: String, age: Binding<Int?>) -> some View {
        TextFieldLink(prompt: Text(prompt)) {
            Text(age.wrappedValue.map { "\(prompt) \($0)" } ?? prompt)
        } onSubmit: { value in
            age.wrappedValue = Int(value).flatMap { (1...150).contains($0) ? $0 : nil }
        }
    }
}

private struct WatchPeopleFilterSetup: View {
    @Environment(WatchModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let field: PeopleProfileField

    @State private var audience: InterestVisibility = .public
    @State private var publicProfile = PeopleFilterProfile()
    @State private var privateProfile = PeopleFilterProfile()
    @State private var interests: [OwnInterest] = []
    @State private var edited: Set<InterestVisibility> = []
    @State private var query = ""
    @State private var busy = false
    @State private var error: String?

    private var profile: PeopleFilterProfile { audience == .public ? publicProfile : privateProfile }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text(field.label).font(WatchFont.body)
                if field != .birthYear {
                    Picker(L10n.People.setupTitle, selection: $audience) {
                        Text(L10n.People.setupPublic).tag(InterestVisibility.public)
                        Text(L10n.People.setupPrivate).tag(InterestVisibility.private)
                    }
                    Text(audience == .public ? L10n.People.setupPublicHint : L10n.People.setupPrivateHint)
                        .font(.footnote)
                    if audience == .private {
                        Button(L10n.People.setupCopy, action: copy)
                    }
                } else {
                    Text(L10n.People.setupOnlyFiltering).font(.footnote)
                }
                if audience == .public && !model.peoplePublicEditsAllowed {
                    Text(L10n.People.setupPublicAccount).font(.footnote)
                } else {
                    editor
                }
                if let error { Text(error).font(.footnote) }
                Button(L10n.People.setupSave) { Task { await save() } }
            }
            .disabled(busy)
        }
        .onAppear {
            audience = field == .birthYear ? .private : .public
            let person = model.me
            publicProfile = person.filterProfile ?? PeopleFilterProfile()
            privateProfile = person.privateFilterProfile ?? PeopleFilterProfile()
            interests = Interests.ownInterests(person)
        }
    }

    @ViewBuilder private var editor: some View {
        switch field {
        case .city:
            Picker(L10n.People.setupCityLabel, selection: binding(\.city)) {
                Text(L10n.People.filterAny).tag(nil as String?)
                ForEach(model.grouper.knownCities.keys.sorted(), id: \.self) { city in
                    Text(city.capitalized).tag(Optional(city.capitalized))
                }
            }
        case .birthYear:
            TextFieldLink(prompt: Text(L10n.People.setupBirthYearLabel)) {
                Text(profile.birthYear.map(String.init) ?? L10n.People.setupBirthYearLabel)
            } onSubmit: { input in
                if let year = Int(input), (1900...PeopleFilters.currentYear).contains(year) { binding(\.birthYear).wrappedValue = year }
                else { error = L10n.People.setupInvalid }
            }
            Button(L10n.People.filterAny) { binding(\.birthYear).wrappedValue = nil }
        case .languages:
            TextFieldLink(prompt: Text(L10n.People.setupLanguagesLabel)) {
                Text(profile.languages?.joined(separator: ", ") ?? L10n.People.setupLanguagesLabel)
            } onSubmit: { input in
                let languages = input.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                if languages.count > 20 || languages.contains(where: { $0.count > 40 }) { error = L10n.People.setupInvalid }
                else { binding(\.languages).wrappedValue = languages }
            }
        case .gender:
            Picker(L10n.People.filterGender, selection: Binding(get: { profile.gender?.kind }, set: { kind in
                binding(\.gender).wrappedValue = kind.map { .init(kind: $0) }
            })) {
                Text(L10n.People.filterAny).tag(nil as PeopleGender?)
                ForEach(PeopleGender.allCases, id: \.self) { Text($0.label).tag(Optional($0)) }
            }
            if profile.gender?.kind == .selfDescribe {
                TextFieldLink(prompt: Text(L10n.People.setupGenderDescription)) {
                    Text(profile.gender?.description ?? L10n.People.setupGenderDescription)
                } onSubmit: { value in
                    binding(\.gender).wrappedValue = .init(kind: .selfDescribe, description: value)
                }
            }
        case .interests:
            TextFieldLink(prompt: Text(L10n.Interests.searchLabel)) {
                Text(query.isEmpty ? L10n.Interests.searchLabel : query)
            } onSubmit: { query = $0 }
            let chosen = interests.filter { $0.visibility == audience }
            let results = Interests.search(query).map(\.id)
            let keys = Array(Set(chosen.map(\.key) + results)).sorted { Interests.label($0) < Interests.label($1) }
            ForEach(keys, id: \.self) { key in
                let selected = chosen.contains { $0.key == key }
                Button {
                    if selected { interests.removeAll { $0.visibility == audience && $0.key == key } }
                    else {
                        let next = Interests.add(chosen, key: key, visibility: audience)
                        if let problem = next.problem { error = problem }
                        else { interests = interests.filter { $0.visibility != audience } + next.list }
                    }
                } label: {
                    Label(Interests.label(key), systemImage: selected ? "checkmark.circle.fill" : "circle")
                }
            }
        }
    }

    private func binding<Value>(_ path: WritableKeyPath<PeopleFilterProfile, Value>) -> Binding<Value> {
        Binding(get: { profile[keyPath: path] }, set: {
            if audience == .public { publicProfile[keyPath: path] = $0 }
            else { privateProfile[keyPath: path] = $0 }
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
            var seen = Set<String>()
            privateProfile.languages = ((privateProfile.languages ?? []) + (publicProfile.languages ?? []))
                .filter { seen.insert(Interests.fold($0)).inserted }
            edited.insert(.private)
        } else {
            privateProfile.copy(field, from: publicProfile)
            edited.insert(.private)
        }
    }

    private func save() async {
        busy = true
        defer { busy = false }
        do {
            if field == .interests { try await model.savePeopleInterests(interests) }
            else {
                for scope in [InterestVisibility.public, .private] where edited.contains(scope) {
                    let profile = scope == .public ? publicProfile : privateProfile
                    if field == .gender, let gender = profile.gender, gender.kind == .selfDescribe,
                       gender.description?.isEmpty != false || (gender.description?.count ?? 0) > 80 {
                        throw InterestError(L10n.People.setupInvalid)
                    }
                    try await model.savePeopleProfile(field: field, audience: scope, profile: profile)
                }
            }
            dismiss()
        } catch {
            self.error = Interests.errorText(error, fallback: L10n.People.setupInvalid)
        }
    }
}
