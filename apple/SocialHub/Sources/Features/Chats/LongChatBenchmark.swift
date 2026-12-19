// Web counterpart: the synthetic long-chat fixture in frontend/tests. Enabled by UI tests only.
import CoreGraphics
import Darwin
import ImageIO
import UniformTypeIdentifiers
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
    private weak var model: AppModel?

    /// One set of small, locally generated media files is shared by the synthetic messages.
    /// Generating them before opening the conversation keeps setup outside the measured interval.
    private func image(_ page: CGPDFPage? = nil) -> Data? {
        let width = page == nil ? 96 : 180, height = page == nil ? 64 : 240
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                  bytesPerRow: 4 * width, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        ctx.setFillColor(red: 0.21, green: 0.51, blue: 0.48, alpha: 1)
        ctx.fill(bounds)
        if let page {
            ctx.concatenate(page.getDrawingTransform(.mediaBox, rect: bounds, rotate: 0, preserveAspectRatio: true))
            ctx.drawPDFPage(page)
        }
        let bytes = NSMutableData()
        guard let raster = ctx.makeImage(), let writer = CGImageDestinationCreateWithData(bytes, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(writer, raster, nil)
        return CGImageDestinationFinalize(writer) ? bytes as Data : nil
    }

    private func media() throws -> (ChatMedia, ChatMedia, ChatMedia, String) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("LongChatFixtures", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        func file(_ name: String, _ bytes: Data) throws -> String {
            let url = directory.appendingPathComponent(name)
            try bytes.write(to: url, options: .atomic)
            return url.path
        }
        guard let png = image(), let document = DocumentAttachmentFixtures.files.first,
              let source = CGDataProvider(data: document.data as CFData), let page = CGPDFDocument(source)?.page(at: 1),
              let firstPage = image(page) else { throw CocoaError(.fileReadCorruptFile) }
        let photoPath = try file("image.png", png)
        let photo = ChatMedia(kind: .image, width: 96, height: 64,
                              local: ["thumb": photoPath, "feed": photoPath, "full": photoPath])
        let clip = try ReadAloudRuntime.testClip()
        var audio = ChatMedia(kind: .audio, width: 0, height: 0, duration: 4, mime: "audio/wav",
                              local: ["full": try file("audio.wav", clip)])
        audio.waveform = Array(repeating: [48, 96, 192, 64], count: 12).flatMap { $0 }
        var pdf = ChatMedia(kind: .file, width: 0, height: 0, filename: document.filename, mime: "application/pdf",
                            local: ["full": try file("plan.pdf", document.data), "thumb": try file("plan.png", firstPage)])
        pdf.pages = 2
        pdf.thumbnail = true
        pdf.size = document.data.count
        return (photo, audio, pdf, png.base64EncodedString())
    }

    func install(in model: AppModel) {
        self.model = model
        let args = ProcessInfo.processInfo.arguments
        // `-SHLongChatGroup`: the same history in a group chat (the first demo group as template).
        let templateID = args.contains("-SHLongChatGroup")
            ? model.state.conversations.first(where: { $0.group != nil })?.id ?? "christopher" : "christopher"
        guard var chat = model.state.conversations.first(where: { $0.id == templateID }),
              let (photo, audio, pdf, thumbnail) = try? media() else { return }
        chat.id = Self.chatID
        chat.pinned = true
        chat.unread = 0
        let date = Date(timeIntervalSince1970: 1_767_225_600)
        let pagePlayback = args.contains("-SHLongChatReadAloud")
        let length = args.contains("-SHLongChatShort") ? 200 : 10_000
        chat.messages = (0..<length).map { i in
            var row = Message(id: "benchmark-row-\(i)", authorId: i.isMultiple(of: 2) ? "me" : chat.personIds.first ?? "peer",
                              text: "", time: "09:30", sentAt: date.addingTimeInterval(Double(i * 60)))
            var details = ChatMessageDetails()
            details.sequence = i + 1
            switch i % 40 {
            case 0: row.media = [photo]
            case 1: row.media = [audio]
            case 2: row.media = [pdf]
            case 3:
                row.text = "https://example.test/workshop"
                details.linkPreview = ChatLinkPreview(title: "Workshop", thumbnail: thumbnail, description: "Synthetic preview") // i18n-ignore: UI test fixture
            case 4:
                row.call = CallRecord(outcome: .completed, seconds: 45, outgoing: true)
            default: row.text = "Workshop note \(i + 1): meet at the front entrance." // i18n-ignore: UI test fixture
            }
            if i == length - 1, args.contains("-SHLongChatLastVoice") {
                // Marco, 19 Dec 2026: an own voice message last opened to a blank log.
                row.authorId = "me"
                row.text = ""
                row.media = [audio]
            }
            if pagePlayback {
                if i == 9957 { details.pinnedAt = 1 }
                if (9958...9998).contains(i) { details.deleted = true }
            }
            row.details = details
            return row
        }
        if ProcessInfo.processInfo.arguments.contains("-SHLongChatUnread") {
            chat.unread = chat.messages.dropFirst(225).filter {
                $0.authorId != "me" && $0.system == nil && $0.call == nil && $0.details?.deleted != true
            }.count
        }
        model.state.conversations.insert(chat, at: 0)
    }

    func begin() {
        result = ""
        start = ProcessInfo.processInfo.systemUptime
        // `-SHLongChatLateTranscript`: a transcript arrives after the chat opened, which makes
        // the last (voice) bubble taller while the log is pinned to the bottom.
        if ProcessInfo.processInfo.arguments.contains("-SHLongChatLateTranscript") {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(1500))
                guard let model = self?.model,
                      let c = model.state.conversations.firstIndex(where: { $0.id == Self.chatID }),
                      let m = model.state.conversations[c].messages.indices.last,
                      model.state.conversations[c].messages[m].media?.isEmpty == false else { return }
                model.state.conversations[c].messages[m].media?[0].transcript = VoiceTranscript(
                    text: String(repeating: "Transcript words arriving after the chat opened. ", count: 12)) // i18n-ignore: UI test fixture
            }
        }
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

// The native probe sits behind the last message's text. Sample only after it has a window
// and intersect its presentation bounds with the scroll clip and the visible window.
#if os(macOS)
import AppKit
private typealias BenchmarkNativeView = NSView
#else
import UIKit
private typealias BenchmarkNativeView = UIView
#endif
import SwiftUI
import QuartzCore

@MainActor
private final class BenchmarkTextView: BenchmarkNativeView {
    private var sampling: Task<Void, Never>?

    #if os(macOS)
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateSampling()
    }
    #else
    override func didMoveToWindow() {
        super.didMoveToWindow()
        updateSampling()
    }
    #endif

    func stopSampling() {
        sampling?.cancel()
        sampling = nil
    }

    private func updateSampling() {
        guard window != nil else { stopSampling(); return }
        guard sampling == nil else { return }
        sampling = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(8))
                guard !Task.isCancelled, let self else { return }
                if self.textVisible() { LongChatBenchmark.shared.visible(); return }
            }
        }
    }

    private func displayedRect(_ rect: CGRect, from view: BenchmarkNativeView, in root: BenchmarkNativeView) -> CGRect {
        #if os(macOS)
        let source = view.layer?.presentation()
        let destination = root.layer?.presentation()
        #else
        let source = view.layer.presentation()
        let destination = root.layer.presentation()
        #endif
        if let source, let destination { return source.convert(rect, to: destination) }
        return view.convert(rect, to: root)
    }

    private func textVisible() -> Bool {
        #if os(macOS)
        guard let root = window?.contentView else { return false }
        #else
        guard let root = window else { return false }
        #endif
        let box = displayedRect(bounds, from: self, in: root)
        guard !box.isEmpty else { return false }
        var visible = box.intersection(root.bounds)
        #if os(macOS)
        visible = visible.intersection(displayedRect(visibleRect, from: self, in: root))
        #else
        var ancestor = superview
        while let view = ancestor, view !== root {
            if view.clipsToBounds { visible = visible.intersection(displayedRect(view.bounds, from: view, in: root)) }
            ancestor = view.superview
        }
        #endif
        return !visible.isNull && visible.width >= min(64, box.width) && visible.height >= min(6, box.height)
    }
}

#if os(macOS)
struct LongChatVisibilityProbe: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = BenchmarkTextView()
        view.wantsLayer = true
        return view
    }
    func updateNSView(_ view: NSView, context: Context) {}
    static func dismantleNSView(_ view: NSView, coordinator: ()) { (view as? BenchmarkTextView)?.stopSampling() }
}
#else
struct LongChatVisibilityProbe: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let view = BenchmarkTextView()
        view.isUserInteractionEnabled = false
        return view
    }
    func updateUIView(_ view: UIView, context: Context) {}
    static func dismantleUIView(_ view: UIView, coordinator: ()) { (view as? BenchmarkTextView)?.stopSampling() }
}
#endif
