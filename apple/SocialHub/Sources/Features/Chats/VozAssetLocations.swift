// Where the Voz model lives on this device (docs/specs/voice-transcription.md "B. Delivery").
// Compiled into the app and into its Background Assets extension (SocialHubAssets), which share an
// app group: the extension places the files the system downloaded at install or update there, and
// the app loads them from there. Without the app group (a development build without the
// capability), the app downloads into its own Application Support instead.
import Foundation
import SocialHubKit

enum VozAssetLocations {
    /// Info.plist `SocialHubAppGroup` (iOS `group.dev.socialhub.app`; macOS the team-prefixed form).
    static var appGroup: String {
        let value = Bundle.main.object(forInfoDictionaryKey: "SocialHubAppGroup") as? String ?? ""
        return value.isEmpty || value.hasPrefix("$(") ? VozAssets.appGroup : value
    }

    /// `<app group>/Library/Application Support/SpeechModels`, nil without the app group.
    static var groupModels: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
            .appendingPathComponent("Library/Application Support/SpeechModels", isDirectory: true)
    }

    /// The folder Background Assets fills (one file per download).
    /// Nil while the Background Assets extension is parked (no `BAManifestURL` in Info.plist, see
    /// apple/project.yml): then the app downloads the model itself with the SDK.
    static var backgroundFolder: URL? {
        guard Bundle.main.object(forInfoDictionaryKey: "BAManifestURL") != nil else { return nil }
        return groupModels?.appendingPathComponent((VozAssets.folderName as NSString).lastPathComponent, isDirectory: true)
    }

    /// The person removed the model in Settings: nothing downloads it again until they ask.
    static var removedByUser: Bool {
        guard let groupModels else { return UserDefaults.standard.bool(forKey: VozAssets.removedMarker) }
        return FileManager.default.fileExists(atPath: groupModels.appendingPathComponent(VozAssets.removedMarker).path)
    }

    static func setRemovedByUser(_ removed: Bool) {
        UserDefaults.standard.set(removed, forKey: VozAssets.removedMarker)
        guard let groupModels else { return }
        let marker = groupModels.appendingPathComponent(VozAssets.removedMarker)
        if removed {
            try? FileManager.default.createDirectory(at: groupModels, withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: marker.path, contents: Data())
        } else {
            try? FileManager.default.removeItem(at: marker)
        }
    }
}
