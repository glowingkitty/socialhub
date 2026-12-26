// Web counterpart: frontend/src/lib/components/TagEditor.tsx
import SwiftUI
import SocialHubKit

struct TagEditor: View {
    @Environment(\.theme) private var theme
    @Binding var draft: TagDraft
    let title: String
    let description: String
    var gathering = false
    /// On a page of a refined sheet, which has the heading.
    var sheet = false
    @State private var expanded = false
    @State private var category = Interests.categories().first?.id ?? ""
    @State private var input = ""
    @State private var error = ""

    var body: some View {
        let suggested = draft.suggested(title: title, description: description)
        let tags = draft.added + suggested
        VStack(alignment: .leading, spacing: 8) {
            if !sheet { ItemLegend(text: L10n.Interests.tags) }
            if !tags.isEmpty {
                FlowLayout(spacing: 6) {
                    ForEach(tags, id: \.self) { key in
                        Button { draft.remove(key) } label: {
                            Text("\(Interests.label(key)) ×").font(.lexend(13))
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .background(suggested.contains(key) ? theme.surfaceSoft : theme.surfaceStrong, in: Capsule())
                        }
                        .buttonStyle(.pressable)
                        .accessibilityLabel(L10n.Interests.removeTag(label: Interests.label(key)))
                        .accessibilityIdentifier("item-tag-\(key)")
                    }
                }
            }
            if !suggested.isEmpty { ItemHint(text: L10n.Interests.tagsSuggested) }
            HStack(alignment: .bottom, spacing: 8) {
                entry.onSubmit { add(tags) }
                button(L10n.Interests.addTag, identifier: "tag-add") { add(tags) }
                    .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if gathering { interestChoices(tags) }
            if !error.isEmpty { ItemError(text: error) }
        }
        .task {
            guard draft.matcher == nil else { return }
            draft.matcher = TagMatcher.currentVocabulary()
        }
    }

    @ViewBuilder private var entry: some View {
        let label = gathering ? L10n.Interests.searchLabel : L10n.Interests.tagPrompt
        if sheet {
            RefinedFormField(label: label, text: $input, limit: 40, icon: .search, identifier: "tag-input")
        } else {
            ItemTextField(label: label, identifier: "tag-input", text: $input, limit: 40)
        }
    }

    @ViewBuilder private func button(_ title: String, chosen: Bool = false, identifier: String, action: @escaping () -> Void) -> some View {
        if sheet {
            RefinedSmallButton(title: title, kind: chosen ? .primary : .plain, identifier: identifier, action: action)
        } else {
            ItemButton(title: title, identifier: identifier, action: action)
        }
    }

    private func interestChoices(_ tags: [String]) -> some View {
        let query = Interests.normalizeTag(input)
        let choices = !query.isEmpty ? Interests.search(query).map(\.id)
            : expanded ? Interests.categoryInterests(category) : Interests.gatheringSuggestions
        return VStack(alignment: .leading, spacing: 8) {
            if expanded && query.isEmpty {
                FlowLayout(spacing: 6) {
                    ForEach(Interests.categories().map(\.id), id: \.self) { key in
                        button(Interests.categoryLabel(key), chosen: category == key, identifier: "tag-category-\(key)") { category = key }
                            .accessibilityAddTraits(category == key ? .isSelected : [])
                    }
                }
            }
            FlowLayout(spacing: 6) {
                ForEach(choices.filter { !tags.contains($0) }, id: \.self) { key in
                    button(Interests.label(key), identifier: "tag-suggestion-\(key)") { pick(key, tags: tags) }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(L10n.Interests.a11ySuggested)
            if query.isEmpty {
                button(expanded ? L10n.Common.showLess : L10n.Interests.showAll, identifier: "tag-browse") {
                    expanded.toggle()
                }
            }
        }
    }

    private func add(_ tags: [String]) {
        let trimmed = Interests.normalizeTag(input)
        let problem = Interests.tagProblem(trimmed)
        guard problem.isEmpty else { error = problem; return }
        let key = Interests.curatedFor(trimmed) ?? draft.matcher?.exactAlias(trimmed) ?? Interests.customKey(trimmed)
        pick(key, tags: tags)
    }

    private func pick(_ key: String, tags: [String]) {
        guard !tags.contains(where: { Interests.matchKey($0) == Interests.matchKey(key) }) else {
            error = L10n.Interests.duplicateTag
            return
        }
        guard draft.added.count < TagMatcher.limit else {
            error = L10n.Interests.tagLimit(count: String(TagMatcher.limit))
            return
        }
        draft.add(key)
        input = ""
        error = ""
    }
}

extension TagMatcher {
    static func currentVocabulary() -> TagMatcher {
        let catalog = Interests.catalog
        return TagMatcher(preferences: Locale.preferredLanguages, catalog: catalog) { language in
            guard let url = Bundle.main.url(forResource: language, withExtension: "json", subdirectory: "interests"),
                  let data = try? Data(contentsOf: url),
                  let rows = try? JSONDecoder().decode([[String]].self, from: data),
                  rows.count == catalog.interests.count else { return [:] }
            return Dictionary(uniqueKeysWithValues: zip(catalog.interests.map(\.id), rows))
        }
    }
}
