// Apple speech vs Voz benchmark (docs/reports/apple-speech-evaluation-2026-12.md): the synthetic
// sentences, word error rate, speed and the rule that decides whether Apple's on-device model
// becomes the default. Pure logic; the engines run in the app. Synthetic audio only: the app
// speaks these sentences itself (AVSpeechSynthesizer), so no recording of a person is involved.
import Foundation

public enum SpeechBenchmark {
    public struct Sample: Equatable, Sendable {
        public let id: String
        public let language: String
        public let text: String
    }

    /// Casual voice-message style sentences, 8 per language.
    public static let corpus: [Sample] = {
        let en = [
            "Hey, I'm running about ten minutes late, can you grab us a table?",
            "Did you see the game last night? I still can't believe that ending.",
            "Could you bring the drill to the workshop on Saturday morning?",
            "I'll call you back after lunch, I'm just finishing something here.",
            "Thanks so much for the lift yesterday, I really appreciate it.",
            "Let's meet at the station at half past six and walk over together.",
            "The new place around the corner has great coffee, we should try it.",
            "I forgot my keys again, so please leave the back door open for me.",
        ]
        let de = [
            "Hallo, ich bin ungefähr zehn Minuten später da, kannst du uns einen Tisch holen?",
            "Hast du das Spiel gestern Abend gesehen? Ich kann das Ende immer noch nicht glauben.",
            "Kannst du am Samstagvormittag die Bohrmaschine in die Werkstatt mitbringen?",
            "Ich rufe dich nach dem Mittagessen zurück, ich mache hier nur noch etwas fertig.",
            "Vielen Dank fürs Mitnehmen gestern, das war wirklich nett von dir.",
            "Wir treffen uns um halb sieben am Bahnhof und gehen dann zusammen hin.",
            "Das neue Café gleich um die Ecke hat richtig guten Kaffee, das sollten wir probieren.",
            "Ich habe schon wieder meinen Schlüssel vergessen, lass bitte die Hintertür für mich offen.",
        ]
        return en.enumerated().map { Sample(id: "en-\($0.offset + 1)", language: "en", text: $0.element) }
            + de.enumerated().map { Sample(id: "de-\($0.offset + 1)", language: "de", text: $0.element) }
    }()

    /// Lower case, punctuation and extra spaces removed, so only the words count.
    public static func words(_ text: String) -> [String] {
        let cleaned = text.lowercased().unicodeScalars.map { scalar -> Character in
            CharacterSet.letters.contains(scalar) || CharacterSet.decimalDigits.contains(scalar) ? Character(scalar) : " "
        }
        return String(cleaned).split(separator: " ").map(String.init)
    }

    /// Word error rate = (substitutions + deletions + insertions) / reference words.
    public static func wordErrorRate(reference: String, hypothesis: String) -> Double {
        let ref = words(reference), hyp = words(hypothesis)
        if ref.isEmpty { return hyp.isEmpty ? 0 : 1 }
        var previous = Array(0...hyp.count)
        for i in 1...ref.count {
            var row = [i] + Array(repeating: 0, count: hyp.count)
            for j in 1...max(hyp.count, 1) where !hyp.isEmpty {
                let cost = ref[i - 1] == hyp[j - 1] ? 0 : 1
                row[j] = min(previous[j] + 1, row[j - 1] + 1, previous[j - 1] + cost)
            }
            previous = row
        }
        return Double(previous[hyp.count]) / Double(ref.count)
    }

    public struct Measurement: Equatable, Sendable, Codable {
        public var engine: String
        public var sample: String
        public var language: String
        public var wer: Double
        /// Seconds of work per second of audio (lower is faster).
        public var realTimeFactor: Double
        public init(engine: String, sample: String, language: String, wer: Double, realTimeFactor: Double) {
            self.engine = engine; self.sample = sample; self.language = language
            self.wer = wer; self.realTimeFactor = realTimeFactor
        }
    }

    public struct Summary: Equatable, Sendable, Codable {
        public var engine: String
        public var language: String
        public var wer: Double
        public var realTimeFactor: Double
        public var count: Int
    }

    public static func summarize(_ items: [Measurement]) -> [Summary] {
        Dictionary(grouping: items, by: { "\($0.engine)|\($0.language)" }).values.map { group in
            let n = Double(group.count)
            return Summary(engine: group[0].engine, language: group[0].language,
                           wer: group.map(\.wer).reduce(0, +) / n,
                           realTimeFactor: group.map(\.realTimeFactor).reduce(0, +) / n, count: group.count)
        }.sorted { ($0.language, $0.engine) < ($1.language, $1.engine) }
    }

    /// Apple becomes the default for a language only when its word error rate is at least as good
    /// as Voz's (tolerance 1 percentage point) on this device class.
    public static let tolerance = 0.01

    public static func appleIsAtLeastAsGood(apple: Summary, voz: Summary) -> Bool {
        apple.count > 0 && voz.count > 0 && apple.wer <= voz.wer + tolerance
    }

    /// Languages for which Apple's result is at least as good, from a set of summaries.
    public static func verifiedLanguages(_ summaries: [Summary]) -> Set<String> {
        var result = Set<String>()
        for apple in summaries where apple.engine == "apple" {
            if let voz = summaries.first(where: { $0.engine == "voz" && $0.language == apple.language }),
               appleIsAtLeastAsGood(apple: apple, voz: voz) { result.insert(apple.language) }
        }
        return result
    }
}

/// When the app prefers Apple's built-in recognition (iOS / iPadOS / macOS 26 or later only;
/// watchOS has no such API).
public enum AppleSpeechPolicy {
    /// Languages the benchmark showed Apple at least as good as Voz. Filled from the measured
    /// numbers (docs/reports/apple-speech-evaluation-2026-12.md); until then Apple is only used
    /// when forced for the benchmark.
    public static let verifiedLanguages: Set<String> = []

    public static func shouldUseApple(preferredLanguages: [String], osSupported: Bool, localeInstalled: Bool,
                                      forced: Bool = false, verifiedLanguages: Set<String> = AppleSpeechPolicy.verifiedLanguages) -> Bool {
        guard osSupported, localeInstalled else { return false }
        if forced { return true }
        guard let first = preferredLanguages.first else { return false }
        return verifiedLanguages.contains(TranscriptionLanguage.code(first))
    }

    /// The Voz download is skipped when Apple's model is the primary engine and its locale is ready.
    public static func needsVozDownload(useApple: Bool) -> Bool { !useApple }
}
