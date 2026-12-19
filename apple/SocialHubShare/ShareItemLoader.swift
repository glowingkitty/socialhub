// Reads what the host app shares (NSItemProvider attachments) into `RawSharedItem`s for
// `ShareIntake.parse` (docs/specs/share-extension.md). Files are sealed straight into the share's
// folder in the App Group under the share key, streamed in 1 MiB records (never loaded into memory:
// the extension's memory limit is small; nothing private in the clear, data-inventory section 1);
// links and text are small values. Web counterpart: the share target's form fields
// (frontend/static/reminder-sw.js, frontend/src/lib/share-intake.ts).
import Foundation
import SocialHubKit
import UniformTypeIdentifiers
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

enum ShareLoadError: Error {
    case tooLarge(String)
    case unreadable
}

enum ShareItemLoader {
    /// Reads every attachment of the extension's input items. `folder` receives the files, sealed
    /// with `inbox`'s share key.
    static func load(_ items: [NSExtensionItem], into folder: URL, inbox: ShareInbox) async throws -> IncomingShare {
        var raw: [RawSharedItem] = []
        var title: String?
        var linkProvider: NSItemProvider?
        var index = 0
        var files = 0
        for item in items {
            if title == nil {
                title = (item.attributedTitle?.string ?? item.attributedContentText?.string)?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
            for provider in item.attachments ?? [] where files < ShareIntake.maxFiles {
                if let value = try await read(provider, index: index, into: folder, inbox: inbox) {
                    raw.append(value)
                    if case .file = value { files += 1 }
                    index += 1
                    // A web link's page picture as the sharing app shows it (Safari): the card's
                    // thumbnail, made here so nothing is fetched for it.
                    if case .url = value, linkProvider == nil { linkProvider = provider }
                }
            }
        }
        // A text item that equals the title (some hosts send both) is dropped by the parser.
        var share = ShareIntake.parse(raw, title: title)
        guard !share.isEmpty else { throw ShareLoadError.unreadable }
        if share.url != nil, let linkProvider { share.linkThumbnail = await previewThumbnail(linkProvider) }
        return share
    }

    /// The provider's preview picture, if the host app offers one within 3 seconds.
    private static func previewThumbnail(_ provider: NSItemProvider) async -> String? {
        await withCheckedContinuation { (continuation: CheckedContinuation<String?, Never>) in
            let once = ResumeOnce(continuation)
            provider.loadPreviewImage(options: [:]) { item, _ in once.resume(thumbnail(item)) }
            DispatchQueue.global().asyncAfter(deadline: .now() + 3) { once.resume(nil) }
        }
    }

    private static func thumbnail(_ item: NSSecureCoding?) -> String? {
        if let data = item as? Data { return LinkThumbnail.make(data) }
        #if canImport(UIKit)
        if let image = (item as? UIImage)?.cgImage { return LinkThumbnail.make(image) }
        #else
        if let image = (item as? NSImage)?.cgImage(forProposedRect: nil, context: nil, hints: nil) { return LinkThumbnail.make(image) }
        #endif
        return nil
    }

    private static func read(_ provider: NSItemProvider, index: Int, into folder: URL, inbox: ShareInbox) async throws -> RawSharedItem? {
        let types = provider.registeredTypeIdentifiers
        let conforms = { (type: UTType) in types.contains { UTType($0)?.conforms(to: type) == true } }
        if conforms(.fileURL), let url = try await loadURL(provider), url.isFileURL {
            return try copy(url, provider: provider, types: types, index: index, into: folder, inbox: inbox)
        }
        if let fileType = [UTType.pdf, .image, .movie, .video, .audio, .archive, .spreadsheet, .presentation]
            .first(where: conforms) {
            return try await loadFile(provider, type: fileType, types: types, index: index, into: folder, inbox: inbox)
        }
        if conforms(.url), let url = try await loadURL(provider) {
            return url.isFileURL ? try copy(url, provider: provider, types: types, index: index, into: folder, inbox: inbox) : .url(url)
        }
        if conforms(.plainText) || conforms(.text) {
            if let text = try await loadText(provider) { return .text(text) }
        }
        if conforms(.data) {
            return try await loadFile(provider, type: .data, types: types, index: index, into: folder, inbox: inbox)
        }
        return nil
    }

    private static func loadURL(_ provider: NSItemProvider) async throws -> URL? {
        let type = provider.registeredTypeIdentifiers.contains(UTType.fileURL.identifier) ? UTType.fileURL : UTType.url
        let value = try await provider.loadItem(forTypeIdentifier: type.identifier)
        if let url = value as? URL { return url }
        if let data = value as? Data { return URL(dataRepresentation: data, relativeTo: nil) }
        if let text = value as? String { return URL(string: text) }
        return nil
    }

    private static func loadText(_ provider: NSItemProvider) async throws -> String? {
        let type = provider.registeredTypeIdentifiers.first { UTType($0)?.conforms(to: .plainText) == true } ?? UTType.plainText.identifier
        let value = try await provider.loadItem(forTypeIdentifier: type)
        if let text = value as? String { return text }
        if let text = value as? NSAttributedString { return text.string }
        if let data = value as? Data { return String(data: data, encoding: .utf8) }
        return nil
    }

    private static func loadFile(_ provider: NSItemProvider, type: UTType, types: [String], index: Int,
                                 into folder: URL, inbox: ShareInbox) async throws -> RawSharedItem? {
        // The most specific registered type that conforms (public.jpeg rather than public.image).
        let identifier = types.first { UTType($0)?.conforms(to: type) == true } ?? type.identifier
        return try await withCheckedThrowingContinuation { continuation in
            _ = provider.loadFileRepresentation(forTypeIdentifier: identifier) { url, error in
                // The file is deleted when this returns: copy it now.
                guard let url else {
                    continuation.resume(throwing: error ?? ShareLoadError.unreadable)
                    return
                }
                do {
                    continuation.resume(returning: try copy(url, provider: provider, types: types, index: index, into: folder, inbox: inbox))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// Seals a shared file into the share's folder as `<index>-<name>.sealed` (the app opens it
    /// with the share key: ShareInbox.fileData / openFile).
    private static func copy(_ url: URL, provider: NSItemProvider, types: [String], index: Int, into folder: URL,
                             inbox: ShareInbox) throws -> RawSharedItem {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        var name = url.lastPathComponent
        if let suggested = provider.suggestedName, !suggested.isEmpty {
            name = (suggested as NSString).pathExtension.isEmpty && !url.pathExtension.isEmpty
                ? "\(suggested).\(url.pathExtension)" : suggested
        }
        name = name.replacingOccurrences(of: "/", with: "-")
        let values = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .contentTypeKey])
        guard values.isRegularFile == true, let size = values.fileSize, size > 0 else { throw ShareLoadError.unreadable }
        let identifiers = types + [values.contentType?.identifier].compactMap { $0 }
        let kind = ShareIntake.kind(typeIdentifiers: identifiers, name: name)
        guard size <= ShareIntake.fileSizeLimit(name: name, kind: kind) else { throw ShareLoadError.tooLarge(name) }
        let path = "\(index)-\(name)"
        try inbox.sealFile(from: url, path: path, in: folder)
        return .file(name: name, typeIdentifiers: identifiers, byteCount: size, path: path)
    }
}

/// Resumes a continuation once: whichever of the answer and the time limit comes first.
private final class ResumeOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<String?, Never>?

    init(_ continuation: CheckedContinuation<String?, Never>) { self.continuation = continuation }

    func resume(_ value: String?) {
        lock.lock()
        let waiting = continuation
        continuation = nil
        lock.unlock()
        waiting?.resume(returning: value)
    }
}
