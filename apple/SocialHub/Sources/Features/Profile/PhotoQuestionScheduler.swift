// Routine photo questions (SocialHubKit PhotoQuestions.swift): loads the questions the server
// offered (after its content-free wake push, and with the catch-up planning), words the first one
// from this device's own contacts and books it as a local notification with the photo attached,
// at a daytime moment within the catch-up cap. A tap opens the sheet; Yes / No / Not sure answer
// from the notification. One device books (the catch-up lease). The same question is never
// notified twice on this device.
//
// Web counterpart: frontend/src/lib/components/PhotoQuestionCard.tsx (an in-app card in Chats).
import Foundation
import SocialHubKit
import UserNotifications

@MainActor
@Observable
final class PhotoQuestionScheduler {
    static let shared = PhotoQuestionScheduler()

    struct Presented: Identifiable, Equatable {
        var id: String { check }
        let person: String
        let check: String
        let context: PhotoQuestions.Context
        let photo: String?
    }

    /// The question sheet over the app (a notification tap).
    var presented: Presented?
    @ObservationIgnored private var offered: [PhotoQuestions.Offered] = []
    @ObservationIgnored private var lastLoad = Date.distantPast
    @ObservationIgnored private weak var model: AppModel?
    /// A tap before the app's model was ready (a launch from the notification).
    @ObservationIgnored private var pendingOpen: (person: String, check: String)?

    private struct Booked: Codable, Equatable { var check: String; var person: String; var date: Date }
    // Who you were asked about is private: sealed private prefs (Core/SecureStore, kit PrivateFiles).
    private static let bookedKey = "socialhub-photo-question-booked"
    private static let notifiedKey = "socialhub-photo-question-notified"

    private var booked: Booked? {
        get { PrivatePrefs.shared.data(forKey: Self.bookedKey).flatMap { try? JSONDecoder().decode(Booked.self, from: $0) } }
        set { PrivatePrefs.shared.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: Self.bookedKey) }
    }
    private var notified: [String] {
        get { PrivatePrefs.shared.stringArray(forKey: Self.notifiedKey) ?? [] }
        set { PrivatePrefs.shared.set(Array(newValue.suffix(100)), forKey: Self.notifiedKey) }
    }

    /// The wake push: load again at the next planning run.
    func wake() {
        lastLoad = .distantPast
        Task { await CatchUpScheduler.shared.run(force: true) }
    }

    /// Called from the catch-up planning (CatchUpScheduler.run). Returns the marks to note in the
    /// catch-up state (a booked question counts toward the week's cap at its time).
    func run(model: AppModel, isBooker: Bool, permitted: Bool, state: CatchUp.State, busy: [Date], now: Date,
             calendar: Calendar = .current) async -> [(key: String, date: Date)] {
        self.model = model
        if let tap = pendingOpen { pendingOpen = nil; open(person: tap.person, check: tap.check) }
        let center = UNUserNotificationCenter.current()
        guard let live = model.guest.live, live.isSignedIn else {
            if booked != nil { center.removePendingNotificationRequests(withIdentifiers: [PhotoQuestions.notificationId]); booked = nil }
            return []
        }
        if now.timeIntervalSince(lastLoad) > 15 * 60, let fresh = try? await live.photoQuestions() {
            offered = fresh
            lastLoad = now
        }
        // Answered elsewhere (another device, the profile): its pending notification goes.
        if let current = booked, !offered.contains(where: { $0.check == current.check }) {
            center.removePendingNotificationRequests(withIdentifiers: [PhotoQuestions.notificationId])
            booked = nil
        }
        guard isBooker, permitted else { return [] }
        if let current = booked, current.date > now { return [] }
        let seen = Set(notified)
        guard let pick = offered.first(where: { !seen.contains($0.check) && model.person(LiveMirror.personPrefix + $0.person) != nil }),
              let person = model.person(LiveMirror.personPrefix + pick.person),
              let date = PhotoQuestions.slot(pick.person, after: now, state: state, busy: busy, calendar: calendar)
        else { return [] }
        let context = PhotoQuestions.Context(person: person, contacts: model.state.contacts)
        do {
            try await center.add(PhotoQuestions.request(pick, context: context, at: date, photo: nil))
        } catch { return [] }
        booked = Booked(check: pick.check, person: pick.person, date: date)
        notified = notified + [pick.check]
        return [(PhotoQuestions.markKey(pick.person), date)]
    }

    // No photo in the notification: the system would keep a clear copy of someone's private
    // picture in its own notification store (AGENTS.md "Private data at rest"). The sheet the
    // notification opens shows it from the sealed image store.

    // MARK: Taps and answers

    /// A notification tap (open the sheet) or one of its buttons (answer at once).
    func handle(action: String, person: String, check: String, model: AppModel?) {
        if let model { self.model = model }
        if let answer = PhotoQuestions.Answer(actionId: action) {
            Task { try? await self.answer(person: person, check: check, answer) }
            return
        }
        guard action != UNNotificationDismissActionIdentifier else { return }
        open(person: person, check: check)
    }

    func open(person: String, check: String) {
        guard let model else { pendingOpen = (person, check); return }
        let found = model.person(LiveMirror.personPrefix + person)
        presented = Presented(person: person, check: check,
                              context: PhotoQuestions.Context(person: found, contacts: model.state.contacts),
                              photo: found?.avatar)
    }

    func answer(person: String, check: String, _ answer: PhotoQuestions.Answer) async throws {
        guard let live = model?.guest.live else { throw CoreError("401: signed_out") }
        try await live.answerPhotoQuestion(person: person, check: check, answer: answer)
        offered.removeAll { $0.check == check }
        if booked?.check == check {
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [PhotoQuestions.notificationId])
            booked = nil
        }
    }
}
