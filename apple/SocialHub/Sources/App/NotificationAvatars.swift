#if os(iOS)
import SocialHubKit
import UIKit

@MainActor
final class NotificationAvatars {
    private var written: [UUID: String] = [:]
    private var key: Data?

    func update(sender: String, path: String?, store: ProfileImageStore) {
        guard let sender = UUID(uuidString: sender), let directory = NotificationAvatarCache.sharedDirectory,
              let current = NotificationKeychain.load() else { return }
        if current != key {
            written.removeAll()
            key = current
        }
        if let path, written[sender] == path { return }
        let avatar = store.data(path)
            .flatMap { ProfileImageProcessing.avatar($0, pixels: 64) }
            .flatMap { UIImage(cgImage: $0).jpegData(compressionQuality: 0.75) }
        do {
            try NotificationAvatarCache(directory: directory, notificationKey: current).write(avatar, sender: sender)
            written[sender] = avatar == nil ? nil : path
        } catch {
            written[sender] = nil
        }
    }

    func clear() {
        key = nil
        written.removeAll()
        if let directory = NotificationAvatarCache.sharedDirectory {
            try? FileManager.default.removeItem(at: directory)
        }
    }
}
#endif
