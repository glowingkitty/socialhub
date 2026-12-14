// A shared link's card, built on this device before it is sent (docs/specs/share-extension.md
// "Link previews"): the title and picture the sharing app gave (Safari's page title and image),
// then what LinkPresentation reads from the page on this device (title and image; it handles
// redirects and large pages such as YouTube's), then the core's reader for the description. The
// card travels end-to-end encrypted inside the message; receivers never fetch anything.
//
// Web counterpart: shareLinkPreview in frontend/src/lib/link-preview.ts (the browser can read few
// pages because of CORS; docs/reports/link-previews.md).
import Foundation
import LinkPresentation
import SocialHubKit
import UniformTypeIdentifiers

@MainActor
enum LinkCardBuilder {
    static func card(for url: URL, shared: ChatLinkPreview?) async -> ChatLinkPreview? {
        // UI tests and links that may not be read (http, local hosts): the sharing app's card only.
        guard ChatLinkPreview.canFetch(url), !ProcessInfo.processInfo.arguments.contains("-SHUITest") else { return shared }
        async let page = presentation(url)
        async let reader = coreCard(url)
        let fromPage = await page
        let fromReader = await reader
        guard let base = shared ?? fromPage ?? fromReader else { return nil }
        return base.filled(from: fromPage).filled(from: fromReader)
    }

    /// LinkPresentation on this device: title and the page's image (else its icon).
    private static func presentation(_ url: URL) async -> ChatLinkPreview? {
        let provider = LPMetadataProvider()
        provider.timeout = 8
        guard let metadata = try? await provider.startFetchingMetadata(for: url) else { return nil }
        var thumbnail: String?
        for item in [metadata.imageProvider, metadata.iconProvider].compactMap({ $0 }) where thumbnail == nil {
            if let data = await imageData(item) { thumbnail = LinkThumbnail.make(data) }
        }
        return ChatLinkPreview(title: metadata.title, thumbnail: thumbnail)
    }

    private static func imageData(_ provider: NSItemProvider) async -> Data? {
        let type = provider.registeredTypeIdentifiers.first { UTType($0)?.conforms(to: .image) == true } ?? UTType.image.identifier
        return await withCheckedContinuation { continuation in
            _ = provider.loadDataRepresentation(forTypeIdentifier: type) { data, _ in continuation.resume(returning: data) }
        }
    }

    private nonisolated static func coreCard(_ url: URL) async -> ChatLinkPreview? {
        #if os(watchOS)
        return nil
        #else
        return try? await FFICore.fetchLinkPreview(url)
        #endif
    }
}
