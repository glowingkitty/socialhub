// "Export my data" (GDPR Art. 15 and 20): the same archive as the web app, built on the device.
// `export.json` follows schema `socialhub.export` version 1 (docs/specs/privacy.md), `media/`
// holds the original files, `index.html` a readable overview, `README.txt` what is inside.
//
// Web counterpart: frontend/src/lib/privacy/export.ts
// i18n-ignore-file: the archive's README.txt and index.html are an English data document like export.json (same as the web export.ts).
import Foundation

public enum DataExport {
    public static let schema = "socialhub.export"
    public static let version = 1

    /// What this device holds (gathered by the app) and, for an online identity, the core's
    /// `export_server` result plus decrypted media.
    public struct Input {
        public var state: DemoState?
        public var settings: DemoSettings?
        public var localUsername: String
        /// The guest's private name (web `local_name`).
        public var localName: String
        public var consent: LocalConsent?
        /// UserDefaults values under `socialhub-…` keys.
        public var defaults: [String: JSONValue]
        /// Contact photo id → file.
        public var contactPhotos: [(id: String, url: URL)]
        /// Own post id → its media files on this device.
        public var postMedia: [(post: String, urls: [URL])]
        public var hasDeviceJournal: Bool
        public var server: JSONValue?
        /// Decrypted media of the account's posts: (post id, index, file).
        public var serverMedia: [(post: String, index: Int, url: URL)]
        public init(state: DemoState?, settings: DemoSettings?, localUsername: String, consent: LocalConsent?,
                    defaults: [String: JSONValue] = [:], contactPhotos: [(id: String, url: URL)] = [],
                    postMedia: [(post: String, urls: [URL])] = [], hasDeviceJournal: Bool = false,
                    server: JSONValue? = nil, serverMedia: [(post: String, index: Int, url: URL)] = [], localName: String = "") {
            self.state = state; self.settings = settings; self.localUsername = localUsername; self.consent = consent
            self.localName = localName
            self.defaults = defaults; self.contactPhotos = contactPhotos; self.postMedia = postMedia
            self.hasDeviceJournal = hasDeviceJournal; self.server = server; self.serverMedia = serverMedia
        }
    }

    static func json<T: Encodable>(_ value: T?) -> JSONValue {
        guard let value, let data = try? JSONEncoder().encode(value),
              let decoded = try? JSONDecoder().decode(JSONValue.self, from: data) else { return .null }
        return decoded
    }
    static func safe(_ id: String) -> String {
        String(id.map { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" ? $0 : "_" }.prefix(80))
    }
    static func mime(_ url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "jpg", "jpeg": "image/jpeg"
        case "png": "image/png"
        case "heic": "image/heic"
        case "webp": "image/webp"
        case "mp4": "video/mp4"
        case "mov": "video/quicktime"
        default: "application/octet-stream"
        }
    }
    static func bytes(_ url: URL) -> Int {
        ((try? FileManager.default.attributesOfItem(atPath: url.path)[.size]) as? NSNumber)?.intValue ?? 0
    }

    /// The JSON document and the archive entries for the media files.
    public static func collect(_ input: Input, now: Date = Date()) -> (document: JSONValue, files: [ZipArchive.Entry]) {
        var files: [ZipArchive.Entry] = []
        var index: [JSONValue] = []
        func add(_ path: String, _ url: URL, kind: String, of: String) -> JSONValue {
            files.append(ZipArchive.Entry(path: path, source: .file(url)))
            index.append(["path": .string(path), "kind": .string(kind), "of": .string(of),
                          "mime": .string(mime(url)), "bytes": .number(Double(bytes(url)))])
            return .string(path)
        }
        var photos: [String: JSONValue] = [:]
        for photo in input.contactPhotos {
            let ext = photo.url.pathExtension.isEmpty ? "jpg" : photo.url.pathExtension
            photos[photo.id] = add("media/contacts/\(safe(photo.id)).\(ext)", photo.url, kind: "contact_photo", of: photo.id)
        }
        let myId = input.state?.me.id ?? "me"
        let posts = (input.state?.posts ?? []).filter { $0.authorId == myId || $0.authorId == "me" }
        var localPosts: [JSONValue] = []
        for post in posts {
            var entry = json(post)
            let urls = input.postMedia.first { $0.post == post.id }?.urls ?? []
            entry["media_files"] = .array(urls.enumerated().map { offset, url in
                add("media/posts/\(safe(post.id))-\(offset + 1).\(url.pathExtension.isEmpty ? "bin" : url.pathExtension)", url, kind: "post", of: post.id)
            })
            localPosts.append(entry)
        }
        var server = input.server ?? .null
        if !input.serverMedia.isEmpty, case .object(var root) = server, case .object(var decrypted)? = root["decrypted"],
           case .array(var serverPosts)? = decrypted["posts"] {
            for i in serverPosts.indices {
                let id = serverPosts[i]["id"].string ?? ""
                let mine = input.serverMedia.filter { $0.post == id }.sorted { $0.index < $1.index }
                guard !mine.isEmpty else { continue }
                serverPosts[i]["media_files"] = .array(mine.map { item in
                    add("media/server-posts/\(safe(id))-\(item.index + 1).\(item.url.pathExtension.isEmpty ? "bin" : item.url.pathExtension)", item.url, kind: "post", of: id)
                })
            }
            decrypted["posts"] = .array(serverPosts)
            root["decrypted"] = .object(decrypted)
            server = .object(root)
        }
        let kind: String = server.isNull ? "guest" : (server["server"]["identity"]["kind"].string ?? "account")
        let state = input.state
        var settings: [String: JSONValue] = [:]
        if let s = input.settings { settings["demo-settings"] = json(s) }
        for (key, value) in input.defaults where key != LocalProfileStore.profileKey && key != LocalProfileStore.consentKey {
            settings[key] = value
        }
        let document: JSONValue = [
            "schema": .string(schema),
            "version": .number(Double(version)),
            "generated_at": .string(LocalProfileStore.isoString(now)),
            "kind": .string(kind),
            "device": [
                "profile": ["local_name": input.localName.isEmpty ? .null : .string(input.localName),
                            "local_username": input.localUsername.isEmpty ? .null : .string(input.localUsername), "me": json(state?.me)],
                "consent": json(input.consent),
                "contacts": json(state?.contacts ?? []),
                "contact_photos": .object(photos),
                "chats": json(state?.conversations ?? []),
                "posts": .array(localPosts),
                "events": json(state?.events ?? []),
                "spaces": json(state?.spaces ?? []),
                "settings": .object(settings),
                "encrypted_device_journal": .string(input.hasDeviceJournal ? "present; its contents are in 'server.decrypted'" : "absent"),
                "storage": ["userDefaults": .object(input.defaults)],
            ],
            "server": server,
            "files": .array(index),
        ]
        return (document, files)
    }

    /// Writes the archive and returns its URL (`socialhub-export-YYYY-MM-DD.zip` in `directory`).
    @discardableResult
    public static func write(_ input: Input, to directory: URL, now: Date = Date(),
                             progress: ((Double) -> Void)? = nil) throws -> URL {
        let (document, files) = collect(input, now: now)
        let day = String(LocalProfileStore.isoString(now).prefix(10))
        let url = directory.appendingPathComponent("socialhub-export-\(day).zip")
        try? FileManager.default.removeItem(at: url)
        let entries = [ZipArchive.Entry(path: "export.json", text: document.prettyText),
                       ZipArchive.Entry(path: "index.html", text: indexHTML(document)),
                       ZipArchive.Entry(path: "README.txt", text: readme)] + files
        try ZipArchive.write(entries, to: url, date: now) { done, total in
            progress?(total == 0 ? 1 : Double(done) / Double(total))
        }
        return url
    }

    public static let readme = """
    SocialHub data export
    =====================

    export.json   Everything in machine-readable JSON. Schema "socialhub.export", version 1,
                  documented in docs/specs/privacy.md of the SocialHub source code.
    index.html    A readable overview. Open it in any browser; it works offline.
    media/        The original files: your posts' photos and videos, contact photos.

    "device" is what this device stored. "server" (accounts and online guests) is what our server
    holds for you; end-to-end encrypted parts were decrypted on your device ("server.decrypted").
    "server.metadata_kept" lists the metadata the server sees or keeps.
    Messages you sent stay on the devices of the people who received them; they are not part of
    this export.

    """

    static func esc(_ value: String) -> String {
        value.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }
    static func count(_ value: JSONValue) -> Int { value.array?.count ?? value.object?.count ?? 0 }

    /// Readable overview without scripts or external resources (same sections as the web).
    public static func indexHTML(_ doc: JSONValue) -> String {
        let device = doc["device"], server = doc["server"]["server"]
        var rows: [(String, Int)] = [("Contacts on this device", count(device["contacts"])), ("Chats on this device", count(device["chats"])),
                                     ("Posts made on this device", count(device["posts"])), ("Contact photos", count(device["contact_photos"])),
                                     ("Files in this archive", count(doc["files"]))]
        if !server.isNull {
            rows += [("Contacts (synced, decrypted)", count(doc["server"]["decrypted"]["contacts"])), ("Your posts on the server", count(server["posts"])),
                     ("Connections", count(server["connections"])), ("Following", count(server["following"])), ("Likes", count(server["likes"])),
                     ("Events", count(server["events"])), ("Spaces", count(server["spaces"])), ("Reports you filed", count(server["reports_filed"])),
                     ("Reports about you", count(server["reports_about_you"])), ("Login sessions", count(server["sessions"]))]
        }
        let contacts = (device["contacts"].array ?? []) + (doc["server"]["decrypted"]["contacts"].array ?? [])
        let images = (doc["files"].array ?? []).filter { $0["mime"].string?.hasPrefix("image/") == true }
        let consent = device["consent"]
        var html = """
        <!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
        <title>Your SocialHub data</title><style>body{font:16px/1.5 system-ui,sans-serif;margin:0 auto;max-width:860px;padding:24px}
        @media (prefers-color-scheme:dark){body{background:#121216;color:#ececf1}}table{border-collapse:collapse;width:100%}td,th{border-bottom:1px solid #8884;padding:6px 4px;text-align:left}
        .grid{display:flex;flex-wrap:wrap;gap:8px}.grid img{width:120px;height:120px;object-fit:cover;border-radius:8px}</style></head><body>
        <h1>Your SocialHub data</h1>
        """
        html += "<p>Exported \(esc(doc["generated_at"].string ?? "")) · \(doc["kind"].string == "guest" ? "Guest (this device only)" : "Account")"
        if let name = server["identity"]["username"].text { html += " · @\(esc(name))" }
        if let email = server["identity"]["email"].text { html += " · \(esc(email))" }
        html += "</p><p>The complete data is in <code>export.json</code> (schema \(schema) v\(version)). Files are in <code>media/</code>.</p>"
        html += "<h2>Overview</h2><table>" + rows.map { "<tr><th scope=\"row\">\(esc($0.0))</th><td>\($0.1)</td></tr>" }.joined() + "</table>"
        html += "<h2>Consent</h2><p>" + (consent.isNull ? "No consent record on this device." :
            "Accepted \(esc(consent["acceptedAt"].string ?? "")) (Terms \(esc(consent["terms"].string ?? "")), Privacy \(esc(consent["privacy"].string ?? "")))") + "</p>"
        html += "<h2>Contacts</h2>" + (contacts.isEmpty ? "<p>None.</p>" : "<ul>" + contacts.map { c in
            "<li>\(esc(c["name"].string ?? ""))\(c["notes"].text.map { " — \(esc($0))" } ?? "")</li>" }.joined() + "</ul>")
        html += "<h2>Photos and videos</h2>" + (images.isEmpty ? "<p>None.</p>" : "<div class=\"grid\">" + images.map { f in
            let path = esc(f["path"].string ?? ""); return "<a href=\"\(path)\"><img src=\"\(path)\" alt=\"\(esc(f["kind"].string ?? ""))\"></a>" }.joined() + "</div>")
        if let kept = server["metadata_kept"].array {
            html += "<h2>What our server keeps about you</h2><ul>" + kept.map { "<li>\(esc($0.string ?? ""))</li>" }.joined() + "</ul>"
        }
        html += "<p>Messages you sent stay on the devices of the people who received them.</p></body></html>"
        return html
    }
}

/// "Delete account" on this device: every SocialHub file, folder and setting (the app removes
/// its Keychain item through its master key store).
///
/// Web counterpart: frontend/src/lib/privacy/device-data.ts (wipeDevice)
public enum DeviceWipe {
    public static let keyPrefix = "socialhub"
    /// Folders under Application Support the app creates.
    /// (`CatchUp` is the macOS catch-up queue; iOS keeps it in the App Group, wiped by the app.)
    public static let folders = ["SocialHub", "SocialHubLive", "SocialHubDemo", "SocialHubStickers", "CatchUp"]
    /// Older builds' defaults keys without the prefix (their values now live in `PrivatePrefs`).
    public static let unprefixedKeys = PrivatePrefs.migratedKeys.filter { !$0.hasPrefix(keyPrefix) }

    /// Removes the folders, the saved People lists, temporary files, `socialhub…` defaults and the private settings.
    /// Returns what was removed.
    @discardableResult
    public static func wipe(applicationSupport: URL, caches: URL? = nil, temporary: URL? = nil, defaults: UserDefaults = .standard) -> (folders: [String], keys: [String]) {
        var removed: [String] = []
        for name in folders {
            let url = applicationSupport.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: url.path) {
                try? FileManager.default.removeItem(at: url)
                removed.append(name)
            }
        }
        if let caches { PublicDirectory.clearCache(in: caches) }
        if let temporary, let items = try? FileManager.default.contentsOfDirectory(at: temporary, includingPropertiesForKeys: nil) {
            for item in items { try? FileManager.default.removeItem(at: item) }
        }
        let keys = defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix(keyPrefix) || unprefixedKeys.contains($0) }.sorted()
        for key in keys { defaults.removeObject(forKey: key) }
        // The sealed private settings: file, Keychain key and the copy in memory.
        PrivatePrefs.for(defaults).clear()
        return (removed, keys)
    }

    /// `socialhub…` defaults and every sealed private setting (`PrivatePrefs`) as JSON values
    /// (export; the values are JSON strings or plain values).
    public static func defaultsSnapshot(_ defaults: UserDefaults = .standard, privatePrefs: PrivatePrefs? = nil) -> [String: JSONValue] {
        var out: [String: JSONValue] = [:]
        let plain = defaults.dictionaryRepresentation().filter { $0.key.hasPrefix(keyPrefix) }
        for (key, value) in plain.merging(privatePrefs?.dictionaryRepresentation() ?? [:], uniquingKeysWith: { _, sealed in sealed }) {
            switch value {
            case let text as String: out[key] = (try? JSONValue.parse(text)) ?? .string(text)
            case let flag as Bool: out[key] = .bool(flag)
            case let number as NSNumber: out[key] = .number(number.doubleValue)
            case let list as [String]: out[key] = .array(list.map { .string($0) })
            case let data as Data: out[key] = (try? JSONValue.parse(String(decoding: data, as: UTF8.self))) ?? .string(data.base64EncodedString())
            default: out[key] = .string(String(describing: value))
            }
        }
        return out
    }
}
