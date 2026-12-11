// The photo editor of the composer (owner request, 29 Nov 2026), opened from Edit in the
// attachment viewer: a full-screen dark surface with Cancel, Reset and Done; three tools —
// Crop and rotate (Free, Square, 4:5, 16:9, Rotate 90°, a Straighten slider ±45°), Adjust
// (Brightness, Contrast, Saturation, Warmth) and Filters (Vivid, Warm, Cool, Faded, Mono,
// Vintage, each with a strength). Every edit starts from the ORIGINAL photo; the live preview is
// drawn on this device with Core Image from a copy at most 1200 px long (PhotoEditRenderer), the
// result from the original at full size. The crop frame moves by dragging inside it and resizes
// by its corners (44pt targets); a preset keeps its aspect. Math: SocialHubKit/PhotoEdit.swift.
//
// Web counterparts: frontend/src/lib/components/PhotoEditor.tsx, PhotoEditor.css,
// PhotoEditor.preview.ts
// The photo editor: crop and rotate (shapes, rotate 90°, straighten), adjust (brightness,
// contrast, saturation, warmth) and filters, with a live preview. Icon-based like standard photo
// editors (owner, 30 Nov 2026): X (Cancel), counter-clockwise arrow (Reset), checkmark (Done),
// tool tabs, crop shapes drawn at their aspect ratio and slider icons, each with its accessibility
// label and a pointer tooltip (`.help`).
//
// Web counterparts: frontend/src/lib/components/PhotoEditor.tsx, PhotoEditor.css,
// frontend/src/lib/components/PhotoEditorIcons.tsx (the SF Symbols below match its icons),
// frontend/src/lib/photo-edit.ts
import CoreGraphics
import CoreImage
import ImageIO
import SocialHubKit
import SwiftUI
import UniformTypeIdentifiers

struct PhotoEditorView: View {
    @Environment(\.reducedMotion) private var reduced
    /// The original photo (never the edited copy).
    let source: Data
    /// The settings saved with the attachment, if it was edited before.
    let initial: PhotoEdit?
    let onCancel: () -> Void
    /// nil: back to the original photo.
    let onDone: (PhotoEdit?) -> Void

    enum Tool: String, CaseIterable {
        case crop, adjust, filters, draw
        var label: String {
            switch self {
            case .crop: return L10n.Composer.photoToolCrop
            case .adjust: return L10n.Composer.photoToolAdjust
            case .filters: return L10n.Composer.photoToolFilters
            case .draw: return L10n.Composer.photoToolDraw
            }
        }
        /// SF Symbols matching the web icons (PhotoEditorIcons.tsx).
        var symbol: String {
            switch self {
            case .crop: return "crop"
            case .adjust: return "slider.horizontal.3"
            case .filters: return "camera.filters"
            case .draw: return "pencil"
            }
        }
    }

    @State private var drawingTools = DrawingToolsState()
    @State private var edit: PhotoEdit
    @State private var tool: Tool = .crop
    @State private var photo: OpenPhoto?
    @State private var preview: CGImage?
    @State private var swatches: [String: CGImage] = [:]
    @State private var error = ""
    @State private var dragStart: PhotoCrop?

    private static let stage = Color.hex(0x101010)
    private static let ink = Color.hex(0x101010)
    /// Unselected editor buttons: translucent white with white icons, no shadow (web PhotoEditor.css).
    private static let idle = Color.white.opacity(0.14)

    init(source: Data, initial: PhotoEdit?, initialTool: Tool = .crop, onCancel: @escaping () -> Void, onDone: @escaping (PhotoEdit?) -> Void) {
        self.source = source
        self.initial = initial
        self.onCancel = onCancel
        self.onDone = onDone
        _edit = State(initialValue: initial ?? .original)
        _tool = State(initialValue: initialTool)
    }

    /// Crop and rotate shows the whole turned frame under the crop; the other tools show the result.
    private var shown: PhotoEdit {
        var current = tool == .crop ? edit.uncropped : edit
        if tool == .draw { current.strokes = nil }
        return current
    }

    private var drawingStrokes: Binding<[InkStroke]> {
        Binding {
            guard let photo else { return [] }
            return PhotoEditRenderer.project(edit.strokes ?? [], photo: photo, edit: edit, maxEdge: PhotoEdit.previewEdge)
        } set: { strokes in
            guard let photo else { return }
            edit.strokes = PhotoEditRenderer.project(strokes, photo: photo, edit: edit, maxEdge: PhotoEdit.previewEdge, inverse: true)
        }
    }
    private var frame: (width: Double, height: Double) {
        guard let photo else { return (4, 3) }
        return PhotoEdit.frameSize(width: photo.width, height: photo.height, turns: edit.turns)
    }
    private var shownRatio: Double {
        tool == .crop ? frame.width / frame.height : (edit.crop.width * frame.width) / max(0.0001, edit.crop.height * frame.height)
    }

    var body: some View {
        VStack(spacing: 0) {
            bar
            GeometryReader { proxy in
                stageArea(in: proxy.size)
                    .frame(width: proxy.size.width, height: proxy.size.height)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            controls
        }
        .background(Self.stage.ignoresSafeArea())
        .foregroundStyle(.white)
        .task { await load() }
        .task(id: RenderKey(edit: shown, ready: photo != nil)) { await render() }
        .onKeyPress(.escape) {
            onCancel()
            return .handled
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Composer.photoEditTitle)
        .accessibilityIdentifier("photo-editor")
        .accessibilityAddTraits(.isModal)
    }

    private struct RenderKey: Hashable {
        var edit: PhotoEdit
        var ready: Bool
    }

    // MARK: Bar

    private var bar: some View {
        HStack(spacing: 8) {
            barIcon("xmark", label: L10n.Common.cancel, help: L10n.Common.cancel, identifier: "photo-editor-cancel", action: onCancel)
            // The title is for assistive tech only (web: a visually hidden h2).
            Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                .accessibilityElement()
                .accessibilityLabel(L10n.Composer.photoEditTitle)
                .accessibilityAddTraits(.isHeader)
            barIcon("arrow.counterclockwise", label: L10n.Composer.photoReset, help: L10n.Composer.photoResetHint, identifier: "photo-editor-reset") {
                edit = .original
                drawingTools.resetHistory()
            }
            .disabled(edit.isOriginal)
            .opacity(edit.isOriginal ? 0.45 : 1)
            barIcon("checkmark", label: L10n.Common.done, help: L10n.Common.done, identifier: "photo-editor-done", done: true) {
                onDone(edit.isOriginal ? nil : edit)
            }
            .disabled(photo == nil)
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }

    /// Round 44pt icon button (web `.photo-editor-icon`: translucent white, white icon, no shadow;
    /// Done: white filled circle, dark ink).
    private func barIcon(_ symbol: String, label: String, help: String, identifier: String, done: Bool = false,
                         action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(done ? Self.ink : Color.white)
                .frame(width: 44, height: 44)
                .background(Circle().fill(done ? Color.white : Self.idle))
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(label)
        .help(help)
        .accessibilityIdentifier(identifier)
    }

    private func stageArea(in size: CGSize) -> some View {
        let ratio = CGFloat(shownRatio)
        let width = max(1, min(size.width, size.height * ratio))
        let height = max(1, width / ratio)
        return Group {
            if !error.isEmpty {
                Text(error).font(.lexend(14)).multilineTextAlignment(.center)
                    .accessibilityIdentifier("photo-editor-error")
            } else {
                ZStack(alignment: .topLeading) {
                    if let preview, tool == .draw {
                        DrawingCanvas(strokes: drawingStrokes, tools: $drawingTools, zoomable: true) {
                            Image(decorative: preview, scale: 1).resizable().interpolation(.high)
                        }
                        .frame(width: width, height: height)
                    } else if let preview {
                        Image(decorative: preview, scale: 1)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: width, height: height)
                            .accessibilityElement()
                            .accessibilityAddTraits(.isImage)
                            .accessibilityLabel(L10n.Composer.photoPreview)
                            .accessibilityIdentifier("photo-editor-preview")
                    } else {
                        Color.white.opacity(0.06).frame(width: width, height: height)
                    }
                    if tool == .crop, photo != nil {
                        cropOverlay(CGSize(width: width, height: height))
                    }
                }
                .frame(width: width, height: height)
                .clipped()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func cropOverlay(_ area: CGSize) -> some View {
        let crop = edit.crop
        let rect = CGRect(x: crop.x * area.width, y: crop.y * area.height, width: crop.width * area.width, height: crop.height * area.height)
        let pixels = photo.map { edit.cropPixels(width: $0.width, height: $0.height) } ?? (0, 0)
        return ZStack(alignment: .topLeading) {
            // The dimmed photo outside the crop.
            Path { path in
                path.addRect(CGRect(origin: .zero, size: area))
                path.addRect(rect)
            }
            .fill(Color.black.opacity(0.55), style: FillStyle(eoFill: true))
            .allowsHitTesting(false)
            // The crop: border, thirds, dragged to move.
            ZStack {
                Rectangle().strokeBorder(Color.white.opacity(0.9), lineWidth: 1)
                Path { path in
                    for share in [1.0 / 3, 2.0 / 3] {
                        path.move(to: CGPoint(x: rect.width * share, y: 0))
                        path.addLine(to: CGPoint(x: rect.width * share, y: rect.height))
                        path.move(to: CGPoint(x: 0, y: rect.height * share))
                        path.addLine(to: CGPoint(x: rect.width, y: rect.height * share))
                    }
                }
                .stroke(Color.white.opacity(0.35), lineWidth: 1)
            }
            .frame(width: rect.width, height: rect.height)
            .contentShape(Rectangle())
            .gesture(cropDrag(corner: nil, area: area))
            .offset(x: rect.minX, y: rect.minY)
            .accessibilityElement()
            .accessibilityLabel(L10n.Composer.photoCropArea)
            .accessibilityValue(L10n.Composer.photoPixels(width: String(pixels.0), height: String(pixels.1)))
            .accessibilityAction(named: Text(L10n.Composer.photoMoveLeft)) { nudge(dx: -0.02, dy: 0) }
            .accessibilityAction(named: Text(L10n.Composer.photoMoveRight)) { nudge(dx: 0.02, dy: 0) }
            .accessibilityAction(named: Text(L10n.Composer.photoMoveUp)) { nudge(dx: 0, dy: -0.02) }
            .accessibilityAction(named: Text(L10n.Composer.photoMoveDown)) { nudge(dx: 0, dy: 0.02) }
            .accessibilityAction(named: Text(L10n.Composer.photoSmaller)) { nudge(dx: -0.02, dy: -0.02, resize: true) }
            .accessibilityAction(named: Text(L10n.Composer.photoLarger)) { nudge(dx: 0.02, dy: 0.02, resize: true) }
            .accessibilityIdentifier("photo-editor-crop")
            ForEach(PhotoCorner.allCases, id: \.self) { corner in
                handle(corner)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
                    .gesture(cropDrag(corner: corner, area: area))
                    .offset(x: (corner == .nw || corner == .sw ? rect.minX : rect.maxX) - 22,
                            y: (corner == .nw || corner == .ne ? rect.minY : rect.maxY) - 22)
                    .accessibilityHidden(true)
            }
        }
        .frame(width: area.width, height: area.height, alignment: .topLeading)
    }

    /// A small L inside each 44pt corner target (web `.photo-editor-handle::after`).
    private func handle(_ corner: PhotoCorner) -> some View {
        let west = corner == .nw || corner == .sw
        let north = corner == .nw || corner == .ne
        return Path { path in
            let x: CGFloat = west ? 19 : 25, y: CGFloat = north ? 19 : 25
            let dx: CGFloat = west ? 16 : -16, dy: CGFloat = north ? 16 : -16
            path.move(to: CGPoint(x: x + dx, y: y))
            path.addLine(to: CGPoint(x: x, y: y))
            path.addLine(to: CGPoint(x: x, y: y + dy))
        }
        .stroke(Color.white, style: StrokeStyle(lineWidth: 3, lineCap: .square))
    }

    private func cropDrag(corner: PhotoCorner?, area: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let start = dragStart ?? edit.crop
                if dragStart == nil { dragStart = start }
                let dx = value.translation.width / max(1, area.width)
                let dy = value.translation.height / max(1, area.height)
                if let corner {
                    edit.crop = PhotoEdit.resizeCrop(start, corner: corner, dx: dx, dy: dy, frameWidth: frame.width,
                                                     frameHeight: frame.height, ratio: edit.aspect.ratio)
                } else {
                    edit.crop = PhotoEdit.moveCrop(start, dx: dx, dy: dy)
                }
            }
            .onEnded { _ in dragStart = nil }
    }

    private func nudge(dx: Double, dy: Double, resize: Bool = false) {
        edit.crop = resize
            ? PhotoEdit.resizeCrop(edit.crop, corner: .se, dx: dx, dy: dy, frameWidth: frame.width, frameHeight: frame.height, ratio: edit.aspect.ratio)
            : PhotoEdit.moveCrop(edit.crop, dx: dx, dy: dy)
    }

    // MARK: Controls

    private var controls: some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                ForEach(Tool.allCases, id: \.self) { item in
                    pill(item.label, help: item.label, selected: tool == item, identifier: "photo-editor-tab-\(item.rawValue)") {
                        if item == .draw && tool != .draw { drawingTools.resetHistory() }
                        withAnimation(reduced ? nil : .easeInOut(duration: 0.15)) { tool = item }
                    } content: {
                        Image(systemName: item.symbol).font(.system(size: 18, weight: .semibold))
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(L10n.Composer.photoTools)
            VStack(spacing: 10) {
                switch tool {
                case .crop: cropPanel
                case .adjust: adjustPanel
                case .filters: filtersPanel
                case .draw: DrawingToolbar(tools: $drawingTools, strokes: drawingStrokes)
                }
            }
            .frame(minHeight: 120, alignment: .top)
        }
        .frame(maxWidth: 720)
        .padding(.horizontal, 14)
        .padding(.top, 4)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity)
    }

    /// Icon chip (web `.photo-editor-tabs button`, `.photo-editor-chips button`: min 52pt wide).
    private func pill<Content: View>(_ label: String, help: String, selected: Bool, identifier: String,
                                     action: @escaping () -> Void, @ViewBuilder content: () -> Content) -> some View {
        Button(action: action) {
            content()
                .foregroundStyle(selected ? Self.ink : Color.white)
                .padding(.horizontal, 12)
                .frame(minWidth: 52, minHeight: 44)
                .background(Capsule().fill(selected ? Color.white : Self.idle))
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(help)
        .accessibilityIdentifier(identifier)
    }

    private var cropPanel: some View {
        VStack(spacing: 10) {
            FlowLayout(spacing: 6) {
                ForEach(PhotoAspect.allCases, id: \.self) { aspect in
                    pill(aspect.label, help: aspect == .free ? L10n.Composer.photoFreeCrop : L10n.Composer.photoCropTo(shape: aspect.label), selected: edit.aspect == aspect,
                         identifier: "photo-editor-aspect-\(aspect.label)") {
                        if let photo { edit = edit.withAspect(aspect, width: photo.width, height: photo.height) }
                    } content: {
                        AspectIcon(aspect: aspect)
                    }
                    .disabled(photo == nil)
                }
                pill("Rotate 90°", help: "Rotate 90°", selected: false, identifier: "photo-editor-rotate") {
                    if let photo { edit = edit.turnedClockwise(width: photo.width, height: photo.height) }
                } content: {
                    Image(systemName: "rotate.right").font(.system(size: 18, weight: .semibold))
                }
                .disabled(photo == nil)
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(L10n.Composer.photoCropShape)
            EditorSlider(label: L10n.Composer.photoStraighten, symbol: "level", range: -PhotoEdit.straightenLimit...PhotoEdit.straightenLimit, step: 0.5,
                         value: Binding(get: { edit.straighten }, set: { edit.straighten = $0 }),
                         text: Self.degrees(edit.straighten), identifier: "photo-editor-slider-straighten")
        }
    }

    private var adjustPanel: some View {
        VStack(spacing: 4) {
            ForEach(PhotoAdjustment.allCases, id: \.self) { key in
                EditorSlider(label: key.label, symbol: Self.symbol(key), range: -100...100, step: 1,
                             value: Binding(get: { (edit[key] * 100).rounded() }, set: { edit[key] = $0 / 100 }),
                             text: "\(Int((edit[key] * 100).rounded()))", identifier: "photo-editor-slider-\(key.rawValue)")
            }
        }
    }

    private var filtersPanel: some View {
        VStack(spacing: 10) {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    filterButton(nil, label: L10n.Composer.photoFilterNone)
                    ForEach(PhotoFilter.allCases, id: \.self) { filter in filterButton(filter, label: filter.label) }
                }
                .padding(.horizontal, 2).padding(.vertical, 4)
            }
            .scrollIndicators(.hidden)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(L10n.Composer.photoToolFilters)
            if let filter = edit.filter {
                EditorSlider(label: L10n.Composer.photoFilterStrength(filter: filter.label), range: 0...100, step: 1,
                             value: Binding(get: { (edit.filterStrength * 100).rounded() }, set: { edit.filterStrength = $0 / 100 }),
                             text: "\(Int((edit.filterStrength * 100).rounded()))%", identifier: "photo-editor-slider-strength")
            }
        }
    }

    private func filterButton(_ filter: PhotoFilter?, label: String) -> some View {
        let selected = edit.filter == filter
        return Button {
            let strength = filter == edit.filter ? edit.filterStrength : 1
            edit.filter = filter
            edit.filterStrength = strength
        } label: {
            VStack(spacing: 4) {
                Group {
                    if let swatch = swatches[filter?.rawValue ?? "none"] {
                        Image(decorative: swatch, scale: 1).resizable().scaledToFill()
                    } else {
                        Color.hex(0x333333)
                    }
                }
                .frame(width: 56, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .padding(2)
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(selected ? Color.white : .clear, lineWidth: 2)
                    .padding(-2))
                Text(label).font(.lexend(12, selected ? .semibold : .regular))
            }
            .frame(minWidth: 64, minHeight: 44)
            .padding(4)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("photo-editor-filter-\(filter?.rawValue ?? "none")")
    }

    /// Slider icons (web PhotoEditorIcons.tsx brightness, contrast, saturation, warmth).
    static func symbol(_ key: PhotoAdjustment) -> String {
        switch key {
        case .brightness: return "sun.max"
        case .contrast: return "circle.lefthalf.filled"
        case .saturation: return "drop"
        case .warmth: return "thermometer.medium"
        }
    }

    static func degrees(_ value: Double) -> String {
        value == value.rounded() ? "\(Int(value))°" : String(format: "%.1f°", value)
    }

    // MARK: Drawing

    /// Opens the original (orientation applied), a 1200 px copy for the preview and the filter swatches.
    private func load() async {
        let data = source
        let result = await Task.detached(priority: .userInitiated) { () -> Result<(OpenPhoto, [String: CGImage]), Error> in
            Result {
                let full = try PhotoEditRenderer.open(data)
                let small = PhotoEditRenderer.downscale(full, maxEdge: PhotoEdit.previewEdge)
                let tiny = PhotoEditRenderer.downscale(small, maxEdge: PhotoEdit.swatchEdge)
                var swatches: [String: CGImage] = [:]
                for filter in [nil] + PhotoFilter.allCases.map(Optional.some) {
                    let edit = PhotoEdit(filter: filter, filterStrength: 1)
                    swatches[filter?.rawValue ?? "none"] = try? PhotoEditRenderer.render(tiny, edit: edit, maxEdge: PhotoEdit.swatchEdge)
                }
                return (small, swatches)
            }
        }.value
        switch result {
        case .success(let (small, made)):
            photo = small
            swatches = made
        case .failure(let failure):
            error = (failure as? LocalizedError)?.errorDescription ?? PhotoEditError.unreadable.localizedDescription
        }
    }

    /// The live preview of the shown edit (the latest wins; an older drawing is dropped).
    private func render() async {
        guard let photo else { return }
        let edit = shown
        let image = await Task.detached(priority: .userInitiated) {
            try? PhotoEditRenderer.render(photo, edit: edit, maxEdge: PhotoEdit.previewEdge)
        }.value
        guard !Task.isCancelled, let image else { return }
        preview = image
    }
}

/// A labelled slider in the editor's style (web `.photo-editor-slider`): the name and value above
/// a white track; drag or adjust with VoiceOver; a double tap resets it.
/// A crop shape drawn at its aspect ratio on a 22pt square (web `AspectIcon`; Free: dashed frame).
struct AspectIcon: View {
    let aspect: PhotoAspect

    private var box: (CGFloat, CGFloat) {
        switch aspect {
        case .free: return (18, 14)
        case .square: return (15, 15)
        case .fourFive: return (13, 16)
        case .sixteenNine: return (19, 11)
        }
    }

    var body: some View {
        let scale: CGFloat = 22.0 / 24.0
        RoundedRectangle(cornerRadius: 1.5 * scale)
            .stroke(style: StrokeStyle(lineWidth: 2 * scale, lineJoin: .round, dash: aspect == .free ? [3 * scale, 2.5 * scale] : []))
            .frame(width: box.0 * scale, height: box.1 * scale)
            .frame(width: 22, height: 22)
            .accessibilityHidden(true)
    }
}

struct EditorSlider: View {
    let label: String
    /// Leading icon instead of the text label (web `.photo-editor-slider[data-icon]`).
    var symbol: String? = nil
    let range: ClosedRange<Double>
    let step: Double
    @Binding var value: Double
    let text: String
    let identifier: String

    private var share: Double { (value - range.lowerBound) / (range.upperBound - range.lowerBound) }
    private var resting: Double { range.lowerBound < 0 ? 0 : range.upperBound }

    var body: some View {
        Group {
            if let symbol {
                HStack(spacing: 8) {
                    Image(systemName: symbol)
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(.white.opacity(0.85))
                        .frame(width: 32, height: 32)
                    track
                    valueText.frame(minWidth: 42, alignment: .trailing)
                }
                .help(label)
            } else {
                VStack(spacing: 2) {
                    HStack {
                        Text(label).font(.lexend(13))
                        Spacer(minLength: 12)
                        valueText
                    }
                    track
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(text)
        .accessibilityAdjustableAction { direction in
            let delta = max(step, (range.upperBound - range.lowerBound) / 40)
            switch direction {
            case .increment: value = min(range.upperBound, value + delta)
            case .decrement: value = max(range.lowerBound, value - delta)
            @unknown default: break
            }
        }
        .accessibilityIdentifier(identifier)
    }

    private var valueText: some View {
        Text(text).font(.lexend(13)).monospacedDigit().foregroundStyle(.white.opacity(0.75))
            .accessibilityHidden(true)
    }

    private var track: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let thumb = CGFloat(share) * max(0, width - 20) + 10
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.25)).frame(height: 4)
                let origin = range.lowerBound < 0 ? CGFloat((0 - range.lowerBound) / (range.upperBound - range.lowerBound)) * max(0, width - 20) + 10 : 0
                Capsule().fill(Color.white)
                    .frame(width: abs(thumb - origin), height: 4)
                    .offset(x: min(thumb, origin))
                Circle().fill(Color.white).frame(width: 20, height: 20)
                    .shadow(color: .black.opacity(0.3), radius: 2, x: 0, y: 1)
                    .offset(x: thumb - 10)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                set(Double((drag.location.x - 10) / max(1, width - 20)))
            })
            .onTapGesture(count: 2) { value = resting }
        }
        .frame(height: 44)
    }

    private func set(_ share: Double) {
        let raw = range.lowerBound + min(1, max(0, share)) * (range.upperBound - range.lowerBound)
        value = min(range.upperBound, max(range.lowerBound, (raw / step).rounded() * step))
    }
}

/// The editor's preview states (web PhotoEditor.preview.ts): an original stand-in photo — simple
/// bands, a sun and a house drawn here (no external media) — and the saved settings of an edit.
enum PhotoEditorPreview {
    static let edited = PhotoEdit(aspect: .square, crop: PhotoEdit.presetCrop(.square, frameWidth: 1200, frameHeight: 900),
                                  straighten: 4, brightness: 0.1, saturation: 0.2, warmth: 0.25, filter: .vivid, filterStrength: 0.6)

    static func standIn() throws -> Data {
        let width = 1200, height = 900
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw PhotoEditError.failed }
        // Core Graphics draws bottom-up: flip so the rectangles read like the web's SVG.
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        func fill(_ rect: CGRect, _ colour: UInt32, ellipse: Bool = false) {
            context.setFillColor(red: CGFloat((colour >> 16) & 0xff) / 255, green: CGFloat((colour >> 8) & 0xff) / 255,
                                 blue: CGFloat(colour & 0xff) / 255, alpha: 1)
            if ellipse { context.fillEllipse(in: rect) } else { context.fill(rect) }
        }
        fill(CGRect(x: 0, y: 0, width: 1200, height: 520), 0x7fb4d8)
        fill(CGRect(x: 0, y: 520, width: 1200, height: 380), 0x4f7d4a)
        fill(CGRect(x: 0, y: 640, width: 1200, height: 260), 0xc9a66b)
        fill(CGRect(x: 740, y: 130, width: 240, height: 240), 0xf2c14e, ellipse: true)
        fill(CGRect(x: 180, y: 380, width: 260, height: 260), 0xc45a3c)
        fill(CGRect(x: 240, y: 300, width: 140, height: 80), 0x7b2e1f)
        guard let image = context.makeImage() else { throw PhotoEditError.failed }
        let bytes = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(bytes, UTType.png.identifier as CFString, 1, nil) else {
            throw PhotoEditError.failed
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw PhotoEditError.failed }
        return bytes as Data
    }
}
