// Web counterparts: frontend/src/lib/components/PostPoll.tsx, PostPollEditor.tsx, PostPoll.css
import SwiftUI
import SocialHubKit

struct PostPollView: View {
    @Environment(\.theme) private var theme
    let definition: PostPollDefinition
    let canVote: Bool
    let load: () async throws -> PostPollResults
    let vote: ([Int]) async throws -> PostPollResults

    @State private var results: PostPollResults?
    @State private var answers: [Int: Int] = [:]
    @State private var loadingFailed = false
    @State private var votingFailed = false
    @State private var saving = false
    @State private var saved = false
    @State private var attempt = 0

    private var selected: [Int] { definition.questions.indices.compactMap { answers[$0] } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(definition.questions.indices, id: \.self) { index in
                let question = definition.questions[index]
                PollQuestionGroup(title: question.prompt) {
                    ForEach(question.options.indices, id: \.self) { choice in
                        if canVote {
                            Button {
                                answers[index] = choice
                                saved = false
                            } label: {
                                option(index, choice)
                            }
                            .buttonStyle(.pressableFlat)
                            .disabled(results == nil || saving)
                            .accessibilityAddTraits(answers[index] == choice ? .isSelected : [])
                            .accessibilityIdentifier("post-poll-choice-\(index)-\(choice)")
                        } else {
                            option(index, choice)
                        }
                    }
                }
            }
            if loadingFailed {
                ItemHint(text: L10n.Posts.pollLoadError)
                ItemButton(title: L10n.Common.retry, identifier: "post-poll-retry") {
                    loadingFailed = false
                    attempt += 1
                }
            } else if results == nil {
                ItemHint(text: L10n.Posts.pollLoading)
            }
            if votingFailed { ItemHint(text: L10n.Posts.pollVoteError) }
            if saved {
                ItemHint(text: L10n.Posts.pollSaved)
                    .accessibilityIdentifier("post-poll-saved")
            }
            if canVote, let results {
                ItemButton(title: saving ? L10n.Posts.saving : results.answers == nil ? L10n.Posts.pollVote : L10n.Posts.pollUpdate,
                           identifier: "post-poll-submit") { Task { await submit() } }
                    .disabled(saving || selected.count != definition.questions.count || selected == results.answers)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Posts.pollPoll)
        .accessibilityIdentifier("post-poll")
        .task(id: attempt) {
            do {
                update(try await load())
            } catch {
                if !Task.isCancelled { loadingFailed = true }
            }
        }
    }

    private func option(_ index: Int, _ choice: Int) -> some View {
        HStack(spacing: 8) {
            if canVote {
                Image(systemName: answers[index] == choice ? "largecircle.fill.circle" : "circle")
                    .accessibilityHidden(true)
            }
            Text(definition.questions[index].options[choice])
                .font(.lexend(DesignTokens.fontBody))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            if let totals = results?.totals, totals.indices.contains(index), totals[index].indices.contains(choice) {
                Text(L10n.Posts.pollVotes(count: totals[index][choice]))
                    .font(.lexend(14)).monospacedDigit()
                    .fixedSize()
            }
        }
        .frame(minHeight: 32)
        .padding(.horizontal, 4)
        .foregroundStyle(theme.ink)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func update(_ next: PostPollResults) {
        results = next
        answers = Dictionary(uniqueKeysWithValues: (next.answers ?? []).enumerated().map { ($0.offset, $0.element) })
    }

    private func submit() async {
        guard !saving, selected.count == definition.questions.count else { return }
        saving = true
        votingFailed = false
        saved = false
        defer { saving = false }
        do {
            update(try await vote(selected))
            saved = true
        } catch {
            votingFailed = true
        }
    }
}

struct PostPollEditor: View {
    @Environment(\.theme) private var theme
    let definition: PostPollDefinition
    let requiresPublic: Bool
    let change: (PostPollDefinition?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if requiresPublic { ItemHint(text: L10n.Posts.pollPublic) }
            ForEach(definition.questions.indices, id: \.self) { index in
                let number = String(index + 1)
                let label = L10n.Posts.pollQuestion(number: number)
                PollQuestionGroup(title: label) {
                    field(label, value: prompt(at: index), id: "post-poll-question-\(index)", multiline: true)
                    ForEach(definition.questions[index].options.indices, id: \.self) { choice in
                        optionField(index, choice)
                    }
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) { questionActions(index) }
                        VStack(alignment: .leading, spacing: 8) { questionActions(index) }
                    }
                }
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { editorActions }
                VStack(alignment: .leading, spacing: 8) { editorActions }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Posts.pollPoll)
        .accessibilityIdentifier("post-poll-editor")
    }

    private func optionField(_ index: Int, _ choice: Int) -> some View {
        let number = String(choice + 1)
        return HStack(spacing: 8) {
            field(L10n.Posts.pollOption(number: number), value: option(at: index, choice), id: "post-poll-option-\(index)-\(choice)")
            if definition.questions[index].options.count > 2 {
                Button { edit(index) { $0.options.remove(at: choice) } } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(L10n.Posts.pollRemoveOption(number: number))
            }
        }
    }

    private func field(_ label: String, value: Binding<String>, id: String, multiline: Bool = false) -> some View {
        TextField("", text: value, axis: multiline ? .vertical : .horizontal)
            .lineLimit(multiline ? 2...5 : 1...1)
            .font(.lexend(16))
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(minHeight: 40)
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(theme.ink))
            .accessibilityLabel(label)
            .accessibilityIdentifier(id)
    }

    @ViewBuilder private func questionActions(_ index: Int) -> some View {
        if definition.questions[index].options.count < 6 {
            ItemButton(title: L10n.Posts.pollAddOption, identifier: "post-poll-add-option-\(index)") {
                edit(index) { $0.options.append("") }
            }
        }
        if definition.questions.count > 1 {
            ItemButton(title: L10n.Posts.pollRemoveQuestion(number: String(index + 1)),
                       identifier: "post-poll-remove-question-\(index)") {
                var value = definition
                value.questions.remove(at: index)
                change(value)
            }
        }
    }

    @ViewBuilder private var editorActions: some View {
        if definition.questions.count < 5 {
            ItemButton(title: L10n.Posts.pollAddQuestion, identifier: "post-poll-add-question") {
                var value = definition
                value.questions.append(.init())
                change(value)
            }
        }
        ItemButton(title: L10n.Posts.pollRemove, identifier: "post-poll-remove") { change(nil) }
    }

    private func edit(_ index: Int, update: (inout PostPollDefinition.Question) -> Void) {
        var value = definition
        update(&value.questions[index])
        change(value)
    }

    private func prompt(at index: Int) -> Binding<String> {
        Binding(get: { definition.questions[index].prompt },
                set: { text in edit(index) { $0.prompt = String(text.prefix(160)) } })
    }

    private func option(at index: Int, _ choice: Int) -> Binding<String> {
        Binding(get: { definition.questions[index].options[choice] },
                set: { text in edit(index) { $0.options[choice] = String(text.prefix(80)) } })
    }
}

private struct PollQuestionGroup<Content: View>: View {
    @Environment(\.theme) private var theme
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.lexend(DesignTokens.fontBody, .semibold))
                .fixedSize(horizontal: false, vertical: true)
            content
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(theme.ink)
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(theme.ink))
    }
}
