import CryptoKit
import CoreLocation
import Foundation
import Security
import SocialHubKit
import WatchConnectivity

struct WatchCache: Codable {
    var account = ""
    var sections: [WatchSection: [WatchCard]] = [:]
    var messages: [String: [WatchChatMessage]] = [:]
}

private enum EncryptedWatchCache {
    private static let keyQuery: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "dev.socialhub.app.watch",
        kSecAttrAccount as String: "local-cache",
    ]

    private static var file: URL {
        URL.applicationSupportDirectory.appendingPathComponent("socialhub-watch.sealed")
    }

    private static func key(create: Bool) throws -> SymmetricKey {
        var query = keyQuery
        query[kSecReturnData as String] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecSuccess, let bytes = item as? Data { return SymmetricKey(data: bytes) }
        guard create, status == errSecItemNotFound else { throw CocoaError(.fileReadNoPermission) }
        let key = SymmetricKey(size: .bits256)
        var record = keyQuery
        record[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        record[kSecValueData as String] = key.withUnsafeBytes { Data($0) }
        guard SecItemAdd(record as CFDictionary, nil) == errSecSuccess else { throw CocoaError(.fileWriteNoPermission) }
        return key
    }

    static func read() throws -> WatchCache {
        let sealed = try AES.GCM.SealedBox(combined: Data(contentsOf: file))
        return try JSONDecoder().decode(WatchCache.self, from: AES.GCM.open(sealed, using: key(create: false)))
    }

    static func write(_ value: WatchCache) throws {
        let boxed = try AES.GCM.seal(JSONEncoder().encode(value), using: key(create: true))
        guard let encrypted = boxed.combined else { throw CocoaError(.fileWriteUnknown) }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encrypted.write(to: file, options: [.atomic])
        var local = file
        var resources = URLResourceValues()
        resources.isExcludedFromBackup = true
        try? local.setResourceValues(resources)
    }

    static func clear() {
        try? FileManager.default.removeItem(at: file)
        SecItemDelete(keyQuery as CFDictionary)
    }
}

@MainActor
@Observable
final class WatchStore: NSObject, WCSessionDelegate, CLLocationManagerDelegate {
    private(set) var cached = WatchCache()
    private(set) var signedIn = false
    private(set) var offline = false
    private(set) var phoneReachable = false
    private(set) var loading = false
    private(set) var ready = false
    private(set) var pairing: DevicePairing?
    var notice: String?
    private var running: Set<WatchSection> = []
    private var watchLocation: GeoPoint?
    private var location: CLLocationManager?
    private var live: LiveSession?
    private var started = false

    func start() async {
        guard !started else { return }
        started = true
        if ProcessInfo.processInfo.arguments.contains("-SHWatchUITest") {
            if !ProcessInfo.processInfo.arguments.contains("-SHWatchPairingPreview") {
                let sections = Dictionary(uniqueKeysWithValues: WatchSection.allCases.map { section in
                    (section, [WatchCard(id: section.rawValue, title: section == .chats ? "Lena" : section.title,
                                         detail: "Berlin", body: "Sample for UI testing")])
                })
                cached = WatchCache(account: "test", sections: sections)
                signedIn = true
                offline = true
            }
            ready = true
            return
        }
        defer { ready = true }
        let url = Bundle.main.object(forInfoDictionaryKey: "SocialHubAPIURL") as? String ?? ""
        guard let bridge = try? FFICore(apiURL: url) else {
            notice = "Couldn’t open SocialHub."
            return
        }
        let client = CoreClient(apiURL: url, bridge: bridge, journal: FileJournalStore.standard(), masterStore: KeychainMasterKeyStore())
        let live = LiveSession(client: client, profileStore: LocalProfileStore(), autoPoll: false)
        self.live = live
        live.onAccountDeleted = { [weak self] in self?.forgetCache() }
        await live.start()
        if let account = live.status?.accountId, live.isSignedIn {
            signedIn = true
            if let stored = try? EncryptedWatchCache.read(), stored.account == account { cached = stored }
            else { cached = WatchCache(account: account) }
        }
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
    }

    func beginPairing() async {
        guard let live, !loading else { return }
        loading = true
        notice = nil
        defer { loading = false }
        do { pairing = try await live.beginDevicePairing() }
        catch { notice = "Couldn’t start pairing. Check your connection and try again." }
    }

    func awaitApproval(_ pair: DevicePairing) async {
        guard let live else { return }
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(300)
        while pairing == pair, !Task.isCancelled, clock.now < deadline {
            do {
                if !loading, try await live.devicePairingApproved(), pairing == pair, !Task.isCancelled {
                    try await live.finishDevicePairing()
                    guard let account = live.status?.accountId else { return }
                    EncryptedWatchCache.clear()
                    cached = WatchCache(account: account)
                    signedIn = true
                    offline = false
                    pairing = nil
                    notice = nil
                    return
                }
            } catch let error as CoreError where error.raw.hasPrefix("404:") {
                break
            } catch {
                if !Task.isCancelled { notice = "Reconnecting to SocialHub…" }
            }
            try? await Task.sleep(for: .seconds(3))
        }
        if pairing == pair, !Task.isCancelled, !loading {
            pairing = nil
            notice = "This code expired. Start a new pairing."
        }
    }

    func requestNearby() {
        let manager = location ?? CLLocationManager()
        location = manager
        manager.delegate = self
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse: manager.requestLocation()
        default: notice = "Enable location access in Watch Settings to sort nearby."
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let allowed = manager.authorizationStatus == .authorizedAlways || manager.authorizationStatus == .authorizedWhenInUse
        if allowed { Task { @MainActor in self.location?.requestLocation() } }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let coordinate = locations.last?.coordinate else { return }
        let point = GeoPoint(latitude: coordinate.latitude, longitude: coordinate.longitude)
        Task { @MainActor in
            self.watchLocation = point
            self.sortPeople()
            self.save()
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.notice = "Couldn’t get your location." }
    }

    func refresh(_ section: WatchSection) async {
        guard let live, live.isSignedIn, !running.contains(section) else { return }
        running.insert(section)
        loading = true
        defer { running.remove(section); loading = !running.isEmpty }
        do {
            let cards = try await read(section, live: live)
            guard live.isSignedIn, live.status?.accountId == cached.account else { return }
            cached.sections[section] = cards
            if section == .people { sortPeople() }
            offline = false
            save()
        } catch { refreshFailed() }
    }

    private func read(_ section: WatchSection, live: LiveSession) async throws -> [WatchCard] {
        switch section {
        case .people:
            try await live.refreshConnections()
            _ = try await live.client.call("contacts_sync", [:])
            let saved = try await live.loadContacts().map {
                WatchCard(id: $0.id, title: $0.name, detail: $0.meetingPlace?.city ?? $0.homeCities?.first ?? "",
                          point: $0.homeAddress?.point ?? $0.meetingPlace?.point)
            }
            return live.connections.map {
                WatchCard(id: $0.id, title: $0.name, detail: $0.meetingPlace?.city ?? "", point: $0.meetingPlace?.point)
            } + saved
        case .posts:
            try await live.refreshFeed()
            return (live.posts ?? []).map { post in
                let author = post.authorId == "me" ? live.ownPrivateName ?? live.username : live.person(post.authorId)?.name
                var card = WatchCard(id: post.id, title: author ?? "SocialHub",
                                     detail: PostTime.label(post, now: Date()), body: post.text, point: post.location?.point)
                let media = live.postMediaItems[post.id]?.first
                if media?.preview == true { card.mediaIndex = media?.index }
                return card
            }
        case .events:
            try await live.refreshEvents()
            return (live.events ?? []).map { event in
                WatchCard(id: event.id, title: event.title, detail: [event.date, event.time, event.venue].filter { !$0.isEmpty }.joined(separator: " · "),
                          body: event.description, point: point(event.latitude, event.longitude), listingSource: event.listingSource)
            }
        case .spaces:
            return try await live.catalogSpaces().map { space in
                WatchCard(id: space.id, title: space.title, detail: space.address, body: space.description,
                          point: point(space.latitude, space.longitude), listingSource: space.listingSource)
            }
        case .chats:
            try await live.refreshChats()
            let active = Set(live.chats.map(\.id))
            cached.messages = cached.messages.filter { active.contains($0.key) }
            return live.chats.map { chat in
                let latest = chat.messages.reversed().compactMap(WatchChatMessage.init).first ?? cached.messages[chat.id]?.last
                return WatchCard(id: chat.id, title: chat.title, detail: latest?.time ?? "", body: latest?.text ?? "",
                                 canCall: chat.group == nil)
            }
        }
    }

    func postThumbnail(_ card: WatchCard) async -> Data? {
        guard let live, live.isSignedIn, let index = card.mediaIndex else { return nil }
        return try? await live.postMedia(post: card.id, index: index, part: .thumb)
    }

    private func point(_ latitude: Double?, _ longitude: Double?) -> GeoPoint? {
        guard let latitude, let longitude else { return nil }
        return GeoPoint(latitude: latitude, longitude: longitude)
    }

    private func sortPeople() {
        guard let watchLocation else { return }
        func distance(_ card: WatchCard) -> Double {
            card.point.map { Geo.distanceKm(watchLocation, $0) } ?? .infinity
        }
        cached.sections[.people]?.sort {
            let (left, right) = (distance($0), distance($1))
            return left == right ? $0.title.localizedCompare($1.title) == .orderedAscending : left < right
        }
    }

    func chat(_ id: String) async {
        guard let live, live.isSignedIn else { return }
        do {
            if live.chat(id) == nil { try await live.refreshChats() }
            guard live.chat(id) != nil else { return }
            try await live.readChat(id)
            cacheChat(id, live: live)
        } catch { refreshFailed() }
    }

    func send(_ text: String, to id: String) async -> Bool {
        guard let live, live.isSignedIn, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              text.utf8.count <= 4_000 else { return false }
        do {
            if live.chat(id) == nil { try await live.refreshChats() }
            guard live.chat(id) != nil else { return false }
            try await live.send(text, in: id)
            cacheChat(id, live: live)
            return true
        } catch { refreshFailed(); return false }
    }

    private func cacheChat(_ id: String, live: LiveSession) {
        guard live.status?.accountId == cached.account, let chat = live.chat(id) else { return }
        offline = false
        cached.messages[id] = chat.messages.suffix(80).compactMap(WatchChatMessage.init)
        save()
    }

    func signOut() async {
        guard let live else { return }
        do {
            try await live.signOut()
            forgetCache()
        } catch { notice = "Couldn’t sign out. Try again when online." }
    }

    private func forgetCache() {
        cached = WatchCache()
        EncryptedWatchCache.clear()
        signedIn = false
    }

    private func refreshFailed() {
        offline = true
        notice = "Couldn’t reach SocialHub. Try again when online."
    }

    private func save() {
        guard signedIn else { return }
        do { try EncryptedWatchCache.write(cached) }
        catch { notice = "Couldn’t save the offline copy." }
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        let reachable = session.isReachable
        Task { @MainActor in self.phoneReachable = reachable }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        Task { @MainActor in self.phoneReachable = reachable }
    }

    func openApprovalOnPhone(_ pair: DevicePairing) async { await phone(.pair(pair.code)) }
    func call(_ id: String) async { await phone(.callOnPhone(id)) }

    private func phone(_ command: WatchCommand) async {
        guard phoneReachable, let data = try? JSONEncoder().encode(command) else { return }
        do {
            let raw = try await withCheckedThrowingContinuation { (reply: CheckedContinuation<Data, Error>) in
                WCSession.default.sendMessageData(data, replyHandler: { reply.resume(returning: $0) },
                                                  errorHandler: { reply.resume(throwing: $0) })
            }
            notice = String(data: raw, encoding: .utf8)
        } catch { notice = "Open SocialHub on your iPhone and try again." }
    }
}
