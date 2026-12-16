import Foundation

/// The one serial queue of on-device summaries (web: `frontend/src/lib/summary-queue.ts`).
/// One job runs at a time. Order: what the reader asked for, then the open chat newest first,
/// then other chats newest first. A cancelled message is remembered and never starts by itself.
@MainActor
public final class SummaryQueue {
    public struct Item: Equatable, Sendable {
        public let key: String
        public let chat: String
        public let sentAt: Date
        public let manual: Bool

        public init(key: String, chat: String, sentAt: Date, manual: Bool) {
            self.key = key
            self.chat = chat
            self.sentAt = sentAt
            self.manual = manual
        }
    }

    public typealias Work = @MainActor () async -> Void

    private struct Job {
        let item: Item
        let order: Int
        let work: Work
    }

    public var openChat: String?
    private var pending: [String: Job] = [:]
    private var running: (job: Job, task: Task<Void, Never>)?
    private var paused = false
    private var scheduled = false
    private var order = 0
    private var cancelled: Set<String>
    private let remember: ([String]) -> Void

    /// `cancelled` and `remember` keep the cancelled messages across launches (opaque ids only).
    public init(cancelled: [String] = [], remember: @escaping ([String]) -> Void = { _ in }) {
        self.cancelled = Set(cancelled)
        self.remember = remember
    }

    public var runningKey: String? { running?.job.item.key }
    public func contains(_ key: String) -> Bool { pending[key] != nil || running?.job.item.key == key }
    public func wasCancelled(_ id: String) -> Bool { cancelled.contains(id) }

    /// False when the job is not taken: cancelled earlier, or already queued or running.
    /// A manual job clears the memory of a cancel and stops a running automatic one, which waits its turn again.
    @discardableResult
    public func submit(_ item: Item, id: String, work: @escaping Work) -> Bool {
        if item.manual {
            if cancelled.remove(id) != nil { remember(cancelled.sorted()) }
        } else if cancelled.contains(id) || contains(item.key) {
            return false
        }
        order += 1
        pending[item.key] = Job(item: item, order: order, work: work)
        if item.manual, let running, !running.job.item.manual {
            requeue(running.job)
            running.task.cancel()
        }
        schedule()
        return true
    }

    public func cancel(_ key: String, id: String) {
        cancelled.insert(id)
        remember(cancelled.sorted())
        pending[key] = nil
        if running?.job.item.key == key { running?.task.cancel() }
    }

    /// The app leaves the foreground: stops the running job. An automatic one runs again after
    /// `resume`; a manual one is dropped and returned, so its row can say it was interrupted.
    @discardableResult
    public func pause() -> String? {
        paused = true
        guard let running else { return nil }
        running.task.cancel()
        if running.job.item.manual { return running.job.item.key }
        requeue(running.job)
        return nil
    }

    public func resume() {
        paused = false
        schedule()
    }

    public func clear() {
        pending = [:]
        running?.task.cancel()
        cancelled = []
        remember([])
    }

    public func next() -> Item? { nextJob()?.item }

    private func requeue(_ job: Job) {
        if pending[job.item.key] == nil { pending[job.item.key] = job }
    }

    private func nextJob() -> Job? {
        pending.values.min { a, b in
            if a.item.manual != b.item.manual { return a.item.manual }
            if a.item.manual { return a.order < b.order }
            let aOpen = a.item.chat == openChat, bOpen = b.item.chat == openChat
            if aOpen != bOpen { return aOpen }
            if a.item.sentAt != b.item.sentAt { return a.item.sentAt > b.item.sentAt }
            return a.order < b.order
        }
    }

    /// Picks on the next turn, so everything queued together is ordered before the first starts.
    private func schedule() {
        guard !scheduled else { return }
        scheduled = true
        Task { @MainActor [weak self] in
            self?.scheduled = false
            self?.pump()
        }
    }

    private func pump() {
        guard !paused, running == nil, let job = nextJob() else { return }
        pending[job.item.key] = nil
        let task = Task { @MainActor [weak self] in
            if !Task.isCancelled { await job.work() }
            // The next job starts only once this one has really returned.
            self?.running = nil
            self?.pump()
        }
        running = (job, task)
    }
}
