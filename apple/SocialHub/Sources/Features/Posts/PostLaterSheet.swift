// "Post later" in the refined design: Tonight, Tomorrow or a time of your own, then what is waiting.
// Setting a time doesn't post yet: the box shows it as a line and Post reads "Schedule".
//
// Web counterpart: frontend/src/lib/components/PostScheduleSheet.tsx (refined).
import SwiftUI
import SocialHubKit

struct PostLaterSheet: View {
    @Environment(AppModel.self) private var model
    /// A draft to schedule. Without: only the list.
    let canSchedule: Bool
    /// The Buffer accounts this post also goes to; Buffer is scheduled for the same time.
    let bufferNames: [String]
    var audience: String? = nil
    var dayLimit: Int? = nil
    let openPost: (String) -> Void
    let onSetTime: (Date) -> Void
    let close: () -> Void

    private let suggested: (tonight: Date?, tomorrow: Date)
    @State private var date: Date
    /// The date and time fields: after "Pick a time", or when the time is no suggestion.
    @State private var picking: Bool
    @State private var error = ""
    @State private var nearby: [NearbyPost] = []

    init(canSchedule: Bool, at: Date?, bufferNames: [String], audience: String? = nil, dayLimit: Int? = nil,
         openPost: @escaping (String) -> Void, onSetTime: @escaping (Date) -> Void, close: @escaping () -> Void) {
        self.canSchedule = canSchedule
        self.bufferNames = bufferNames
        self.audience = audience
        self.dayLimit = dayLimit
        self.openPost = openPost
        self.onSetTime = onSetTime
        self.close = close
        let times = PostSchedule.suggested(now: Date())
        suggested = times
        _date = State(initialValue: at ?? times.tonight ?? times.tomorrow)
        _picking = State(initialValue: at.map { $0 != times.tonight && $0 != times.tomorrow } ?? false)
    }

    private var tonight: Bool { !picking && date == suggested.tonight }
    private var tomorrow: Bool { !picking && date == suggested.tomorrow }

    private var note: String? {
        guard canSchedule else { return nil }
        let time = date.formatted(date: .omitted, time: .shortened)
        if tonight { return L10n.Schedule.tonightAt(time: time) }
        if tomorrow { return L10n.Schedule.tomorrowAt(time: time) }
        return PostBoxCopy.time(date)
    }

    var body: some View {
        SchedulePanel(presentation: SchedulePresentation(chat: nil, startsWithPicker: false, create: nil),
                      top: canSchedule ? AnyView(top) : nil, head: head, close: close)
            .task { nearby = await model.ownPostsNearby() }
    }

    private var head: RefinedScheduleHead {
        let button = RefinedMainButton(title: L10n.Schedule.setTime, icon: .clock, identifier: "post-schedule-set", action: confirm)
        return RefinedScheduleHead(title: canSchedule ? L10n.Schedule.postLater : L10n.Schedule.posts,
                                   note: note, footer: canSchedule ? AnyView(button) : nil)
    }

    private var top: some View {
        VStack(alignment: .leading, spacing: 14) {
            PostBoxChoices(label: L10n.Schedule.postLater, choices: choices)
            if !tonight && !tomorrow { fields }
            if PostSchedule.dayFull(at: date, posts: nearby, limit: dayLimit) {
                line(L10n.Schedule.dayFull(limit: String(dayLimit ?? 0)), id: "post-schedule-day-full")
            }
            if let hit = PostSchedule.collision(at: date, posts: nearby, now: Date()) {
                ScheduleCollisionNote(hit: hit, audience: audience, openPost: openPost, use: choose)
            }
            if !bufferNames.isEmpty {
                line(L10n.Schedule.bufferSameTime(names: bufferNames.joined(separator: ", ")), id: "post-schedule-buffer")
            }
            if !error.isEmpty { line(error, id: "post-schedule-error") }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("post-schedule-time")
    }

    private var choices: [PostBoxChoice] {
        var list: [PostBoxChoice] = []
        if let time = suggested.tonight {
            list.append(PostBoxChoice(id: "tonight", icon: .lucide(.sunset), label: L10n.Schedule.tonight, on: tonight) { choose(time) })
        }
        list.append(PostBoxChoice(id: "tomorrow", icon: .lucide(.sunrise), label: L10n.Schedule.tomorrow, on: tomorrow) { choose(suggested.tomorrow) })
        list.append(PostBoxChoice(id: "pick", icon: .lucide(.calendarClock), label: L10n.Schedule.pickTime, on: !tonight && !tomorrow) { picking = true })
        return list
    }

    private var fields: some View {
        let now = Date()
        let range = now...now.addingTimeInterval(ScheduledItem.maxAdvance)
        return HStack(spacing: 12) {
            DatePicker(L10n.Schedule.date, selection: $date, in: range, displayedComponents: .date)
                .labelsHidden()
                .accessibilityIdentifier("post-schedule-date")
            DatePicker(L10n.Schedule.time, selection: $date, displayedComponents: .hourAndMinute)
                .labelsHidden()
                .accessibilityIdentifier("post-schedule-clock")
        }
        .frame(maxWidth: .infinity)
    }

    private func line(_ text: String, id: String) -> some View {
        Text(text).font(RefinedText.small)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
            .accessibilityIdentifier(id)
    }

    private func choose(_ time: Date) {
        error = ""
        date = time
        picking = time != suggested.tonight && time != suggested.tomorrow
    }

    private func confirm() {
        guard let time = PostSchedule.usable(date, now: Date()) else {
            error = L10n.Schedule.dateRange
            return
        }
        onSetTime(time)
        close()
    }
}

extension AppModel {
    /// Your own posts a new one could come too close to: the waiting ones and today's on this device.
    func ownPostsNearby(now: Date = Date()) async -> [NearbyPost] {
        let waiting = ((try? await schedules(in: nil)) ?? []).filter { $0.status != .sent }
        var list = waiting.map { NearbyPost(id: $0.id, at: $0.due, text: $0.text ?? "") }
        let known = Set(list.map(\.id))
        for post in state.posts where post.authorId == state.me.id && !known.contains(post.id) {
            guard let at = post.createdAt, now.timeIntervalSince(at) < 86_400 else { continue }
            list.append(NearbyPost(id: post.id, at: at, text: post.text, audience: post.audience))
        }
        return list
    }
}
