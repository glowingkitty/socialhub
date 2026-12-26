// Web counterparts: frontend/src/lib/components/MessageSchedule.tsx and MessageSchedule.css.
import SocialHubKit
import SwiftUI

struct SchedulePresentation: Identifiable {
    let id = UUID()
    var chat: String?
    var startsWithPicker: Bool
    var create: (@MainActor (Date) async throws -> Void)?
    var isPost: Bool { chat == nil }

    var listTitle: String { isPost ? L10n.Schedule.posts : L10n.Schedule.messages }
    var newTitle: String { isPost ? L10n.Schedule.newPost : L10n.Schedule.newMessage }
}

extension AppModel {
    func schedules(in chat: String?) async throws -> [ScheduledItem] {
        if let live = guest.live, guest.isLive {
            if let chat {
                try await live.refreshScheduledMessages()
                return live.scheduledMessages.filter { $0.chatId == chat }
            }
            return try await live.scheduledPosts()
        }
        return demoScheduledItems.filter { $0.chatId == chat }
    }

    func saveDemoSchedule(chat: String?, text: String, date: Date, replacing item: ScheduledItem? = nil, post: Post? = nil) {
        var row = ScheduledItem(id: item?.id ?? post?.id ?? UUID().uuidString.lowercased(), chatId: chat, due: date,
                                text: text, revision: (item?.revision ?? 0) + 1, replyTo: item?.replyTo)
        row.demoPost = post ?? item?.demoPost
        row.demoPost?.text = text
        row.demoPost?.createdAt = date
        demoScheduledItems.removeAll { $0.id == row.id }
        demoScheduledItems.append(row)
        persistDemoSchedules()
    }

    func updateSchedule(_ item: ScheduledItem, text: String, date: Date) async throws {
        if let live = guest.live, guest.isLive {
            if let chat = item.chatId {
                try await live.scheduleMessage(in: chat, text: text, due: date, item: item)
            } else {
                try await live.updateScheduledPost(item.id, text: text == item.text ? nil : text, due: date)
            }
        } else {
            saveDemoSchedule(chat: item.chatId, text: text, date: date, replacing: item)
        }
    }

    func cancelSchedule(_ item: ScheduledItem) async throws {
        if let live = guest.live, guest.isLive {
            if item.chatId == nil { try await live.cancelScheduledPost(item.id) }
            else { try await live.cancelScheduledMessage(item.id) }
        } else {
            if let post = item.demoPost { removeDemoPostMedia(post) }
            demoScheduledItems.removeAll { $0.id == item.id }
            persistDemoSchedules()
        }
    }

    var nextDemoPostSchedule: Date? {
        guard !guest.isLive else { return nil }
        return demoScheduledItems.filter { $0.demoPost != nil }.map(\.due).min()
    }

    func releaseDemoPostSchedules(now: Date = Date()) {
        guard !guest.isLive else { return }
        let ready = demoScheduledItems.filter { $0.demoPost != nil && $0.due <= now }
        guard !ready.isEmpty else { return }
        let ids = Set(ready.map(\.id))
        let existing = Set(state.posts.map(\.id))
        state.posts.insert(contentsOf: ready.compactMap(\.demoPost).filter { !existing.contains($0.id) }, at: 0)
        do {
            try repository.save(state)
            demoScheduledItems.removeAll { ids.contains($0.id) }
            persistDemoSchedules()
        } catch {
            state.posts.removeAll { ids.contains($0.id) && !existing.contains($0.id) }
        }
    }

    private func persistDemoSchedules() {
        if let data = try? JSONEncoder().encode(demoScheduledItems) {
            UserDefaults.standard.set(data, forKey: "socialhub.demo.schedules")
        }
    }
}

/// What the refined "Post later" sheet shows around the list: the line under the title and the button
/// that stays at the bottom, both only while the list shows.
struct RefinedScheduleHead {
    var title: String
    var note: String? = nil
    var footer: AnyView? = nil
}

struct SchedulePanel: View {
    private enum Mode { case list, create, edit }

    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let presentation: SchedulePresentation
    /// The post composer's "Schedule this post" panel above the list (PostScheduleSheet).
    let top: AnyView?
    /// Refined design only: draws the panel as a refined sheet.
    let head: RefinedScheduleHead?
    let close: () -> Void
    @State private var mode: Mode
    @State private var items: [ScheduledItem] = []
    @State private var editing: ScheduledItem?
    @State private var cancelling: ScheduledItem?
    @State private var date = Date().addingTimeInterval(3600)
    @State private var text = ""
    @State private var busy = false
    @State private var loading = true
    @State private var error: String?

    init(presentation: SchedulePresentation, top: AnyView? = nil, head: RefinedScheduleHead? = nil, close: @escaping () -> Void) {
        self.presentation = presentation
        self.top = top
        self.head = head
        self.close = close
        _mode = State(initialValue: presentation.startsWithPicker ? .create : .list)
    }

    private var title: String {
        switch mode {
        case .list: top != nil ? L10n.Schedule.sheetTitle : presentation.listTitle
        case .create: presentation.newTitle
        case .edit: L10n.Schedule.edit
        }
    }

    @ViewBuilder private var sheet: some View {
        if let head, RefinedDesign.isOn {
            let listing = mode == .list
            RefinedSheet(title: listing ? head.title : title, note: listing ? head.note : nil, art: .sky,
                         tint: .hex(0x7d4468), footer: listing ? head.footer : nil, closeDisabled: busy,
                         closeIdentifier: "schedule-close", close: close) {
                VStack(alignment: .leading, spacing: 12) { content }
            }
        } else {
            BottomSheet(title: title, closeDisabled: busy,
                        closeIdentifier: "schedule-close", titleIdentifier: "schedule-title", close: close) {
                VStack(alignment: .leading, spacing: 12) { content }
            }
        }
    }

    var body: some View {
        sheet
        .accessibilityIdentifier("composer-schedule")
        .task {
            do { try await load() }
            catch { self.error = L10n.Schedule.saveError }
            loading = false
        }
    }

    @ViewBuilder private var content: some View {
        if mode == .list { scheduleList } else { picker }
        if let error {
            Text(error).font(.lexend(14)).foregroundStyle(theme.ink)
                .accessibilityIdentifier("schedule-error")
        }
    }

    private var scheduleList: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let top {
                top
                Text(L10n.Schedule.upcoming).font(.lexend(15, .semibold))
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("schedule-upcoming")
            }
            if loading && items.isEmpty {
                ProgressView()
            } else if items.isEmpty {
                Text(presentation.isPost ? L10n.Schedule.emptyPosts : L10n.Schedule.emptyMessages)
                    .font(.lexend(15))
                    .accessibilityIdentifier("schedule-empty")
            } else {
                ViewThatFits(in: .vertical) {
                    rows
                    ScrollView { rows }
                }
                .frame(maxHeight: 360)
            }
            ViewThatFits(in: .horizontal) {
                HStack { listActions }
                VStack(alignment: .leading) { listActions }
            }
        }
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(items) { item in
                VStack(alignment: .leading, spacing: 6) {
                    if let text = item.text, !text.isEmpty {
                        Text(text).font(.lexend(15)).fixedSize(horizontal: false, vertical: true)
                    }
                    Text(L10nFormat.date(item.due, template: "yMMMdjjmm"))
                        .font(.lexend(14)).foregroundStyle(theme.muted)
                    if let label = statusLabel(item.status) {
                        Text(label).font(.lexend(13)).foregroundStyle(theme.muted)
                    }
                    if item.status == .scheduled || item.status == .waitingForSender || (presentation.isPost && item.status == .failed) {
                        ViewThatFits(in: .horizontal) {
                            HStack { rowActions(item) }
                            VStack(alignment: .leading) { rowActions(item) }
                        }
                    }
                    Divider()
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("scheduled-item-\(item.id)")
            }
        }
    }

    @ViewBuilder private var listActions: some View {
        if presentation.create != nil {
            ChatDialogButton(title: presentation.newTitle, kind: .primary, identifier: "schedule-new") {
                error = nil
                mode = .create
            }
        }
    }

    @ViewBuilder private func rowActions(_ item: ScheduledItem) -> some View {
        if cancelling?.id == item.id {
            ChatDialogButton(title: L10n.Schedule.keep, identifier: "schedule-keep") { cancelling = nil }
            ChatDialogButton(title: L10n.Schedule.confirmCancel, identifier: "schedule-confirm-cancel") {
                run(fallback: L10n.Schedule.cancelError) {
                    try await model.cancelSchedule(item)
                    cancelling = nil
                    try await load()
                }
            }
        } else {
            if item.status != .failed {
                ChatDialogButton(title: L10n.Schedule.edit, identifier: "schedule-edit") {
                    editing = item
                    text = item.text ?? ""
                    date = item.due > Date() ? item.due : Date().addingTimeInterval(3600)
                    error = nil
                    mode = .edit
                }
                .disabled(item.text == nil)
            }
            ChatDialogButton(title: L10n.Schedule.cancel, identifier: "schedule-cancel") {
                cancelling = item
                error = nil
            }
        }
    }

    private var picker: some View {
        VStack(alignment: .leading, spacing: 10) {
            if mode == .edit {
                let label = presentation.isPost ? L10n.Schedule.postText : L10n.Schedule.message
                Text(label).font(.lexend(14, .semibold))
                TextField(label, text: $text, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.lexend(15))
                    .lineLimit(2...5)
                    .padding(9)
                    .background(RoundedRectangle(cornerRadius: 8).strokeBorder(theme.line))
                    .accessibilityIdentifier("schedule-text")
            }
            Text(L10n.Schedule.dateTime).font(.lexend(14, .semibold))
            let now = Date()
            DatePicker(L10n.Schedule.dateTime, selection: $date,
                       in: now...now.addingTimeInterval(ScheduledItem.maxAdvance),
                       displayedComponents: [.date, .hourAndMinute])
                .labelsHidden()
                .accessibilityIdentifier("schedule-date")
            ViewThatFits(in: .horizontal) {
                HStack { pickerActions }
                VStack(alignment: .leading) { pickerActions }
            }
        }
    }

    @ViewBuilder private var pickerActions: some View {
        ChatDialogButton(title: presentation.listTitle, identifier: "schedule-list") {
            error = nil
            mode = .list
        }
        .disabled(busy)
        ChatDialogButton(title: mode == .edit ? L10n.Common.save : L10n.Schedule.action,
                         kind: .primary, identifier: "schedule-save") {
            guard ScheduledItem.accepts(date, now: Date()) else { error = L10n.Schedule.dateRange; return }
            run(fallback: L10n.Schedule.saveError) {
                if mode == .create { try await presentation.create?(date) }
                else if let editing {
                    try await model.updateSchedule(editing, text: text.trimmingCharacters(in: .whitespacesAndNewlines), date: date)
                }
                try await load()
                mode = .list
            }
        }
        .disabled(busy || (mode == .edit && !presentation.isPost && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
    }

    private func statusLabel(_ status: ScheduledItem.Status) -> String? {
        switch status {
        case .waitingForSender: L10n.Schedule.waiting
        case .sentLate: L10n.Schedule.late
        case .failed: presentation.isPost ? L10n.Schedule.postNotApproved : L10n.Schedule.failed
        default: nil
        }
    }

    private func load() async throws {
        items = try await model.schedules(in: presentation.chat)
            .filter { $0.status != .sent }
            .sorted { $0.due < $1.due }
    }

    private func run(fallback: String, _ action: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true
        error = nil
        Task { @MainActor in
            defer { busy = false }
            do { try await action() }
            catch {
                let code = CoreErrors.code(error)
                switch code {
                case "scheduled_day_full": self.error = L10n.Schedule.dayFullError
                case "scheduled_too_fast": self.error = L10n.Schedule.tooFast
                case "scheduled_waiting_full": self.error = L10n.Schedule.waitingFull
                case "scheduled_message_limit", "scheduled_post_limit": self.error = L10n.Schedule.rateLimited
                case "scheduled_post_has_buffer_jobs": self.error = L10n.Schedule.bufferManage
                case "scheduled_post_not_approved": self.error = L10n.Schedule.postNotApproved
                default: self.error = fallback
                }
            }
        }
    }
}

struct ScheduleClock: View {
    @Environment(\.theme) private var theme
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "clock")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(theme.ink)
                .frame(width: 34, height: 36)
                .background(Circle().fill(theme.surfaceSoft))
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(label)
        .accessibilityIdentifier("schedule-clock")
    }
}
