// Web counterparts: frontend/src/lib/types.ts, components/PostPollEditor.tsx
import Foundation

public struct PostPollDefinition: Codable, Hashable, Sendable {
    public struct Question: Codable, Hashable, Sendable {
        public var prompt: String
        public var options: [String]

        public init(prompt: String = "", options: [String] = ["", ""]) {
            self.prompt = prompt
            self.options = options
        }
    }

    public var questions: [Question]

    public init(questions: [Question] = [Question()]) {
        self.questions = questions
    }

    init?(_ value: JSONValue) {
        guard let decoded = try? JSONDecoder().decode(Self.self, from: Data(value.prettyText.utf8)) else { return nil }
        self = decoded
    }

    public var normalized: PostPollDefinition {
        PostPollDefinition(questions: questions.map { question in
            Question(prompt: question.prompt.trimmingCharacters(in: .whitespacesAndNewlines),
                     options: question.options.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) })
        })
    }

    public var complete: Bool {
        (1...5).contains(questions.count) && questions.allSatisfy { question in
            !question.prompt.isEmpty && (2...6).contains(question.options.count)
                && question.options.allSatisfy { !$0.isEmpty }
                && Set(question.options.map { $0.lowercased() }).count == question.options.count
        }
    }

    var coreValue: JSONValue {
        ["questions": .array(questions.map { question in
            ["prompt": .string(question.prompt), "options": .array(question.options.map(JSONValue.string))]
        })]
    }
}

public struct PostPollResults: Codable, Hashable, Sendable {
    public let totals: [[Int]]
    public let answers: [Int]?

    public init(totals: [[Int]], answers: [Int]?) {
        self.totals = totals
        self.answers = answers
    }

    public init(local poll: PostPollDefinition, answers: [Int]?) {
        self.init(totals: poll.questions.enumerated().map { index, question in
            question.options.indices.map { choice in
                guard let answers, answers.indices.contains(index) else { return 0 }
                return answers[index] == choice ? 1 : 0
            }
        }, answers: answers)
    }
}
