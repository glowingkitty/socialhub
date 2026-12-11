// Web counterpart: none (Apple performance seam).
// Off unless SH_HANG_LOG=1 (apple/scripts/perf-hangs.sh): writes every main run loop turn that
// keeps the main thread busy for more than 50 ms to Documents/hangs.log ("start_ms duration_ms").
// SH_HANG_LOG=append keeps the log of earlier launches (a run that restarts the app).
import Foundation

@MainActor
enum HangMonitor {
    private static var busySince: CFAbsoluteTime?
    private static var log: FileHandle?

    static func startIfRequested() {
        let mode = ProcessInfo.processInfo.environment["SH_HANG_LOG"]
        guard mode == "1" || mode == "append",
              let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("hangs.log")
        if mode == "1" || !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: nil)
        }
        log = try? FileHandle(forWritingTo: url)
        _ = try? log?.seekToEnd()
        let activities: CFRunLoopActivity = [.entry, .afterWaiting, .beforeWaiting, .exit]
        let observer = CFRunLoopObserverCreateWithHandler(nil, activities.rawValue, true, 0) { _, activity in
            MainActor.assumeIsolated { turn(activity) }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }

    private static func turn(_ activity: CFRunLoopActivity) {
        let now = CFAbsoluteTimeGetCurrent()
        if activity == .afterWaiting || activity == .entry {
            busySince = now
            return
        }
        guard let start = busySince else { return }
        busySince = nil
        let duration = (now - start) * 1000
        guard duration > 50 else { return }
        let epoch = (start + kCFAbsoluteTimeIntervalSince1970) * 1000
        try? log?.write(contentsOf: Data(String(format: "%.0f %.0f\n", epoch, duration) /* i18n-ignore: log line */.utf8))
    }
}
