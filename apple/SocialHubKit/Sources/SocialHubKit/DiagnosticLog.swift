// Web counterpart: frontend/src/lib/diagnostics/log.ts.
import Foundation

public enum DiagnosticEvent: Int, Sendable {
    case environment = 1, network, console, request, sync, call, rtc, capacity, webStorage
    case indexedStore, cache, model, content, crash, disk, appleEnvironment, build, startup

    fileprivate var fields: Int {
        switch self {
        case .environment, .rtc, .capacity, .build: 4
        case .console, .sync: 1
        case .call, .cache, .network: 2
        case .request, .webStorage, .indexedStore, .content, .disk, .appleEnvironment, .startup: 3
        case .model: 7
        case .crash: 6
        }
    }
}

/// Startup event fields: stage, stage duration in ms, and ms since launch. `qrShown`: the time
/// from opening Share to the first frame with the live QR (docs/specs/offline-qr.md), with 0 for
/// the time since launch.
public enum StartupStage: UInt64 {
    case journal = 1, cachedMessages, cachedProfilePhoto, downloadedProfilePhoto, qrShown
}

public enum DiagnosticRetention: Int, CaseIterable, Sendable {
    case off = 0, fifteen = 15, thirty = 30, hour = 60
}

public actor DiagnosticLog {
    private static let maximum = 16_000
    private static let maximumField: UInt64 = (1 << 48) - 1
    private let file: URL
    private let defaults: UserDefaults
    private let key = "socialhub-diagnostics-retention"
    private var entries: [[UInt64]]?
    private var saveTask: Task<Void, Never>?

    public init(file: URL, preferencesSuite: String? = nil) {
        self.file = file
        self.defaults = preferencesSuite.flatMap(UserDefaults.init(suiteName:)) ?? .standard
    }

    /// Rejects strings (including ids and keys), booleans, objects and unknown fields. The only
    /// data the buffer accepts is a fixed event code, a timestamp and bounded measurements.
    public static func redact(_ wire: JSONValue) -> [UInt64]? {
        guard let array = wire.array, array.count >= 2 else { return nil }
        let numbers = array.compactMap { part -> UInt64? in
            guard let value = part.double, value >= 0, value <= Double(maximumField),
                  value.rounded() == value else { return nil }
            return UInt64(value)
        }
        guard numbers.count == array.count, numbers[0] > 0,
              let event = DiagnosticEvent(rawValue: Int(numbers[1])),
              event.fields == array.count - 2 else { return nil }
        return numbers
    }

    public func retention() -> DiagnosticRetention {
        (defaults.object(forKey: key) as? Int).flatMap(DiagnosticRetention.init(rawValue:)) ?? .thirty
    }

    public func setRetention(_ retention: DiagnosticRetention, now: Date = Date()) throws {
        if retention == .off {
            defaults.set(retention.rawValue, forKey: key)
            try delete()
        } else {
            defaults.set(retention.rawValue, forKey: key)
            try flush(now: now)
        }
    }

    public func record(_ event: DiagnosticEvent, _ fields: [UInt64], now: Date = Date()) {
        let retention = retention()
        guard retention != .off, fields.count == event.fields,
              fields.allSatisfy({ $0 <= Self.maximumField }) else { return }
        load()
        entries?.append([Self.milliseconds(now), UInt64(event.rawValue)] + fields)
        if let count = entries?.count, count > Self.maximum {
            // Evict a small block so a burst need not shift the full buffer on every append.
            entries?.removeFirst(min(128, count))
        }
        if saveTask == nil {
            saveTask = Task { [weak self] in
                do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
                await self?.savePending()
            }
        }
    }

    private func savePending() {
        saveTask = nil
        try? flush()
    }

    public func snapshot(now: Date = Date()) -> [[UInt64]] {
        guard retention() != .off else { return [] }
        load()
        prune(now: now)
        return entries ?? []
    }

    public func flush(now: Date = Date()) throws {
        guard retention() != .off else { try delete(); return }
        load()
        prune(now: now)
        guard let entries, !entries.isEmpty else { try delete(); return }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(entries)
        #if os(iOS)
        try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to: file, options: .atomic)
        #endif
    }

    public func delete() throws {
        saveTask?.cancel()
        saveTask = nil
        entries = []
        if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
    }

    /// The device wipe clears both the recorded events and the old user's preference.
    public func reset() throws {
        defer { defaults.removeObject(forKey: key) }
        try delete()
    }

    private func load() {
        guard entries == nil else { return }
        guard let size = (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize,
              size <= 2 * 1024 * 1024, let data = try? Data(contentsOf: file),
              let stored = try? JSONDecoder().decode([JSONValue].self, from: data) else {
            entries = []
            return
        }
        entries = Array(stored.suffix(Self.maximum)).compactMap(Self.redact)
    }

    private func prune(now: Date) {
        let cutoff = Self.milliseconds(now.addingTimeInterval(-Double(retention().rawValue) * 60))
        entries?.removeAll { $0[0] < cutoff }
    }

    private static func milliseconds(_ date: Date) -> UInt64 {
        UInt64(max(1, date.timeIntervalSince1970 * 1000))
    }
}
