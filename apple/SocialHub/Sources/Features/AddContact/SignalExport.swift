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
    /// From the phone contact card (read on this device only); a hand-entered birthday is never overwritten.
    var birthday: BirthdayDay?

    init(id: String, name: String, phones: [String], emails: [String], photo: Data?, birthday: BirthdayDay? = nil) {
        self.birthday = birthday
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
    static var failed: Self { Self(text: L10n.AddContact.importReadFailed) }

    /// The offline importer's (Rust core) English error text in the UI language; unknown texts as they came.
    static func localized(_ english: String) -> String {
        switch english {
        case "Could not read the contact export.": L10n.AddContact.importReadFailed // i18n-ignore
        case "Export exceeds 512 MiB.": L10n.AddContact.importTooLarge // i18n-ignore
        case "No Telegram contacts list found. In Telegram Desktop, select Contacts list and export as JSON.": L10n.AddContact.importNoTelegramList // i18n-ignore
        case "This is a Signal export. Choose Signal to import main.jsonl.": L10n.AddContact.importIsSignal // i18n-ignore
        case "This is an HTML export. In Telegram Desktop, export again with Contacts list selected and choose JSON, then select result.json.": L10n.AddContact.importIsHtml // i18n-ignore
        case "Telegram export exceeds 512 MiB.": L10n.AddContact.importTelegramTooLarge // i18n-ignore
        case "Telegram export contains too many contacts.": L10n.AddContact.importTelegramTooMany // i18n-ignore
        case "Could not read the Telegram export.": L10n.AddContact.importTelegramReadFailed // i18n-ignore
        case "Signal export exceeds 512 MiB.": L10n.AddContact.importSignalTooLarge // i18n-ignore
        case "Could not read the Signal export.": L10n.AddContact.importSignalReadFailed // i18n-ignore
        case "Could not read contacts.list. Choose result.json exported with Contacts list selected.": L10n.AddContact.importContactsListFailed // i18n-ignore
        case "This is a Telegram export. Choose Telegram to import result.json.": L10n.AddContact.importIsTelegram // i18n-ignore
        case "Signal export contains too many recipients or chats.": L10n.AddContact.importSignalTooMany // i18n-ignore
        case "Choose a Signal export containing recipient or chat records.": L10n.AddContact.importSignalNoRecords // i18n-ignore
        default: english
        }
    }
}

enum ContactExport {
    static func read(_ url: URL, source: ContactImportSource, countryCode: UInt16, progress: (Double) async -> Void) async throws -> ContactImportResult {
        guard source != .addressBook else { throw ContactImportError.failed }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let folder = try url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true
        let chooseFile = source == .signal
            ? L10n.AddContact.importChooseSignalFile : L10n.AddContact.importChooseTelegramFile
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
            throw ContactImportError(text: L10n.AddContact.importNotLocal)
        }
        let total = attributes.fileSize ?? 0
        guard total <= 512 * 1024 * 1024 else {
            throw ContactImportError(text: L10n.AddContact.importTooLarge)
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
            return data.isEmpty ? .failed : ContactImportError(text: ContactImportError.localized(String(decoding: data, as: UTF8.self)))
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
