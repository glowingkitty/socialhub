// Web counterparts: frontend/src/lib/signal-import/import.worker.js and types.ts.
import Foundation
import SocialHubSignalImport

struct SignalContact: Decodable, Sendable, Identifiable {
    let name: String
    let phones: [String]
    let signalLinks: [String]
    let lastContact: UInt64?

    private enum CodingKeys: String, CodingKey { case name, phones, signalLinks, lastContact }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func scalarText(_ text: String) -> String { String(decoding: text.utf16, as: UTF16.self) }
        name = scalarText(try values.decode(String.self, forKey: .name))
        phones = try values.decode([String].self, forKey: .phones).map(scalarText)
        signalLinks = try values.decode([String].self, forKey: .signalLinks).map(scalarText)
        lastContact = try values.decodeIfPresent(UInt64.self, forKey: .lastContact)
        guard !phones.isEmpty, phones.count == signalLinks.count else {
            throw SignalReadError.failed
        }
    }

    var id: String { phones[0] }

    var lastMessageDate: String? {
        guard let lastContact else { return nil }
        let date = Date(timeIntervalSince1970: Double(lastContact) / 1000)
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate]
        return formatter.string(from: date)
    }
}

struct SignalResult: Decodable, Sendable {
    struct Counts: Decodable, Sendable {
        let contacts: Int
        let recipients: Int
        let ignoredRecipients: Int
        let missingNameOrPhone: Int
        let withoutDirectChat: Int
        let skippedLines: Int
    }
    let contacts: [SignalContact]
    let counts: Counts
}

struct SignalReadError: Error {
    let text: String
    static let failed = Self(text: "Could not read the Signal export.")
}

enum SignalExport {
    static func read(_ url: URL, progress: (Double) async -> Void) async throws -> SignalResult {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let folder = try url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true
        let file = folder ? url.appendingPathComponent("main.jsonl", isDirectory: false) : url
        guard file.pathExtension.lowercased() == "jsonl" else {
            throw SignalReadError(text: "Choose main.jsonl or an export folder containing it.")
        }
        let attributes = try file.resourceValues(forKeys: [
            .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .isUbiquitousItemKey,
            .ubiquitousItemDownloadingStatusKey,
        ])
        guard attributes.isRegularFile == true, attributes.isSymbolicLink != true else {
            throw SignalReadError(text: "Choose main.jsonl or an export folder containing it.")
        }
        if attributes.isUbiquitousItem == true,
           attributes.ubiquitousItemDownloadingStatus == .notDownloaded {
            throw SignalReadError(text: "Choose a Signal export available on this device.")
        }
        let total = attributes.fileSize ?? 0
        guard total <= 512 * 1024 * 1024 else {
            throw SignalReadError(text: "Signal export exceeds 512 MiB.")
        }
        guard let stream = InputStream(url: file), let session = signal_new() else {
            throw SignalReadError.failed
        }
        defer { signal_free(session) }
        stream.open()
        defer { stream.close() }
        guard let buffer = signal_chunk(session) else { throw SignalReadError.failed }
        let capacity = signal_chunk_size()
        let clock = ContinuousClock()
        var lastUpdate = clock.now
        var read = 0

        func resultData() -> Data {
            guard let bytes = signal_result(session) else { return Data() }
            return Data(bytesNoCopy: UnsafeMutableRawPointer(mutating: bytes),
                        count: signal_result_size(session), deallocator: .none)
        }

        func failure() -> SignalReadError {
            let data = resultData()
            return data.isEmpty ? .failed : SignalReadError(text: String(decoding: data, as: UTF8.self))
        }

        while true {
            try Task.checkCancellation()
            let count = stream.read(buffer, maxLength: capacity)
            if count < 0 { throw SignalReadError.failed }
            if count == 0 { break }
            if signal_push(session, count) != 0 { throw failure() }
            read += count
            if read == total || lastUpdate.duration(to: clock.now) > .milliseconds(100) {
                await progress(total > 0 ? min(1, Double(read) / Double(total)) : 0)
                lastUpdate = clock.now
            }
        }
        try Task.checkCancellation()
        if signal_finish(session) != 0 { throw failure() }
        return try JSONDecoder().decode(SignalResult.self, from: resultData())
    }
}
