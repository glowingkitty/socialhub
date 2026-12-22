// Web counterparts: ChatMediaComposer.tsx, ChatMediaComposer.css, photo-edit-canvas.ts.
import AVKit
import CoreGraphics
import ImageIO
import PhotosUI
import SocialHubKit
import SwiftUI
import UniformTypeIdentifiers

struct ChatMediaComposerRequest: Identifiable {
    let id = UUID()
    let sources: [PostAttachSource]
}

struct ChatMediaComposer: View {
    private struct Draft: Identifiable {
        let id = UUID()
        let source: PostAttachSource
        var photo: Data?
        var dimensions: CGSize?
        /// Downsampled once off the main thread, so a body pass never decodes the picked bytes.
        var preview: CGImage?
        var thumb: CGImage?
        var ready: PreparedChatItem?
        var original: Data?
        var edit: PhotoEdit?
        var drawing: DrawingVectors?
        var error: String?
    }
    /// Longest side of the stage preview and the strip thumbnails, in pixels.
    private static let stagePixels = 1600, stripPixels = 120
    private static let times = [(10, "10 seconds"), (60, "1 minute"), (3600, "1 hour"), (86400, "1 day")]

    @Environment(AppModel.self) private var model
    let chatName: String
    let limit: Int
    let canExpire: Bool
    let close: () -> Void
    let send: (String, [PostAttachSource], [PreparedChatItem], ChatMediaPolicy?) -> Void
    @State private var items: [Draft]
    @State private var caption: String
    @State private var index = 0
    @State private var timer = false
    @State private var expiry: ChatMediaPolicy?
    @State private var editing: PhotoEditorView.Tool?
    @State private var sketch = false
    @State private var addMore = false
    @State private var picked: [PhotosPickerItem] = []
    @State private var busy = false
    @State private var sent = false
    @State private var failure: String?
    @State private var loading: Set<UUID> = []

    init(chatName: String, sources: [PostAttachSource], caption: String, limit: Int, canExpire: Bool,
         close: @escaping () -> Void, send: @escaping (String, [PostAttachSource], [PreparedChatItem], ChatMediaPolicy?) -> Void) {
        self.chatName = chatName; self.limit = limit; self.canExpire = canExpire
        self.close = close; self.send = send
        _items = State(initialValue: sources.map { Draft(source: $0) })
        _caption = State(initialValue: caption)
    }

    private var item: Draft? { items.indices.contains(index) ? items[index] : nil }
    private var retention: String {
        switch expiry?.kind {
        case .once: L10n.Chats.viewOnce
        case .timed: L10n.Chats.keepAfterOpening(duration: Self.times.first { $0.0 == expiry?.seconds }?.1 ?? "")
        case nil: MediaSyncLogic.Copy.keptDefault
        }
    }

    var body: some View {
        ZStack {
            Color(white: 0.07).ignoresSafeArea()
            if sketch {
                SketchEditorView(onCancel: { sketch = false }) { image, vectors in
                    sketch = false
                    index = items.count
                    let next = Draft(source: .drawnPhoto(image, vectors, filename: "Sketch.png")) // i18n-ignore: generated attachment filename
                    items.append(next)
                    load(next.id)
                }
            } else if let editing, let item, let original = item.original {
                PhotoEditorView(source: original, initial: item.edit, initialTool: editing, onCancel: { self.editing = nil }) { change in
                    self.editing = nil
                    let id = item.id
                    loading.insert(id)
                    Task { @MainActor in
                        defer { loading.remove(id) }
                        do {
                            let next = try change.map { try PhotoEditRenderer.export(original, edit: $0) } ?? original
                            let base = item.source.drawing
                            let vectors = try change.flatMap { try PhotoEditRenderer.vectors(original, edit: $0, base: base) } ?? base
                            let decoded = await Self.decode(next)
                            guard let position = items.firstIndex(where: { $0.id == id }) else { return }
                            guard decoded.preview != nil else { throw PhotoEditError.failed }
                            items[position].photo = next
                            items[position].edit = change
                            items[position].drawing = vectors
                            apply(decoded, at: position)
                        } catch { failure = L10n.Chats.photoEditsError }
                    }
                }
            } else {
                VStack(spacing: 8) {
                    HStack {
                        icon("xmark", L10n.Chats.a11yCloseMediaComposer, close)
                        Text(L10n.Chats.sendAttachmentsTo(name: chatName)).font(.lexend(17, .bold)).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    stage
                    controls
                    strip
                    HStack {
                        // Label and identifier on the text field itself, before padding and
                        // clipping: applied outside them, VoiceOver and UI tests found no caption
                        // field (iOS Tier 1, 22 Dec 2026; same as the post text field).
                        TextField(L10n.Chats.captionPlaceholder, text: $caption, axis: .vertical)
                            .accessibilityLabel(L10n.Chats.a11yCaption)
                            .accessibilityIdentifier("chat-media-caption")
                            .font(.lexend(16)).padding(8).background(Color.white.opacity(0.1))
                            .clipShape(RoundedRectangle(cornerRadius: 9))
                        button(busy ? L10n.Chats.preparing : L10n.Common.send) {
                            Task { @MainActor in await submit() }
                        }.disabled(busy || !loading.isEmpty || items.contains { $0.error != nil })
                    }
                    if let failure { Text(failure).font(.lexend(13)) }
                }
                .frame(maxWidth: 768)
                .padding(12)
                .foregroundStyle(.white)
            }
        }
        .onAppear { for item in items { load(item.id) } }
        .onDisappear {
            if !sent { for item in items { if let ready = item.ready { model.discardChatItem(ready) } } }
        }
        .onKeyPress(.escape) { if !busy { if sketch { sketch = false } else if editing != nil { editing = nil } else { close() } }; return .handled }
        .photosPicker(isPresented: $addMore, selection: $picked, maxSelectionCount: max(1, limit - items.count),
                      matching: .any(of: [.images, .videos]))
        .onChange(of: picked) { _, additions in
            guard !additions.isEmpty else { return }
            let more = additions.prefix(max(0, limit - items.count)).map { Draft(source: .picker($0)) }
            if !more.isEmpty {
                index = items.count
                items.append(contentsOf: more)
                for entry in more { load(entry.id) }
            }
            picked = []
        }
        // A container: without it SwiftUI handed this identifier to every child, so the caption
        // field (and every other control) answered to "chat-media-composer" (iOS Tier 1, 22 Dec 2026).
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chat-media-composer")
    }

    private var stage: some View {
        GeometryReader { proxy in
            ZStack {
                if let item {
                    if let ready = item.ready, item.source.isVideo {
                        VideoPlayer(player: AVPlayer(url: model.chatMediaDrafts.url(ready.prepared, .full)))
                            .id(item.id)
                            .accessibilityLabel(L10n.Chats.a11yVideoPreview)
                    } else if let size = item.dimensions, let preview = item.preview {
                        let image = Image(decorative: preview, scale: 1)
                        let scale = min(proxy.size.width / size.width, proxy.size.height / size.height)
                        let width = max(1, size.width * scale), height = max(1, size.height * scale)
                        image.resizable().accessibilityLabel(L10n.Chats.photoPreview)
                            .frame(width: width, height: height)
                    } else if let error = item.error {
                        Text(error).font(.lexend(14))
                    } else {
                        ProgressView().tint(.white).accessibilityLabel(L10n.Chats.a11yPreparingMedia)
                    }
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .contentShape(Rectangle())
            .simultaneousGesture(DragGesture(minimumDistance: 35).onEnded { value in
                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                select(index + (value.translation.width < 0 ? 1 : -1))
            })
        }
    }

    @ViewBuilder private var controls: some View {
        HStack(spacing: 8) {
            if item?.photo != nil {
                icon("crop", L10n.Chats.a11yCropRotate) { editing = .crop; timer = false }
                icon("pencil", "Draw") { editing = .draw; timer = false }
            }
            if items.count < limit { icon("pencil", L10n.Chats.a11yAddSketch) { sketch = true } }
            if canExpire { icon("timer", L10n.Chats.a11yMediaTimer) { timer.toggle() } }
            Text(retention).font(.lexend(13)).accessibilityIdentifier("chat-media-retention")
            Spacer(minLength: 0)
        }
        if timer {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150))], alignment: .leading, spacing: 6) {
                button(MediaSyncLogic.Copy.keptDefault) { expiry = nil; timer = false }
                button(L10n.Chats.viewOnce) { expiry = .once; timer = false }
                ForEach(Self.times.indices, id: \.self) { position in
                    let (seconds, label) = Self.times[position]
                    button(L10n.Chats.keepAfterOpening(duration: label)) { expiry = .timed(seconds); timer = false }
                }
            }
        }
        if expiry?.kind == .once {
            Text(L10n.Chats.deviceScreenshots).font(.lexend(12))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var strip: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(Array(items.enumerated()), id: \.element.id) { position, entry in
                    Button { select(position) } label: {
                        ZStack {
                            RoundedRectangle(cornerRadius: 8).fill(.white.opacity(0.14))
                            if let thumb = entry.thumb { Image(decorative: thumb, scale: 1).resizable().scaledToFill() }
                            if entry.source.isVideo { Image(systemName: "play.fill").font(.system(size: 12)) }
                        }.frame(width: 54, height: 54).clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.white.opacity(position == index ? 1 : 0.2)))
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(L10n.Chats.a11yPreviewAttachment(number: L10nFormat.number(position + 1)))
                    .overlay(alignment: .topTrailing) {
                        Button {
                            if let ready = entry.ready { model.discardChatItem(ready) }
                            items.removeAll { $0.id == entry.id }
                            if items.isEmpty { close() } else { select(position < index ? index - 1 : index) }
                        } label: {
                            Image(systemName: "xmark").font(.system(size: 10, weight: .semibold))
                                .frame(width: 20, height: 20).background(Circle().fill(.black.opacity(0.75)))
                        }.buttonStyle(.pressable).disabled(busy).accessibilityLabel(L10n.Chats.a11yRemoveAttachmentNumber(number: L10nFormat.number(position + 1)))
                    }
                }
                icon("plus", L10n.Chats.a11yAddMoreMedia) { addMore = true }.disabled(items.count >= limit)
            }
        }
        .scrollIndicators(.hidden)
    }

    private func select(_ position: Int) {
        guard !items.isEmpty else { return }
        index = max(0, min(position, items.count - 1)); timer = false
    }
    private func icon(_ name: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name).font(.system(size: 16)).frame(width: 38, height: 38)
                .background(RoundedRectangle(cornerRadius: 9).fill(.white.opacity(0.12)))
        }.buttonStyle(.pressable).disabled(busy).accessibilityLabel(label)
    }
    private func button(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.lexend(12, .medium)).padding(.horizontal, 8).padding(.vertical, 7)
                .frame(minHeight: 34).background(RoundedRectangle(cornerRadius: 9).fill(.white.opacity(0.13)))
        }.buttonStyle(.pressable)
    }

    private func load(_ id: UUID) {
        guard let entry = items.first(where: { $0.id == id }), loading.insert(id).inserted else { return }
        Task { @MainActor in
            defer { loading.remove(id) }
            do {
                if entry.source.isVideo {
                    let ready = try await model.prepareChatItem(entry.source) { _ in }
                    let thumb = await Self.thumbnail(ready.thumb)
                    if let position = items.firstIndex(where: { $0.id == id }) {
                        items[position].ready = ready
                        items[position].thumb = thumb
                    } else { model.discardChatItem(ready) }
                } else {
                    let data: Data?
                    switch entry.source {
                    case let .photo(value), let .drawnPhoto(value, _, _), let .rasterSVG(value, _): data = value
                    // Capped like the post composer (40 MB), so a huge pick can't exhaust memory.
                    case let .picker(pick):
                        guard let received = try await pick.loadTransferable(type: PickerPostImage.self)?.data else {
                            throw PhotoEditError.unreadable
                        }
                        data = try await PostComposerModel.rasterPickerImage(received, item: pick)
                    case .testPhoto: data = try PhotoEditorPreview.standIn()
                    default: data = nil
                    }
                    guard let data, data.count <= PostMediaPreparation.byteLimit else {
                        throw data == nil ? PhotoEditError.unreadable : PostMediaError.tooLarge
                    }
                    let decoded = await Self.decode(data)
                    guard decoded.size != nil, decoded.preview != nil else { throw PhotoEditError.unreadable }
                    if let position = items.firstIndex(where: { $0.id == id }) {
                        items[position].photo = data
                        items[position].original = data
                        items[position].drawing = entry.source.drawing
                        apply(decoded, at: position)
                    }
                }
            } catch {
                let message = (error as? PostMediaError).flatMap(\.errorDescription) ?? L10n.Chats.mediaPrepareFailedDevice
                if let position = items.firstIndex(where: { $0.id == id }) { items[position].error = message }
            }
        }
    }

    private func submit() async {
        busy = true; failure = nil
        var new: [PreparedChatItem] = []
        do {
            var prepared: [PreparedChatItem] = []
            let sources = try items.map { item -> PostAttachSource in
                if item.source.isVideo { return item.source }
                guard let photo = item.photo else { throw PhotoEditError.unreadable }
                if let vectors = item.drawing { return .drawnPhoto(photo, vectors, filename: item.source.filename) }
                if let filename = item.source.filename { return .rasterSVG(photo, filename: filename) }
                return .photo(photo)
            }
            for (position, source) in sources.enumerated() {
                if let ready = items[position].ready { prepared.append(ready) }
                else {
                    let ready = try await model.prepareChatItem(source) { _ in }
                    new.append(ready); prepared.append(ready)
                }
            }
            sent = true
            send(caption.trimmingCharacters(in: .whitespacesAndNewlines), sources, prepared, canExpire ? expiry : nil)
        } catch {
            for item in new { model.discardChatItem(item) }
            failure = L10n.Chats.mediaPrepareError
        }
        busy = false
    }

    /// A photo's upright size and its downsampled stage and strip images.
    private struct Decoded: @unchecked Sendable {
        var size: CGSize?
        var preview: CGImage?
        var thumb: CGImage?
    }

    /// Reads the size and decodes the downsampled images once, off the main thread.
    private static func decode(_ data: Data) async -> Decoded {
        let stagePixels = Self.stagePixels, stripPixels = Self.stripPixels
        return await Task.detached(priority: .userInitiated) {
            let size = (try? PhotoEditRenderer.open(data)).map { CGSize(width: CGFloat($0.width), height: CGFloat($0.height)) }
            return Decoded(size: size,
                           preview: ContactPhotoImaging.thumbnail(data, maxPixels: stagePixels),
                           thumb: ContactPhotoImaging.thumbnail(data, maxPixels: stripPixels))
        }.value
    }

    /// A video's strip thumbnail from its prepared thumb file, read once off the main thread.
    private static func thumbnail(_ url: URL) async -> CGImage? {
        let stripPixels = Self.stripPixels
        return await Task.detached(priority: .userInitiated) {
            Decoded(thumb: ContactPhotoImaging.thumbnail(try? Data(contentsOf: url), maxPixels: stripPixels))
        }.value.thumb
    }

    private func apply(_ decoded: Decoded, at position: Int) {
        items[position].dimensions = decoded.size
        items[position].preview = decoded.preview
        items[position].thumb = decoded.thumb
    }

}
