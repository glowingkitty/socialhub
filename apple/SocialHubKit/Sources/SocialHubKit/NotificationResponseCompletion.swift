import Foundation

/// Runs the app's work for a tapped notification or a notification action, then calls the
/// system's completion handler on the main thread.
///
/// UIKit requires that: when a notification action launches the app in the background
/// ("Non UI" role, for example 👍 or Reply from the lock screen), the completion handler updates
/// the app snapshot and asserts the main thread. The `async` delegate variant called it from a
/// Swift concurrency thread and aborted the app (TestFlight 202612141435).
public enum NotificationResponseCompletion {
    private struct Handler: @unchecked Sendable {
        let call: () -> Void
    }

    public static func run(_ work: @escaping @Sendable @MainActor () async -> Void,
                           completion: @escaping () -> Void) {
        let handler = Handler(call: completion)
        Task { @MainActor in
            await work()
            MainActor.assertIsolated()
            handler.call()
        }
    }
}
