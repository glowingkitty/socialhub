// UserNotifications can wake the app without presenting a window. Save the response on the
// device before starting the background send, and let the shared core encrypt and send it.
import Foundation
import SocialHubKit
import UserNotifications
#if os(iOS)
import UIKit
#endif

@MainActor
final class NotificationActionDelivery {
    static let shared = NotificationActionDelivery()
    private static let directory = URL.applicationSupportDirectory.appendingPathComponent("NotificationActionOutbox", isDirectory: true)

    weak var live: LiveSession?
    private var worker: Task<Void, Never>?
    private var deadline: Task<Void, Never>?
    private var anotherPass = false
    private var awaitingAcknowledgment: [UUID: NotificationQuickAction.Kind] = [:]
    #if os(iOS)
    private var assertion: UIBackgroundTaskIdentifier = .invalid
    #endif

    func accept(_ item: NotificationQuickAction) {
        do {
            guard let key = NotificationKeychain.load() else { throw CocoaError(.fileWriteNoPermission) }
            try outbox(key).write(item)
        } catch {
            notify(item.id, text: item.kind == .reply ? L10n.Notifications.replyNotSaved : L10n.Notifications.reactionNotSaved)
            return
        }
        NotificationSync.shared.read(item.chat)
        awaitingAcknowledgment[item.id] = item.kind
        if live == nil || (worker != nil && deadline == nil) { reportDelay(item.id) }
        retry()
    }

    func retry() {
        guard let live, let key = NotificationKeychain.load() else { return }
        guard worker == nil else {
            anotherPass = true
            return
        }
        let queue = outbox(key)
        let pending = queue.pending()
        guard !pending.isEmpty else { return }
        for item in pending where item.readThrough == nil && !item.reportedDelay {
            awaitingAcknowledgment[item.id] = item.kind
        }

        #if os(iOS)
        assertion = UIApplication.shared.beginBackgroundTask(withName: "Message notification action") { [weak self] in
            self?.expire()
        }
        #endif
        deadline = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(8)) } catch { return }
            self?.expire()
        }
        worker = Task {
            defer {
                finishWindow()
                worker = nil
                if anotherPass {
                    anotherPass = false
                    retry()
                }
            }
            await live.start()
            for item in pending {
                guard !Task.isCancelled, NotificationKeychain.load() == key else { break }
                do {
                    try await queue.deliver(item, send: { action in
                        guard live.isSignedIn else { throw CocoaError(.userCancelled) }
                        let sequence = try await live.sendNotificationAction(action)
                        if action.kind == .thumbsUp || sequence != nil { acknowledged(action.id) }
                        return sequence
                    }, markRead: { chat, sequence in
                        try Task.checkCancellation()
                        guard live.isSignedIn else { throw CocoaError(.userCancelled) }
                        try await live.markNotificationReplyRead(chat: chat, through: sequence)
                    }, checkAccess: {
                        guard NotificationKeychain.load() == key else { throw CocoaError(.userCancelled) }
                    })
                } catch {
                    if NotificationKeychain.load() == key { reportDelay(item.id) }
                }
            }
        }
    }

    func clear() {
        anotherPass = false
        worker?.cancel()
        let center = UNUserNotificationCenter.current()
        let ids = (NotificationKeychain.load().map { outbox($0).pending().map(\.id) } ?? [])
        center.removePendingNotificationRequests(withIdentifiers: ids.map(noticeID))
        center.removeDeliveredNotifications(withIdentifiers: ids.map(noticeID))
        awaitingAcknowledgment.removeAll()
        finishWindow()
        try? FileManager.default.removeItem(at: Self.directory)
    }

    private func expire() {
        worker?.cancel()
        anotherPass = false
        for id in Array(awaitingAcknowledgment.keys) { reportDelay(id) }
        finishWindow()
    }

    private func finishWindow() {
        deadline?.cancel()
        deadline = nil
        #if os(iOS)
        if assertion != .invalid {
            UIApplication.shared.endBackgroundTask(assertion)
            assertion = .invalid
        }
        #endif
    }

    private func outbox(_ key: Data) -> NotificationActionOutbox {
        NotificationActionOutbox(directory: Self.directory, notificationKey: key)
    }

    private func noticeID(_ id: UUID) -> String { "notification-action-\(id.uuidString)" }

    private func acknowledged(_ id: UUID) {
        awaitingAcknowledgment[id] = nil
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [noticeID(id)])
        center.removeDeliveredNotifications(withIdentifiers: [noticeID(id)])
    }

    private func reportDelay(_ id: UUID) {
        guard let kind = awaitingAcknowledgment.removeValue(forKey: id) else { return }
        notify(id, text: kind == .reply ? L10n.Notifications.replyWillRetry : L10n.Notifications.reactionWillRetry)
        if let key = NotificationKeychain.load() {
            let queue = outbox(key)
            if var item = queue.read(id) {
                item.reportedDelay = true
                try? queue.write(item)
            }
        }
    }

    private func notify(_ id: UUID, text: String) {
        let content = UNMutableNotificationContent()
        content.body = text
        content.userInfo = ["kind": MessageNotificationActions.deliveryNotice]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: noticeID(id), content: content, trigger: nil), withCompletionHandler: nil)
    }
}
