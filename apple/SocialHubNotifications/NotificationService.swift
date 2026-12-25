// Notification Service Extension (iOS, iPadOS and macOS; docs/specs/push-notifications.md "Content
// notifications"). Message, like, comment, missed-call and Mac call alerts arrive with
// `mutable-content` and a preview sealed to this device; the extension opens it with this device's
// notification key (Keychain access group shared with the app, NotificationKeychain.swift) and
// sets the title, body and thread ("Anna" / "See you at 7?", "Climbing crew" / "Anna: …",
// "Anna and 3 others liked your post"). Anything that fails keeps the server's generic text
// ("New message"); a notification is never dropped. No network, no Rust core: the extension only
// opens the preview (SocialHubKit NotificationSeal / NotificationTexts).
//
// Web counterpart: frontend/static/reminder-sw.js (the service worker opens the same previews)
import Foundation
import UserNotifications
import SocialHubKit
#if os(iOS)
import Intents
import UIKit
import WidgetKit
#endif

final class NotificationService: UNNotificationServiceExtension {
    private let lock = NSLock()
    private var delivery: Delivery?

    private struct Delivery {
        let id: UUID
        let requestId: String
        let handler: (UNNotificationContent) -> Void
        var fallback: UNNotificationContent
    }

    override func didReceive(_ request: UNNotificationRequest, withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void) {
        let id = UUID()
        lock.withLock {
            delivery = Delivery(id: id, requestId: request.identifier, handler: contentHandler, fallback: request.content)
        }
        guard let content = request.content.mutableCopy() as? UNMutableNotificationContent else {
            finish(id: id)
            return
        }
        if let language = NotificationKeychain.loadLanguage() { L10n.override(language) }
        var payload = NotificationPayload(userInfo: request.content.userInfo)
        // Privacy stage a (PA-10): the ids arrive sealed to this device ("r"); open them here and
        // keep them in the delivered notification's userInfo for taps and actions (on device only).
        if let routing = payload.routing {
            payload.applyRouting(NotificationKeychain.open(routing))
            content.userInfo = content.userInfo.merging(payload.routedUserInfo) { _, routed in routed }
        }
        #if os(iOS)
        // A message with a booked catch-up person (from any device) cancels their nudge; the next
        // candidate takes the slot (docs/specs/catch-up-nudges.md).
        if let destination = NotificationChatDestination(payload: payload) { Self.catchUpTouched(chat: destination.chat) }
        #endif
        let key = payload.sealed == nil ? nil : NotificationKeychain.load()
        let preview: NotificationPreview?
        if let sealed = payload.sealed, let key,
           let plaintext = try? NotificationSeal.open(sealed, privateKey: key) {
            preview = NotificationPreview(data: plaintext)
            #if os(iOS)
            if preview != nil, let destination = NotificationChatDestination(payload: payload),
               let directory = NotificationPreviewCache.sharedDirectory {
                try? NotificationPreviewCache(directory: directory, notificationKey: key).write(plaintext, for: destination)
            }
            #endif
        } else {
            preview = nil
        }
        if let text = preview.flatMap({ NotificationTexts.opened(payload, $0) }) ?? NotificationTexts.generic(payload) {
            content.title = text.title
            content.body = text.body
        }
        #if os(iOS)
        // Widgets (docs/specs/widgets.md "Refresh"): the chat moves up with one more unread
        // message; its line only when message previews in widgets are on and the preview opened.
        if payload.kind == NotificationKind.message.rawValue, let chat = payload.chat {
            Self.updateWidgets(chat: chat, preview: preview.flatMap { NotificationTexts.opened(payload, $0)?.body })
        }
        #endif
        if let thread = NotificationTexts.thread(payload) { content.threadIdentifier = thread }
        if payload.kind == NotificationKind.call.rawValue { content.categoryIdentifier = NotificationPayload.callCategory }
        if NotificationChatDestination(payload: payload)?.messageId != nil {
            content.categoryIdentifier = MessageNotificationActions.category
        }
        lock.withLock {
            if delivery?.id == id { delivery?.fallback = content }
        }

        #if os(iOS)
        if let message = CommunicationMessage(payload: payload, preview: preview), let key {
            let intent = Self.intent(for: message, key: key)
            let interaction = INInteraction(intent: intent, response: nil)
            interaction.direction = .incoming
            interaction.donate { error in
                let updated: UNNotificationContent?
                if error == nil {
                    if let communication = try? content.updating(from: intent),
                       let routed = communication.mutableCopy() as? UNMutableNotificationContent {
                        routed.userInfo = content.userInfo
                        routed.threadIdentifier = content.threadIdentifier
                        routed.categoryIdentifier = content.categoryIdentifier
                        updated = routed
                    } else {
                        updated = nil
                    }
                } else {
                    updated = nil
                }
                self.finish(id: id, content: updated)
            }
            return
        }
        #endif
        finish(id: id)
    }

    override func serviceExtensionTimeWillExpire() {
        finish()
    }

    /// The donation and deadline may complete on different queues. Deliver exactly once.
    private func finish(id: UUID? = nil, content: UNNotificationContent? = nil) {
        let pending = lock.withLock { () -> Delivery? in
            guard let pending = delivery, id == nil || pending.id == id else { return nil }
            delivery = nil
            return pending
        }
        guard let pending else { return }
        Self.deliver(content ?? pending.fallback, id: pending.requestId, badged: id != nil, to: pending.handler)
    }

    /// A message push also sets the app icon badge (the app may not be running). Out of time
    /// (`badged` false), deliver at once.
    private static func deliver(_ content: UNNotificationContent, id: String, badged: Bool,
                                to handler: @escaping (UNNotificationContent) -> Void) {
        guard badged, NotificationPayload(userInfo: content.userInfo).kind == NotificationKind.message.rawValue,
              let next = content.mutableCopy() as? UNMutableNotificationContent else {
            handler(content)
            return
        }
        UNUserNotificationCenter.current().getDeliveredNotifications { delivered in
            let notices = delivered.map {
                DeliveredNotice(id: $0.request.identifier, thread: $0.request.content.threadIdentifier,
                                userInfo: $0.request.content.userInfo)
            }
            next.badge = NSNumber(value: NotificationCleanup.badge(arriving: id, delivered: notices))
            handler(next)
        }
    }

    #if os(iOS)
    private static func catchUpTouched(chat: String) {
        // The catch-up queue is sealed under a key derived from the shared widget key
        // (SocialHubKit CatchUpNotifications.swift); the extension only reads it, never makes it.
        if CatchUpQueueStore.sharedKey == nil { CatchUpQueueStore.sharedKey = { WidgetKeychain.load() } }
        guard let store = CatchUpQueueStore.shared else { return }
        var queue = store.load()
        let same: (CatchUp.Planned) -> Bool = { $0.chatId?.lowercased() == chat.lowercased() }
        guard queue.booked.contains(where: same) || queue.spare.contains(where: same) else { return }
        let change = queue.chatTouched(chat)
        store.save(queue)
        let center = UNUserNotificationCenter.current()
        if !change.cancel.isEmpty { center.removePendingNotificationRequests(withIdentifiers: change.cancel) }
        let group = DispatchGroup()
        for item in change.add {
            group.enter()
            center.add(CatchUp.request(item)) { _ in group.leave() }
        }
        _ = group.wait(timeout: .now() + 2)
    }

    private static func updateWidgets(chat: String, preview: String?) {
        guard let store = WidgetContainer.store(), let snapshot = store.read(),
              let next = snapshot.receivingMessage(in: chat, preview: preview),
              (try? store.write(next)) != nil else { return }
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetKindID.chats.rawValue)
    }

    private static func intent(for message: CommunicationMessage, key: Data) -> INSendMessageIntent {
        let cached = NotificationAvatarCache.sharedDirectory.flatMap {
            NotificationAvatarCache(directory: $0, notificationKey: key).read(sender: message.sender)
        }
        let image = cached.map { INImage(imageData: $0) } ?? initialsImage(message.initials)
        let sender = INPerson(personHandle: INPersonHandle(value: message.sender.uuidString.lowercased(), type: .unknown),
                              nameComponents: nil, displayName: message.name, image: image,
                              contactIdentifier: nil, customIdentifier: nil)
        return INSendMessageIntent(recipients: nil, outgoingMessageType: .outgoingMessageText,
                                   content: nil, speakableGroupName: message.groupName.map { INSpeakableString(spokenPhrase: $0) },
                                   conversationIdentifier: message.conversation.uuidString.lowercased(), serviceName: nil,
                                   sender: sender, attachments: nil)
    }

    private static func initialsImage(_ initials: String) -> INImage? {
        let size = CGSize(width: 128, height: 128)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(red: 0.26, green: 0.32, blue: 0.46, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            let text = initials as NSString
            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 44, weight: .semibold),
                .foregroundColor: UIColor.white,
            ]
            let bounds = text.size(withAttributes: attributes)
            text.draw(at: CGPoint(x: (size.width - bounds.width) / 2, y: (size.height - bounds.height) / 2),
                      withAttributes: attributes)
        }
        return image.pngData().map { INImage(imageData: $0) }
    }
    #endif
}
