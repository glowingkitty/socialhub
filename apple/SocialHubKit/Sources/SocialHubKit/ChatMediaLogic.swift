// Photos and videos in chats (docs/specs/chat-media.md): the Foundation-only logic behind the
// bubble grid, the viewer and sending. The device prepares every size with the post pipeline
// (thumb ≈480 px, feed 1280 px, full up to 2560 px; videos H.264 ≤1080p with a poster and the
// duration; metadata dropped); accounts upload each size through the shared core as its own
// encrypted object (`LiveSession.sendMedia`), the demo keeps them on this device.
//
// Web counterparts: frontend/src/lib/chat-media.ts (MAX_CHAT_MEDIA, CHAT_MEDIA_DAYS,
// chatMediaFilename, mediaClock, chatMediaList), frontend/src/lib/group-chats.ts (mediaSummary),
// frontend/src/lib/components/ChatMediaGrid.tsx (layout); tests: frontend/tests/flows/chat-media.spec.ts
import Foundation

public enum ChatMediaLogic {
    /// Most photos and videos in one message (the core checks the same).
    public static let maxItems = 10
    /// Tiles shown in a bubble; the last of them says "+N" for the rest.
    public static let shown = 4

    public enum Part: String, Sendable { case thumb, feed, poster, full }

    /// One item: its own aspect ratio, clamped to 1:2 … 2:1. Several: squares.
    public static func ratio(_ media: [ChatMedia]) -> Double {
        guard media.count == 1, let item = media.first, item.height > 0 else { return 1 }
        return min(2, max(0.5, Double(item.width) / Double(item.height)))
    }
    /// "+2" on the fourth tile of six.
    public static func more(_ media: [ChatMedia], at index: Int) -> Int {
        index == shown - 1 ? max(0, media.count - shown) : 0
    }

    /// "Photo", "Video", "3 photos", "A photo and a video", "Voice message · 0:12" (or its
    /// transcript, see `voicePreview`), "📎 Plan.pdf", "3 files" (chat list, banners; web
    /// `mediaSummary`). `transcript`: this account's saved fallback for the voice message.
    public static func summary(_ media: [ChatMedia], transcript: String? = nil) -> String {
        if let voice = media.first(where: { $0.kind == .audio }) {
            let sent = voice.transcript?.text ?? ""
            return voicePreview(duration: voice.duration, transcript: sent.isEmpty ? transcript : sent)
        }
        let files = media.filter { $0.kind == .file }
        if files.count == media.count {
            return files.count == 1
                ? "📎 \(files[0].filename ?? L10n.Chats.fileFallback)"
                : L10n.Chats.fileCount(count: files.count)
        }
        let visual = media.filter { $0.kind == .image || $0.kind == .video }
        let photos = visual.filter { $0.kind == .image }.count
        let videos = visual.count - photos
        if videos == 0 { return L10n.Chats.photoCount(count: photos) }
        if photos == 0 { return L10n.Chats.videoCount(count: videos) }
        if photos == 1 && videos == 1 { return L10n.Chats.photoAndVideo }
        if videos == 1 { return L10n.Chats.photosAndVideo(count: photos) }
        if photos == 1 { return L10n.Chats.photoAndVideos(count: videos) }
        return L10n.Chats.photosAndVideos(photos: L10nFormat.number(photos), videos: L10nFormat.number(videos))
    }

    /// A voice message's preview line (chat list, notifications; docs/specs/voice-transcription.md
    /// "Previews"; web `voicePreview`, core `voice_preview`): "🎤 0:07 · <transcript>" with the
    /// transcript made on the sender's device (or this account's fallback), else
    /// "Voice message · 0:07" until one exists.
    public static func voicePreview(duration: Double?, transcript: String?) -> String {
        let text = (transcript ?? "").split(whereSeparator: { $0.isWhitespace || $0.isNewline }).joined(separator: " ")
        return text.isEmpty ? L10n.Voice.preview(time: clock(duration)) : "🎤 \(clock(duration)) · \(text)"
    }

    /// "0:42".
    public static func clock(_ seconds: Double?) -> String {
        let total = max(0, Int((seconds ?? 0).rounded()))
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    /// VoiceOver label of a tile, like the web button: "Open photo 1 of 3", "Open video (0:42) 3 of 3".
    public static func label(_ item: ChatMedia, index: Int, count: Int) -> String {
        let position = L10nFormat.number(index + 1)
        let total = L10nFormat.number(count)
        guard item.kind == .video else { return L10n.Chats.tileOpenPhoto(position: position, total: total) }
        if let duration = item.duration {
            return L10n.Chats.tileOpenVideoDuration(duration: clock(duration), position: position, total: total)
        }
        return L10n.Chats.tileOpenVideo(position: position, total: total)
    }

    /// A sensible file name: the sender's name for it, else "SocialHub photo 2026-11-29 14-05.jpg".
    public static func filename(_ message: Message, index: Int, mime: String? = nil, timeZone: TimeZone = .current) -> String {
        let item = message.media?[safe: index]
        if let name = item?.filename, !name.isEmpty { return name }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: message.sentAt ?? Date())
        let stamp = String(format: "%04d-%02d-%02d %02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0, c.hour ?? 0, c.minute ?? 0) // i18n-ignore: stable generated download filename
        let kind = item?.kind == .video ? "video" : "photo"
        return "SocialHub \(kind) \(stamp).\(fileExtension(mime: mime ?? item?.mime, kind: item?.kind ?? .image))" // i18n-ignore: stable generated download filename
    }
    public static func fileExtension(mime: String?, kind: ChatMedia.Kind) -> String {
        let type = mime ?? ""
        if type.contains("webp") { return "webp" }
        if type.contains("png") { return "png" }
        if type.contains("webm") { return "webm" }
        return kind == .video ? "mp4" : "jpg"
    }
    /// The name a just-prepared item is sent with: the chosen name, the prepared file's extension.
    public static func sendName(_ original: String?, kind: ChatMedia.Kind, fileExtension: String) -> String {
        let base = (original ?? "").replacingOccurrences(of: "\\.[^.]+$", with: "", options: .regularExpression)
            .components(separatedBy: CharacterSet(charactersIn: "\\/:*?\"<>|").union(.controlCharacters)).joined()
            .trimmingCharacters(in: .whitespaces)
        let name = String((base.isEmpty ? (kind == .video ? "video" : "photo") : base).prefix(80))
        return "\(name).\(fileExtension)"
    }

    /// Every photo and video of a chat in order (swiping in the viewer). Voice messages and files
    /// have their own bubbles (ChatFilesLogic).
    public static func list(_ chat: Conversation) -> [(message: Message, index: Int)] {
        chat.messages.flatMap { message in
            (message.media ?? []).indices.filter { isVisual(message.media![$0]) }.map { (message, $0) }
        }
    }
    public static func isVisual(_ item: ChatMedia) -> Bool { item.kind == .image || item.kind == .video }

    /// Expired view-once or timed media (`410`). Kept media gone from the server is "Not available
    /// on this device" instead (MediaSyncLogic.isGone, docs/specs/media-sync.md).
    public static func isExpired(_ error: Error) -> Bool {
        let raw = (error as? CoreError)?.raw ?? String(describing: error)
        return raw.hasPrefix("410") || raw.contains("expired")
    }

    /// The bubble's item for a prepared attachment (dimensions known before anything uploads).
    public static func item(_ prepared: PreparedPostMedia, files: PostDraftFiles, blur: String?, filename: String?) -> ChatMedia {
        var local = ["thumb": files.url(prepared, .thumb).path, "full": files.url(prepared, .full).path]
        local["feed"] = files.exists(prepared, .feed) ? files.url(prepared, .feed).path : local["thumb"]
        if prepared.hasPoster { local["poster"] = files.url(prepared, .poster).path }
        return ChatMedia(kind: prepared.kind == .video ? .video : .image, width: prepared.width, height: prepared.height,
                         duration: prepared.duration, blur: blur, filename: filename, local: local)
    }

    /// The file of one size on this device, if there is one (`local` paths, or `stored` names in
    /// the demo's folder).
    public static func localURL(_ item: ChatMedia, _ part: Part, storedIn folder: URL?) -> URL? {
        let key = part == .poster ? (item.local?["poster"] != nil || item.stored?["poster"] != nil ? "poster" : "feed") : part.rawValue
        if let path = item.local?[key] { return URL(fileURLWithPath: path) }
        if let name = item.stored?[key], let folder { return folder.appendingPathComponent(name) }
        return nil
    }
}

public extension DemoState {
    /// The demo: copy the prepared sizes into the chat media folder and add the message.
    @discardableResult
    mutating func sendDemoMedia(_ items: [(PreparedPostMedia, blur: String?, filename: String?)], attachments: [ChatFileUpload] = [],
                                files: PostDraftFiles, caption: String, to conversationId: String, folder: URL,
                                at date: Date = Date()) throws -> Message? {
        guard let index = conversations.firstIndex(where: { $0.id == conversationId }) else { return nil }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var media: [ChatMedia] = []
        for (prepared, blur, filename) in items {
            var stored: [String: String] = [:]
            var parts: [(String, PreparedPart)] = [("thumb", .thumb), ("full", .full)]
            if files.exists(prepared, .feed) { parts.append(("feed", .feed)) }
            if prepared.hasPoster { parts.append(("poster", .poster)) }
            for (key, part) in parts {
                let name = "\(prepared.id)-\(files.url(prepared, part).lastPathComponent)"
                let target = folder.appendingPathComponent(name)
                try? FileManager.default.removeItem(at: target)
                try FileManager.default.copyItem(at: files.url(prepared, part), to: target)
                stored[key] = name
            }
            if stored["feed"] == nil { stored["feed"] = stored["thumb"] }
            media.append(ChatMedia(kind: prepared.kind == .video ? .video : .image, width: prepared.width, height: prepared.height,
                                   duration: prepared.duration, blur: blur, filename: filename, stored: stored))
        }
        // Voice messages and files: one file each (docs/specs/chat-files.md).
        for item in attachments {
            let name = "\(UUID().uuidString)-\(ChatFilesLogic.cleanName(item.filename))"
            try item.data.write(to: folder.appendingPathComponent(name))
            var entry = ChatMedia(kind: item.kind == .audio ? .audio : .file, width: 1, height: 1, duration: item.duration,
                                  filename: item.filename, mime: item.mime, stored: ["full": name])
            entry.waveform = item.waveform
            if item.pausesRemoved { entry.pausesRemoved = true }
            entry.transcript = item.transcript
            entry.size = item.data.count
            entry.pages = item.pages
            entry.summary = item.summary
            if let thumbnail = item.thumbnail {
                let thumbName = "\(UUID().uuidString)-preview.jpg"
                try thumbnail.write(to: folder.appendingPathComponent(thumbName))
                entry.stored?["thumb"] = thumbName
                entry.thumbnail = true
            }
            media.append(entry)
        }
        let message = Message(id: UUID().uuidString, authorId: "me", text: caption, time: ChatMessages.clock(date), sentAt: date, media: media)
        conversations[index].messages.append(message)
        return message
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
