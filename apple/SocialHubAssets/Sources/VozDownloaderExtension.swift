// Background Assets extension (unmanaged: the files come straight from Desert Ant's Hugging Face repo, nothing self-hosted) of the iOS and macOS apps
// (docs/specs/voice-transcription.md "B. Delivery"). The system runs it right after the app is
// installed or updated, and now and then in the background: it asks for the pinned Voz model
// files (Hugging Face `desert-ant-labs/voz` at `v0.5.0`, 337 MB) that are not on the device yet, as
// non-essential downloads, so the app opens at once and the model arrives in the background, on
// Wi-Fi or mobile data, with no prompt. Finished files go into the app group, where the app loads
// them (`VozAssetLocations.backgroundFolder`). Only model files are downloaded; nothing is sent.
//
// The manifest (Info.plist `BAManifestURL`) is the model's small `meta.json`; the file list itself
// is pinned in SocialHubKit (`VozAssets.files`), so a changed repo can't change what we download.
import BackgroundAssets
import Foundation
import SocialHubKit

@main
struct VozDownloaderExtension: BADownloaderExtension {
    func downloads(for request: BAContentRequest, manifestURL: URL, extensionInfo: BAAppExtensionInfo) -> Set<BADownload> {
        guard !VozAssetLocations.removedByUser, let folder = VozAssetLocations.backgroundFolder else { return [] }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var downloads: Set<BADownload> = []
        for file in VozAssets.missing(in: folder) {
            downloads.insert(BAURLDownload(identifier: VozAssets.identifier(file), request: URLRequest(url: VozAssets.url(file)),
                                           essential: false, fileSize: file.bytes,
                                           applicationGroupIdentifier: VozAssetLocations.appGroup, priority: .default))
        }
        return downloads
    }

    func backgroundDownload(_ finishedDownload: BADownload, finishedWithFileURL fileURL: URL) {
        // The system deletes `fileURL` when this returns: move it into place now.
        guard let folder = VozAssetLocations.backgroundFolder else { return }
        _ = try? VozAssets.place(identifier: finishedDownload.identifier, from: fileURL, in: folder)
    }

    func backgroundDownload(_ failedDownload: BADownload, failedWithError error: any Error) {
        // Nothing to do: the next periodic run asks again for what is missing, and the app
        // downloads the rest itself when it opens.
    }

    func backgroundDownload(_ download: BADownload, didReceive challenge: URLAuthenticationChallenge) async
        -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        (.performDefaultHandling, nil)
    }
}
