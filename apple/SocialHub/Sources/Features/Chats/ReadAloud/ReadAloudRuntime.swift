// Native-only on-device inference using the same pinned Supertonic 3 graphs as OpenMates.
import Foundation
import NaturalLanguage
import SocialHubKit
@preconcurrency import OnnxRuntimeBindings

actor ReadAloudRuntime {
    private var environment: ORTEnv?
    private var engine: ST3TextToSpeech?
    private var styles: [ReadAloud.Voice: ST3Style] = [:]
    private var directory: URL?

    func synthesize(_ text: String, voice: ReadAloud.Voice, from folder: URL) throws -> Data {
        try Task.checkCancellation()
        if directory != folder || engine == nil {
            let start = Date()
            let before = Diagnostics.residentBytes()
            let bytes = Diagnostics.fileTotals(folder).1
            let env = try ORTEnv(loggingLevel: .error)
            let newEngine = try ST3loadTextToSpeech(folder.appendingPathComponent("onnx").path, false, env)
            environment = env
            engine = newEngine
            styles.removeAll()
            directory = folder
            Diagnostics.modelLoaded(id: 7, version: 3, bytes: bytes, backend: 4, start: start, residentBefore: before)
        }
        guard let engine else { throw ReadAloudModel.ModelError.unavailable }
        let style: ST3Style
        if let cached = styles[voice] {
            style = cached
        } else {
            let path = folder.appendingPathComponent("voice_styles/\(voice.rawValue).json").path
            style = try ST3loadVoiceStyle([path], verbose: false)
            styles[voice] = style
        }
        let language = NLLanguageRecognizer.dominantLanguage(for: text)?.rawValue ?? "na"
        let (samples, _) = try engine.call(text, ST3isValidLang(language) ? language : "na", style, 5)
        try Task.checkCancellation()
        return try Self.wav(samples, rate: engine.sampleRate)
    }

    func unload() {
        styles.removeAll()
        engine = nil
        environment = nil
        directory = nil
    }

    #if DEBUG
    static func testClip() throws -> Data {
        let rate = 8_000
        return try wav((0..<(rate * 4)).map { 0.075 * sin(Float($0) * 2 * .pi * 440 / Float(rate)) }, rate: rate)
    }
    #endif

    private static func wav(_ samples: [Float], rate: Int) throws -> Data {
        guard (8_000...96_000).contains(rate), !samples.isEmpty, samples.count <= rate * 120,
              samples.allSatisfy(\.isFinite) else { throw ReadAloudModel.ModelError.incomplete }
        let bytes = UInt32(samples.count * 2)
        var result = Data(capacity: 44 + Int(bytes))
        func append<T: FixedWidthInteger>(_ value: T) {
            var little = value.littleEndian
            withUnsafeBytes(of: &little) { result.append(contentsOf: $0) }
        }
        result.append(contentsOf: "RIFF".utf8)
        append(bytes + 36)
        result.append(contentsOf: "WAVEfmt ".utf8)
        append(UInt32(16))
        append(UInt16(1))
        append(UInt16(1))
        append(UInt32(rate))
        append(UInt32(rate * 2))
        append(UInt16(2))
        append(UInt16(16))
        result.append(contentsOf: "data".utf8)
        append(bytes)
        for sample in samples {
            append(Int16((max(-1, min(1, sample)) * 32767).rounded()))
        }
        return result
    }
}
