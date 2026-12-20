// Apple speech vs Voz benchmark, started with the launch argument `-SHSpeechBenchmark` (never in a
// normal run). The device speaks the synthetic sentences of `SpeechBenchmark.corpus` itself
// (AVSpeechSynthesizer, no recording of a person), transcribes each file with Apple's recognition
// and with Voz (when its model is on the device), and writes word error rate and speed to
// `Documents/speech-benchmark.json`. No audio or text leaves the device.
import AVFoundation
import Foundation
import Speech
import SocialHubKit

enum SpeechBenchmarkRunner {
    struct Report: Codable {
        var device: String
        var os: String
        var date: String
        var summaries: [SpeechBenchmark.Summary]
        var verified: [String]
        var measurements: [SpeechBenchmark.Measurement]
        var skipped: [String]
    }

    @MainActor
    static func runIfRequested() {
        guard ProcessInfo.processInfo.arguments.contains("-SHSpeechBenchmark") else { return }
        Task { await run() }
    }

    @MainActor
    static func run() async {
        let store = SpeechModelStore.shared
        store.prepare()
        var skipped: [String] = []
        var engines: [(String, SpeechModel)] = []
        if #available(iOS 26.0, macOS 26.0, *), let locale = await AppleSpeechSupport.locale() {
            // Apple's model per language: German and English each need their own locale.
            _ = locale
            for code in ["en-US", "de-DE"] {
                if let l = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: code)) {
                    if !(await AppleSpeechSupport.isInstalled(l)) { try? await AppleSpeechSupport.install(l) }
                    engines.append(("apple|\(code.prefix(2))", AppleSpeech(locale: l)))
                } else { skipped.append("apple \(code): locale not supported") }
            }
        } else { skipped.append("apple: needs OS 26 and supported hardware") }
        if let folder = store.vozFolder { engines.append(("voz|*", VozSpeech(folder: folder))) }
        else { skipped.append("voz: model not on this device") }

        var rows: [SpeechBenchmark.Measurement] = []
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("speech-benchmark", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for sample in SpeechBenchmark.corpus {
            let url = dir.appendingPathComponent(sample.id + ".caf")
            guard let seconds = try? await synthesize(sample, to: url), seconds > 0 else {
                skipped.append("\(sample.id): no voice"); continue
            }
            for (key, model) in engines {
                let parts = key.split(separator: "|").map(String.init)
                if parts[1] != "*", parts[1] != sample.language { continue }
                let start = Date()
                guard let result = try? await model.transcribe(audio: url) else { skipped.append("\(parts[0]) \(sample.id): failed"); continue }
                let took = Date().timeIntervalSince(start)
                rows.append(.init(engine: parts[0], sample: sample.id, language: sample.language,
                                  wer: SpeechBenchmark.wordErrorRate(reference: sample.text, hypothesis: result.text),
                                  realTimeFactor: took / seconds))
            }
            try? FileManager.default.removeItem(at: url)
        }
        let summaries = SpeechBenchmark.summarize(rows)
        let report = Report(device: deviceName(), os: ProcessInfo.processInfo.operatingSystemVersionString,
                            date: ISO8601DateFormatter().string(from: Date()), summaries: summaries,
                            verified: SpeechBenchmark.verifiedLanguages(summaries).sorted(), measurements: rows, skipped: skipped)
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(report) {
            try? data.write(to: docs.appendingPathComponent("speech-benchmark.json"), options: .atomic)
            print("SPEECH-BENCHMARK " + (String(data: data, encoding: .utf8) ?? ""))
        }
    }

    private static func deviceName() -> String {
        var size = 0
        #if os(macOS)
        sysctlbyname("hw.model", nil, &size, nil, 0)
        var buffer = [CChar](repeating: 0, count: max(size, 1))
        sysctlbyname("hw.model", &buffer, &size, nil, 0)
        return String(cString: buffer)
        #else
        var info = utsname(); uname(&info)
        return withUnsafePointer(to: &info.machine) { $0.withMemoryRebound(to: CChar.self, capacity: 256) { String(cString: $0) } }
        #endif
    }

    /// Speaks `sample` into `url`; the length in seconds, or nil when the device has no voice for it.
    private static func synthesize(_ sample: SpeechBenchmark.Sample, to url: URL) async throws -> Double? {
        let tag = sample.language == "de" ? "de-DE" : "en-US"
        guard let voice = AVSpeechSynthesisVoice(language: tag) else { return nil }
        let utterance = AVSpeechUtterance(string: sample.text)
        utterance.voice = voice
        let synthesizer = AVSpeechSynthesizer()
        return await withCheckedContinuation { continuation in
            var file: AVAudioFile?
            var frames: AVAudioFramePosition = 0
            var rate = 0.0
            var finished = false
            synthesizer.write(utterance) { buffer in
                guard !finished else { return }
                guard let pcm = buffer as? AVAudioPCMBuffer, pcm.frameLength > 0 else {
                    finished = true
                    _ = synthesizer
                    continuation.resume(returning: rate > 0 ? Double(frames) / rate : nil)
                    return
                }
                do {
                    if file == nil { file = try AVAudioFile(forWriting: url, settings: pcm.format.settings) }
                    try file?.write(from: pcm)
                    frames += AVAudioFramePosition(pcm.frameLength)
                    rate = pcm.format.sampleRate
                } catch {
                    finished = true
                    continuation.resume(returning: nil)
                }
            }
        }
    }
}
