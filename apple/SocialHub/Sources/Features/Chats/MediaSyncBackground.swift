// Media sync in the background on iPhone and iPad (docs/specs/media-sync.md §1): a background app
// refresh (`BGAppRefreshTask`, identifier listed in `BGTaskSchedulerPermittedIdentifiers` in
// project.yml, background mode `fetch`) runs the same pass as the open app: new messages' media
// into the store, refills applied, requests from the account's other devices answered. The
// system decides when it runs; the next one is asked for whenever the app goes to the background.
// macOS keeps running in the background: the app's own pass covers it.
//
// Web counterparts: none (the browser has no background execution; web keeps only photos).
import Foundation
import SocialHubKit
#if os(iOS)
import BackgroundTasks
#endif

@MainActor
final class MediaSyncBackground {
    static let shared = MediaSyncBackground()
    static let identifier = "dev.socialhub.app.media-sync"
    weak var model: AppModel?

    /// From `application(_:didFinishLaunchingWithOptions:)`: the handler must exist before the
    /// app finishes launching.
    func register() {
        #if os(iOS)
        _ = BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.identifier, using: .main) { task in
            MainActor.assumeIsolated {
                guard let refresh = task as? BGAppRefreshTask else { return task.setTaskCompleted(success: false) }
                MediaSyncBackground.shared.run(refresh)
            }
        }
        _ = BGTaskScheduler.shared.register(forTaskWithIdentifier: ShareContainer.deliveryIdentifier, using: .main) { task in
            MainActor.assumeIsolated {
                guard let processing = task as? BGProcessingTask else { return task.setTaskCompleted(success: false) }
                MediaSyncBackground.shared.runShareDelivery(processing)
            }
        }
        #endif
    }

    /// Ask for the next refresh (the app went to the background).
    func schedule() {
        #if os(iOS)
        guard DataMode.live, !ProcessInfo.processInfo.arguments.contains("-SHUITest") else { return }
        let request = BGAppRefreshTaskRequest(identifier: Self.identifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(request)
        #endif
    }

    #if os(iOS)
    /// The running refresh, completed exactly once (finished, or expired).
    private var current: BGAppRefreshTask?
    private var work: Task<Void, Never>?

    private func run(_ task: BGAppRefreshTask) {
        schedule()
        guard let model, let live = model.guest.live else { return task.setTaskCompleted(success: false) }
        complete(success: false)
        current = task
        task.expirationHandler = {
            Task { @MainActor in
                MediaSyncBackground.shared.work?.cancel()
                MediaSyncBackground.shared.complete(success: false)
            }
        }
        work = Task { @MainActor in
            MediaNetworkMonitor.shared.start()
            let indexed = await model.refreshSpotlightIndex()
            await live.start()
            // New messages first (the chat list), then their media.
            _ = try? await live.refreshChats()
            await model.runMediaPass(full: true)
            MediaSyncBackground.shared.complete(success: indexed && !Task.isCancelled)
        }
    }

    private func runShareDelivery(_ task: BGProcessingTask) {
        guard let model else {
            ShareContainer.requestDelivery()
            task.setTaskCompleted(success: false)
            return
        }
        let work = Task { @MainActor in
            await model.deliverPendingShares()
            task.setTaskCompleted(success: !Task.isCancelled)
        }
        task.expirationHandler = { work.cancel() }
    }

    private func complete(success: Bool) {
        guard let task = current else { return }
        current = nil
        task.setTaskCompleted(success: success)
    }
    #endif
}
