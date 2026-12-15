// Web counterpart: the synthetic long-chat fixture in frontend/tests. Enabled by UI tests only.
import Darwin
import Observation
import Foundation
import SocialHubKit

@MainActor
@Observable
final class LongChatBenchmark {
    static let shared = LongChatBenchmark()
    static let chatID = "benchmark-10k"
    static let lastID = "benchmark-row-9999"
    private var start: TimeInterval?
    private(set) var result = ""

    func install(in model: AppModel) {
        guard var chat = model.state.conversations.first else { return }
        chat.id = Self.chatID
        chat.title = "Long chat benchmark" // i18n-ignore: UI test fixture
        chat.pinned = true
        chat.unread = 0
        let date = Date()
        chat.messages = (0..<10_000).map { i in
            var row = Message(id: "benchmark-row-\(i)", authorId: i.isMultiple(of: 3) ? "me" : chat.personIds.first ?? "peer",
                              text: "Benchmark message \(i)", time: "12:00", sentAt: date.addingTimeInterval(Double(i - 10_000))) // i18n-ignore: synthetic benchmark fixture
            switch i % 20 {
            case 1:
                var audio = ChatMedia(kind: .audio, width: 1, height: 1, duration: 12, mime: "audio/mp4")
                audio.waveform = Array(repeating: [48, 96, 192, 64], count: 8).flatMap { $0 }
                row.media = [audio]
            case 2:
                row.media = [ChatMedia(kind: .image, width: 640, height: 480)]
            case 3:
                var pdf = ChatMedia(kind: .file, width: 280, height: 360, filename: "example.pdf", mime: "application/pdf")
                pdf.pages = 3
                row.media = [pdf]
            case 4:
                row.text = "https://example.invalid/benchmark/\(i)"
                var details = ChatMessageDetails()
                details.linkPreview = ChatLinkPreview(title: "Example \(i)", thumbnail: nil) // i18n-ignore: synthetic benchmark fixture
                row.details = details
            case 5:
                row.call = CallRecord(outcome: .completed, seconds: 42, outgoing: false)
            default: break
            }
            return row
        }
        model.state.conversations.insert(chat, at: 0)
    }

    func begin() {
        result = ""
        start = ProcessInfo.processInfo.systemUptime
    }

    func visible() {
        guard let start else { return }
        self.start = nil
        let milliseconds = (ProcessInfo.processInfo.systemUptime - start) * 1000
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.size)
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        result = "\(milliseconds) \(status == KERN_SUCCESS ? info.phys_footprint : 0)"
    }
}
