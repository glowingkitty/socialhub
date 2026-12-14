// Web counterparts: frontend/src/lib/voice-silence-audio.ts and voice-silence.worker.ts.
import AVFoundation
import CryptoKit
import Observation
import SocialHubKit

@MainActor @Observable
final class VoicePausePlayback {
    static let shared = VoicePausePlayback()

    struct Info: Sendable {
        let map: VoiceSilence
        let duration: Double
        let bars: [Int]
    }

    struct Audio: Sendable {
        let original: Data
        let compact: Data?
        let info: Info?

        func source(skip: Bool) -> Data { skip ? compact ?? original : original }
    }

    private var infos: [VoiceSlot: Info] = [:]
    private var originals: Set<VoiceSlot> = []
    /// Messages whose "pauses" hold words the transcript heard (`VoiceSilence.coversSpeech`): never skipped.
    private var speech: Set<VoiceSlot> = []
    private var revision = 0

    func info(for slot: VoiceSlot) -> Info? { infos[slot] }
    func skips(_ slot: VoiceSlot) -> Bool { !originals.contains(slot) && !speech.contains(slot) }
    func coversSpeech(_ slot: VoiceSlot) -> Bool { speech.contains(slot) }

    func setSpeech(_ slot: VoiceSlot, covered: Bool) {
        if covered { speech.insert(slot) } else { speech.remove(slot) }
    }

    func toggle(_ slot: VoiceSlot) {
        if originals.remove(slot) == nil { originals.insert(slot) }
    }

    func prepare(_ original: Data, slot: VoiceSlot, keep: Bool) async throws -> Audio {
        let revision = self.revision
        let work = Task.detached(priority: .userInitiated) {
            try await VoicePauseAudio.prepare(original, slot: slot, keep: keep)
        }
        let audio = try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
        try Task.checkCancellation()
        guard revision == self.revision else { throw CancellationError() }
        infos[slot] = audio.info
        return audio
    }

    func forget(chat: String, message: String) {
        infos = infos.filter { $0.key.chatId != chat || $0.key.messageId != message }
        originals = originals.filter { $0.chatId != chat || $0.messageId != message }
        speech = speech.filter { $0.chatId != chat || $0.messageId != message }
        Task { await VoicePauseCache.shared.forget(chat: chat, message: message) }
    }

    func clear() async {
        revision += 1
        infos.removeAll()
        originals.removeAll()
        speech.removeAll()
        await VoicePauseCache.shared.clear()
    }
}

private enum VoicePauseAudio {
    static func prepare(_ original: Data, slot: VoiceSlot, keep: Bool) async throws -> VoicePausePlayback.Audio {
        let generation = await VoicePauseCache.shared.generation
        do {
            // AVAudioFile needs a URL. Keep the staging file protected and unlink it as soon as
            // decoding ends. Only the map is persisted by this feature.
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("voice-decode-\(UUID().uuidString).audio")
            defer { try? FileManager.default.removeItem(at: url) }
            var options: Data.WritingOptions = [.atomic]
            #if os(iOS)
            options.insert(.completeFileProtectionUntilFirstUserAuthentication)
            #endif
            try original.write(to: url, options: options)
            let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
            let rate = file.processingFormat.sampleRate
            guard file.length > 0, file.length < Int64(UInt32.max / 16),
                  let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)) else {
                throw URLError(.cannotDecodeContentData)
            }
            try file.read(into: buffer)
            try Task.checkCancellation()
            guard let samples = buffer.floatChannelData, buffer.frameLength > 0 else {
                throw URLError(.cannotDecodeContentData)
            }

            let duration = Double(buffer.frameLength) / rate
            let digest = keep ? Data(SHA256.hash(data: original)) : nil
            let cached: VoiceSilence?
            if let digest {
                cached = await VoicePauseCache.shared.load(slot, digest: digest, generation: generation)
            } else {
                cached = nil
            }
            let result = render(buffer, samples: samples, rate: rate, cached: cached)
            try Task.checkCancellation()
            if let digest, cached == nil {
                await VoicePauseCache.shared.save(result.map, slot: slot, digest: digest, generation: generation)
            }
            let info = VoicePausePlayback.Info(map: result.map, duration: duration, bars: result.bars)
            return VoicePausePlayback.Audio(original: original, compact: result.wav, info: info)
        } catch {
            try Task.checkCancellation()
            return VoicePausePlayback.Audio(original: original, compact: nil, info: nil)
        }
    }

    private static func render(_ buffer: AVAudioPCMBuffer, samples: UnsafePointer<UnsafeMutablePointer<Float>>,
                               rate: Double, cached: VoiceSilence?) -> (map: VoiceSilence, bars: [Int], wav: Data?) {
        let length = Int(buffer.frameLength)
        let channels = (0..<Int(buffer.format.channelCount)).map {
            UnsafeBufferPointer(start: samples[$0], count: length)
        }
        let duration = Double(length) / rate
        let valid = cached?.cuts.allSatisfy { $0.start >= 0 && $0.end > $0.start && $0.end <= duration } ?? false
        let map = (valid ? cached : nil) ?? VoiceSilence.detect(channels: channels, rate: rate)
        guard !map.cuts.isEmpty else { return (map, [], nil) }
        let jumps = map.cuts.map { (Int(($0.start * rate).rounded()), Int(($0.end * rate).rounded())) }
        let frames = jumps.reduce(length) { $0 - ($1.1 - $1.0) }
        let count = channels.count
        let bodyBytes = frames * count * 2
        guard frames > 0, bodyBytes <= Int(UInt32.max) - 36 else { return (VoiceSilence(), [], nil) }

        let sampleRate = UInt32(rate.rounded())
        var wav = Data()
        wav.reserveCapacity(44 + bodyBytes)
        func append<T: FixedWidthInteger>(_ value: T) {
            var little = value.littleEndian
            withUnsafeBytes(of: &little) { wav.append(contentsOf: $0) }
        }
        wav.append(contentsOf: "RIFF".utf8)
        append(UInt32(bodyBytes + 36))
        wav.append(contentsOf: "WAVEfmt ".utf8)
        append(UInt32(16))
        append(UInt16(1))
        append(UInt16(count))
        append(sampleRate)
        append(sampleRate * UInt32(count) * 2)
        append(UInt16(count * 2))
        append(UInt16(16))
        wav.append(contentsOf: "data".utf8)
        append(UInt32(bodyBytes))

        var peaks = [Float](repeating: 0, count: 64)
        let fade = Float(max(1, Int((rate * 0.004).rounded())))
        var output = [Int16]()
        output.reserveCapacity(frames * count)
        var from = 0, out = 0
        for (start, end) in jumps + [(length, length)] {
            for at in from..<start {
                let gain = min(1, from > 0 ? Float(at - from) / fade : 1,
                               start < length ? Float(start - 1 - at) / fade : 1)
                let bar = out * peaks.count / frames
                for channel in channels {
                    let sample = max(-1, min(1, channel[at] * gain))
                    peaks[bar] = max(peaks[bar], abs(sample))
                    output.append(Int16(sample * 32767).littleEndian)
                }
                out += 1
            }
            from = end
        }
        output.withUnsafeBytes { wav.append(contentsOf: $0) }
        let loudest = max(0.001, peaks.max() ?? 0)
        return (map, peaks.map { Int(($0 / loudest * 255).rounded()) }, wav)
    }
}

private actor VoicePauseCache {
    static let shared = VoicePauseCache()
    private static let service = "dev.socialhub.voice-pause-map"
    private(set) var generation = 0
    private let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("SocialHubVoicePauses", isDirectory: true)

    private func messageFolder(chat: String, message: String) -> URL {
        let address = Data("\(chat)/\(message)".utf8)
        let name = SHA256.hash(data: address).map { String(format: "%02x", $0) }.joined()
        return folder.appendingPathComponent(name, isDirectory: true)
    }

    private func vault(_ slot: VoiceSlot, digest: Data) -> SealedChatListVault {
        let address = Data("\(slot.chatId)/\(slot.messageId)/\(slot.index)".utf8)
        let file = messageFolder(chat: slot.chatId, message: slot.messageId).appendingPathComponent(String(slot.index))
        return SealedChatListVault(file: file, service: Self.service,
                                   context: Data("socialhub-voice-pauses:1:".utf8) + address + digest)
    }

    func load(_ slot: VoiceSlot, digest: Data, generation: Int) -> VoiceSilence? {
        guard generation == self.generation, let bytes = vault(slot, digest: digest).load() else { return nil }
        return try? JSONDecoder().decode(VoiceSilence.self, from: bytes)
    }

    func save(_ map: VoiceSilence, slot: VoiceSlot, digest: Data, generation: Int) {
        guard generation == self.generation, let bytes = try? JSONEncoder().encode(map) else { return }
        try? vault(slot, digest: digest).save(bytes)
    }

    func forget(chat: String, message: String) {
        generation += 1
        try? FileManager.default.removeItem(at: messageFolder(chat: chat, message: message))
    }

    func clear() {
        generation += 1
        SealedChatListVault(file: folder, service: Self.service).clear()
    }
}
