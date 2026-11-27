// Bars that hide while scrolling come back once scrolling stops: after `chromeIdle` without any
// scroll movement, `onIdle` runs once. Every scroll movement (`arm`) restarts the countdown;
// hiding is itself caused by a scroll, so the shell arms it when the bars hide. The slide back
// in is the shell's (crossfade under Reduce Motion). The delay and the sleep are injected so
// tests can drive the timer without waiting.
//
// Web counterparts: frontend/src/lib/scroll-idle.ts (CHROME_IDLE_MS, watchScrollIdle),
// frontend/src/lib/components/AppShell.tsx, frontend/src/lib/components/ViewControls.tsx
import Foundation

@MainActor
public final class ScrollIdleTimer {
    /// Web `CHROME_IDLE_MS` (2.5 s).
    public static let chromeIdle: Duration = .milliseconds(2500)

    public typealias Sleep = @Sendable (Duration) async throws -> Void

    /// The delay a launch uses: `-SHChromeIdleMs <ms>` overrides it; UI test launches
    /// (`-SHUITest`) without that argument keep hidden bars hidden (nil), so tests that look at
    /// the hidden state are not raced by the restore.
    public static func delay(arguments: [String]) -> Duration? {
        if let index = arguments.firstIndex(of: "-SHChromeIdleMs"), index + 1 < arguments.count,
           let ms = Int(arguments[index + 1]), ms >= 0 {
            return .milliseconds(ms)
        }
        return arguments.contains("-SHUITest") ? nil : chromeIdle
    }

    public let delay: Duration?
    private let sleep: Sleep
    private var generation = 0
    private var task: Task<Void, Never>?
    private var onIdle: (@MainActor () -> Void)?

    public init(delay: Duration? = ScrollIdleTimer.delay(arguments: ProcessInfo.processInfo.arguments),
                sleep: @escaping Sleep = { try await Task.sleep(for: $0) }) {
        self.delay = delay
        self.sleep = sleep
    }

    /// True while a countdown is running.
    public var isArmed: Bool { task != nil }

    /// Start (or restart) the countdown; `onIdle` runs once when it ends without another `arm`.
    public func arm(_ onIdle: @escaping @MainActor () -> Void) {
        guard let delay else { return }
        self.onIdle = onIdle
        generation += 1
        let current = generation
        task?.cancel()
        let sleep = sleep
        task = Task { @MainActor [weak self] in
            do { try await sleep(delay) } catch { return }
            guard let self, self.generation == current, !Task.isCancelled else { return }
            self.task = nil
            let action = self.onIdle
            self.onIdle = nil
            action?()
        }
    }

    /// Restart a running countdown (scroll movement while the bars are hidden).
    public func touch() {
        guard task != nil, let onIdle else { return }
        arm(onIdle)
    }

    /// Stop without running `onIdle` (the bars came back some other way).
    public func cancel() {
        generation += 1
        task?.cancel()
        task = nil
        onIdle = nil
    }
}
