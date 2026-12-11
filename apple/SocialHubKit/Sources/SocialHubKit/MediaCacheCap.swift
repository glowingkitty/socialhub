// How much chat media this device keeps (docs/specs/chat-history.md "Storage"): a cap the person
// chooses in Settings → Storage & data, 10 GB to start, never more than the device has room for.
// When the media is over the cap, the oldest media (by message date) is removed from this device
// first; messages are never removed for space, they live in the encrypted journal, not here.
// Removed media shows "Not available on this device" with "Request from your other device".
//
// Native only: the browser keeps photo previews only and opens full-size files when asked
// (frontend/src/lib/chat-media.ts `keptPart`), so it has no cap to choose.
import Foundation

public enum MediaCacheCap {
    public static let defaultsKey = "socialhub-media-cap-gb"
    public static let gb = 1024 * 1024 * 1024
    /// The choices in GB; 10 is the start.
    public static let choices = [1, 2, 5, 10, 20, 50]
    public static let defaultGB = 10
    /// Room left for the system and the message journal when free space bounds the cap.
    public static let reserve = 2 * 1024 * 1024 * 1024
    /// Something opened or requested in the last minutes stays even when it is old.
    public static let keepRecent: TimeInterval = 10 * 60

    public enum Copy {
        public static let title = "Keep media up to"
        public static let note = "When it’s full, the oldest photos, videos, voice messages and files are removed from this device first. Your messages always stay."
        public static func limited(_ bytes: Int) -> String { "Limited to \(MediaSyncLogic.format(bytes)) by the free space on this device." }
        public static func choice(_ gb: Int) -> String { "\(gb) GB" }
    }

    public static func load(_ defaults: UserDefaults = .standard) -> Int {
        let value = defaults.integer(forKey: defaultsKey)
        return choices.contains(value) ? value : defaultGB
    }

    public static func save(_ value: Int, _ defaults: UserDefaults = .standard) {
        defaults.set(choices.contains(value) ? value : defaultGB, forKey: defaultsKey)
    }

    /// The cap in bytes: the chosen size, but never more than the media kept now plus the free
    /// space left after the reserve. `free` nil (unknown) leaves the chosen size.
    public static func effective(chosenGB: Int, used: Int, free: Int?) -> Int {
        let chosen = chosenGB * gb
        guard let free else { return chosen }
        return max(0, min(chosen, used + max(0, free - reserve)))
    }

    /// One kept item (every size of it together).
    public struct Item: Hashable, Sendable {
        public var chat: String
        public var message: String
        public var index: Int
        public var size: Int
        /// The message's date: the oldest go first.
        public var at: Date
        /// When its newest size was written here.
        public var stored: Date
        public var key: String { MediaSyncLogic.itemKey(chat: chat, message: message, index: index) }
        public init(chat: String, message: String, index: Int, size: Int, at: Date, stored: Date) {
            self.chat = chat; self.message = message; self.index = index; self.size = size; self.at = at; self.stored = stored
        }
    }

    /// Groups the store's sizes into items.
    public static func items(_ entries: [(file: MediaSyncLogic.StoredFile, stored: Date)]) -> [Item] {
        var items: [String: Item] = [:]
        for entry in entries {
            let file = entry.file
            if var item = items[file.itemKey] {
                item.size += file.size
                item.stored = max(item.stored, entry.stored)
                items[file.itemKey] = item
            } else {
                items[file.itemKey] = Item(chat: file.chat, message: file.message, index: file.index, size: file.size, at: file.at, stored: entry.stored)
            }
        }
        return Array(items.values)
    }

    /// The items to remove so the rest fits under `cap`: oldest message first, never one stored in
    /// the last `keepRecent` seconds. Empty when everything fits.
    public static func evictions(_ items: [Item], cap: Int, now: Date = Date(), keepRecent: TimeInterval = keepRecent) -> [Item] {
        var total = items.reduce(0) { $0 + $1.size }
        guard total > cap else { return [] }
        var out: [Item] = []
        let oldest = items.sorted { $0.at != $1.at ? $0.at < $1.at : $0.key < $1.key }
        for item in oldest where total > cap {
            if now.timeIntervalSince(item.stored) < keepRecent { continue }
            out.append(item)
            total -= item.size
        }
        return out
    }
}
