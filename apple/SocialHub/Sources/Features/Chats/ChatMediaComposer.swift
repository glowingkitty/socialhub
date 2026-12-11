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
    private struct Stroke {
        var ink: Ink
        var width: CGFloat
        var points: [CGPoint]
    }
    private struct Ink: Identifiable {
        var id: String
        var rgba: (CGFloat, CGFloat, CGFloat)
        var color: Color { Color(red: rgba.0, green: rgba.1, blue: rgba.2) }
        var cg: CGColor { CGColor(red: rgba.0, green: rgba.1, blue: rgba.2, alpha: 1) }
    }
    private struct Draft: Identifiable {
        let id = UUID()
        let source: PostAttachSource
        var photo: Data?
        var dimensions: CGSize?
        /// Downsampled once off the main thread, so a body pass never decodes the picked bytes.
        var preview: CGImage?
        var thumb: CGImage?
        var ready: PreparedChatItem?
        var strokes: [Stroke] = []
        var redo: [Stroke] = []
        var error: String?
    }
    private enum Tool { case draw, timer }

    private static let palette = [
        Ink(id: "White", rgba: (1, 1, 1)), Ink(id: "Black", rgba: (0.08, 0.08, 0.08)),
        Ink(id: "Red", rgba: (0.98, 0.24, 0.34)), Ink(id: "Yellow", rgba: (1, 0.80, 0.28)),
        Ink(id: "Green", rgba: (0.26, 0.85, 0.56)), Ink(id: "Blue", rgba: (0.33, 0.63, 1)),
    ]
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
    @State private var tool: Tool?
    @State private var expiry: ChatMediaPolicy?
    @State private var editing: Data?
    @State private var addMore = false
    @State private var picked: [PhotosPickerItem] = []
    @State private var color = 2
    @State private var pen = 1
    @State private var drawing: Stroke?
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
        case .once: "View once"
        case .timed: "Keep for \(Self.times.first { $0.0 == expiry?.seconds }?.1 ?? "") after opening"
        case nil: MediaSyncLogic.Copy.keptDefault
        }
    }

    var body: some View {
        ZStack {
            Color(white: 0.07).ignoresSafeArea()
            if let editing {
                PhotoEditorView(source: editing, initial: nil, onCancel: { self.editing = nil }) { change in
                    self.editing = nil
                    if let change {
                        do {
                            let next = try PhotoEditRenderer.export(editing, edit: change)
                            let id = items[index].id
                            items[index].photo = next
                            items[index].dimensions = nil
                            items[index].strokes = []
                            items[index].redo = []
                            Task { @MainActor in
                                let decoded = await Self.decode(next)
                                guard let position = items.firstIndex(where: { $0.id == id }), items[position].photo == next else { return }
                                apply(decoded, at: position)
                                if decoded.preview == nil { items[position].error = "This media couldn’t be prepared." }
                            }
                        } catch { failure = "Couldn’t apply the crop." }
                    }
                }
            } else {
                VStack(spacing: 8) {
                    HStack {
                        icon("xmark", "Close media composer", close)
                        Text("Send to \(chatName)").font(.lexend(17, .bold)).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    stage
                    controls
                    strip
                    HStack {
                        TextField("Add a caption", text: $caption, axis: .vertical)
                            .font(.lexend(16)).padding(8).background(Color.white.opacity(0.1))
                            .clipShape(RoundedRectangle(cornerRadius: 9))
                            .accessibilityLabel("Caption")
                            .accessibilityIdentifier("chat-media-caption")
                        button(busy ? "Preparing…" : "Send") {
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
        .onKeyPress(.escape) { if !busy { if editing != nil { editing = nil } else { close() } }; return .handled }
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
        .accessibilityIdentifier("chat-media-composer")
    }

    private var stage: some View {
        GeometryReader { proxy in
            ZStack {
                if let item {
                    if let ready = item.ready, item.source.isVideo {
                        VideoPlayer(player: AVPlayer(url: model.chatMediaDrafts.url(ready.prepared, .full)))
                            .id(item.id)
                            .accessibilityLabel("Video preview")
                    } else if let size = item.dimensions, let preview = item.preview {
                        let image = Image(decorative: preview, scale: 1)
                        let scale = min(proxy.size.width / size.width, proxy.size.height / size.height)
                        let width = max(1, size.width * scale), height = max(1, size.height * scale)
                        ZStack {
                            image.resizable().accessibilityLabel("Photo preview")
                            Canvas { context, canvas in
                                for stroke in item.strokes + (drawing.map { [$0] } ?? []) {
                                    context.stroke(path(stroke, in: canvas), with: .color(stroke.ink.color),
                                                   style: StrokeStyle(lineWidth: stroke.width * min(canvas.width, canvas.height), lineCap: .round, lineJoin: .round))
                                }
                            }.allowsHitTesting(false)
                            if tool == .draw {
                                Rectangle().fill(Color.clear).contentShape(Rectangle())
                                    .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                                        let point = CGPoint(x: value.location.x / width, y: value.location.y / height)
                                        if drawing == nil {
                                            drawing = Stroke(ink: Self.palette[color], width: [0.006, 0.015, 0.035][pen], points: [point])
                                        } else { drawing?.points.append(point) }
                                    }.onEnded { _ in
                                        if let drawing { items[index].strokes.append(drawing); items[index].redo = [] }
                                        drawing = nil
                                    })
                                    .accessibilityLabel("Drawing overlay")
                            }
                        }
                        .frame(width: width, height: height)
                    } else if let error = item.error {
                        Text(error).font(.lexend(14))
                    } else {
                        ProgressView().tint(.white).accessibilityLabel("Preparing media")
                    }
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .contentShape(Rectangle())
            .simultaneousGesture(DragGesture(minimumDistance: 35).onEnded { value in
                guard tool != .draw, abs(value.translation.width) > abs(value.translation.height) else { return }
                select(index + (value.translation.width < 0 ? 1 : -1))
            })
        }
    }

    @ViewBuilder private var controls: some View {
        HStack(spacing: 8) {
            if item?.photo != nil {
                icon("crop.rotate", "Crop and rotate") {
                    do { if let item { editing = try rendered(item); tool = nil } }
                    catch { failure = "Couldn’t open the photo editor." }
                }
                icon("pencil.tip", "Draw") { tool = tool == .draw ? nil : .draw }
            }
            if canExpire { icon("timer", "Media timer") { tool = tool == .timer ? nil : .timer } }
            Text(retention).font(.lexend(13)).accessibilityIdentifier("chat-media-retention")
            Spacer(minLength: 0)
        }
        if tool == .timer {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150))], alignment: .leading, spacing: 6) {
                button(MediaSyncLogic.Copy.keptDefault) { expiry = nil; tool = nil }
                button("View once") { expiry = .once; tool = nil }
                ForEach(Self.times.indices, id: \.self) { position in
                    let (seconds, label) = Self.times[position]
                    button("Keep for \(label) after opening") { expiry = .timed(seconds); tool = nil }
                }
            }
        }
        if expiry?.kind == .once {
            Text("People can still take screenshots or screen recordings.").font(.lexend(12))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        if tool == .draw {
            HStack(spacing: 5) {
                ForEach(Array(Self.palette.enumerated()), id: \.element.id) { position, ink in
                    Button { color = position } label: {
                        Circle().fill(ink.color).frame(width: 24, height: 24)
                            .overlay(Circle().strokeBorder(.white.opacity(color == position ? 1 : 0.25), lineWidth: 2))
                    }.buttonStyle(.pressable).accessibilityLabel(ink.id)
                }
                ForEach(0..<3) { position in
                    Button { pen = position } label: {
                        Circle().fill(.white).frame(width: 4 + 3 * CGFloat(position), height: 4 + 3 * CGFloat(position))
                            .frame(width: 28, height: 28).background(Circle().fill(.white.opacity(pen == position ? 0.3 : 0.1)))
                    }.buttonStyle(.pressable).accessibilityLabel(["Thin pen", "Medium pen", "Thick pen"][position])
                }
                Spacer(minLength: 0)
            }
            HStack {
                button("Undo") { if let stroke = items[index].strokes.popLast() { items[index].redo.append(stroke) } }
                    .disabled(item?.strokes.isEmpty != false)
                button("Redo") { if let stroke = items[index].redo.popLast() { items[index].strokes.append(stroke) } }
                    .disabled(item?.redo.isEmpty != false)
                button("Clear drawing") { items[index].strokes = []; items[index].redo = [] }
                    .disabled(item?.strokes.isEmpty != false)
                Spacer(minLength: 0)
            }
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
                    .accessibilityLabel("Preview attachment \(position + 1)")
                    .overlay(alignment: .topTrailing) {
                        Button {
                            if let ready = entry.ready { model.discardChatItem(ready) }
                            items.removeAll { $0.id == entry.id }
                            if items.isEmpty { close() } else { select(position < index ? index - 1 : index) }
                        } label: {
                            Image(systemName: "xmark").font(.system(size: 10, weight: .semibold))
                                .frame(width: 20, height: 20).background(Circle().fill(.black.opacity(0.75)))
                        }.buttonStyle(.pressable).disabled(busy).accessibilityLabel("Remove attachment \(position + 1)")
                    }
                }
                icon("plus", "Add more media") { addMore = true }.disabled(items.count >= limit)
            }
        }
        .scrollIndicators(.hidden)
    }

    private func select(_ position: Int) {
        guard !items.isEmpty else { return }
        index = max(0, min(position, items.count - 1)); drawing = nil; tool = nil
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
                    case let .photo(value): data = value
                    // Capped like the post composer (40 MB), so a huge pick can't exhaust memory.
                    case let .picker(pick): data = try await pick.loadTransferable(type: PickerPostImage.self)?.data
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
                        apply(decoded, at: position)
                    }
                }
            } catch {
                let message = (error as? PostMediaError).flatMap(\.errorDescription) ?? "This media couldn’t be prepared."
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
                let raster = try rendered(item)
                if let filename = item.source.filename { return .rasterSVG(raster, filename: filename) }
                return .photo(raster)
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
            failure = "These photos or videos couldn’t be prepared."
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

    private func path(_ stroke: Stroke, in size: CGSize) -> Path {
        var path = Path()
        guard let first = stroke.points.first else { return path }
        let start = CGPoint(x: first.x * size.width, y: first.y * size.height)
        path.move(to: start)
        if stroke.points.count == 1 { path.addLine(to: CGPoint(x: start.x + 0.1, y: start.y)) }
        for point in stroke.points.dropFirst() { path.addLine(to: CGPoint(x: point.x * size.width, y: point.y * size.height)) }
        return path
    }

    private func rendered(_ item: Draft) throws -> Data {
        guard let original = item.photo else { throw PhotoEditError.unreadable }
        guard !item.strokes.isEmpty else { return original }
        let photo = try PhotoEditRenderer.open(original)
        let image = try PhotoEditRenderer.render(photo, edit: PhotoEdit())
        let width = image.width, height = image.height
        guard let canvas = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw PhotoEditError.failed }
        let size = CGSize(width: CGFloat(width), height: CGFloat(height))
        canvas.draw(image, in: CGRect(origin: .zero, size: size))
        canvas.translateBy(x: 0, y: CGFloat(height)); canvas.scaleBy(x: 1, y: -1)
        canvas.setLineCap(.round); canvas.setLineJoin(.round)
        for stroke in item.strokes {
            canvas.setStrokeColor(stroke.ink.cg)
            canvas.setLineWidth(stroke.width * CGFloat(min(width, height)))
            canvas.addPath(path(stroke, in: size).cgPath)
            canvas.strokePath()
        }
        let output = NSMutableData()
        guard let result = canvas.makeImage(),
              let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil)
        else { throw PhotoEditError.failed }
        CGImageDestinationAddImage(destination, result, nil)
        guard CGImageDestinationFinalize(destination) else { throw PhotoEditError.failed }
        return output as Data
    }
}
