// Reads what the host app shares (NSItemProvider attachments) into `RawSharedItem`s for
// `ShareIntake.parse` (docs/specs/share-extension.md). Files are copied straight into the share's
// folder in the App Group (never loaded into memory: the extension's memory limit is small);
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
    /// Reads every attachment of the extension's input items. `folder` receives the files.
    static func load(_ items: [NSExtensionItem], into folder: URL) async throws -> IncomingShare {
        var raw: [RawSharedItem] = []
        var title: String?
        var linkThumbnail: String?
        var index = 0
        for item in items {
            if title == nil {
                title = (item.attributedTitle?.string ?? item.attributedContentText?.string)?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
            for provider in item.attachments ?? [] {
                if let value = try await read(provider, index: index, into: folder) {
                    raw.append(value)
                    index += 1
                    // A web link's page picture as the sharing app shows it (Safari): the card's
                    // thumbnail, made here so nothing is fetched for it.
                    if case .url = value, linkThumbnail == nil { linkThumbnail = await previewThumbnail(provider) }
                }
            }
        }
        // A text item that equals the title (some hosts send both) is dropped by the parser.
        var share = ShareIntake.parse(raw, title: title)
        guard !share.isEmpty else { throw ShareLoadError.unreadable }
        if share.url != nil { share.linkThumbnail = linkThumbnail }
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

    private static func read(_ provider: NSItemProvider, index: Int, into folder: URL) async throws -> RawSharedItem? {
        let types = provider.registeredTypeIdentifiers
        let conforms = { (type: UTType) in types.contains { UTType($0)?.conforms(to: type) == true } }
        if conforms(.url), !conforms(.fileURL) {
            if let url = try await loadURL(provider) { return url.isFileURL ? try copy(url, provider: provider, types: types, index: index, into: folder) : .url(url) }
            return nil
        }
        if let fileType = [UTType.image, .movie, .audiovisualContent, .pdf].first(where: conforms) {
            return try await loadFile(provider, type: fileType, types: types, index: index, into: folder)
        }
        if conforms(.plainText) || conforms(.text), !conforms(.fileURL) {
            if let text = try await loadText(provider) { return .text(text) }
            return nil
        }
        if conforms(.fileURL), let url = try await loadURL(provider) {
            return try copy(url, provider: provider, types: types, index: index, into: folder)
        }
        if conforms(.data) {
            return try await loadFile(provider, type: .data, types: types, index: index, into: folder)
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
                                 into folder: URL) async throws -> RawSharedItem? {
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
                    continuation.resume(returning: try copy(url, provider: provider, types: types, index: index, into: folder))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// Copies a shared file into the share's folder as `<index>-<name>`.
    private static func copy(_ url: URL, provider: NSItemProvider, types: [String], index: Int, into folder: URL) throws -> RawSharedItem {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        var name = url.lastPathComponent
        if let suggested = provider.suggestedName, !suggested.isEmpty {
            name = (suggested as NSString).pathExtension.isEmpty && !url.pathExtension.isEmpty
                ? "\(suggested).\(url.pathExtension)" : suggested
        }
        name = name.replacingOccurrences(of: "/", with: "-")
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        guard size <= ShareIntake.maxFileBytes else { throw ShareLoadError.tooLarge(name) }
        let path = "\(index)-\(name)"
        let target = folder.appendingPathComponent(path)
        try? FileManager.default.removeItem(at: target)
        try FileManager.default.copyItem(at: url, to: target)
        return .file(name: name, typeIdentifiers: types, byteCount: size, path: path)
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
