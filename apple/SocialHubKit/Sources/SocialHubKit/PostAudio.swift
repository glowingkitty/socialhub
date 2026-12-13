import Foundation

/// A draft or published post transcript. The word offsets refer to the audio attachment.
public struct PostAudioTranscript: Codable, Hashable, Sendable {
    public var text: String
    public var lang: String?
    public var words: [SpokenWord]?

    public init(text: String, lang: String? = nil, words: [SpokenWord]? = nil) {
        self.text = text
        self.lang = lang
        self.words = words
    }

    var coreValue: JSONValue {
        [
            "text": .string(text),
            "lang": lang.map(JSONValue.string) ?? .null,
            "words": words.map { .array($0.map { word in
                ["word": .string(word.text), "start": .number(word.start), "end": .number(word.end)]
            }) } ?? .null,
        ]
    }

    init(_ value: JSONValue) {
        text = value["text"].string ?? ""
        lang = value["lang"].text
        words = value["words"].array?.compactMap { word in
            guard let text = word["word"].text, let start = word["start"].double,
                  let end = word["end"].double else { return nil }
            return SpokenWord(text: text, start: start, end: end)
        }
    }
}

public struct PostAudioClip: Codable, Hashable, Sendable {
    public var transcript: PostAudioTranscript
    public var duration: Double
    public var index: Int?
    public var localID: UUID?

    public init(transcript: PostAudioTranscript, duration: Double, index: Int? = nil, localID: UUID? = nil) {
        self.transcript = transcript
        self.duration = duration
        self.index = index
        self.localID = localID
    }
}

public enum PostAudioPCM {
    public static let maxSeconds = 180
    public static let sampleRate = 16_000

    /// The chat waveform for one of our canonical PCM recordings.
    public static func waveform(_ wav: Data) -> [Int] {
        guard wav.count > 44, wav.prefix(4) == Data("RIFF".utf8),
              wav.dropFirst(36).prefix(4) == Data("data".utf8) else { return [] }
        let count = min((wav.count - 44) / 2, sampleRate * maxSeconds)
        return wav.withUnsafeBytes { bytes in
            let samples = (0..<count).map { index in
                let sample = bytes.loadUnaligned(fromByteOffset: 44 + 2 * index, as: Int16.self)
                return Float(Int16(littleEndian: sample)) / 32768
            }
            return ChatFilesLogic.waveform(samples)
        }
    }

    /// A canonical 16 kHz, mono, signed PCM WAV with no metadata chunks.
    public static func encode(_ samples: UnsafeBufferPointer<Float>) -> Data {
        let samples = samples.prefix(sampleRate * maxSeconds)
        let size = UInt32(samples.count * MemoryLayout<Int16>.size)
        var data = Data()
        data.reserveCapacity(Int(size) + 44)
        func append<T: FixedWidthInteger>(_ value: T) {
            var value = value.littleEndian
            withUnsafeBytes(of: &value) { data.append(contentsOf: $0) }
        }
        data.append(contentsOf: "RIFF".utf8)
        append(size + 36)
        data.append(contentsOf: "WAVEfmt ".utf8)
        append(UInt32(16))
        append(UInt16(1))
        append(UInt16(1))
        append(UInt32(sampleRate))
        append(UInt32(sampleRate * 2))
        append(UInt16(2))
        append(UInt16(16))
        data.append(contentsOf: "data".utf8)
        append(size)
        for sample in samples {
            let scaled = sample.isFinite ? min(32767, max(-32768, (sample * 32768).rounded())) : 0
            append(Int16(scaled))
        }
        return data
    }
}
