// Chats on the watch: frame 11 (list) and frame 12 (open chat with keyboard, sticker and
// microphone). Sending goes through the same paths as iOS (`WatchModel.send…`); the microphone
// uses the iOS hold model (`VoiceHold`): hold to record, release to send, slide left to cancel,
// slide up to lock; a short tap shows "Hold to record".
import AVFoundation
import SocialHubKit
import SwiftUI

struct ChatsScreen: View {
    @Environment(WatchModel.self) private var model
    var body: some View {
        let chats = model.chats
        ScrollView {
            LazyVStack(spacing: 10) {
                if chats.isEmpty {
                    Text(model.live != nil && !model.hasProfile
                         ? "Connect with someone you’ve met to start chatting. Share your QR code from the menu."
                         : "No chats yet.")
                        .font(WatchFont.meta).foregroundStyle(WatchColor.muted).padding(.top, 16)
                }
                ForEach(chats) { chat in
                    NavigationLink(value: WatchRoute.chat(chat.id)) { ChatRow(chat: chat) }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("watch-chat-\(chat.id)")
                }
            }
        }
        .task { await model.refresh() }
    }
}

struct ChatRow: View {
    @Environment(WatchModel.self) private var model
    let chat: Conversation
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                WatchAvatar(person: model.chatPerson(chat) ?? Person.placeholder(chat.title), size: 42)
                VStack(alignment: .leading, spacing: 1) {
                    Text(chat.title).font(WatchFont.lexend(15, .bold)).lineLimit(1)
                    Text(ChatList.time(chat)).font(WatchFont.lexend(13, .medium)).foregroundStyle(WatchColor.muted)
                }
                Spacer(minLength: 0)
                if chat.unread > 0 { Circle().fill(WatchColor.accent).frame(width: 9, height: 9).accessibilityLabel("Unread") }
            }
            Text(ChatList.preview(chat) { model.person($0)?.name ?? "Someone" })
                .font(WatchFont.lexend(14, .medium)).foregroundStyle(WatchColor.muted).lineLimit(3)
        }
        .foregroundStyle(WatchColor.ink)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .watchCard(radius: 18)
        .accessibilityElement(children: .combine)
    }
}

struct ChatScreen: View {
    @Environment(WatchModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    let id: String
    @State private var stickers = false
    @State private var recorder = WatchVoiceRecorder()

    var body: some View {
        let chat = model.conversation(id)
        ScrollView {
            LazyVStack(spacing: 6) {
                ForEach(chat?.messages ?? []) { message in
                    MessageBubble(message: message, chatId: id, group: chat?.group != nil)
                }
            }
            .padding(.bottom, 4)
        }
        .defaultScrollAnchor(.bottom)
        .safeAreaInset(edge: .bottom) { composer }
        .backHeader("Chats") { model.closeChat(); model.path.removeLast() }
        .onAppear { model.openChat(id) }
        .onDisappear { model.closeChat() }
        .sheet(isPresented: $stickers) { StickerPicker { sticker in stickers = false; Task { await model.sendSticker(sticker, in: id) } } }
        .task(id: scenePhase) {
            guard model.live != nil else { return }
            while !Task.isCancelled && scenePhase == .active {
                try? await model.live?.readChat(id)
                model.mirrorLive()
                try? await Task.sleep(for: .seconds(6))
            }
        }
    }

    @ViewBuilder private var composer: some View {
        if recorder.recording {
            RecordingBar(recorder: recorder) { Task { await finishLocked() } }
        } else {
            HStack {
                TextFieldLink(prompt: Text("Message")) {
                    composerIcon(Image(systemName: "keyboard.fill"))
                } onSubmit: { text in Task { await model.send(text, in: id) } }
                .buttonStyle(.plain)
                .accessibilityLabel("Write a message")
                .accessibilityIdentifier("watch-keyboard")
                Spacer()
                Button { stickers = true } label: { composerIcon(Image(systemName: "face.smiling.inverse")) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Send a sticker")
                    .accessibilityIdentifier("watch-sticker")
                Spacer()
                MicButton(recorder: recorder) { upload in Task { await model.sendVoice(upload, in: id) } }
            }
            .padding(.horizontal, 2)
            .padding(.top, 4)
            .background(WatchColor.page.opacity(0.92))
        }
    }

    private func composerIcon(_ image: Image) -> some View {
        image.font(.system(size: 19, weight: .semibold))
            .foregroundStyle(WatchColor.ink)
            .frame(width: 46, height: 40)
            .background(Capsule().fill(WatchColor.surfaceStrong))
    }

    private func finishLocked() async {
        if let upload = await recorder.stop() { await model.sendVoice(upload, in: id) }
    }
}

struct MessageBubble: View {
    @Environment(WatchModel.self) private var model
    let message: Message
    let chatId: String
    let group: Bool

    var body: some View {
        let mine = message.authorId == "me"
        if let system = message.system {
            Text(GroupChats.systemText(system, authorId: message.authorId, name: { model.person($0)?.name ?? "Someone" }))
                .font(WatchFont.small).foregroundStyle(WatchColor.muted).frame(maxWidth: .infinity)
        } else {
            VStack(alignment: .leading, spacing: 2) {
                if group, !mine { Text(model.person(message.authorId)?.name ?? "").font(WatchFont.lexend(11, .bold)).foregroundStyle(WatchColor.accent) }
                if let sticker = message.sticker {
                    StickerImage(sticker: sticker).frame(width: 78, height: 78)
                }
                ForEach(ChatFilesLogic.entries(message), id: \.index) { entry in
                    if entry.item.kind == .audio { VoiceBubble(item: entry.item, index: entry.index, message: message, chatId: chatId) }
                }
                HStack(alignment: .lastTextBaseline, spacing: 6) {
                    if message.sticker == nil, !message.text.isEmpty {
                        Text(message.text).font(WatchFont.lexend(14, .medium))
                    }
                    Spacer(minLength: 0)
                    Text(message.time).font(WatchFont.lexend(10, .medium)).foregroundStyle(WatchColor.muted)
                }
            }
            .foregroundStyle(WatchColor.ink)
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(mine ? WatchColor.accentSoft : WatchColor.surfaceStrong))
            .frame(maxWidth: 160, alignment: mine ? .trailing : .leading)
            .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
            .accessibilityElement(children: .combine)
        }
    }
}

struct StickerImage: View {
    let sticker: MessageSticker
    var body: some View {
        if !WatchMedia.off, let asset = AssetName.forWebPath(sticker.src), WatchMedia.hasAsset(asset) {
            Image(asset).resizable().scaledToFit().accessibilityLabel(sticker.alt)
        } else {
            Text(sticker.alt).font(WatchFont.small).padding(6).background(Circle().fill(WatchColor.surface))
        }
    }
}

/// The sticker packs (the same catalog as iOS).
struct StickerPicker: View {
    let pick: (MessageSticker) -> Void
    var body: some View {
        ScrollView {
            ForEach(StickerCatalog.packs) { pack in
                VStack(alignment: .leading, spacing: 4) {
                    Text(pack.title).font(WatchFont.meta).foregroundStyle(WatchColor.muted)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 48), spacing: 6)], spacing: 6) {
                        ForEach(pack.stickers) { sticker in
                            Button { pick(sticker) } label: { StickerImage(sticker: sticker).frame(width: 48, height: 48) }
                                .buttonStyle(.plain)
                                .accessibilityLabel(sticker.alt)
                                .accessibilityIdentifier("watch-sticker-\(sticker.id)")
                        }
                    }
                }
            }
        }
    }
}

// MARK: Voice

/// A voice message: play, the waveform and the length. Demo files play from this watch; live
/// ones are fetched and decrypted through the core.
struct VoiceBubble: View {
    @Environment(WatchModel.self) private var model
    let item: ChatMedia
    let index: Int
    let message: Message
    let chatId: String
    @State private var player: AVAudioPlayer?
    @State private var playing = false

    var body: some View {
        HStack(spacing: 6) {
            Button { Task { await toggle() } } label: {
                Image(systemName: playing ? "pause.fill" : "play.fill").font(.system(size: 14, weight: .bold))
                    .frame(width: 28, height: 28).background(Circle().fill(WatchColor.accent)).foregroundStyle(WatchColor.inverse)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(playing ? "Pause voice message" : "Play voice message")
            Canvas { context, size in
                let bars = ChatFilesLogic.fit(item.waveform ?? [], count: max(8, Int(size.width / 3)))
                for (i, bar) in bars.enumerated() {
                    let height = max(2, size.height * CGFloat(bar) / 255)
                    let rect = CGRect(x: CGFloat(i) * 3, y: (size.height - height) / 2, width: 2, height: height)
                    context.fill(Path(roundedRect: rect, cornerRadius: 1), with: .color(WatchColor.ink.opacity(0.8)))
                }
            }
            .frame(height: 22)
            Text(VoiceSessionLogic.timerText(elapsed: item.duration ?? 0).text).font(WatchFont.lexend(10, .medium))
        }
        .frame(minWidth: 120)
    }

    private func toggle() async {
        if playing { player?.pause(); playing = false; return }
        if player == nil, let data = await audio() {
            try? AVAudioSession.sharedInstance().setCategory(.playback)
            try? AVAudioSession.sharedInstance().setActive(true)
            player = try? AVAudioPlayer(data: data)
        }
        playing = player?.play() ?? false
    }

    private func audio() async -> Data? {
        if let path = item.local?["full"] ?? item.local?.values.first, let data = try? Data(contentsOf: URL(fileURLWithPath: path)) { return data }
        if let name = item.stored?["full"] {
            let url = URL.temporaryDirectory.appendingPathComponent("watch-chat-media").appendingPathComponent(name)
            if let data = try? Data(contentsOf: url) { return data }
        }
        return try? await model.live?.chatMedia(chatId, message: message.id, index: index, part: .full)
    }
}

/// Records AAC to a temporary file with a level meter for the waveform (iOS VoiceRecorder).
@MainActor
@Observable
final class WatchVoiceRecorder {
    private(set) var recording = false
    private(set) var locked = false
    private(set) var elapsed: Double = 0
    @ObservationIgnored private var recorder: AVAudioRecorder?
    @ObservationIgnored private var levels: [Float] = []
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var started = Date()

    func start() async -> Bool {
        guard await AVAudioApplication.requestRecordPermission() else { return false }
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .default)
            try session.setActive(true)
            let url = URL.temporaryDirectory.appendingPathComponent("watch-voice-\(UUID().uuidString).m4a")
            let settings: [String: Any] = [AVFormatIDKey: Int(kAudioFormatMPEG4AAC), AVSampleRateKey: 44_100.0,
                                           AVNumberOfChannelsKey: 1, AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue]
            let recorder = try AVAudioRecorder(url: url, settings: settings)
            recorder.isMeteringEnabled = true
            guard recorder.record() else { return false }
            self.recorder = recorder
        } catch { return false }
        levels = []
        started = Date()
        elapsed = 0
        recording = true
        locked = false
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, let recorder = self.recorder else { return }
                recorder.updateMeters()
                self.levels.append(pow(10, recorder.averagePower(forChannel: 0) / 20))
                self.elapsed = Date().timeIntervalSince(self.started)
            }
        }
        return true
    }

    func lock() { locked = true }

    func stop() async -> ChatFileUpload? {
        ticker?.cancel()
        guard let recorder else { recording = false; return nil }
        let duration = recorder.currentTime
        recorder.stop()
        self.recorder = nil
        recording = false
        locked = false
        try? AVAudioSession.sharedInstance().setActive(false)
        guard let data = try? Data(contentsOf: recorder.url) else { return nil }
        try? FileManager.default.removeItem(at: recorder.url)
        return ChatFileUpload(kind: .audio, data: data, filename: "voice-message.m4a", mime: "audio/mp4",
                              duration: duration, waveform: ChatFilesLogic.waveform(levels))
    }

    func cancel() {
        ticker?.cancel()
        recorder?.stop()
        if let url = recorder?.url { try? FileManager.default.removeItem(at: url) }
        recorder = nil
        recording = false
        locked = false
        try? AVAudioSession.sharedInstance().setActive(false)
    }
}

/// Press and hold to record, release to send (iOS `VoiceHold`).
struct MicButton: View {
    @Environment(WatchModel.self) private var model
    let recorder: WatchVoiceRecorder
    let send: (ChatFileUpload) -> Void
    @State private var pressedAt: Date?
    @State private var starting = false

    var body: some View {
        Image(systemName: "mic.fill")
            .font(.system(size: 19, weight: .semibold))
            .foregroundStyle(WatchColor.ink)
            .frame(width: 46, height: 40)
            .background(Capsule().fill(WatchColor.surfaceStrong))
            .contentShape(Capsule())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if pressedAt == nil {
                            pressedAt = Date()
                            starting = true
                            Task { _ = await recorder.start(); starting = false }
                        }
                        switch VoiceHold.outcome(dx: value.translation.width, dy: value.translation.height) {
                        case .cancel: recorder.cancel(); pressedAt = nil
                        case .lock: recorder.lock()
                        case nil: break
                        }
                    }
                    .onEnded { _ in
                        guard let pressed = pressedAt else { return }
                        pressedAt = nil
                        if recorder.locked { return }
                        if VoiceHold.isTap(held: Date().timeIntervalSince(pressed)) {
                            recorder.cancel()
                            model.notice = VoiceHold.hint
                            return
                        }
                        Task {
                            while starting { try? await Task.sleep(for: .milliseconds(30)) }
                            if let upload = await recorder.stop() { send(upload) }
                        }
                    }
            )
            .accessibilityLabel("Voice message")
            .accessibilityHint(VoiceHold.hint)
            .accessibilityIdentifier("watch-mic")
    }
}

struct RecordingBar: View {
    let recorder: WatchVoiceRecorder
    let send: () -> Void
    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(Color.red).frame(width: 8, height: 8)
            Text(VoiceSessionLogic.timerText(elapsed: recorder.elapsed).text).font(WatchFont.lexend(13, .semibold)).monospacedDigit()
            Spacer(minLength: 0)
            if recorder.locked {
                Button { recorder.cancel() } label: { Image(systemName: "trash.fill") }
                    .buttonStyle(.plain).accessibilityLabel("Discard")
                Button(action: send) {
                    Image(systemName: "arrow.up").font(.system(size: 15, weight: .bold)).foregroundStyle(WatchColor.inverse)
                        .frame(width: 34, height: 34).background(Circle().fill(WatchColor.accent))
                }
                .buttonStyle(.plain).accessibilityLabel("Send voice message")
            } else {
                Text("‹ Cancel · ↑ Lock").font(WatchFont.small).foregroundStyle(WatchColor.muted)
            }
        }
        .foregroundStyle(WatchColor.ink)
        .padding(.horizontal, 10)
        .frame(height: 40)
        .background(Capsule().fill(WatchColor.surfaceStrong))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("watch-recording")
    }
}

// MARK: New chat (+ on Chats)

struct NewChatScreen: View {
    @Environment(WatchModel.self) private var model
    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                if model.chatCandidates.isEmpty {
                    Text("Connect with someone first.").font(WatchFont.meta).foregroundStyle(WatchColor.muted)
                }
                ForEach(model.chatCandidates) { person in
                    Button {
                        Task { if let id = await model.startChat(with: person.id) { model.path = [.chat(id)] } }
                    } label: {
                        HStack(spacing: 8) {
                            WatchAvatar(person: person, size: 32)
                            Text(DisplayName.privateName(person)).font(WatchFont.name)
                            Spacer(minLength: 0)
                        }
                        .foregroundStyle(WatchColor.ink).padding(8).watchCard()
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .backHeader("Chats")
    }
}

// MARK: Search (all sections)

struct SearchScreen: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        let query = model.searches[.search] ?? ""
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                TextFieldLink(prompt: Text("Search SocialHub")) {
                    Label(query.isEmpty ? "Search SocialHub" : query, systemImage: "magnifyingglass")
                        .font(WatchFont.body).foregroundStyle(WatchColor.ink)
                        .frame(maxWidth: .infinity, minHeight: 42, alignment: .leading).padding(.horizontal, 12)
                        .background(Capsule().fill(WatchColor.surfaceStrong))
                } onSubmit: { model.searches[.search] = $0 }
                .buttonStyle(.plain)
                .accessibilityIdentifier("watch-search-field")
                let hits = model.search(query)
                if !query.isEmpty, hits.isEmpty {
                    Text("Nothing found for “\(query)”.").font(WatchFont.meta).foregroundStyle(WatchColor.muted)
                }
                ForEach(hits) { hit in
                    NavigationLink(value: route(hit)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(hit.kind.rawValue.capitalized).font(WatchFont.lexend(10, .bold)).foregroundStyle(WatchColor.accent)
                            Text(hit.title).font(WatchFont.name).lineLimit(1)
                            if !hit.detail.isEmpty { Text(hit.detail).font(WatchFont.small).foregroundStyle(WatchColor.muted).lineLimit(2) }
                        }
                        .foregroundStyle(WatchColor.ink).frame(maxWidth: .infinity, alignment: .leading).padding(8).watchCard()
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func route(_ hit: WatchModel.SearchHit) -> WatchRoute {
        switch hit.kind {
        case .person: model.person(hit.id).map(PersonLink.route) ?? .person(hit.id)
        case .post: .comments(hit.id)
        case .event: .event(hit.id)
        case .space: .space(hit.id)
        case .chat: .chat(hit.id)
        }
    }
}
