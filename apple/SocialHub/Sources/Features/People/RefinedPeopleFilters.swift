// The filters of People in the refined design: who, interests, distance and age on the sheet, the rest as
// pages of the same sheet. A filter that first needs a detail from you says so in its place; that detail has
// a sheet of its own (PeopleFilterSetupSheet) above this one, which stays as it is.
//
// Web counterpart: frontend/src/lib/components/PeopleFilterSheet.tsx
import SwiftUI
import SocialHubKit

struct RefinedPeopleFilterSheet: View {
    @Environment(AppModel.self) private var model
    @State private var page: Page?

    private enum Page { case interests, gender, languages, shared, meeting, sort, profile }

    /// The slider's stops in km; the far end means any distance.
    private static let distances: [Int?] = [5, 10, 25, 50, 100, 250, 500, nil]
    /// The ages the slider covers; an end handle means "or younger" and "or older".
    private static let ages = 16...80
    private static let relations: [CircleFilter] = [.all, .close, .met, .following, .discover, .connections]

    private var filters: PeopleFilters { model.activePeopleFilters }
    private var anything: String { L10n.People.filterAny }

    var body: some View {
        @Bindable var model = model
        let listing = model.peopleListing(filter: model.peopleFilter, interests: model.activePeopleInterests)
        let options = Interests.options([listing.interests, Interests.ownInterests(model.ownPerson).map(\.key)], mine: model.myInterestKeys)
        let count = listing.groups.reduce(0) { $0 + $1.items.count }
        RefinedFilterSheet(label: L10n.Shell.filterPeople, showLabel: L10n.People.filterShowPeople(count: count),
                           page: opened(options), back: { page = nil }, reset: reset,
                           close: { model.overlay = .none }) {
            // A phone has no other search until the search page exists; the web opens it from the list.
            RefinedFilterSearch(label: L10n.Shell.searchPeople, text: model.searchBinding(for: .people), identifier: "filter-search")
            RefinedFilterRow(icon: .users, title: L10n.People.filterShow) {
                RefinedChoicePills(label: L10n.People.connections, choices: Self.relations.map(Self.relation), selection: $model.peopleFilter)
            }
            interests(options)
            distance
            age
            more
        }
    }

    // MARK: On the sheet

    private static func relation(_ filter: CircleFilter) -> RefinedChoice<CircleFilter> {
        let icon: LucideIcon = switch filter {
        case .all: .navigation
        case .close: .heart
        case .met: .users
        case .following: .bell
        case .discover: .compass
        case .connections: .bookUser
        }
        return RefinedChoice(value: filter, title: filter == .met ? L10n.Profile.relationMet : filter.label, icon: icon,
                             identifier: "people-filter-\(filter.rawValue)")
    }

    @ViewBuilder private func interests(_ options: [String]) -> some View {
        if model.myInterestKeys.isEmpty {
            RefinedFilterRow(icon: .sparkles, title: L10n.Interests.title) { setup(.interests) }
        } else {
            RefinedInterestFilterRow(options: options, selected: model.interestsBinding(for: .people), mine: model.myInterestKeys) {
                page = .interests
            }
        }
    }

    private var distance: some View {
        let ready = ready(.city)
        let last = Self.distances.count - 1
        let index = Self.distances.firstIndex(of: filters.distance) ?? last
        return RefinedFilterRow(icon: .route, title: L10n.People.filterDistance, value: ready ? kilometers(filters.distance) : nil) {
            if ready {
                RefinedFilterSlider(range: 0...last,
                                    handle: .init(label: L10n.People.filterDistance, identifier: "people-filter-distance", value: index) {
                                        change(\.distance, Self.distances[$0])
                                    },
                                    spoken: { kilometers(Self.distances[$0]) })
            } else {
                setup(.city)
            }
        }
    }

    private var age: some View {
        let ready = ready(.birthYear)
        let ages = Self.ages
        let from = min(max(filters.minAge ?? ages.lowerBound, ages.lowerBound), ages.upperBound)
        let to = max(min(filters.maxAge ?? ages.upperBound, ages.upperBound), from)
        let span = filters.minAge == nil && filters.maxAge == nil ? anything : "\(years(from)) – \(years(to))"
        return RefinedFilterRow(icon: .cake, title: L10n.People.filterAge, value: ready ? span : nil) {
            if ready {
                RefinedFilterSlider(range: ages,
                                    lower: .init(label: L10n.People.filterMinAge, identifier: "people-filter-min-age", value: from) {
                                        change(\.minAge, $0 == ages.lowerBound ? nil : $0)
                                    },
                                    upper: .init(label: L10n.People.filterMaxAge, identifier: "people-filter-max-age", value: to) {
                                        change(\.maxAge, $0 == ages.upperBound ? nil : $0)
                                    },
                                    spoken: years)
            } else {
                setup(.birthYear)
            }
        }
    }

    private var more: some View {
        let sort = model.listSort(for: .people)
        return RefinedFormGroup {
            RefinedFilterListRow(icon: .venusAndMars, title: L10n.People.filterGender, value: filters.gender?.label ?? anything,
                                 identifier: "people-filter-gender") { open(.gender, needs: .gender) }
            RefinedFilterListRow(icon: .languages, title: L10n.People.filterLanguages, value: filters.languages.isEmpty ? anything : String(filters.languages.count), line: true,
                                 identifier: "people-filter-language") { open(.languages, needs: .languages) }
            RefinedFilterListRow(icon: .arrowUpDown, title: L10n.Shell.sort,
                                 value: Sorts.options(for: .people).first { $0.id == sort }?.label ?? "", line: true,
                                 identifier: "filter-sort") { page = .sort }
            RefinedFilterListRow(icon: .calendarCheck, title: L10n.People.filterShared, value: filters.shared?.label ?? anything, line: true,
                                 identifier: "people-filter-shared") { page = .shared }
            RefinedFilterListRow(icon: .heartHandshake, title: L10n.People.filterMeeting, value: filters.meeting?.label ?? anything, line: true,
                                 identifier: "people-filter-meeting") { page = .meeting }
            RefinedFilterListRow(icon: .userRound, title: L10n.People.setupTitle, line: true,
                                 identifier: "people-filter-profile") { page = .profile }
        }
    }

    // MARK: Pages

    private func opened(_ options: [String]) -> RefinedFilterPage? {
        switch page {
        case .interests:
            RefinedFilterPage(title: L10n.Interests.title, content: AnyView(
                RefinedInterestFilterPage(options: options, selected: model.interestsBinding(for: .people), mine: model.myInterestKeys)))
        case .gender:
            single(L10n.People.filterGender, "gender", PeopleGender.allCases.filter { $0 != .preferNotToSay }, \.gender) { ($0.rawValue, $0.label) }
        case .languages:
            RefinedFilterPage(title: L10n.People.filterLanguages, content: AnyView(
                RefinedFilterOptions(label: L10n.People.filterLanguages,
                                     choices: languages.map { RefinedChoice(value: $0, title: $0, identifier: "language-\($0)") },
                                     isOn: { filters.languages.contains($0) }) { name in
                    let chosen = filters.languages
                    change(\.languages, chosen.contains(name) ? chosen.filter { $0 != name } : chosen + [name])
                }))
        case .shared:
            single(L10n.People.filterShared, "shared", PeopleSharedGathering.allCases, \.shared) { ($0.rawValue, $0.label) }
        case .meeting:
            single(L10n.People.filterMeeting, "meeting", PeopleMeeting.allCases, \.meeting) { ($0.rawValue, $0.label) }
        case .sort:
            RefinedFilterPage(title: L10n.Shell.sort, content: AnyView(
                RefinedFilterOptions(label: L10n.Shell.sort,
                                     choices: Sorts.options(for: .people).map { RefinedChoice(value: $0.id, title: $0.label, identifier: "sort-\($0.id.rawValue)") },
                                     isOn: { $0 == model.listSort(for: .people) }, choose: { model.setListSort($0, for: .people) })))
        case .profile:
            RefinedFilterPage(title: L10n.People.setupTitle, content: AnyView(details))
        case nil:
            nil
        }
    }

    /// "Any" and the choices, one at a time.
    private func single<Value: Hashable>(_ title: String, _ name: String, _ values: [Value], _ path: WritableKeyPath<PeopleFilters, Value?>,
                                         text: (Value) -> (id: String, label: String)) -> RefinedFilterPage {
        let choices = [RefinedChoice<Value?>(value: nil, title: anything, identifier: "\(name)-any")]
            + values.map { RefinedChoice<Value?>(value: $0, title: text($0).label, identifier: "\(name)-\(text($0).id)") }
        return RefinedFilterPage(title: title, content: AnyView(
            RefinedFilterOptions(label: title, choices: choices, isOn: { $0 == filters[keyPath: path] }, choose: { change(path, $0) })))
    }

    private var languages: [String] {
        let known = model.peopleFilterLanguages
        return known + filters.languages.filter { !known.contains($0) }
    }

    /// What you share yourself, one row per detail.
    private var details: some View {
        RefinedFormGroup {
            detail(.interests, .sparkles, L10n.Interests.title, line: false)
            detail(.city, .mapPin, L10n.People.setupCityLabel)
            detail(.birthYear, .cake, L10n.People.setupBirthYearLabel)
            detail(.gender, .venusAndMars, L10n.People.filterGender)
            detail(.languages, .languages, L10n.People.filterLanguages)
        }
    }

    private func detail(_ field: PeopleProfileField, _ icon: LucideIcon, _ title: String, line: Bool = true) -> some View {
        RefinedFilterListRow(icon: icon, title: title, line: line, identifier: "people-setup-\(field.rawValue)") { model.peopleSetupField = field }
    }

    // MARK: Values

    /// As in today's panel: the search and the sort order go too.
    private func reset() {
        model.searches[.people] = nil
        model.setListSort(.nearby, for: .people)
        model.resetSectionFilters(.people)
    }

    private func ready(_ field: PeopleProfileField) -> Bool { model.ownPeopleFilterProfile.ready(field, grouper: model.grouper) }

    private func setup(_ field: PeopleProfileField) -> some View {
        RefinedFilterSetup(text: field.setupPrompt, identifier: "people-setup-\(field.rawValue)") { model.peopleSetupField = field }
    }

    private func open(_ next: Page, needs field: PeopleProfileField) {
        if ready(field) { page = next } else { model.peopleSetupField = field }
    }

    private func change<Value>(_ path: WritableKeyPath<PeopleFilters, Value>, _ value: Value) {
        model.peopleFilterPreferences.filters[keyPath: path] = value
    }

    private func kilometers(_ distance: Int?) -> String {
        guard let distance else { return anything }
        return Measurement(value: Double(distance), unit: UnitLength.kilometers)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided).locale(L10n.locale))
    }

    private func years(_ age: Int) -> String { age == Self.ages.upperBound ? "\(age)+" : String(age) }
}
