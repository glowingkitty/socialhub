// "Your scheduled post" (owner, 23 Dec 2026). Web counterparts: frontend/src/lib/scheduled-posts.ts,
// components/ScheduledOwnPosts.tsx and ScheduledOwnPosts.css.
//
// Directly under the composer and above "Your latest post", and at the top of the Posts tab of
// your own profile (only you see it): only the next scheduled post, in the same compact card as
// the latest post, with a clock and "Today at 19:30" instead of age and place. "Show all (n)"
// lists all, soonest first. A card opens the post as it will look (PostCard, photos included)
// with Edit, Change time, Post now and Delete. Nothing scheduled: no section. Once published it
// moves to "Your latest post".
import SwiftUI
import SocialHubKit

/// One scheduled post with the post itself when it could be opened (for the photo and the card).
struct ScheduledOwnItem: Identifiable, Equatable {
    var item: ScheduledItem
    var post: Post?
    var id: String { item.id }
    var text: String { item.text ?? post?.text ?? "" }
}

extension AppModel {
    /// Your waiting posts, soonest first: the live account's (each opened with `post_get`) or
    /// this device's demo ones.
    func ownScheduledPosts(now: Date = Date()) async throws -> [ScheduledOwnItem] {
        if let live = guest.live, guest.isLive {
            let items = ScheduledPosts.upcoming(try await live.scheduledPosts(), now: now)
            var result: [ScheduledOwnItem] = []
            for item in items {
                let post = try? await live.referencedPost(item.id)
                result.append(ScheduledOwnItem(item: item, post: post))
            }
            return result
        }
        return ScheduledPosts.upcoming(demoScheduledItems, now: now).map { ScheduledOwnItem(item: $0, post: $0.demoPost) }
    }

    /// "Post now": published at once (its Buffer accounts get it now too). Demo: due in a second,
    /// released by the Posts screen's schedule task (web `postScheduledNow`).
    func publishScheduledNow(_ item: ScheduledItem) async throws {
        if let live = guest.live, guest.isLive {
            try await live.publishScheduledNow(item.id)
        } else {
            saveDemoSchedule(chat: nil, text: item.text ?? "", date: Date().addingTimeInterval(1), replacing: item)
        }
    }
}

struct ScheduledOwnPosts: View {
    @Environment(AppModel.self) private var model
    @Environment(\.shellMetrics) private var metrics
    @Environment(\.theme) private var theme
    @State private var items: [ScheduledOwnItem] = []
    @State private var showAll = false
    @State private var opened: ScheduledOwnItem?
    @State private var reload = 0
    /// Space under the section when it shows.
    var gap: CGFloat = 0
    /// The parent stack's spacing, taken back while nothing is scheduled (the section is empty
    /// but still in the stack, to keep watching for new scheduled posts).
    var collapse: CGFloat = 0

    /// Changes whenever something may have been scheduled, moved, posted or cancelled.
    private var refreshKey: String {
        let demo = model.demoScheduledItems.map { "\($0.id):\($0.revision):\($0.due.timeIntervalSince1970)" }.joined(separator: ",")
        return [demo, model.publishedPostID ?? "", model.guest.live?.posts?.first?.id ?? "",
                model.schedulePanel == nil ? "closed" : "open", String(reload)].joined(separator: "|")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let first = items.first {
                HStack(alignment: .firstTextBaseline) {
                    GroupHeadingView(heading: ListHeading(title: L10n.Schedule.yourScheduledPost))
                    Spacer(minLength: 12)
                    if items.count > 1 {
                        Button(L10n.Schedule.showAll(count: items.count)) { showAll = true }
                            .font(.lexend(14, .semibold))
                            .foregroundStyle(theme.ink)
                            .frame(minHeight: 44)
                            .accessibilityIdentifier("scheduled-own-all")
                    }
                }
                .padding(.top, 6)
                .padding(.bottom, metrics.wide ? 24 : 18)
                .accessibilityIdentifier("scheduled-own-heading")
                ScheduledOwnRow(entry: first) { opened = first }
            }
        }
        .padding(.bottom, items.isEmpty ? -collapse : gap)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("scheduled-own-post")
        .task(id: refreshKey) {
            await load()
            // When the next one goes out it moves to "Your latest post": look again then.
            while !Task.isCancelled, let next = items.first?.item.due {
                let wait = max(1, next.timeIntervalSinceNow + 1.5)
                try? await Task.sleep(for: .seconds(min(wait, 3600)))
                if Task.isCancelled { break }
                await load()
            }
        }
        .postViewerPresentation(isPresented: Binding(get: { showAll && opened == nil && items.count > 1 }, set: { if !$0 { showAll = false } })) {
            BottomSheet(title: L10n.Schedule.allScheduled, closeLabel: L10n.Schedule.closeScheduled,
                        identifier: "scheduled-own-list", close: { showAll = false }) {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(items) { entry in
                        ScheduledOwnRow(entry: entry) { opened = entry }
                    }
                }
            }
            .environment(model)
            .environment(\.theme, theme)
            .presentationBackground(.clear)
        }
        .postViewerPresentation(item: $opened) { entry in
            ScheduledOwnDetail(entry: entry, others: items.filter { $0.id != entry.id }, done: {
                opened = nil
                reload += 1
            }, changed: { reload += 1 })
            .environment(model)
            .environment(\.theme, theme)
            .presentationBackground(.clear)
        }
    }

    private func load() async {
        guard let next = try? await model.ownScheduledPosts() else { return }
        if next != items { items = next }
        if items.count < 2 { showAll = false }
    }
}

/// The compact card: the same look as "Your latest post" (LatestOwnRow), with a clock and the time.
struct ScheduledOwnRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let entry: ScheduledOwnItem
    let open: () -> Void

    var body: some View {
        let author = model.person(entry.post?.authorId ?? "me")
        let media = entry.post.map(LatestOwnPosts.hasMedia) ?? false
        let text = entry.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && media ? L10n.Posts.latestPhoto : entry.text
        let when = ScheduledPosts.when(entry.item.due, now: Date())
        Button(action: open) {
            HStack(spacing: 10) {
                Avatar(path: author?.avatar, size: LatestOwnRow.avatar, id: author?.id, name: author?.name)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) {
                    Text(text)
                        .font(.lexend(14, .medium))
                        .foregroundStyle(theme.ink)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .accessibilityIdentifier("scheduled-own-text")
                    HStack(spacing: 4) {
                        Image(systemName: "clock").font(.system(size: 10, weight: .semibold)).accessibilityHidden(true)
                        Text(when).lineLimit(1)
                    }
                    .font(.lexend(11))
                    .foregroundStyle(theme.muted)
                    .accessibilityIdentifier("scheduled-own-when")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if media, let post = entry.post, let first = post.attachments?.first {
                    LocalPostImage(attachment: first, part: .thumb)
                        .frame(width: LatestOwnRow.avatar, height: LatestOwnRow.avatar)
                        .background(theme.surfaceSoft)
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .accessibilityHidden(true)
                        .accessibilityIdentifier("scheduled-own-thumb")
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .frame(minHeight: LatestOwnRow.avatar + 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
        .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
        .accessibilityLabel(L10n.Schedule.a11yOpenScheduled(when: when, text: text))
        .accessibilityIdentifier("scheduled-own-row")
    }
}

/// The post as it will look, with Edit, Change time, Post now and Delete.
struct ScheduledOwnDetail: View {
    private enum Mode { case view, edit, time, delete }
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let entry: ScheduledOwnItem
    let others: [ScheduledOwnItem]
    let done: () -> Void
    let changed: () -> Void
    @State private var mode: Mode = .view
    @State private var text: String
    @State private var busy = false
    @State private var error = ""

    init(entry: ScheduledOwnItem, others: [ScheduledOwnItem], done: @escaping () -> Void, changed: @escaping () -> Void) {
        self.entry = entry
        self.others = others
        self.done = done
        self.changed = changed
        _text = State(initialValue: entry.text)
    }

    var body: some View {
        BottomSheet(title: L10n.Schedule.scheduledPost, closeDisabled: busy, closeLabel: L10n.Schedule.closeScheduled,
                    identifier: "scheduled-detail", close: done) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 5) {
                    Image(systemName: "clock").accessibilityHidden(true)
                    Text(ScheduledPosts.when(entry.item.due, now: Date()))
                }
                .font(.lexend(14, .semibold))
                .foregroundStyle(theme.muted)
                .accessibilityIdentifier("scheduled-detail-when")
                if let post = entry.post {
                    PostCard(post: shown(post))
                        .allowsHitTesting(false)
                        .accessibilityIdentifier("scheduled-detail-post")
                } else {
                    Text(entry.text).font(.lexend(15)).foregroundStyle(theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("scheduled-detail-text")
                }
                switch mode {
                case .view: actions
                case .edit: editor
                case .time:
                    PostScheduleTime(at: entry.item.due, bufferNames: [],
                                     nearby: others.map { NearbyPost(id: $0.id, at: $0.item.due, text: $0.text) },
                                     own: entry.id, setLabel: L10n.Schedule.saveTime) { at in
                        run(close: false) { try await model.updateSchedule(entry.item, text: entry.text, date: at) }
                    }
                case .delete: confirmDelete
                }
                if !error.isEmpty {
                    Text(error).font(.lexend(13.6)).foregroundStyle(theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("scheduled-detail-error")
                }
            }
        }
    }

    /// The card shows the edited text while editing.
    private func shown(_ post: Post) -> Post {
        var copy = post
        if mode == .edit { copy.text = text }
        return copy
    }

    private var actions: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { actionButtons }
            VStack(alignment: .leading, spacing: 8) { actionButtons }
        }
    }

    @ViewBuilder private var actionButtons: some View {
        ChatDialogButton(title: L10n.Schedule.editPost, identifier: "scheduled-detail-edit") { mode = .edit }
        ChatDialogButton(title: L10n.Schedule.changeTimeButton, identifier: "scheduled-detail-time") { mode = .time }
        ChatDialogButton(title: L10n.Schedule.postNow, kind: .primary, identifier: "scheduled-detail-post-now") {
            run(close: true) { try await model.publishScheduledNow(entry.item) }
        }
        ChatDialogButton(title: L10n.Schedule.deleteScheduled, kind: .danger, identifier: "scheduled-detail-delete") { mode = .delete }
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField(L10n.Schedule.editText, text: $text, axis: .vertical)
                .font(.lexend(15))
                .lineLimit(3...8)
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(theme.surface))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
                .accessibilityIdentifier("scheduled-detail-text-field")
            HStack(spacing: 8) {
                ChatDialogButton(title: L10n.Common.cancel, identifier: "scheduled-detail-edit-cancel") {
                    text = entry.text
                    mode = .view
                }
                ChatDialogButton(title: L10n.Schedule.saveText, kind: .primary, identifier: "scheduled-detail-edit-save") {
                    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else { return }
                    run(close: false) { try await model.updateSchedule(entry.item, text: trimmed, date: entry.item.due) }
                }
            }
        }
    }

    private var confirmDelete: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.Schedule.deleteConfirm).font(.lexend(14)).foregroundStyle(theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                ChatDialogButton(title: L10n.Common.cancel, identifier: "scheduled-detail-delete-cancel") { mode = .view }
                ChatDialogButton(title: L10n.Schedule.deleteScheduled, kind: .danger, identifier: "scheduled-detail-delete-confirm") {
                    run(close: true) { try await model.cancelSchedule(entry.item) }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("scheduled-detail-delete-confirm-box")
    }

    private func run(close: Bool, _ action: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true
        error = ""
        Task { @MainActor in
            defer { busy = false }
            do {
                try await action()
                changed()
                if close { done() } else { mode = .view }
            } catch {
                self.error = CoreErrors.message(error, fallback: L10n.Schedule.saveError)
            }
        }
    }
}
