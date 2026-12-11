// Web counterparts: frontend/src/lib/diagnostics/log.ts and submit.ts.
import Foundation
import Darwin
import MetricKit
import Network

import SocialHubKit
#if canImport(SocialHubCore)
import SocialHubCore
#endif

final class Diagnostics: NSObject, MXMetricManagerSubscriber, @unchecked Sendable {
    static let shared = Diagnostics()
    let log: DiagnosticLog
    private let network = NWPathMonitor()
    private let testing = ProcessInfo.processInfo.arguments.contains("-SHUITest")

    private override init() {
        let testing = ProcessInfo.processInfo.arguments.contains("-SHUITest")
        let name = testing ? UUID().uuidString : "SocialHub"
        let base = testing ? FileManager.default.temporaryDirectory :
            FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        log = DiagnosticLog(file: base.appendingPathComponent(name).appendingPathComponent("diagnostics.json"),
                            preferencesSuite: testing ? name : nil)
        super.init()
        if !testing {
            MXMetricManager.shared.add(self)
            network.pathUpdateHandler = { path in
                let online: UInt64 = path.status == .satisfied ? 1 : 0
                let interface = ([.wifi, .cellular, .wiredEthernet] as [NWInterface.InterfaceType]).firstIndex(where: path.usesInterfaceType)
                Self.record(.network, [online, interface.map { UInt64($0 + 1) } ?? 0])
            }
            network.start(queue: DispatchQueue(label: "dev.socialhub.diagnostics.network"))
        }
        #if canImport(SocialHubCore)
        sh_core_diagnostic_requests { route, status, milliseconds in
            Diagnostics.record(.request, [UInt64(route), UInt64(status), milliseconds])
        }
        #endif
    }

    static func record(_ event: DiagnosticEvent, _ numbers: [UInt64]) {
        Task { await shared.log.record(event, numbers) }
    }

    @MainActor
    func environment() async {
        let device: UInt64
        switch LiveCore.currentPlatform {
        case .iphone: device = 1
        case .ipad: device = 2
        case .mac: device = 3
        default: device = 0
        }
        let os = ProcessInfo.processInfo.operatingSystemVersion
        let version = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
            .split(separator: ".").compactMap { UInt64($0) }
        let build = UInt64(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") ?? 0
        await log.record(.appleEnvironment, [device, UInt64(os.majorVersion), UInt64(os.minorVersion)])
        await log.record(.build, [version.first ?? 0, version.dropFirst().first ?? 0, version.dropFirst(2).first ?? 0, build])
    }

    nonisolated func didReceive(_ payloads: [MXDiagnosticPayload]) {
        // Keep only small numeric summary fields. Objective-C reasons and virtual memory
        // details can contain personal content or addresses and are never copied.
        for payload in payloads {
            for crash in payload.crashDiagnostics ?? [] {
                let signal = min(crash.signal?.uint64Value ?? 0, 64)
                let exception = min(crash.exceptionType?.uint64Value ?? 0, 64)
                let rawReason = crash.terminationReason ?? ""
                let reason: UInt64 = rawReason.hasPrefix("Namespace SIGNAL") ? 1 : // i18n-ignore: MetricKit prefix
                    rawReason.hasPrefix("Namespace CODESIGNING") ? 2 : // i18n-ignore: MetricKit prefix
                    rawReason.hasPrefix("Namespace FRONTBOARD") ? 3 : 0 // i18n-ignore: MetricKit prefix
                Self.record(.crash, [signal, exception, reason, UInt64(ProcessInfo.processInfo.operatingSystemVersion.majorVersion), 0, 1])
            }
        }
    }

    func storage() async {
        guard await log.retention() != .off else { return }
        let areas: [FileManager.SearchPathDirectory] = [.cachesDirectory, .applicationSupportDirectory, .documentDirectory]
        let sizes = await Task.detached(priority: .utility) {
            areas.map { area in
                let url = FileManager.default.urls(for: area, in: .userDomainMask).first
                return url.map(Self.fileTotals) ?? (0, 0)
            }
        }.value
        for (index, size) in sizes.enumerated() {
            await log.record(.disk, [UInt64(index + 1), size.0, size.1])
        }
    }

    static func recordRTC(rtt: Double, sent: UInt64, received: UInt64, candidate: String?) {
        let type = ["host", "srflx", "prflx", "relay"].firstIndex(of: candidate ?? "").map { UInt64($0 + 1) } ?? 0
        let milliseconds = rtt.isFinite && rtt >= 0 && rtt < 300 ? UInt64((rtt * 1000).rounded()) : 0
        record(.rtc, [milliseconds, sent, received, type])
    }

    static func modelLoaded(id: UInt64, version: UInt64, bytes: UInt64, backend: UInt64,
                            start: Date, residentBefore: UInt64) {
        let after = residentBytes()
        record(.model, [id, version, bytes, backend, UInt64(max(0, Date().timeIntervalSince(start) * 1000)),
                        after > residentBefore ? after - residentBefore : 0, 2])
    }

    static func residentBytes() -> UInt64 {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? UInt64(info.resident_size) : 0
    }

    static func fileTotals(_ folder: URL) -> (UInt64, UInt64) {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]
        guard let names = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: Array(keys)) else { return (0, 0) }
        var files: UInt64 = 0
        var bytes: UInt64 = 0
        for case let file as URL in names {
            guard let metadata = try? file.resourceValues(forKeys: keys),
                  metadata.isRegularFile == true, metadata.isSymbolicLink != true else { continue }
            files += 1
            bytes += UInt64(max(0, metadata.fileSize ?? 0))
        }
        return (files, bytes)
    }

    func send(id: String, description: String, entries: [[UInt64]], screenshot: Data?) async throws -> String {
        #if canImport(SocialHubCore)
        if DataMode.live {
            let client = try FFICore(apiURL: DataMode.apiURL)
            let result = try await client.call("diagnostic_report", [
                "id": .string(id),
                "description": .string(description),
                "entries": .array(entries.map { .array($0.map { .number(Double($0)) }) }),
                "screenshot": screenshot.map { .string($0.base64EncodedString()) } ?? .null
            ], bytes: nil)
            guard result["id"].string == id else { throw CoreError("diagnostic_receipt_invalid") }
            return id
        }
        #endif
        if testing { return id }
        throw CoreError("diagnostics_unavailable")
    }
}

extension AppModel {
    func openProblemReport() {
        guard !appLock.locked, !guest.signupOpen else { return }
        overlay = .menu
        settingsGroup = .reportProblem
    }

    func diagnosticsSnapshot() async -> [[UInt64]] {
        let diagnostics = Diagnostics.shared
        guard await diagnostics.log.retention() != .off else { return [] }
        var count: [UInt64] = [0, 0, 0, 0, 0]
        var bytes: [UInt64] = [0, 0, 0, 0, 0]
        func accumulate(_ media: [ChatMedia]?) {
            count[0] += 1
            for part in media ?? [] {
                let index = ([.image, .video, .audio, .file] as [ChatMedia.Kind]).firstIndex(of: part.kind)! + 1
                count[index] += 1
                bytes[index] += UInt64(max(0, part.size ?? 0))
            }
        }
        if let live = guest.live {
            for chat in live.chats { for message in chat.messages { accumulate(message.media) } }
        } else {
            for chat in state.conversations { for message in chat.messages { accumulate(message.media) } }
        }
        for index in count.indices {
            await diagnostics.log.record(.content, [UInt64(index), count[index], bytes[index]])
        }
        await diagnostics.environment()
        await diagnostics.storage()
        return await diagnostics.log.snapshot()
    }
}
