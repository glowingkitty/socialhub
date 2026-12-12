import SocialHubKit
import SwiftUI
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

extension AppModel {
    func postDownloadTitle(_ post: Post) -> String? {
        if guest.live?.postMediaItems[post.id]?.contains(where: { $0.document != nil }) == true
            || post.attachments?.contains(where: { $0.document != nil }) == true {
            return L10n.Posts.downloadAttachments
        }
        let kinds = guest.live?.postMediaItems[post.id]?.filter { $0.audioClip == nil }.map(\.isVideo) ?? (post.attachments ?? []).map(\.isVideo)
        guard !kinds.isEmpty else { return nil }
        let videos = kinds.count(where: { $0 })
        let photos = kinds.count - videos
        if videos > 0 && photos > 0 { return L10n.Composer.downloadBoth }
        if videos > 0 { return videos == 1 ? L10n.Composer.downloadVideo : L10n.Composer.downloadVideos }
        return photos == 1 ? L10n.Composer.downloadPhoto : L10n.Composer.downloadPhotos
    }

    func downloadPostMedia(_ id: String) {
        guard let post = postById(id), isOwnPost(post) else { return }
        Task {
            let folder = postMedia.liveDirectory.appendingPathComponent("download-" + UUID().uuidString, isDirectory: true)
            do {
                let exported = try await exportPostMedia(post, to: folder)
                try presentPostDownload(exported)
            } catch {
                try? FileManager.default.removeItem(at: folder)
                notify(CoreErrors.message(error, fallback: L10n.Posts.downloadError))
            }
        }
    }

    func downloadPostDocument(_ post: Post, position: Int, document: PostDocument) async {
        let folder = postMedia.liveDirectory.appendingPathComponent("document-" + UUID().uuidString, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            DeviceFiles.excludeFromBackup(folder)
            #if os(iOS)
            try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: folder.path)
            #endif
            let url = folder.appendingPathComponent(documentName(document.filename))
            let bytes: Data
            if let items = guest.live?.postMediaItems[post.id] ?? publicPostMedia[post.id],
               let item = items.filter({ $0.audioClip == nil }).sorted(by: { $0.index < $1.index })[safe: position] {
                bytes = try await postMediaBytes(post: post.id, index: item.index, part: .document)
            } else if let attachment = post.attachments?[safe: position], attachment.document != nil {
                bytes = try Data(contentsOf: postMedia.url(attachment, .document))
            } else {
                throw CoreError("document_not_found")
            }
            try bytes.write(to: url, options: .atomic)
            try presentPostDownload(url)
        } catch {
            try? FileManager.default.removeItem(at: folder)
            notify(CoreErrors.message(error, fallback: L10n.Posts.downloadDocumentRetry))
        }
    }

    private func documentName(_ name: String) -> String {
        let clean = ChatFilesLogic.cleanName(name)
        return clean.hasPrefix(".") ? "document" : clean
    }

    private func exportPostMedia(_ post: Post, to folder: URL) async throws -> URL {
        let files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        DeviceFiles.excludeFromBackup(folder)
        #if os(iOS)
        try files.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: folder.path)
        #endif

        let stamp = SharedFormatters.string(post.createdAt ?? Date(), .format("yyyy-MM-dd HH-mm"), // i18n-ignore: timestamp in generated filename
                                            locale: Locale(identifier: "en_US_POSIX"))
        var parts: [URL] = []

        func target(video: Bool, ext: String, index: Int, count: Int) -> URL {
            let number = count > 1 ? " \(index + 1)" : ""
            return folder.appendingPathComponent("SocialHub \(video ? "video" : "photo") \(stamp)\(number).\(ext)")
        }

        func documentTarget(_ name: String) -> URL {
            let filename = documentName(name)
            let base = (filename as NSString).deletingPathExtension
            let ext = (filename as NSString).pathExtension
            var candidate = folder.appendingPathComponent(filename)
            var counter = 2
            while files.fileExists(atPath: candidate.path) {
                let suffix = ext.isEmpty ? "" : ".\(ext)"
                candidate = folder.appendingPathComponent("\(base) \(counter)\(suffix)")
                counter += 1
            }
            return candidate
        }

        if let live = guest.live, let items = live.postMediaItems[post.id]?.filter({ $0.audioClip == nil }), !items.isEmpty {
            let extensions = ["image/jpeg": "jpg", "image/png": "png", "image/webp": "webp", "image/gif": "gif",
                              "video/mp4": "mp4", "video/quicktime": "mov", "video/webm": "webm"]
            for (position, item) in items.sorted(by: { $0.index < $1.index }).enumerated() {
                let ext = extensions[item.mime] ?? (item.isVideo ? "mp4" : "jpg")
                let file = item.document.map { documentTarget($0.filename) }
                    ?? target(video: item.isVideo, ext: ext, index: position, count: items.count)
                let bytes = try await live.postMedia(post: post.id, index: item.index, part: item.document == nil ? .full : .document)
                try bytes.write(to: file, options: .atomic)
                parts.append(file)
            }
        } else if let attachments = post.attachments {
            for (position, attachment) in attachments.enumerated() {
                let source = postMedia.url(attachment, attachment.document == nil ? .full : .document)
                let file = attachment.document.map { documentTarget($0.filename) }
                    ?? target(video: attachment.isVideo, ext: source.pathExtension, index: position, count: attachments.count)
                try files.copyItem(at: source, to: file)
                parts.append(file)
            }
        }
        guard let first = parts.first else { throw CoreError("media_not_found") }
        guard parts.count > 1 else { return first }
        let archive = folder.appendingPathComponent("SocialHub post \(stamp).zip")
        let entries = parts.map { ZipArchive.Entry(path: $0.lastPathComponent, source: .file($0)) }
        try await Task.detached(priority: .userInitiated) { try ZipArchive.write(entries, to: archive) }.value
        for part in parts { try? files.removeItem(at: part) }
        return archive
    }

    private func presentPostDownload(_ url: URL) throws {
        #if os(iOS)
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }),
              var presenter = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController else {
            throw CoreError("could_not_open_file_picker")
        }
        while let next = presenter.presentedViewController { presenter = next }
        presenter.present(UIDocumentPickerViewController(forExporting: [url], asCopy: true), animated: true)
        #elseif os(macOS)
        let picker = NSSavePanel()
        picker.nameFieldStringValue = url.lastPathComponent
        picker.begin { response in
            defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
            guard response == .OK, let destination = picker.url else { return }
            do {
                if FileManager.default.fileExists(atPath: destination.path) {
                    _ = try FileManager.default.replaceItemAt(destination, withItemAt: url)
                } else {
                    try FileManager.default.copyItem(at: url, to: destination)
                }
            } catch {
                Task { @MainActor in self.notify(L10n.Composer.downloadSaveFailed) }
            }
        }
        #endif
    }
}
