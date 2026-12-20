// Catch-up nudges (docs/specs/catch-up-nudges.md): books the next Tuesday and Saturday evening
// nudge as local notifications, from the chats, people and contacts on this device. Whenever the
// data changes (a message on any device syncs in) the plan is worked out again, so a person you
// just talked to loses the slot and the next candidate takes it. The choices (nudged, "we're in
// touch", "don't suggest", the on/off switch and which device books) are one small record in the
// encrypted settings (`preferences.catch_up`), merged across devices. The notification extension
// shares the queue file and does the same cancel-and-re-pick while the app is closed.
//
// Web counterpart: frontend/src/lib/catch-up.ts (in-app suggestions; no local scheduling there)
import Foundation
import UserNotifications
import SocialHubKit

@MainActor
@Observable
final class CatchUpScheduler {
    static let shared = CatchUpScheduler()

    private(set) var state: CatchUp.State
    @ObservationIgnored private weak var model: AppModel?
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var signature = ""
    @ObservationIgnored private var lastRun = Date.distantPast
    @ObservationIgnored private var lastPull = Date.distantPast
    @ObservationIgnored private let enabled = !ProcessInfo.processInfo.arguments.contains("-SHUITest")
    @ObservationIgnored private let device: String
    @ObservationIgnored private let queueStore: CatchUpQueueStore

    private static let stateKey = "socialhub-catch-up-state"
    private static let deviceKey = "socialhub-catch-up-device"

    private init() {
        // Who was nudged and this device's id: private settings, sealed (SocialHubKit PrivateFiles.swift).
        let defaults = PrivatePrefs.shared
        if let data = defaults.data(forKey: Self.stateKey) {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .secondsSince1970
            state = (try? decoder.decode(CatchUp.State.self, from: data)) ?? CatchUp.State()
        } else {
            state = CatchUp.State()
        }
        if let id = defaults.string(forKey: Self.deviceKey) { device = id } else {
            device = UUID().uuidString
            defaults.set(device, forKey: Self.deviceKey)
        }
        #if os(iOS)
        // The queue is sealed under a key the notification extension shares (the widget key).
        CatchUpQueueStore.sharedKey = { WidgetKeychain.ensure() }
        queueStore = CatchUpQueueStore.shared ?? CatchUpQueueStore(directory: URL.applicationSupportDirectory.appendingPathComponent("CatchUp", isDirectory: true))
        #else
        queueStore = CatchUpQueueStore(directory: URL.applicationSupportDirectory.appendingPathComponent("CatchUp", isDirectory: true))
        #endif
    }

    var isOn: Bool { state.enabled }

    /// Sign-out wipe: the queue in every form (the App Group's and the app's own).
    func clearQueue() {
        queueStore.clear()
        CatchUpQueueStore(directory: URL.applicationSupportDirectory.appendingPathComponent("CatchUp", isDirectory: true)).clear()
        PrivateFiles.sealer.forget(purpose: CatchUpQueueStore.purpose, container: nil)
    }

    func start(_ model: AppModel) {
        self.model = model
        guard enabled, loop == nil else { return }
        Task { await run(force: true) }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(20))
                await self?.tick()
            }
        }
    }

    // MARK: Choices (every one syncs to the account's other devices)

    func setOn(_ on: Bool) {
        state.setEnabled(on, now: Date())
        if on { ChatReminders.shared.askPermission() }
        commit()
    }

    func isNever(_ key: String) -> Bool { state.isNever(key) }

    func setNever(_ key: String, _ never: Bool) {
        state.setNever(key, never, now: Date())
        commit()
    }

    private func commit() {
        persist()
        signature = ""
        Task { await run(force: true) }
        pushSettings()
    }

    private func persist() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        if let data = try? encoder.encode(state) { PrivatePrefs.shared.set(data, forKey: Self.stateKey) }
    }

    private func pushSettings() {
        guard let live = model?.guest.live, live.isSignedIn else { return }
        let value = state.pruned(now: Date()).json()
        Task { try? await live.setPreference(CatchUp.preferenceKey, value) }
    }

    // MARK: Planning

    private func tick() async {
        guard let model else { return }
        let chats = model.state.conversations
        let last = chats.map { "\($0.id):\($0.messages.count):\($0.messages.last?.id ?? ""):\($0.archived == true):\($0.mutedUntil ?? "")" }.joined(separator: "|")
        let next = "\(last)#\(model.state.contacts.count)#\(model.allPeople.count)#\(ChatReminders.shared.permission)"
        let due = Date().timeIntervalSince(lastRun) > 15 * 60
        guard next != signature || due else { return }
        signature = next
        await run(force: false)
    }

    func run(force: Bool) async {
        guard enabled, let model else { return }
        let now = Date()
        lastRun = now
        // The account's choices from the other devices (every few minutes, and on a forced run).
        if let live = model.guest.live, live.isSignedIn, force || now.timeIntervalSince(lastPull) > 5 * 60 {
            lastPull = now
            if let remote = CatchUp.State.from(try? await live.loadPreferences()) {
                let merged = CatchUp.State.merged(state, remote)
                if merged != state { state = merged; persist() }
            }
        }
        // Nudges whose time has passed were shown: they count, once.
        var queue = queueStore.load()
        let shown = CatchUp.delivered(queue.booked, now: now)
        var changed = false
        for item in shown {
            state.noteNudged(item.key, at: item.date, now: now)
            queue.booked.removeAll { $0.id == item.id && $0.date == item.date }
            changed = true
        }
        // Only one device books.
        let claim = CatchUp.claim(state, device: device, now: now)
        if claim.changed { state = claim.state; changed = true }
        // Birthday reminders (BirthdayScheduler.swift) share the lease: a shown one counts toward the
        // two a week, and the person's nudge on that day steps aside (`occasions`).
        let birthdays = await BirthdayScheduler.shared.run(model: model, isBooker: claim.isBooker,
                                                           permitted: ChatReminders.shared.permission == .granted, now: now)
        for item in birthdays.shown { state.noteNudged(item.key, at: item.date, now: now); changed = true }
        // Routine photo questions (PhotoQuestionScheduler.swift) share the lease and the cap: a
        // booked one counts toward the week's two at its time and avoids days with other nudges.
        let questions = await PhotoQuestionScheduler.shared.run(
            model: model, isBooker: claim.isBooker, permitted: ChatReminders.shared.permission == .granted,
            state: state, busy: queue.booked.map(\.date) + birthdays.occasions.map(\.day), now: now)
        for item in questions { state.noteNudged(item.key, at: item.date, now: now); changed = true }
        if changed { persist(); pushSettings() }
        let center = UNUserNotificationCenter.current()
        guard claim.isBooker, state.enabled, ChatReminders.shared.permission == .granted else {
            if !queue.booked.isEmpty { center.removePendingNotificationRequests(withIdentifiers: queue.booked.map(\.id)) }
            queueStore.save(CatchUp.Queue())
            return
        }
        let input = CatchUp.Input(conversations: model.state.conversations, people: model.allPeople, contacts: model.state.contacts,
                                  state: state, now: now, calendar: .current, meId: model.state.me.id,
                                  occasions: birthdays.occasions)
        let plan = CatchUp.plan(input)
        let change = CatchUp.reconcile(booked: queue.booked, plan: plan)
        if !change.cancel.isEmpty { center.removePendingNotificationRequests(withIdentifiers: change.cancel) }
        for item in change.add { try? await center.add(CatchUp.request(item)) }
        queueStore.save(CatchUp.Queue(booked: plan, spare: CatchUp.spares(input)))
    }

    // MARK: Taps

    /// A tap on the notification (its own tap is "Message") or one of its buttons.
    func handle(action: String, key: String, chat: String?, contact: String?) {
        guard let model else { return }
        let action = CatchUp.Action(rawValue: action) ?? .message
        state = CatchUp.apply(action, key: key, to: state, now: Date())
        commit()
        guard action == .message else { return }
        if let chat, model.conversation(chat) != nil {
            if model.section != .chats { model.select(.chats) }
            model.openChat(chat)
        } else if let contact {
            model.catchUpMessage(contact: contact)
        }
    }
}

extension AppModel {
    /// Slot 2: opens the person's messenger (the first of their saved ones, as on their profile)
    /// and copies the invite message with its one-time link.
    func catchUpMessage(contact id: String) {
        guard let contact = savedContact(id), let target = ContactInvite.messageTarget(contact) else { return }
        Task { [weak self] in
            guard let self else { return }
            var link = ContactInvite.demoLink
            if let live = guest.live {
                guard live.isSignedIn else { ContactLinkOpener.open(target.href); return }
                do { link = try await live.contactInviteLink(id) } catch {
                    notify(CoreErrors.message(error, fallback: L10n.Notifications.catchUpInviteFailed))
                    return
                }
            }
            _ = Pasteboard.copy(ContactInvite.copiedMessage(link: link))
            notify(L10n.Notifications.catchUpCopied)
            ContactLinkOpener.open(target.href)
        }
    }
}
