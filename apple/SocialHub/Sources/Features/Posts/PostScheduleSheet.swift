// The one schedule sheet of the post composer (docs/specs/posting.md "Scheduling"): opened by the
// clock button, by press-and-hold on Post and by "Scheduled posts" in the + menu. On top
// "Schedule this post" with date and time, below it "Upcoming" with the scheduled posts (edit,
// cancel). Setting a time doesn't post yet: the time shows as a card above Post, which becomes
// "Schedule". With an empty draft only the list shows.
//
// Web counterparts: frontend/src/lib/components/PostScheduleSheet.tsx, PostScheduleSheet.css.
import SwiftUI
import SocialHubKit

struct PostScheduleSheet: View {
    /// A draft to schedule: date and time above the list. Without: only the list.
    let canSchedule: Bool
    /// The time chosen earlier for this draft, if any.
    let at: Date?
    /// The Buffer accounts this post also goes to; Buffer is scheduled for the same time.
    let bufferNames: [String]
    let onSetTime: (Date) -> Void
    let close: () -> Void
    /// Your own posts: scheduled, and published today (compared on this device).
    var nearby: [NearbyPost] = []
    /// The post being moved: it never collides with itself.
    var own: String? = nil
    var audience: String? = nil
    var channels: [String] = []
    var dayLimit: Int? = nil
    var openPost: (String) -> Void = { _ in }

    var body: some View {
        SchedulePanel(presentation: SchedulePresentation(chat: nil, startsWithPicker: false, create: nil),
                      top: canSchedule ? AnyView(PostScheduleTime(at: at, bufferNames: bufferNames, nearby: nearby, own: own,
                                                                  audience: audience, channels: channels, dayLimit: dayLimit,
                                                                  openPost: openPost, onSetTime: { date in
                          onSetTime(date)
                          close()
                      })) : nil,
                      close: close)
    }
}

/// "Schedule this post": date and time, the Buffer note and "Set time".
struct PostScheduleTime: View {
    @Environment(\.theme) private var theme
    let at: Date?
    let bufferNames: [String]
    var nearby: [NearbyPost] = []
    var own: String? = nil
    var audience: String? = nil
    var channels: [String] = []
    var dayLimit: Int? = nil
    var openPost: (String) -> Void = { _ in }
    /// The button's title: "Set time" in the composer, "Save time" for a scheduled post.
    var setLabel: String = L10n.Schedule.setTime
    let onSetTime: (Date) -> Void
    @State private var date: Date
    @State private var error = ""

    init(at: Date?, bufferNames: [String], nearby: [NearbyPost] = [], own: String? = nil, audience: String? = nil,
         channels: [String] = [], dayLimit: Int? = nil, openPost: @escaping (String) -> Void = { _ in },
         setLabel: String = L10n.Schedule.setTime, onSetTime: @escaping (Date) -> Void) {
        self.setLabel = setLabel
        self.at = at
        self.bufferNames = bufferNames
        self.nearby = nearby
        self.own = own
        self.audience = audience
        self.channels = channels
        self.dayLimit = dayLimit
        self.openPost = openPost
        self.onSetTime = onSetTime
        _date = State(initialValue: at ?? PostSchedule.defaultTime(now: Date()))
    }

    var body: some View {
        let now = Date()
        VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { fields(now) }
                VStack(alignment: .leading, spacing: 8) { fields(now) }
            }
            if PostSchedule.dayFull(at: date, posts: nearby, limit: dayLimit, excluding: own) {
                Text(L10n.Schedule.dayFull(limit: String(dayLimit ?? 0)))
                    .font(.lexend(13, .semibold)).foregroundStyle(theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("post-schedule-day-full")
            }
            if let hit = PostSchedule.collision(at: date, posts: nearby, now: now, excluding: own) {
                ScheduleCollisionNote(hit: hit, audience: audience, channels: channels, openPost: openPost) { date = $0 }
            }
            if !bufferNames.isEmpty {
                Text(L10n.Schedule.bufferSameTime(names: bufferNames.joined(separator: ", ")))
                    .font(.lexend(13)).foregroundStyle(theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("post-schedule-buffer")
            }
            if !error.isEmpty {
                Text(error).font(.lexend(13.6)).foregroundStyle(theme.ink)
                    .accessibilityAddTraits(.updatesFrequently)
                    .accessibilityIdentifier("post-schedule-error")
            }
            ChatDialogButton(title: setLabel, kind: .primary, identifier: "post-schedule-set") {
                guard let chosen = PostSchedule.usable(date, now: Date()) else {
                    error = L10n.Schedule.dateRange
                    return
                }
                onSetTime(chosen)
            }
        }
        .padding(.bottom, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("post-schedule-time")
    }

    @ViewBuilder private func fields(_ now: Date) -> some View {
        let range = now...now.addingTimeInterval(ScheduledItem.maxAdvance)
        VStack(alignment: .leading, spacing: 4) {
            Text(L10n.Schedule.date).font(.lexend(13, .semibold)).foregroundStyle(theme.muted)
            DatePicker(L10n.Schedule.date, selection: $date, in: range, displayedComponents: .date)
                .labelsHidden()
                .accessibilityIdentifier("post-schedule-date")
        }
        VStack(alignment: .leading, spacing: 4) {
            Text(L10n.Schedule.time).font(.lexend(13, .semibold)).foregroundStyle(theme.muted)
            DatePicker(L10n.Schedule.time, selection: $date, displayedComponents: .hourAndMinute)
                .labelsHidden()
                .accessibilityIdentifier("post-schedule-clock")
        }
        .onChange(of: date) { _, _ in error = "" }
    }
}

/// Another of your own posts within two hours: which one, and the next free time. It only informs.
struct ScheduleCollisionNote: View {
    @Environment(\.theme) private var theme
    @Environment(\.refinedField) private var field
    let hit: ScheduleCollision
    var audience: String? = nil
    var channels: [String] = []
    let openPost: (String) -> Void
    let use: (Date) -> Void

    /// Where the other post goes, when that differs from this one.
    private func elsewhere(_ other: NearbyPost) -> String? {
        if let theirs = other.audience, let mine = audience, theirs != mine {
            return theirs == "public" ? L10n.Schedule.collisionPublic : theirs == "close" ? L10n.Schedule.collisionClose : L10n.Schedule.collisionMet
        }
        if let theirs = other.channels, Set(theirs) != Set(channels) { return L10n.Schedule.collisionChannels }
        return nil
    }

    var body: some View {
        let meta = [hit.closest.at.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute()),
                    hit.others > 0 ? L10n.Schedule.collisionMore(count: hit.others) : nil,
                    elsewhere(hit.closest)].compactMap { $0 }.joined(separator: " · ")
        VStack(alignment: .leading, spacing: 6) {
            Button { openPost(hit.closest.id) } label: {
                HStack(spacing: 10) {
                    if let thumb = hit.closest.thumbnail {
                        AsyncImage(url: thumb) { $0.resizable().scaledToFill() } placeholder: { theme.muted.opacity(0.2) }
                            .frame(width: 36, height: 36).clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(hit.sameMinute ? L10n.Schedule.collisionSame : L10n.Schedule.collisionNear(minutes: hit.apartMinutes))
                            .font(.lexend(13.6, .semibold)).foregroundStyle(theme.ink)
                        Text(hit.closest.text).font(.lexend(13.6)).foregroundStyle(theme.ink).lineLimit(1)
                        Text(meta).font(.lexend(12)).foregroundStyle(theme.muted)
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.Schedule.collisionOpen(text: hit.closest.text))
            .accessibilityIdentifier("post-schedule-collision-post")
            if let free = hit.suggestion {
                Button(L10n.Schedule.collisionUse(time: free.formatted(date: .omitted, time: .shortened))) { use(free) }
                    .font(.lexend(13.6, .semibold))
                    .accessibilityIdentifier("post-schedule-collision-use")
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(field ?? Color.orange.opacity(0.14)))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.orange, lineWidth: hit.sameMinute ? 1.5 : 0))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(hit.sameMinute ? "post-schedule-collision-same" : "post-schedule-collision-near")
    }
}
