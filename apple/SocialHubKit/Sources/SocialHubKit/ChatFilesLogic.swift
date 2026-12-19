// Voice messages and any file type in chats (docs/specs/chat-files.md): the Foundation-only rules
// behind recording, sending and the bubbles. Voice messages are AAC (`.m4a`) recorded on the
// device; their waveform (64 bars, 0…255) is computed here on the sender's device and travels
// inside the encrypted message. Files are any type up to 100 MB, sent as encrypted chunks
// (`chat_file` objects). Nothing is scanned (the server can't read them); apps, scripts and
// archives get a warning before they are opened.
//
// Web counterparts: frontend/src/lib/chat-files.ts (MAX_CHAT_FILE_BYTES, waveformOf, riskyFile,
// riskyWarning, fileKind, formatBytes); tests: frontend/tests/flows/chat-files.spec.ts
import Foundation

/// A voice message or file ready to upload.
public struct ChatFileUpload: Sendable, Equatable {
    public enum Kind: String, Sendable { case audio, file }
    public var kind: Kind
    public var data: Data
    public var filename: String
    public var mime: String
    public var duration: Double?
    public var waveform: [Int]?
    public var thumbnail: Data? = nil
    public var pages: Int? = nil
    public var summary: [String]? = nil
    /// Voice messages: long pauses were shortened on this device before sending (VoicePauses).
    public var pausesRemoved = false
    /// Voice messages: made on this device right after recording (Voz), sent encrypted with the audio.
    public var transcript: VoiceTranscript?
    public init(kind: Kind, data: Data, filename: String, mime: String, duration: Double? = nil, waveform: [Int]? = nil,
                transcript: VoiceTranscript? = nil) {
        self.kind = kind; self.data = data; self.filename = filename; self.mime = mime; self.duration = duration; self.waveform = waveform
        self.transcript = transcript
    }

    /// The item inside `chat_send_media` (web-core turns `duration` into milliseconds).
    func json(handle: String) -> JSONValue {
        switch kind {
        case .audio:
            return ["handle": .string(handle), "kind": .string("audio"), "duration": duration.map(JSONValue.number) ?? .null,
                    "waveform": .array((waveform ?? []).map { .number(Double($0)) }), "mime": .string(mime), "filename": .string(filename),
                    "transcript": transcript.map { ["text": .string($0.text), "lang": $0.lang.map(JSONValue.string) ?? .null] } ?? .null,
                    "pauses_removed": pausesRemoved ? .bool(true) : .null]
        case .file:
            return ["handle": .string(handle), "kind": .string("file"), "mime": .string(mime), "filename": .string(filename),
                    "pages": pages.map { .number(Double($0)) } ?? .null,
                    "summary": summary.map { .array($0.map(JSONValue.string)) } ?? .null]
        }
    }
}

public enum ChatFilesLogic {
    /// Largest file or voice message (server `limits.chat_file_bytes`, core `MAX_CHAT_FILE`).
    public static let maxBytes = 100 * 1024 * 1024
    public static let maxDocumentBytes = 10 * 1024 * 1024
    private static let documents: Set<String> = [
        "pdf", "doc", "docx", "docm", "dot", "dotx", "dotm", "xls", "xlsx", "xlsm", "xlsb", "xlt", "xltx", "xltm",
        "ppt", "pptx", "pptm", "pps", "ppsx", "ppsm", "pot", "potx", "potm", "csv", "tsv",
        "txt", "md", "markdown", "rtf", "odt", "ods", "odp", "pages", "numbers", "key"
    ]

    public static func isDocument(_ name: String, mime: String = "") -> Bool {
        documents.contains(ext(name)) || ["application/pdf", "application/rtf", "application/msword",
            "text/csv", "text/plain", "text/markdown", "text/tab-separated-values"].contains(mime.lowercased())
            || ["application/vnd.openxmlformats", "application/vnd.oasis.opendocument", "application/vnd.ms-excel",
                "application/vnd.ms-word", "application/vnd.ms-powerpoint", "application/vnd.apple."].contains {
                mime.lowercased().hasPrefix($0)
            }
    }

    public static let waveformBars = 64
    /// Limit: at 10:00 the recording stops by itself and stays ready to send (web MAX_VOICE_SECONDS;
    /// the core refuses longer voice messages, `MAX_VOICE_MS`).
    public static let maxVoiceSeconds = 10.0 * 60
    /// The timer counts down for the last seconds before the soft limit.
    public static let voiceWarnSeconds = 30.0
    static let chunk = 1024 * 1024

    static func chunks(_ bytes: Int) -> Int { max(1, (bytes + chunk - 1) / chunk) }

    public enum FileError: LocalizedError, Equatable {
        case tooLarge(name: String, bytes: Int)
        case documentTooLarge
        case empty(name: String)
        public var errorDescription: String? {
            switch self {
            case .documentTooLarge: return L10n.Errors.documentTooLarge
            case let .tooLarge(name, bytes): return L10n.Chats.fileTooLarge(file: name, size: ChatFilesLogic.format(bytes))
            case let .empty(name): return L10n.Chats.fileEmpty(file: name)
            }
        }
    }
    public static func check(_ item: ChatFileUpload) throws {
        if item.kind == .file && item.data.count > maxDocumentBytes && isDocument(item.filename, mime: item.mime) {
            throw FileError.documentTooLarge
        }
        if item.data.count > maxBytes { throw FileError.tooLarge(name: item.filename, bytes: item.data.count) }
        if item.data.isEmpty { throw FileError.empty(name: item.filename) }
    }
    /// The same check before reading a chosen file into memory.
    public static func check(name: String, bytes: Int) throws {
        if bytes > maxDocumentBytes && isDocument(name) { throw FileError.documentTooLarge }
        if bytes > maxBytes { throw FileError.tooLarge(name: name, bytes: bytes) }
        if bytes <= 0 { throw FileError.empty(name: name) }
    }

    /// "18 B", "740 KB", "4.2 MB", "100 MB" (web `formatBytes`).
    public static func format(_ bytes: Int) -> String {
        if bytes < 1024 { return L10n.Chats.bytesB(size: L10nFormat.number(bytes)) }
        if bytes < 1024 * 1024 { return L10n.Chats.bytesKB(size: L10nFormat.number(Int((Double(bytes) / 1024).rounded()))) }
        let mb = Double(bytes) / (1024 * 1024)
        let size = bytes < 10 * 1024 * 1024 ? mb.formatted(.number.precision(.fractionLength(1)).locale(L10n.locale)) : L10nFormat.number(Int(mb.rounded()))
        return L10n.Chats.bytesMB(size: size)
    }

    public static func cleanName(_ name: String) -> String {
        let cleaned = name.components(separatedBy: CharacterSet(charactersIn: "\\/:*?\"<>|").union(.controlCharacters)).joined()
            .trimmingCharacters(in: .whitespaces)
        return cleaned.isEmpty ? "file" : String(cleaned.prefix(120))
    }

    private static let risky: Set<String> = ["exe", "msi", "msix", "bat", "cmd", "com", "scr", "pif", "cpl", "ps1", "psm1", "vbs", "vbe", "js",
        "jse", "wsf", "wsh", "hta", "lnk", "reg", "sh", "bash", "zsh", "command", "tool", "app", "dmg", "pkg", "mpkg", "apk", "aab", "ipa",
        "jar", "deb", "rpm", "appimage", "run", "bin", "elf", "dll", "so", "dylib", "py", "pl", "rb", "php", "html", "htm", "svg", "xhtml",
        "docm", "xlsm", "pptm"]
    private static let archives: Set<String> = ["zip", "rar", "7z", "tar", "gz", "tgz", "bz2", "xz", "cab", "iso", "img"]
    private static func ext(_ name: String) -> String { (name as NSString).pathExtension.lowercased() }

    public enum Risk: Equatable { case app, archive }
    /// Apps, scripts, installers, web pages and macro documents, or archives that may hold them.
    public static func risk(_ name: String) -> Risk? {
        let e = ext(name)
        if archives.contains(e) { return .archive }
        return risky.contains(e) ? .app : nil
    }
    public static func warning(_ name: String) -> String {
        risk(name) == .archive
            ? L10n.Chats.riskyArchive(file: name)
            : L10n.Chats.riskyApp(file: name)
    }

    public enum Icon: String, Equatable { case pdf, doc, sheet, slides, archive, audio, code, file }
    public static func icon(_ name: String, mime: String? = nil) -> Icon {
        let e = ext(name)
        if e == "pdf" || mime == "application/pdf" { return .pdf }
        if archives.contains(e) { return .archive }
        if ["doc", "docx", "odt", "rtf", "txt", "md", "pages"].contains(e) { return .doc }
        if ["xls", "xlsx", "ods", "csv", "numbers"].contains(e) { return .sheet }
        if ["ppt", "pptx", "odp", "key"].contains(e) { return .slides }
        if (mime ?? "").hasPrefix("audio/") || ["mp3", "m4a", "wav", "ogg", "flac", "aac"].contains(e) { return .audio }
        if risky.contains(e) { return .code }
        return .file
    }
    public static func isPdf(_ item: ChatMedia) -> Bool {
        item.kind == .file && isPdf(filename: item.filename, mime: item.mime)
    }

    public static func isPdf(filename: String?, mime: String?) -> Bool {
        ext(filename ?? "") == "pdf" || mime?.lowercased() == "application/pdf"
    }

    private static let mimes: [String: String] = ["pdf": "application/pdf", "zip": "application/zip", "txt": "text/plain", "csv": "text/csv",
        "docx": "application/vnd.openxmlformats-officedocument.wordprocessingml.document", "doc": "application/msword",
        "xlsx": "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", "json": "application/json", "m4a": "audio/mp4"]
    public static func mime(_ name: String) -> String { mimes[ext(name)] ?? "application/octet-stream" }

    /// 0…255 bars of the loudest sample in each slice, scaled to the loudest slice (web `waveformOf`).
    public static func waveform(_ samples: [Float], bars: Int = waveformBars) -> [Int] {
        guard !samples.isEmpty else { return Array(repeating: 0, count: bars) }
        let step = max(1, samples.count / bars)
        var peaks: [Float] = []
        for i in 0..<bars {
            let start = min(samples.count, i * step), end = min(samples.count, (i + 1) * step)
            peaks.append(samples[start..<end].reduce(0) { max($0, abs($1)) })
        }
        let top = max(peaks.max() ?? 0, 1e-6)
        return peaks.map { Int((min(1, $0 / top) * 255).rounded()) }
    }

    /// The voice messages and files of a message, with their index in the message.
    /// The waveform resampled to `count` bars (the loudest of each slice), so it fits the space it
    /// has instead of being squeezed to nothing (web `fitBars`).
    public static func fit(_ bars: [Int], count: Int) -> [Int] {
        guard !bars.isEmpty, count > 0 else { return [] }
        guard count < bars.count else { return bars }
        return (0..<count).map { i in
            let start = i * bars.count / count
            let end = max(start + 1, (i + 1) * bars.count / count)
            return bars[start..<end].max() ?? 0
        }
    }

    public static func entries(_ message: Message) -> [(item: ChatMedia, index: Int)] {
        (message.media ?? []).enumerated().filter { $0.element.kind == .audio || $0.element.kind == .file }.map { ($0.element, $0.offset) }
    }
}

// MARK: - Transcripts (native apps only; on demand, on the receiver's device)

/// Word bounds in seconds from the start of the media. Kept in memory for playback.
public struct SpokenWord: Codable, Hashable, Sendable {
    public let text: String
    public let start: Double
    public let end: Double

    public init(text: String, start: Double, end: Double) {
        self.text = text
        self.start = start
        self.end = end
    }

    /// Number of completed words. An inter-word pause keeps the completed prefix.
    public static func completedCount(_ words: [Self], at time: Double) -> Int {
        words.firstIndex(where: { $0.end > time }) ?? words.count
    }

    public static func wordEnds(in text: String) -> [Int] {
        text.ranges(of: /\S+/).map { text.distance(from: text.startIndex, to: $0.upperBound) }
    }

    /// Synthesis returns audio without word timings, so distribute a clip over its words.
    public static func estimatedOffset(_ wordEnds: [Int], at time: Double, duration: Double) -> Int {
        guard duration.isFinite, duration > 0 else { return 0 }
        let count = Int(min(1, max(0, time / duration)) * Double(wordEnds.count))
        return count == 0 ? 0 : wordEnds[count - 1]
    }

    public static func alignedRanges(in transcript: String, words: [Self]) -> [Range<String.Index>]? {
        let ranges = transcript.ranges(of: /\S+/)
        guard !words.isEmpty, ranges.count == words.count,
              zip(ranges, words).allSatisfy({ transcript[$0.0] == $0.1.text.trimmingCharacters(in: .whitespacesAndNewlines) })
        else { return nil }
        return ranges
    }
}

public struct SpeechResult: Sendable {
    public let text: String
    public let language: String?
    public let words: [SpokenWord]

    public init(text: String, language: String?, words: [SpokenWord] = []) {
        self.text = text
        self.language = language
        self.words = words
    }
}

/// An on-device speech model (the app uses WhisperKit; tests use a mock). It must never use the
/// network: the audio stays on this device.
public protocol SpeechModel: Sendable {
    func transcribe(audio: URL) async throws -> SpeechResult
}

public enum TranscriptionLogic {
    /// The model offered on first use (docs/specs/chat-files.md): Whisper small, compressed.
    public static let modelVariant = "openai_whisper-small_216MB"
    public static let modelRepo = "argmaxinc/whisperkit-coreml"
    public static let modelBytes = 216 * 1024 * 1024
    public static let maxCharacters = 60_000

    public enum TranscriptError: LocalizedError, Equatable {
        case notReceived, empty
        public var errorDescription: String? {
            switch self {
            case .notReceived: return L10n.Voice.onlyReceived
            case .empty: return L10n.Voice.noSpeechDevice
            }
        }
    }

    /// Transcribe one received voice message with `model` and save the result with `save`
    /// (LiveSession.saveTranscript: end-to-end encrypted for the account). Only the receiver does
    /// this; nothing is sent along with the audio.
    @MainActor public static func run(message: Message, audio: URL, model: SpeechModel,
                           save: (String, String?) async throws -> Void) async throws -> String {
        let result = try await receivedTranscript(message: message, audio: audio, model: model)
        try await save(result.text, result.language)
        return result.text
    }

    public static func receivedTranscript(message: Message, audio: URL, model: SpeechModel) async throws -> SpeechResult {
        guard message.authorId != "me" else { throw TranscriptError.notReceived }
        return try await transcribe(audio: audio, model: model)
    }

    public static func transcribe(audio: URL, model: SpeechModel) async throws -> SpeechResult {
        let result = try await model.transcribe(audio: audio)
        let text = String(result.text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxCharacters))
        guard !text.isEmpty else { throw TranscriptError.empty }
        return SpeechResult(text: text, language: result.language, words: result.words)
    }

    public static func key(message: String, index: Int) -> String { "\(message)/\(index)" }
}

/// A voice message's transcript (docs/specs/voice-transcription.md; web `VoiceTranscript`).
public struct VoiceTranscript: Codable, Hashable, Sendable {
    public var text: String
    /// BCP 47 language tag when known.
    public var lang: String?
    /// Made by the web's smaller in-browser model (docs/specs/voice-transcription.md "Web"):
    /// shown with "Rough transcript".
    public var rough: Bool?
    public init(text: String, lang: String? = nil, rough: Bool? = nil) { self.text = text; self.lang = lang; self.rough = rough }
    public var isRough: Bool { rough == true }
    /// The small mark under a rough transcript (web `.cf-rough`).
    public static var roughLabel: String { L10n.Chats.roughTranscript }
}
