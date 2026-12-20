// Local notifications for joined events (the morning of the day and an hour before), kept equal
// to the plan in SocialHubKit `Joined.reminders`: changed events move, left ones are withdrawn.
// Each reminder carries a small picture (web `reminderImage`): the event's cover or picture, else
// its or its space's photo, else the space's picture; none while app lock is on. Also writes
// `KnownNames`. Web counterpart: frontend/src/lib/event-reminders.ts.
import Foundation
import UniformTypeIdentifiers
import UserNotifications
import SocialHubKit

@MainActor
final class EventReminders {
    static let shared = EventReminders()
    static let eventKey = "socialhubEvent" // i18n-ignore: notification userInfo key

    private weak var model: AppModel?
    private var loop: Task<Void, Never>?
    private var planned: [Joined.Reminder]?
    /// The picture each planned reminder's event had (a source key), so a new picture reschedules.
    private var plannedPictures: [String: String] = [:]
    /// Reminder thumbnails (JPEG, at most `pictureSide` px) per event id with their source key:
    /// made once, not on every 5 s tick.
    private var thumbnails: [String: (key: String, data: Data)] = [:]
    static let pictureSide = 300
    private var pendingOpen: String?
    /// UI tests never schedule real notifications.
    private let enabled = !ProcessInfo.processInfo.arguments.contains("-SHUITest") || EventReminders.proof

    #if os(iOS)
    nonisolated private static let proof = LockScreenProof.on
    #else
    nonisolated private static let proof = false
    #endif

    func start(_ model: AppModel) {
        self.model = model
        if let id = pendingOpen { pendingOpen = nil; model.openEvent(id) }
        guard loop == nil else { return }
        loop = Task { [weak self] in
            var tick = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                // Joins and changes from other devices: on launch and every 15 minutes.
                if tick % 180 == 1 {
                    self?.model?.refreshEvents()
                    self?.model?.refreshConferences()
                }
                tick += 1
                self?.update()
                #if os(iOS)
                // The event Live Activity: started as soon as a joined or Interested event is
                // within 2 hours or on (foreground only), renewed before the 8-hour limit.
                if tick % 6 == 0, let model = self?.model { CheckinActivity.shared.update(model) }
                #endif
            }
        }
    }

    /// Tapping a reminder opens its event.
    func open(_ id: String) {
        if let model { model.openEvent(id) } else { pendingOpen = id }
    }

    /// Only a loaded list counts: an empty one before loading must not withdraw anything.
    private var events: [EventItem]? {
        guard let model else { return nil }
        if model.guest.isLive {
            guard let live = model.guest.live, live.isSignedIn, live.events != nil else { return nil }
        }
        return model.catalogEvents.filter { !model.isFiller(event: $0) }
    }

    func update() {
        guard let model, let events else { return }
        KnownNames(spaces: model.catalogSpaces.filter { $0.saved && !model.isFiller(space: $0) }.map(\.title),
                   events: Joined.upcoming(events).map(\.title)).save()
        CalendarSync.shared.refresh(events)
        guard enabled else { return }
        let now = Date()
        var next = Joined.reminders(events, now: now, locked: model.appLock.settings.enabled) {
            $0.formatted(date: .omitted, time: .shortened)
        }
        #if os(iOS)
        next = next.filter(LockScreenProof.keep)
        #endif
        let locked = model.appLock.settings.enabled
        var pictures: [String: PictureSource] = [:]
        if !locked {
            for id in Set(next.map(\.eventId)) {
                if let event = events.first(where: { $0.id == id }), let source = pictureSource(event, model: model) {
                    pictures[id] = source
                }
            }
        }
        let keys = pictures.mapValues(\.key)
        guard next != planned || keys != plannedPictures else { return }
        planned = next
        plannedPictures = keys
        if locked { thumbnails = [:] }
        Task {
            let center = UNUserNotificationCenter.current()
            let status = await center.notificationSettings().authorizationStatus
            guard status != .denied, status != .notDetermined else { planned = nil; return }
            let kept = Set(next.map(\.id))
            let stale = await center.pendingNotificationRequests().map(\.identifier)
                .filter { $0.hasPrefix(Joined.reminderPrefix) && !kept.contains($0) }
            center.removePendingNotificationRequests(withIdentifiers: stale)
            for reminder in next {
                let content = UNMutableNotificationContent()
                content.title = reminder.title
                content.body = reminder.body
                content.sound = .default
                content.userInfo = [Self.eventKey: reminder.eventId]
                // A fresh file per request: the system moves it into its own store.
                if let source = pictures[reminder.eventId], let data = await thumbnail(reminder.eventId, source),
                   let attachment = Self.attachment(data) {
                    content.attachments = [attachment]
                }
                let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: reminder.date)
                var trigger: UNNotificationTrigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
                #if os(iOS)
                if let proof = LockScreenProof.trigger(reminder) { trigger = proof }
                #endif
                try? await center.add(UNNotificationRequest(identifier: reminder.id, content: content, trigger: trigger))
            }
        }
    }

    // MARK: Pictures

    /// Where a reminder's picture comes from; `key` tells when it changed.
    enum PictureSource {
        case cover(PostAttachment)
        case asset(String)
        case remote(URL)

        var key: String {
            switch self {
            case .cover(let attachment): "cover:\(attachment.id.uuidString)" // i18n-ignore: cache key
            case .asset(let name): "asset:\(name)" // i18n-ignore: cache key
            case .remote(let url): url.absoluteString
            }
        }
    }

    /// The event's own picture (the cover in the post media store, the demo asset or the live
    /// picture), else the event's or its space's first photo, else the space's picture.
    private func pictureSource(_ event: EventItem, model: AppModel) -> PictureSource? {
        if event.cover != nil, let cover = model.itemAttachments(event.id).first { return .cover(cover) }
        if let source = Self.picture(event.image) { return source }
        let space = model.space(event.spaceId)
        if !DemoMediaMode.catalogPhotosOff, let photo = event.photos?.first ?? space?.photos?.first,
           let url = photo.url(api: model.publicAPI) {
            return .remote(url)
        }
        return space.flatMap { Self.picture($0.image) }
    }

    private static func picture(_ path: String) -> PictureSource? {
        guard !path.isEmpty, !DemoMediaMode.replaces(path) else { return nil }
        if let name = AssetName.forWebPath(path), PlatformImage.hasAsset(name) { return .asset(name) }
        if let url = URL(string: path), url.scheme == "https" || url.scheme == "http" { return .remote(url) }
        return nil
    }

    /// The small JPEG for an event's picture, from memory when its source didn't change. A missing
    /// or unreadable picture gives nil (the reminder goes out without one).
    private func thumbnail(_ eventId: String, _ source: PictureSource) async -> Data? {
        if let cached = thumbnails[eventId], cached.key == source.key { return cached.data }
        let raw: Data?
        switch source {
        case .cover(let attachment):
            guard let store = model?.postMedia else { return nil }
            raw = await Task.detached(priority: .utility) { LocalPostImage.load(store, attachment, .thumb).top }.value
        case .asset(let name):
            raw = PlatformImage.jpegData(ofAsset: name)
        case .remote(let url):
            // Public pictures (space photos, live event pictures): a plain download.
            let loaded = try? await URLSession.shared.data(from: url)
            let ok = (loaded?.1 as? HTTPURLResponse).map { (200..<300).contains($0.statusCode) } ?? (loaded != nil)
            raw = ok ? loaded?.0 : nil
        }
        let side = Self.pictureSide
        guard let small = await Task.detached(priority: .utility, operation: {
            ContactPhotoImaging.thumbnail(raw, maxPixels: side).flatMap(ContactPhotoImaging.jpeg)
        }).value else { return nil }
        // App lock may have come on meanwhile: keep nothing then.
        guard model?.appLock.settings.enabled != true else { return nil }
        thumbnails[eventId] = (source.key, small)
        return small
    }

    private static func attachment(_ data: Data) -> UNNotificationAttachment? {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("event-reminder-\(UUID().uuidString).jpg") // i18n-ignore: file name
        do {
            try PrivateTemporaryFiles.write(data, to: url, untilFirstUnlock: true)
            return try UNNotificationAttachment(identifier: "picture", url: url, // i18n-ignore: attachment id
                                                options: [UNNotificationAttachmentOptionsTypeHintKey: UTType.jpeg.identifier])
        } catch {
            try? FileManager.default.removeItem(at: url)
            return nil
        }
    }

    /// A starred session was moved, got a new room or was cancelled (ConferenceChanges): tell the person
    /// now. Tapping the notification opens the session.
    func announce(_ notices: [ConferenceNotice], locked: Bool) {
        guard enabled else { return }
        Task {
            let center = UNUserNotificationCenter.current()
            let status = await center.notificationSettings().authorizationStatus
            guard status != .denied, status != .notDetermined else { return }
            for notice in notices {
                let content = UNMutableNotificationContent()
                content.title = ConferenceText.changeTitle
                content.body = locked ? "" : notice.text
                content.sound = .default
                content.userInfo = [Self.eventKey: notice.eventId]
                try? await center.add(UNNotificationRequest(identifier: "conference-change:\(notice.id)", content: content, // i18n-ignore: notification id
                                                            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)))
            }
        }
    }

    /// Sign-out and "Delete account" (ChatReminders withdraws the pending notifications).
    func forget() {
        planned = nil
        plannedPictures = [:]
        thumbnails = [:]
        KnownNames.clear()
    }
}
