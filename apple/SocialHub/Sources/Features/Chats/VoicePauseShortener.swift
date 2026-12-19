// Web counterpart: frontend/src/lib/voice-pauses.ts (`shortenVoice`).
import AVFoundation
import Foundation
import SocialHubKit

/// Shorter voice messages (docs/specs/chat-files.md "Pauses"; Marco, 14 Dec 2026): when a
/// recording is finished, this device finds where nobody speaks (Silero VAD in the shared Rust
/// core, robust to background noise), shortens every such stretch longer than 1.5 s to 0.5 s and
/// encodes the result again as AAC. The shorter file is what gets sent. Audio never leaves the
/// device. Without the detector (a build without the model) the original is sent unchanged.
enum VoicePauseShortener {
    struct Shortened: Sendable, Equatable {
        let upload: ChatFileUpload
        let pauses: VoicePauses
        var from: Double { pauses.duration }
        var to: Double { upload.duration ?? pauses.shortened }
    }

    /// The recording with long pauses shortened, or nil when there is nothing worth cutting or the
    /// detector is not available. Runs off the main actor; never throws.
    static func shorten(_ original: ChatFileUpload) async -> Shortened? {
        guard original.kind == .audio else { return nil }
        if ProcessInfo.processInfo.arguments.contains("-SHTestVoicePauses") { return await testShorten(original) }
        #if canImport(SocialHubCore) && !os(watchOS)
        return await Task.detached(priority: .userInitiated) { try? shortenNow(original) }.value
        #else
        return nil
        #endif
    }

    #if canImport(SocialHubCore) && !os(watchOS)
    private static func shortenNow(_ original: ChatFileUpload) throws -> Shortened? {
        let (channels, rate) = try decode(original.data)
        guard let first = channels.first, !first.isEmpty else { return nil }
        let detected = try FFICore.voicePauses(resample16k(first, rate: rate))
        // The detector measured the 16 kHz copy; the cut uses the file's own rate and length.
        let pauses = VoicePauses(duration: Double(first.count) / rate, cuts: detected.cuts)
        guard pauses.worthShortening else { return nil }
        return try encode(pauses.cut(channels, rate: rate), rate: rate, pauses: pauses, filename: original.filename)
    }

    private static func decode(_ data: Data) throws -> ([[Float]], Double) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("voice-pauses-\(UUID().uuidString).m4a")
        defer { try? FileManager.default.removeItem(at: url) }
        try PrivateTemporaryFiles.write(data, to: url)
        let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: buffer)) != nil, let pointers = buffer.floatChannelData else { throw URLError(.cannotDecodeContentData) }
        let frames = Int(buffer.frameLength)
        let channels = (0..<Int(buffer.format.channelCount)).map { Array(UnsafeBufferPointer(start: pointers[$0], count: frames)) }
        return (channels, buffer.format.sampleRate)
    }

    /// 16 kHz mono for the detector (AVAudioConverter, the system's resampler).
    private static func resample16k(_ samples: [Float], rate: Double) throws -> [Float] {
        if rate == 16_000 { return samples }
        guard let input = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: 1, interleaved: false),
              let output = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: input, to: output),
              let source = AVAudioPCMBuffer(pcmFormat: input, frameCapacity: AVAudioFrameCount(samples.count)),
              let target = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: AVAudioFrameCount(Double(samples.count) * 16_000 / rate) + 1024)
        else { throw URLError(.cannotDecodeContentData) }
        source.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { source.floatChannelData![0].update(from: $0.baseAddress!, count: samples.count) }
        var fed = false
        var failure: NSError?
        converter.convert(to: target, error: &failure) { _, status in
            if fed { status.pointee = .endOfStream; return nil }
            fed = true
            status.pointee = .haveData
            return source
        }
        if let failure { throw failure }
        return Array(UnsafeBufferPointer(start: target.floatChannelData![0], count: Int(target.frameLength)))
    }

    private static func encode(_ channels: [[Float]], rate: Double, pauses: VoicePauses, filename: String) throws -> Shortened {
        let frames = channels[0].count
        guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: AVAudioChannelCount(channels.count), interleaved: false),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)) else { throw URLError(.cannotCreateFile) }
        buffer.frameLength = AVAudioFrameCount(frames)
        for (index, samples) in channels.enumerated() {
            samples.withUnsafeBufferPointer { buffer.floatChannelData![index].update(from: $0.baseAddress!, count: frames) }
        }
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("voice-short-\(UUID().uuidString).m4a")
        defer { try? FileManager.default.removeItem(at: out) }
        do {
            // Closed (and the MP4 finished) when it goes out of scope, like VoiceRecorder.prepare.
            let writer = try AVAudioFile(forWriting: out, settings: [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC), AVSampleRateKey: rate,
                AVNumberOfChannelsKey: channels.count, AVEncoderBitRateKey: 48_000,
            ], commonFormat: .pcmFormatFloat32, interleaved: false)
            try writer.write(from: buffer)
        }
        var upload = ChatFileUpload(kind: .audio, data: try Data(contentsOf: out), filename: filename, mime: "audio/mp4", // i18n-ignore: MIME type
                                    duration: Double(frames) / rate, waveform: ChatFilesLogic.waveform(channels[0]))
        upload.pausesRemoved = true
        return Shortened(upload: upload, pauses: pauses)
    }
    #endif

    /// UI tests (`-SHTestVoicePauses`): the synthetic recording's quiet seconds 1–7 become half a second.
    private static func testShorten(_ original: ChatFileUpload) async -> Shortened? {
        let duration = original.duration ?? 0
        guard duration >= 8 else { return nil }
        // Keep the synthetic processing state observable while XCUITest takes its screenshot.
        do {
            try await Task.sleep(for: .seconds(4))
        } catch {
            return nil
        }
        let pauses = VoicePauses(duration: duration, cuts: [.init(start: 1.25, end: 6.75)])
        // The synthetic WAV (VoiceRecorder's test source): 8 kHz, 16 bit, mono, 44-byte header.
        let body = Data(original.data.dropFirst(44).prefix(Int(pauses.shortened * 16_000)))
        var header = Data(original.data.prefix(44))
        func put(_ value: Int, at offset: Int) {
            withUnsafeBytes(of: UInt32(value).littleEndian) { header.replaceSubrange(offset..<offset + 4, with: $0) }
        }
        put(36 + body.count, at: 4)
        put(body.count, at: 40)
        var upload = original
        upload.data = header + body
        upload.duration = pauses.shortened
        upload.pausesRemoved = true
        return Shortened(upload: upload, pauses: pauses)
    }
}
