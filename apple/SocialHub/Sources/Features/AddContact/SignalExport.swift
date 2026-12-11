// Web counterparts: frontend/src/lib/signal-import/import.worker.js and types.ts.
import SocialHubKit
import Foundation
import SocialHubSignalImport

enum ContactImportSource: String, Sendable {
    case signal, telegram, addressBook

    var title: String {
        switch self {
        case .signal: "Signal"
        case .telegram: "Telegram"
        case .addressBook: "Contacts"
        }
    }

    var filename: String { self == .signal ? "main.jsonl" : "result.json" }
    var sample: String { self == .signal ? "sample" : "telegram-sample" }
    var fileExtension: String { self == .signal ? "jsonl" : "json" }
}

struct ImportedContact: Decodable, Sendable, Identifiable {
    let id: String
    let name: String
    let phones: [String]
    let links: [String]
    let lastContact: UInt64?
    let emails: [String]
    let photo: Data?

    init(id: String, name: String, phones: [String], emails: [String], photo: Data?) {
        self.id = id
        self.name = name
        self.phones = phones
        self.emails = emails
        self.photo = photo
        self.links = []
        self.lastContact = nil
    }

    private enum CodingKeys: String, CodingKey { case name, phones, signalLinks, telegramLinks, lastContact }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func scalarText(_ text: String) -> String { String(decoding: text.utf16, as: UTF16.self) }
        name = scalarText(try values.decode(String.self, forKey: .name))
        phones = try values.decode([String].self, forKey: .phones).map(scalarText)
        links = try (values.decodeIfPresent([String].self, forKey: .signalLinks)
                     ?? values.decode([String].self, forKey: .telegramLinks)).map(scalarText)
        lastContact = try values.decodeIfPresent(UInt64.self, forKey: .lastContact)
        guard !phones.isEmpty, phones.count == links.count else {
            throw ContactImportError.failed
        }
        id = phones[0]
        emails = []
        photo = nil
    }

    var lastMessageDate: String? {
        guard let lastContact else { return nil }
        let date = Date(timeIntervalSince1970: Double(lastContact) / 1000)
        return SharedFormatters.isoDay(date)
    }
}

struct ContactImportResult: Decodable, Sendable {
    struct Counts: Decodable, Sendable {
        let contacts: Int
        var recipients: Int?
        var ignoredRecipients: Int?
        var missingNameOrPhone: Int?
        var withoutDirectChat: Int?
        var skippedLines: Int?
        var noPhone: Int?
        var invalidPhone: Int?
        var missingName: Int?
    }
    let contacts: [ImportedContact]
    let counts: Counts
}

struct ContactImportError: Error {
    let text: String
    static let failed = Self(text: "Could not read the contact export.")
}

enum ContactExport {
    static func read(_ url: URL, source: ContactImportSource, countryCode: UInt16, progress: (Double) async -> Void) async throws -> ContactImportResult {
        guard source != .addressBook else { throw ContactImportError.failed }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let folder = try url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true
        let chooseFile = source == .signal
            ? "Choose main.jsonl or an export folder containing it." : "Choose result.json."
        guard !folder || source == .signal else { throw ContactImportError(text: chooseFile) }
        let file = folder ? url.appendingPathComponent(source.filename, isDirectory: false) : url
        let attributes = try file.resourceValues(forKeys: [
            .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .isUbiquitousItemKey,
            .ubiquitousItemDownloadingStatusKey,
        ])
        guard attributes.isRegularFile == true, attributes.isSymbolicLink != true else {
            throw ContactImportError(text: chooseFile)
        }
        if attributes.isUbiquitousItem == true,
           attributes.ubiquitousItemDownloadingStatus == .notDownloaded {
            throw ContactImportError(text: "Choose an export available on this device.")
        }
        let total = attributes.fileSize ?? 0
        guard total <= 512 * 1024 * 1024 else {
            throw ContactImportError(text: "Export exceeds 512 MiB.")
        }
        guard let stream = InputStream(url: file), let session = contact_import_new(source == .telegram ? 1 : 0, countryCode) else {
            throw ContactImportError.failed
        }
        defer { signal_free(session) }
        stream.open()
        defer { stream.close() }
        guard let buffer = signal_chunk(session) else { throw ContactImportError.failed }
        let capacity = signal_chunk_size()
        let clock = ContinuousClock()
        var lastUpdate = clock.now
        var read = 0

        func resultData() -> Data {
            guard let bytes = signal_result(session) else { return Data() }
            return Data(bytesNoCopy: UnsafeMutableRawPointer(mutating: bytes),
                        count: signal_result_size(session), deallocator: .none)
        }

        func failure() -> ContactImportError {
            let data = resultData()
            return data.isEmpty ? .failed : ContactImportError(text: String(decoding: data, as: UTF8.self))
        }

        while true {
            try Task.checkCancellation()
            let count = stream.read(buffer, maxLength: capacity)
            if count < 0 { throw ContactImportError.failed }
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
        return try JSONDecoder().decode(ContactImportResult.self, from: resultData())
    }
}
