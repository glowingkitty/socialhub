// Posting keeps going when the person leaves the app. The core does its HTTP synchronously on
// its own queue, so there's no background URLSession to hand the upload to; instead:
//
// - iOS: `UIApplication.beginBackgroundTask` while attachments upload or a post is being sent
//   (about 30 s of extra time once the app is in the background), and on iOS 26 and later a
//   `BGContinuedProcessingTask` for the posting itself: the system shows its progress and lets it
//   run until it finishes. The task identifier is listed in `BGTaskSchedulerPermittedIdentifiers`
//   (project.yml). A post that finishes or fails while the app is in the background posts a
//   local notification: "Your post is shared." / "Your post couldn’t be shared."
// - macOS: apps keep running in the background; nothing to do but the notification.
//
// A background URLSession upload (chunks the system finishes after the app is suspended) needs
// the core to hand out its encrypted chunks and upload URLs; see apple/README.md
// "Pending web changes" (follow-up, not a re-architecture of the core).
//
// Web counterparts: frontend/src/lib/components/PostComposer.tsx (posting continues while the
// tab is open; the web has no background execution).
import Foundation
import SocialHubKit
import UserNotifications
#if os(iOS)
import BackgroundTasks
import UIKit
#endif

@MainActor
final class PostingBackground {
    /// Registered and submitted per post with a unique suffix (`submitContinued()`).
    static let taskPrefix = "dev.socialhub.app.posting"

    /// One post's continued-processing identifier: matches `BGTaskSchedulerPermittedIdentifiers`
    /// (`dev.socialhub.app.posting.*`) and is registered exactly before it is submitted.
    nonisolated static func continuedIdentifier(_ id: UUID) -> String { taskPrefix + "." + id.uuidString }

    #if os(iOS)
    private var uploadTask: UIBackgroundTaskIdentifier = .invalid
    private var postTask: UIBackgroundTaskIdentifier = .invalid
    /// The running continued-processing task (iOS 26+), kept as `AnyObject` for older SDK targets.
    private var continued: AnyObject?
    #endif
    private var continuedProgress: Progress?
    private var asked = false

    /// The app is in the background (or inactive) right now.
    var inBackground: Bool {
        #if os(iOS)
        UIApplication.shared.applicationState != .active
        #else
        false
        #endif
    }

    #if os(iOS) && compiler(>=6.2)
    /// The instance that submitted the request (one composer posts at a time).
    private static weak var current: PostingBackground?

    /// Registers the launch handler for one unique identifier, then submits the request. The
    /// request is only submitted when the registration succeeded: an unregistered identifier makes
    /// `submit` throw an Objective-C exception (it aborts the app) instead of a Swift error. Without
    /// the continued task, posting still has `beginBackgroundTask`'s time.
    @available(iOS 26.0, *)
    private static func submitContinued() {
        let identifier = continuedIdentifier(UUID())
        let registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) { task in
            MainActor.assumeIsolated {
                guard let task = task as? BGContinuedProcessingTask else { return task.setTaskCompleted(success: false) }
                PostingBackground.adopt(task)
            }
        }
        guard registered else { return }
        let request = BGContinuedProcessingTaskRequest(identifier: identifier,
                                                       title: ComposerCopy.backgroundTaskTitle,
                                                       subtitle: ComposerCopy.posting)
        try? BGTaskScheduler.shared.submit(request)
    }

    @available(iOS 26.0, *)
    private static func adopt(_ task: BGContinuedProcessingTask) {
        guard let owner = current, owner.continuedProgress != nil else { return task.setTaskCompleted(success: false) }
        owner.continued = task
        task.progress.totalUnitCount = 100
        task.progress.completedUnitCount = owner.continuedProgress?.completedUnitCount ?? 0
        task.expirationHandler = { [weak owner] in
            Task { @MainActor in owner?.continued = nil }
        }
    }
    #endif

    /// Uploads are running: hold a background task until they stop (call with false).
    func uploads(running: Bool) {
        #if os(iOS)
        if running, uploadTask == .invalid {
            uploadTask = UIApplication.shared.beginBackgroundTask(withName: "Post uploads") { [weak self] in
                MainActor.assumeIsolated { self?.endUploads() }
            }
        } else if !running {
            endUploads()
        }
        #endif
    }

    #if os(iOS)
    private func endUploads() {
        guard uploadTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(uploadTask)
        uploadTask = .invalid
    }
    #endif

    /// Pressing Post: keeps it running in the background until `finish`.
    func begin() {
        askForNotifications()
        continuedProgress = Progress(totalUnitCount: 100)
        #if os(iOS)
        if postTask == .invalid {
            postTask = UIApplication.shared.beginBackgroundTask(withName: ComposerCopy.backgroundTaskTitle) { [weak self] in
                MainActor.assumeIsolated { self?.endPost() }
            }
        }
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            Self.current = self
            Self.submitContinued()
        }
        #endif
        #endif
    }

    /// The posting bar moved: mirror it into the system's progress (iOS 26+).
    func report(_ bar: PostingBar) {
        continuedProgress?.completedUnitCount = Int64(bar.value)
        #if os(iOS) && compiler(>=6.2)
        if #available(iOS 26.0, *), let task = continued as? BGContinuedProcessingTask {
            task.progress.completedUnitCount = Int64(bar.value)
        }
        #endif
    }

    /// The post was shared (or not): tell the person if they left the app, end the tasks.
    func finish(shared: Bool, notify: Bool = true) {
        if notify && inBackground { post(shared ? ComposerCopy.backgroundShared : ComposerCopy.backgroundFailed) }
        continuedProgress = nil
        #if os(iOS)
        #if compiler(>=6.2)
        if #available(iOS 26.0, *), let task = continued as? BGContinuedProcessingTask {
            task.setTaskCompleted(success: shared)
        }
        continued = nil
        #endif
        endPost()
        #endif
    }

    #if os(iOS)
    private func endPost() {
        guard postTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(postTask)
        postTask = .invalid
    }
    #endif

    /// Asked once per launch, when the first post is sent (only if the person was never asked).
    private func askForNotifications() {
        guard !asked else { return }
        asked = true
        Task {
            let center = UNUserNotificationCenter.current()
            let settings = await center.notificationSettings()
            if settings.authorizationStatus == .notDetermined {
                _ = try? await center.requestAuthorization(options: [.alert, .sound])
            }
        }
    }

    private func post(_ body: String) {
        let content = UNMutableNotificationContent()
        content.body = body
        content.sound = .default
        content.threadIdentifier = "post-sharing"
        let request = UNNotificationRequest(identifier: "post-sharing-" + UUID().uuidString, content: content, trigger: nil)
        Task { try? await UNUserNotificationCenter.current().add(request) }
    }
}
