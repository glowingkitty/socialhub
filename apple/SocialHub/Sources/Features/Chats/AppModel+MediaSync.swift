// Media sync on iPhone, iPad and Mac (docs/specs/media-sync.md): media lives on the devices, the
// server only relays it until every device has it.
//
// - On arrival (new messages from the live poll, the app coming back, a background refresh) a
//   background pass lists the history's media items (`media_items`), asks the core's policy
//   (`media_policy`: type, size, Wi-Fi or mobile data from NWPathMonitor, the Storage & data
//   settings, known sender), downloads every needed size into ChatMediaStore and only then
//   acknowledges it (`media_ack`). Two items at a time, never on the main thread's critical path.
// - The same pass serves the account's other devices: refills addressed to this device are applied
//   and stored (`media_refills_apply`) and requests are answered from the store (`media_requests` →
//   `media_refill`, small sizes first, full last). Chat history never leaves this device by itself:
//   a new device gets it only through a transfer approved with its code in Settings → Storage &
//   data → Chat history (docs/specs/chat-history.md, Features/Settings). History an older version
//   sent here before that is still merged (`history_import`).
// - The media cap (Settings → Storage & data, MediaCacheCap): after each pass the oldest media
//   leaves this device until the rest fits; messages are never removed for space.
// - New device or reinstall: after a log in or pairing, `media_transfer_start` with the store's
//   keys; the chats list shows the progress banner until `media_transfer_status` is no longer
//   active, then `media_transfer_finish`. The core keeps the state, so it resumes after a relaunch.
// - Not on this device: "Request from your other device" (`media_request`), then "Requested ·
//   waiting for your other device" until the refill arrives.
//
// Web counterparts: frontend/src/lib/media-sync.ts, frontend/src/lib/media-store.ts,
// frontend/src/lib/pages/ChatsPage.tsx (transfer banner)
import CoreGraphics
import Foundation
import ImageIO
import Network
import Observation
import SocialHubKit
import UniformTypeIdentifiers
import os

private let mediaSyncLog = Logger(subsystem: "dev.socialhub.app", category: "media-sync")

/// Wi-Fi (or wired), mobile data or offline, for `media_policy`.
final class MediaNetworkMonitor: @unchecked Sendable {
    static let shared = MediaNetworkMonitor()
    private let monitor = NWPathMonitor()
    private let lock = NSLock()
    private var current: MediaSyncLogic.Network = .wifi
    private var started = false

    var network: MediaSyncLogic.Network { lock.withLock { current } }

    func start() {
        let first = lock.withLock { () -> Bool in
            defer { started = true }
            return !started
        }
        guard first else { return }
        monitor.pathUpdateHandler = { [weak self] path in
            let next = MediaNetworkMonitor.network(path)
            self?.lock.withLock { self?.current = next }
        }
        monitor.start(queue: DispatchQueue(label: "dev.socialhub.media-network", qos: .utility))
    }

    static func network(_ path: NWPath) -> MediaSyncLogic.Network {
        guard path.status == .satisfied else { return .offline }
        if path.usesInterfaceType(.wifi) || path.usesInterfaceType(.wiredEthernet) { return .wifi }
        if path.usesInterfaceType(.cellular) { return .cellular }
        return .wifi
    }
}

/// What the screens show of media sync, and the pass's bookkeeping.
@MainActor
@Observable
final class MediaSyncState {
    /// The new device's transfer (the chats list banner); nil when none runs.
    var transfer: MediaTransferStatus?
    /// Bumped when the store changed (the Storage & data screen re-reads it).
    var storeRevision = 0
    /// Auto-download per type and network (Settings → Storage & data).
    var settings = MediaSyncLogic.Settings.load() {
        didSet { settings.save() }
    }

    @ObservationIgnored var running = false
    @ObservationIgnored var again = false
    @ObservationIgnored var lastPass: Date = .distantPast
    @ObservationIgnored var lastServerPass: Date = .distantPast
    @ObservationIgnored var pending: Task<Void, Never>?
    @ObservationIgnored var loop: Task<Void, Never>?
    /// Items that couldn't be downloaded in this launch (gone from the server, or failing).
    @ObservationIgnored var skipped: Set<String> = []
    @ObservationIgnored var nativeDevices = 0
    @ObservationIgnored var registered = false
}

extension AppModel {
    /// Server records (refills, requests, history) are read at most this often.
    static let mediaServerInterval: TimeInterval = 30
    /// Items downloaded in parallel by the background pass.
    static let mediaConcurrency = 2

    // MARK: Start

    /// Called once the live core is open: network monitor, device registration, the periodic
    /// pass (requests from other devices also arrive without new messages).
    func startMediaSync() {
        MediaNetworkMonitor.shared.start()
        MediaSyncBackground.shared.model = self
        guard mediaSync.loop == nil, guest.live != nil else { return }
        mediaSync.loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                if self.guest.live?.isAppActive == true { await self.runMediaPass(full: true) }
                try? await Task.sleep(for: .seconds(Self.mediaServerInterval))
            }
        }
    }

    /// New messages arrived (mirrorLive): a pass soon, at most every few seconds.
    func scheduleMediaPass() {
        guard let live = guest.live, live.isSignedIn, mediaSync.pending == nil else { return }
        mediaSync.pending = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard let self else { return }
            self.mediaSync.pending = nil
            await self.runMediaPass(full: false)
        }
    }

    // MARK: The pass

    /// One pass; `full` also reads the server records (refills, requests, history, transfer).
    func runMediaPass(full: Bool) async {
        guard let live = guest.live, live.isSignedIn else { return }
        if mediaSync.running { mediaSync.again = true; return }
        mediaSync.running = true
        defer {
            mediaSync.running = false
            if mediaSync.again {
                mediaSync.again = false
                scheduleMediaPass()
            }
        }
        let network = MediaNetworkMonitor.shared.network
        guard network != .offline else { return }
        if !mediaSync.registered {
            if let count = try? await live.mediaDeviceSeen() {
                mediaSync.registered = true
                mediaSync.nativeDevices = count
            }
        }
        if live.newDeviceSignIn {
            live.newDeviceSignIn = false
            await startMediaTransfer()
        }
        let serverDue = full || Date().timeIntervalSince(mediaSync.lastServerPass) >= Self.mediaServerInterval
        if serverDue {
            mediaSync.lastServerPass = Date()
            await applyMediaRefills()
        }
        await downloadNewMedia(network: network)
        if serverDue {
            await serveMediaRequests()
            await updateMediaTransfer()
            await importLegacyHistory()
        }
        await enforceMediaCap()
        mediaSync.lastPass = Date()
    }

    /// Known senders' media as the settings allow; unknown senders never (core `media_policy`).
    private func downloadNewMedia(network: MediaSyncLogic.Network) async {
        guard let live = guest.live, let items = try? await live.mediaItems() else { return }
        let store = mediaStore
        let settings = mediaSync.settings
        var decisions: [String: Bool] = [:]
        var queue: [MediaSyncItem] = []
        for item in items where !mediaSync.skipped.contains(item.key) && !store.isRemoved(item.key) {
            if store.isComplete(item.chat, item.message, item.index, kind: item.kind, thumbnail: item.thumbnail) {
                if !store.isAcked(item.key) { await acknowledge(item.chat, item.message, item.index) }
                transcribeDownloadedVoice(item)
                continue
            }
            // A chat not on screen yet counts as unknown: it waits for the next pass (or a tap).
            let known = item.mine || state.conversations.first { $0.id == item.chat }.map(mediaKnown) == true
            if item.isPdf {
                if known, item.thumbnail, !store.has(item.chat, item.message, item.index, .thumb) { queue.append(item) }
                continue
            }
            let decision = "\(item.kind.rawValue)|\(item.size > MediaSyncLogic.bigFile)|\(known)"
            let auto: Bool
            if let cached = decisions[decision] {
                auto = cached
            } else {
                auto = (try? await live.mediaPolicyAuto(kind: item.kind, size: item.size, network: network,
                                                         settings: settings, known: known)) ?? false
                decisions[decision] = auto
            }
            if auto { queue.append(item) }
        }
        guard !queue.isEmpty else { return }
        // Bounded: a few items at a time, newest first (the core lists them that way).
        var next = queue.makeIterator()
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<Self.mediaConcurrency {
                guard let item = next.next() else { break }
                group.addTask { await self.downloadMediaItem(item, automatic: true) }
            }
            while await group.next() != nil {
                guard MediaNetworkMonitor.shared.network != .offline, let item = next.next() else { continue }
                group.addTask { await self.downloadMediaItem(item, automatic: true) }
            }
        }
    }

    /// Store the requested sizes. A PDF preview alone never acknowledges the original.
    @discardableResult
    func downloadMediaItem(_ item: MediaSyncItem, automatic: Bool = false) async -> Bool {
        guard let live = guest.live else { return false }
        let store = mediaStore
        let at = item.at ?? state.conversations.first { $0.id == item.chat }?.messages.first { $0.id == item.message }?.sentAt ?? Date()
        let required = MediaSyncLogic.neededParts(item.kind, thumbnail: item.thumbnail)
        let parts = automatic ? item.automaticParts : required
        for part in parts where !store.has(item.chat, item.message, item.index, part) {
            do {
                let data = try await live.chatMedia(item.chat, message: item.message, index: item.index, part: part)
                try await Task.detached(priority: .utility) {
                    try store.write(data, chat: item.chat, message: item.message, index: item.index, part: part, kind: item.kind, at: at)
                }.value
            } catch {
                let gone = MediaSyncLogic.isGone(error)
                if !automatic || !item.isPdf || gone { mediaSync.skipped.insert(item.key) }
                if gone { ChatMediaCache.shared.unavailable.insert(item.key) }
                mediaSyncLog.error("media download failed: \((error as? CoreError)?.code ?? "error", privacy: .public)") // i18n-ignore: OSLog diagnostic
                return false
            }
        }
        mediaSync.storeRevision += 1
        if store.isComplete(item.chat, item.message, item.index, kind: item.kind, thumbnail: item.thumbnail), !store.isAcked(item.key) {
            await acknowledge(item.chat, item.message, item.index)
        }
        ChatMediaCache.shared.arrive(item.key)
        transcribeDownloadedVoice(item)
        return true
    }

    private func transcribeDownloadedVoice(_ item: MediaSyncItem) {
        guard item.kind == .audio,
              let chat = conversation(item.chat),
              let message = chat.messages.first(where: { $0.id == item.message }),
              !CommunityReviewPolicy.protects(chat, message)
        else { return }
        ensureTranscript(for: message, index: item.index)
    }

    /// One size downloaded for the screen: kept, and acknowledged once the item is complete.
    func storeMediaPart(_ data: Data, chat: String, message: String, index: Int, part: ChatMediaLogic.Part,
                        kind: ChatMedia.Kind, at: Date, thumbnail: Bool = false) async {
        let store = mediaStore
        let written = (try? await Task.detached(priority: .utility) {
            try store.write(data, chat: chat, message: message, index: index, part: part, kind: kind, at: at)
        }.value) != nil
        guard written else { return }
        mediaSync.storeRevision += 1
        if guest.live?.isSignedIn == true, store.isComplete(chat, message, index, kind: kind, thumbnail: thumbnail),
           !store.isAcked(MediaSyncLogic.itemKey(chat: chat, message: message, index: index)) {
            await acknowledge(chat, message, index)
        }
    }

    private func acknowledge(_ chat: String, _ message: String, _ index: Int) async {
        guard let live = guest.live, live.isSignedIn else { return }
        guard await mediaStore.saveDurably() else { return }
        do {
            try await live.mediaAck(chat: chat, message: message, index: index)
            mediaStore.markAcked(MediaSyncLogic.itemKey(chat: chat, message: message, index: index))
        } catch {
            mediaSyncLog.error("media ack failed: \((error as? CoreError)?.code ?? "error", privacy: .public)") // i18n-ignore: OSLog diagnostic
        }
    }

    // MARK: Other devices

    /// Refills sent to this device: download, store, acknowledge.
    private func applyMediaRefills() async {
        guard let live = guest.live, let applied = try? await live.mediaRefillsApply(), !applied.isEmpty else { return }
        let items = (try? await live.mediaItems()) ?? []
        for entry in applied {
            let key = MediaSyncLogic.itemKey(chat: entry.chat, message: entry.message, index: entry.index)
            mediaSync.skipped.remove(key)
            mediaStore.unremove(key)
            let item = items.first { $0.key == key } ?? MediaSyncItem(chat: entry.chat, message: entry.message, index: entry.index,
                                                                    kind: kind(of: entry.chat, entry.message, entry.index))
            await downloadMediaItem(item)
        }
    }

    private func kind(of chat: String, _ message: String, _ index: Int) -> ChatMedia.Kind {
        state.conversations.first { $0.id == chat }?.messages.first { $0.id == message }?.media?[safe: index]?.kind ?? .image
    }

    /// Answer the other devices' requests with what this device has (small sizes first, full
    /// last; the core uploads on `full`).
    private func serveMediaRequests() async {
        guard let live = guest.live, let requests = try? await live.mediaRequests(), !requests.isEmpty else { return }
        let store = mediaStore
        for request in requests {
            let parts = MediaSyncLogic.refillOrder(store.parts(request.chat, request.message, request.index))
            guard !parts.isEmpty else { continue }
            do {
                for part in parts {
                    let (chat, message, index) = (request.chat, request.message, request.index)
                    guard let data = await Task.detached(priority: .utility, operation: { store.data(chat, message, index, part) }).value else {
                        throw CoreError("media_missing")
                    }
                    try await live.mediaRefill(to: request.fromDevice, chat: request.chat, message: request.message,
                                               index: request.index, part: part, bytes: data)
                }
            } catch {
                mediaSyncLog.error("media refill failed: \((error as? CoreError)?.code ?? "error", privacy: .public)") // i18n-ignore: OSLog diagnostic
            }
        }
    }

    /// History an older version of the app sent here without an approval: merged once. Nothing is
    /// sent from this device without the person approving it (Features/Settings/ChatHistorySettingsView).
    private func importLegacyHistory() async {
        guard let live = guest.live else { return }
        if mediaSync.transfer?.active == true, let merged = try? await live.historyImport(), merged > 0 {
            _ = try? await live.refreshChats()
            mirrorLive()
        }
    }

    // MARK: New device transfer

    /// After a log in or pairing on this installation: ask the other devices for everything this
    /// device doesn't have. Only when the account has another native device to answer.
    func startMediaTransfer() async {
        guard let live = guest.live, live.isSignedIn else { return }
        let devices = (try? await live.mediaDeviceSeen(force: true)) ?? mediaSync.nativeDevices
        mediaSync.nativeDevices = devices
        guard devices > 1 else { return }
        let store = mediaStore
        let have = await Task.detached(priority: .utility) { store.completeKeys() }.value
        do {
            let status = try await live.mediaTransferStart(have: have)
            mediaSync.transfer = status.active ? status : nil
        } catch {
            mediaSyncLog.error("transfer start failed: \((error as? CoreError)?.code ?? "error", privacy: .public)") // i18n-ignore: OSLog diagnostic
        }
    }

    /// The banner's progress; finished (or nothing running): the core's state is cleared.
    private func updateMediaTransfer() async {
        guard let live = guest.live else { return }
        let store = mediaStore
        let have = await Task.detached(priority: .utility) { store.completeKeys() }.value
        guard let status = try? await live.mediaTransferStatus(have: have) else { return }
        if status.active {
            mediaSync.transfer = status
        } else {
            if mediaSync.transfer != nil || status.total > 0 { try? await live.mediaTransferFinish() }
            mediaSync.transfer = nil
        }
    }

    // MARK: Taps

    /// Unknown senders: nothing downloads without a tap (docs/specs/media-sync.md §1).
    func mediaKnown(_ chat: Conversation) -> Bool {
        if chat.request == nil, chat.link != nil, let peer = chat.personIds.first,
           chat.met == true || askedToMeet(peer) { return true }
        return MediaSyncLogic.isKnown(chat, people: state.people)
    }

    /// The person tapped "Tap to download" (or a voice message's or file's download button).
    func allowMediaDownload(_ chat: String, _ message: String, _ index: Int) {
        let key = MediaSyncLogic.itemKey(chat: chat, message: message, index: index)
        ChatMediaCache.shared.tapped.insert(key)
        ChatMediaCache.shared.arrive(key)
    }

    /// Whether this device already asked its other devices for the item.
    func mediaRequested(_ chat: String, _ message: String, _ index: Int) async -> Bool {
        let key = MediaSyncLogic.itemKey(chat: chat, message: message, index: index)
        if ChatMediaCache.shared.requested.contains(key) { return true }
        guard let live = guest.live, live.isSignedIn,
              (try? await live.mediaRequested(chat: chat, message: message, index: index)) == true else { return false }
        ChatMediaCache.shared.requested.insert(key)
        return true
    }

    /// "Request from your other device": the server copy first if it is still there (a file
    /// deleted on this device only), else a request to the account's other devices.
    func requestMedia(_ chat: String, _ message: String, _ index: Int) {
        let key = MediaSyncLogic.itemKey(chat: chat, message: message, index: index)
        mediaStore.unremove(key)
        mediaSync.skipped.remove(key)
        guard let live = guest.live else {
            // The demo: "your other device" answers after a moment with a generated photo.
            ChatMediaCache.shared.requested.insert(key)
            ChatMediaCache.shared.bump(key)
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(2.5))
                await fulfilDemoRequest(chat, message, index)
            }
            return
        }
        let kind = kind(of: chat, message, index)
        Task { @MainActor in
            let item = MediaSyncItem(chat: chat, message: message, index: index, kind: kind)
            if await downloadMediaItem(item) { return }
            do {
                try await live.mediaRequest([(chat, message, index)])
                ChatMediaCache.shared.unavailable.insert(key)
                ChatMediaCache.shared.requested.insert(key)
                ChatMediaCache.shared.bump(key)
            } catch {
                notify(CoreErrors.message(error, fallback: MediaSyncLogic.Copy.requestFailed))
            }
        }
    }

    // MARK: Storage & data

    /// What the storage screen lists: everything in this device's media store.
    func storedMediaFiles() -> [MediaSyncLogic.StoredFile] { mediaStore.allFiles() }

    /// Delete one file on this device only; the message shows "Not available on this device".
    func deleteStoredMedia(_ item: MediaSyncLogic.UsageItem) {
        mediaStore.remove(item.chat, item.message, item.index)
        ChatMediaCache.shared.removed(item.id)
        mediaSync.storeRevision += 1
        notify(MediaSyncLogic.Copy.deletedToast)
    }

    /// Delete every file of one chat on this device only.
    func deleteStoredChatMedia(_ chat: String) {
        let keys = Set(storedMediaFiles().filter { $0.chat == chat }.map(\.itemKey))
        for key in keys {
            let parts = key.split(separator: "/", omittingEmptySubsequences: false)
            guard parts.count >= 3, let index = Int(parts[parts.count - 1]) else { continue }
            let message = String(parts[parts.count - 2])
            mediaStore.remove(chat, message, index)
            ChatMediaCache.shared.removed(key)
        }
        mediaSync.storeRevision += 1
        notify(MediaSyncLogic.Copy.deletedToast)
    }

    /// The chat's name for the storage screen.
    func mediaChatTitle(_ chat: String) -> String {
        state.conversations.first { $0.id == chat }?.title ?? L10n.Chats.backChat
    }

    // MARK: Demo

    /// `-SHMediaSyncPreview` (the web's `?media-demo=native`): the fixture chats and messages of
    /// MediaSyncDemo, and the photos already kept on this device written into the store.
    func applyMediaSyncPreview() {
        let kept = MediaSyncDemo.seed(&state) { picture in
            MediaSyncDemoImage.jpeg(picture, longest: 20, quality: 0.6).flatMap(ChatMediaImaging.blur)
        }
        let store = mediaStore
        let sync = mediaSync
        Task.detached(priority: .utility) {
            for item in kept {
                for (part, longest) in [(ChatMediaLogic.Part.thumb, 480), (.feed, 1280), (.full, 2560)] {
                    guard let data = MediaSyncDemoImage.jpeg(item.picture, longest: longest) else { continue }
                    try? store.write(data, chat: item.chat, message: item.message, index: item.index, part: part, kind: .image, at: item.at)
                }
            }
            await MainActor.run {
                sync.storeRevision += 1
                for item in kept { ChatMediaCache.shared.arrive(MediaSyncLogic.itemKey(chat: item.chat, message: item.message, index: item.index)) }
            }
        }
    }

    /// The demo's stand-in server (web `demoMediaFetch`): generated sizes of fixture items, `410`
    /// for the one whose server copy is gone, nothing for anything else.
    func demoMediaFetch(_ chat: String, _ message: String, _ index: Int, _ part: ChatMediaLogic.Part) async throws -> Data {
        switch MediaSyncDemo.served(chat: chat, message: message, index: index, part: part) {
        case .gone: throw CoreError("410: expired")
        case .missing: throw CoreError("404: media_not_found")
        case .tone: return MediaSyncDemo.tone()
        case .picture(let picture, let longest):
            // A short wait like a download, so the loading state shows.
            try? await Task.sleep(for: .milliseconds(250))
            guard let data = await Task.detached(priority: .userInitiated, operation: {
                MediaSyncDemoImage.jpeg(picture, longest: longest)
            }).value else { throw CoreError("404: media_not_found") }
            return data
        }
    }

    /// The demo's "other device" answers a request: the item's generated sizes into the store.
    private func fulfilDemoRequest(_ chat: String, _ message: String, _ index: Int) async {
        let store = mediaStore
        guard let seed = MediaSyncDemo.seeds.first(where: { $0.id == message && $0.chat == chat }),
              index < seed.pictures.count else { return }
        let picture = seed.pictures[index]
        let at = state.conversations.first { $0.id == chat }?.messages.first { $0.id == message }?.sentAt ?? Date()
        await Task.detached(priority: .utility) {
            for (part, longest) in [(ChatMediaLogic.Part.thumb, 480), (.feed, 1280), (.full, 2560)] {
                guard let data = MediaSyncDemoImage.jpeg(picture, longest: longest) else { continue }
                try? store.write(data, chat: chat, message: message, index: index, part: part, kind: .image, at: at)
            }
        }.value
        mediaSync.storeRevision += 1
        ChatMediaCache.shared.arrive(MediaSyncLogic.itemKey(chat: chat, message: message, index: index))
    }
}

/// The demo's pictures, drawn by this app's own code like the web's (soft sky gradient, a sun and
/// rolling hills in the seed's colours; no external or licensed media).
enum MediaSyncDemoImage {
    static func jpeg(_ picture: MediaSyncDemo.Picture, longest: Int, quality: Double = 0.92) -> Data? {
        let scale = min(1, Double(longest) / Double(max(picture.width, picture.height)))
        let w = max(1, Int((Double(picture.width) * scale).rounded())), h = max(1, Int((Double(picture.height) * scale).rounded()))
        let space = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let hues: [Double] = [18, 176, 280, 130, 330, 40, 210, 160]
        let hue = hues[picture.seed % hues.count]
        func hsl(_ h: Double, _ s: Double, _ l: Double) -> CGColor {
            let hue = (h.truncatingRemainder(dividingBy: 360)) / 360
            let c = (1 - abs(2 * l - 1)) * s
            let x = c * (1 - abs((hue * 6).truncatingRemainder(dividingBy: 2) - 1))
            let m = l - c / 2
            let (r, g, b): (Double, Double, Double) = switch Int(hue * 6) % 6 {
            case 0: (c, x, 0)
            case 1: (x, c, 0)
            case 2: (0, c, x)
            case 3: (0, x, c)
            case 4: (x, 0, c)
            default: (c, 0, x)
            }
            return CGColor(red: r + m, green: g + m, blue: b + m, alpha: 1)
        }
        let width = Double(w), height = Double(h)
        // CoreGraphics draws from the bottom: flip so y grows downwards like the web canvas.
        context.translateBy(x: 0, y: height)
        context.scaleBy(x: 1, y: -1)
        if let sky = CGGradient(colorsSpace: space, colors: [hsl(hue, 0.6, 0.78), hsl(hue + 40, 0.55, 0.58)] as CFArray, locations: [0, 1]) {
            context.drawLinearGradient(sky, start: .zero, end: CGPoint(x: 0, y: height), options: [])
        }
        context.setFillColor(hsl(hue + 180, 0.8, 0.88))
        let radius = min(width, height) * 0.12
        let sun = CGPoint(x: width * (0.25 + Double(picture.seed % 5) * 0.12), y: height * 0.3)
        context.fillEllipse(in: CGRect(x: sun.x - radius, y: sun.y - radius, width: radius * 2, height: radius * 2))
        for layer in 0..<3 {
            context.setFillColor(hsl(hue + 200 + Double(layer) * 15, 0.4 + Double(layer) * 0.1, 0.42 - Double(layer) * 0.09))
            let path = CGMutablePath()
            path.move(to: CGPoint(x: 0, y: height))
            var x = 0.0
            while x <= width {
                let y = height * (0.55 + Double(layer) * 0.12) + sin(x / width * .pi * Double(2 + layer) + Double(picture.seed)) * height * 0.06
                path.addLine(to: CGPoint(x: x, y: y))
                x += width / 24
            }
            path.addLine(to: CGPoint(x: width, y: height))
            path.closeSubpath()
            context.addPath(path)
            context.fillPath()
        }
        guard let image = context.makeImage() else { return nil }
        let out = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return out as Data
    }
}
