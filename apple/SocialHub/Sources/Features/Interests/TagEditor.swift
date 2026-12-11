// Web counterpart: frontend/src/lib/components/TagEditor.tsx
import SwiftUI
import SocialHubKit

struct TagEditor: View {
    @Environment(\.theme) private var theme
    @Binding var draft: TagDraft
    let title: String
    let description: String
    @State private var input = ""
    @State private var error = ""

    var body: some View {
        let suggested = draft.suggested(title: title, description: description)
        let tags = draft.added + suggested
        VStack(alignment: .leading, spacing: 8) {
            ItemLegend(text: L10n.Interests.tags)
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
                ItemTextField(label: L10n.Interests.tagPrompt, identifier: "tag-input", text: $input, limit: 40)
                    .onSubmit { add(tags) }
                ItemButton(title: L10n.Interests.addTag, identifier: "tag-add") { add(tags) }
                    .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if !error.isEmpty { ItemError(text: error) }
        }
        .task {
            guard draft.matcher == nil else { return }
            draft.matcher = TagMatcher.currentVocabulary()
        }
    }

    private func add(_ tags: [String]) {
        let trimmed = Interests.normalizeTag(input)
        let problem = Interests.tagProblem(trimmed)
        guard problem.isEmpty else { error = problem; return }
        let key = Interests.curatedFor(trimmed) ?? draft.matcher?.exactAlias(trimmed) ?? Interests.customKey(trimmed)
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
