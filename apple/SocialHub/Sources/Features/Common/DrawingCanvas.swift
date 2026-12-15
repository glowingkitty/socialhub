// Web counterparts: DrawingSurface.tsx/.css, SketchEditor.tsx and drawing.ts.
import CoreGraphics
import ImageIO
import SocialHubKit
import SwiftUI
import UniformTypeIdentifiers
#if os(iOS)
import UIKit
#else
import AppKit
#endif

struct DrawingToolsState {
    var color = "#151515"
    var eraser = false
    var correction = true
    var past: [[InkStroke]] = []
    var future: [[InkStroke]] = []

    mutating func record(_ strokes: [InkStroke]) {
        past.append(strokes)
        future.removeAll()
    }
    mutating func undo(_ strokes: [InkStroke]) -> [InkStroke] {
        guard let last = past.popLast() else { return strokes }
        future.append(strokes)
        return last
    }
    mutating func redo(_ strokes: [InkStroke]) -> [InkStroke] {
        guard let last = future.popLast() else { return strokes }
        past.append(strokes)
        return last
    }
    mutating func resetHistory() { past.removeAll(); future.removeAll() }
}

struct DrawingToolbar: View {
    @Environment(\.theme) private var theme
    @Binding var tools: DrawingToolsState
    @Binding var strokes: [InkStroke]
    var penWidth: Binding<SketchPenWidth>?
    private static var palette: [(String, String)] {
        [
            (L10n.Drawing.colorBlack, "#151515"), (L10n.Drawing.colorWhite, "#ffffff"), (L10n.Drawing.colorRed, "#e32f49"),
            (L10n.Drawing.colorYellow, "#e7a917"), (L10n.Drawing.colorGreen, "#198a57"), (L10n.Drawing.colorBlue, "#2675e6"),
        ]
    }

    var body: some View {
        VStack(spacing: 6) {
            FlowLayout(spacing: 4) {
                button(L10n.Drawing.pen, "pencil", !tools.eraser) { tools.eraser = false }
                button(L10n.Drawing.eraser, "eraser", tools.eraser) { tools.eraser = true }
                button(L10n.Drawing.undo, "arrow.counterclockwise", false) { strokes = tools.undo(strokes) }.disabled(tools.past.isEmpty)
                button(L10n.Drawing.redo, "arrow.clockwise", false) { strokes = tools.redo(strokes) }.disabled(tools.future.isEmpty)
                button(L10n.Drawing.shapeCorrection, "square.on.circle", tools.correction) { tools.correction.toggle() }
            }
            FlowLayout(spacing: 4) {
                ForEach(Self.palette, id: \.1) { name, color in
                    control(name, tools.color == color) {
                        tools.color = color
                        tools.eraser = false
                    } content: {
                        Circle().fill(Color(cgColor: DrawingRendering.color(color)))
                            .overlay { Circle().strokeBorder(.gray) }.frame(width: 20, height: 20)
                    }
                }
            }
            if let penWidth {
                FlowLayout(spacing: 4) {
                    ForEach(SketchPenWidth.allCases, id: \.self) { preset in
                        control(widthLabel(preset), penWidth.wrappedValue == preset) {
                            penWidth.wrappedValue = preset
                            tools.eraser = false
                        } content: {
                            Circle().fill(Color(cgColor: DrawingRendering.color(tools.color)))
                                .overlay { Circle().strokeBorder(.gray) }
                                .frame(width: preset.previewDiameter, height: preset.previewDiameter)
                        }
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel(L10n.Drawing.penWidth)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Drawing.tools)
    }

    private func widthLabel(_ preset: SketchPenWidth) -> String {
        switch preset {
        case .thin: L10n.Drawing.penThin
        case .medium: L10n.Drawing.penMedium
        case .thick: L10n.Drawing.penThick
        }
    }

    private func button(_ label: String, _ symbol: String, _ selected: Bool, action: @escaping () -> Void) -> some View {
        control(label, selected, action: action) { Image(systemName: symbol).font(.system(size: 18, weight: .semibold)) }
    }

    private func control<Content: View>(_ label: String, _ selected: Bool, action: @escaping () -> Void,
                                        @ViewBuilder content: () -> Content) -> some View {
        Button(action: action) {
            content()
                .frame(width: 44, height: 44)
                .foregroundStyle(selected ? .black : theme.ink)
                .background(selected ? .white : theme.surfaceStrong, in: Circle())
                .overlay { if selected { Circle().strokeBorder(Color(red: 0.54, green: 0.72, blue: 1), lineWidth: 2) } }
                .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(label)
    }
}

struct DrawingCanvas<Background: View>: View {
    @Binding var strokes: [InkStroke]
    @Binding var tools: DrawingToolsState
    var zoomable = false
    var showsFit = false
    var penWidth = SketchPenWidth.medium.width
    var canvasAspectRatio: CGFloat?
    @ViewBuilder var background: () -> Background
    @Environment(\.reducedMotion) private var reduceMotion
    @State private var draft: [InkPoint] = []
    @State private var erased: Set<Int> = []
    @State private var draftWidth = SketchPenWidth.medium.width
    @State private var viewport = DrawingViewport()
    @State private var pinchStart: DrawingViewport?
    @State private var acceptsStroke = false
    @State private var showsZoomLevel = false
    @State private var zoomFeedback = 0

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let canvasSize = fittedCanvas(in: size)
            let bounds = viewport.canvasBounds(in: size, canvas: canvasSize)
            ZStack(alignment: .top) {
                ZStack {
                    background()
                    Canvas { context, canvasSize in
                        context.withCGContext { cg in
                            var visible = strokes.enumerated().filter { !erased.contains($0.offset) }.map(\.element)
                            if !draft.isEmpty { visible.append(InkStroke(color: tools.color, width: draftWidth, points: draft)) }
                            DrawingRendering.paint(cg, strokes: visible, size: canvasSize)
                        }
                    }
                }
                .frame(width: canvasSize.width, height: canvasSize.height)
                .clipped()
                .scaleEffect(viewport.scale)
                .position(x: bounds.midX, y: bounds.midY)
                .allowsHitTesting(false)
                #if os(iOS)
                DrawingTouchSurface(
                    point: { add($0, begins: $1, size: size, canvas: canvasSize) },
                    end: { finish(save: $0, size: canvasSize) },
                    pinch: zoomable ? { phase, center, start, ratio in
                        switch phase {
                        case .began:
                            pinchStart = viewport
                            if showsZoomLevel { zoomFeedback += 1 }
                        case .changed:
                            if let pinchStart {
                                setViewport(pinchStart.transformed(by: ratio, from: start, to: center, in: size, canvas: canvasSize))
                            }
                        default:
                            pinchStart = nil
                            if showsZoomLevel { zoomFeedback += 1 }
                        }
                    } : nil)
                #else
                DrawingPointerSurface(point: { add($0, begins: $1, size: size, canvas: canvasSize) }, end: { finish(save: true, size: canvasSize) },
                                      zoom: zoomable ? { zoomBy($0, at: $1, size: size, canvas: canvasSize) } : nil,
                                      pan: showsFit ? { delta in
                                          viewport = viewport.transformed(by: 1, from: .zero, to: delta, in: size, canvas: canvasSize)
                                      } : nil)
                #endif
                if showsZoomLevel {
                    zoomLevelButton.padding(.top, 8).transition(.opacity)
                }
                if showsFit, viewport.scale > 1 {
                    fitButton
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(8)
                }
            }
            .frame(width: size.width, height: size.height)
            .background(canvasAspectRatio != nil && viewport.scale > 1 ? Color(white: 0.898) : .clear)
            .clipped()
            .task(id: zoomFeedback) {
                guard showsZoomLevel, pinchStart == nil else { return }
                do { try await Task.sleep(for: .milliseconds(1200)) } catch { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { showsZoomLevel = false }
            }
            .onKeyPress(keys: ["+", "-", "0"]) { press in
                guard zoomable else { return .ignored }
                if press.key == "0" { setViewport(DrawingViewport()) }
                else { zoomBy(press.key == "+" ? 1.25 : 0.8, at: CGPoint(x: size.width / 2, y: size.height / 2), size: size, canvas: canvasSize) }
                return .handled
            }
        }
        #if os(macOS)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Drawing.canvas)
        .accessibilityIdentifier("drawing-canvas")
        .focusable(zoomable)
        #endif
    }

    private var fitButton: some View {
        Button { setViewport(DrawingViewport()) } label: {
            Image(systemName: "viewfinder")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Color(white: 0.08))
                .frame(width: 44, height: 44)
                .background(.white, in: Circle())
                .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(L10n.Drawing.fitCanvas)
        .accessibilityIdentifier("drawing-fit")
        .help(L10n.Drawing.fitCanvas)
    }

    private var zoomLevelButton: some View {
        Button { setViewport(DrawingViewport()) } label: {
            Text(L10nFormat.percent(Double(viewport.scale)))
                .font(.lexend(14, .semibold)).monospacedDigit()
                .padding(.horizontal, 12)
                .frame(minWidth: 64, minHeight: 44)
                .foregroundStyle(.white)
                .background(Color(white: 0.094), in: Capsule())
                .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
        }
        .buttonStyle(.pressableFlat)
        .accessibilityIdentifier("drawing-zoom-level")
        .accessibilityHint(L10n.Drawing.fitCanvas)
        .help(L10n.Drawing.fitCanvas)
    }

    private func fittedCanvas(in size: CGSize) -> CGSize {
        guard let ratio = canvasAspectRatio else { return size }
        let width = min(size.width, size.height * ratio)
        return CGSize(width: width, height: width / ratio)
    }

    private func setViewport(_ next: DrawingViewport) {
        if showsFit, next.scale != viewport.scale {
            showsZoomLevel = true
            if pinchStart == nil { zoomFeedback += 1 }
        }
        viewport = next
    }

    private func zoomBy(_ ratio: CGFloat, at anchor: CGPoint, size: CGSize, canvas: CGSize) {
        setViewport(viewport.transformed(by: ratio, from: anchor, to: anchor, in: size, canvas: canvas))
    }

    private func add(_ location: CGPoint, begins: Bool, size: CGSize, canvas: CGSize) {
        let point = viewport.canvasPoint(at: location, in: size, canvas: canvas, clamp: !begins || canvasAspectRatio == nil)
        if begins { acceptsStroke = point != nil }
        guard acceptsStroke, let point else { return }
        if tools.eraser {
            func pixel(_ p: InkPoint) -> InkPoint { InkPoint(x: p.x * canvas.width, y: p.y * canvas.height) }
            let hit = pixel(point)
            for (index, stroke) in strokes.enumerated() where !erased.contains(index) {
                let radius = min(canvas.width, canvas.height) * (stroke.width / 2 + 0.025 / viewport.scale)
                if stroke.points.indices.contains(where: {
                    hit.distance(toSegment: pixel(stroke.points[max(0, $0 - 1)]), pixel(stroke.points[$0])) < radius
                }) { erased.insert(index) }
            }
        } else if draft.count < 1024, draft.last.map({ $0.distance(to: point) > 0.0005 }) ?? true {
            if draft.isEmpty { draftWidth = penWidth }
            draft.append(point)
        }
    }

    private func finish(save: Bool, size: CGSize) {
        defer { draft.removeAll(); erased.removeAll(); acceptsStroke = false }
        guard save else { return }
        if tools.eraser, !erased.isEmpty {
            tools.record(strokes)
            strokes = strokes.enumerated().filter { !erased.contains($0.offset) }.map(\.element)
        } else if !tools.eraser, !draft.isEmpty {
            let display = CGSize(width: size.width * viewport.scale, height: size.height * viewport.scale)
            let stroke = InkStroke(color: tools.color, width: draftWidth, points: draft)
            tools.record(strokes)
            strokes.append(tools.correction ? stroke.correctingShape(in: display) : stroke)
        }
    }
}

#if os(iOS)
private struct DrawingTouchSurface: UIViewRepresentable {
    let point: (CGPoint, Bool) -> Void
    let end: (Bool) -> Void
    let pinch: ((UIGestureRecognizer.State, CGPoint, CGPoint, CGFloat) -> Void)?

    func makeUIView(context: Context) -> InputView { InputView() }
    func updateUIView(_ view: InputView, context: Context) {
        view.point = point
        view.end = end
        view.pinch = pinch
        view.isAccessibilityElement = true
        view.accessibilityLabel = L10n.Drawing.canvas
        view.accessibilityIdentifier = "drawing-canvas"
    }

    final class InputView: UIView {
        var point: ((CGPoint, Bool) -> Void)?
        var end: ((Bool) -> Void)?
        var pinch: ((UIGestureRecognizer.State, CGPoint, CGPoint, CGFloat) -> Void)?
        private var tracked: UITouch?
        private var fingers: [UITouch] = []
        private var pinchOrigin: (center: CGPoint, distance: CGFloat)?

        init() {
            super.init(frame: .zero)
            isMultipleTouchEnabled = true
        }

        required init?(coder: NSCoder) { nil }

        private func touchGeometry() -> (center: CGPoint, distance: CGFloat) {
            let first = fingers[0].location(in: self), second = fingers[1].location(in: self)
            return (CGPoint(x: (first.x + second.x) / 2, y: (first.y + second.y) / 2),
                    max(1, hypot(first.x - second.x, first.y - second.y)))
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            if pinch != nil, fingers.count < 2 {
                fingers.append(contentsOf: touches.filter { $0.type == .direct }.prefix(2 - fingers.count))
                if fingers.count == 2 {
                    let origin = touchGeometry()
                    pinchOrigin = origin
                    pinch?(.began, origin.center, origin.center, 1)
                    if tracked?.type == .direct {
                        tracked = nil
                        end?(false)
                    }
                }
            }
            if let pencil = touches.first(where: { $0.type == .pencil }), tracked?.type != .pencil {
                if tracked != nil { end?(false) }
                tracked = pencil
                point?(pencil.location(in: self), true)
            } else if tracked == nil, pinchOrigin == nil, let touch = touches.first(where: {
                pinch == nil || $0.type != .direct || fingers.contains($0)
            }) {
                tracked = touch
                point?(touch.location(in: self), true)
            }
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
            if let origin = pinchOrigin, fingers.contains(where: touches.contains) {
                let current = touchGeometry()
                pinch?(.changed, current.center, origin.center, current.distance / origin.distance)
            }
            guard let touch = tracked, touches.contains(touch) else { return }
            for sample in event?.coalescedTouches(for: touch) ?? [touch] { point?(sample.location(in: self), false) }
        }

        private func finish(_ touches: Set<UITouch>, save: Bool) {
            fingers.removeAll(where: touches.contains)
            if let origin = pinchOrigin, fingers.count < 2 {
                pinchOrigin = nil
                pinch?(save ? .ended : .cancelled, origin.center, origin.center, 1)
            }
            guard let touch = tracked, touches.contains(touch) else { return }
            tracked = nil
            if save { point?(touch.location(in: self), false) }
            end?(save)
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { finish(touches, save: true) }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { finish(touches, save: false) }
    }
}

#else
private struct DrawingPointerSurface: NSViewRepresentable {
    let point: (CGPoint, Bool) -> Void
    let end: () -> Void
    let zoom: ((CGFloat, CGPoint) -> Void)?
    let pan: ((CGPoint) -> Void)?

    func makeNSView(context: Context) -> InputView { InputView() }
    func updateNSView(_ view: InputView, context: Context) {
        view.point = point
        view.end = end
        view.zoom = zoom
        view.pan = pan
    }
    final class InputView: NSView {
        var point: ((CGPoint, Bool) -> Void)?
        var end: (() -> Void)?
        var zoom: ((CGFloat, CGPoint) -> Void)?
        var pan: ((CGPoint) -> Void)?
        override var isFlipped: Bool { true }
        private func location(_ event: NSEvent) -> CGPoint { convert(event.locationInWindow, from: nil) }
        override func mouseDown(with event: NSEvent) { point?(location(event), true) }
        override func mouseDragged(with event: NSEvent) { point?(location(event), false) }
        override func mouseUp(with event: NSEvent) { point?(location(event), false); end?() }
        override func magnify(with event: NSEvent) {
            guard let zoom else { super.magnify(with: event); return }
            zoom(1 + event.magnification, location(event))
        }
        override func scrollWheel(with event: NSEvent) {
            if let pan, !event.modifierFlags.contains(.control) {
                pan(CGPoint(x: -event.scrollingDeltaX, y: event.scrollingDeltaY))
            } else if let zoom {
                zoom(exp(event.scrollingDeltaY / 400), location(event))
            } else {
                super.scrollWheel(with: event)
            }
        }
    }
}
#endif

enum DrawingRendering {
    static func color(_ hex: String) -> CGColor {
        let value = Int(hex.dropFirst(), radix: 16) ?? 0x151515
        return CGColor(red: Double((value >> 16) & 255) / 255, green: Double((value >> 8) & 255) / 255,
                       blue: Double(value & 255) / 255, alpha: 1)
    }

    /// The caller sets up a top-left origin for both preview and exported ink.
    static func paint(_ context: CGContext, strokes: [InkStroke], size: CGSize) {
        context.setLineCap(.round)
        context.setLineJoin(.round)
        for stroke in strokes {
            guard let start = stroke.points.first else { continue }
            let width = min(size.width, size.height) * stroke.width
            let x = start.x * size.width, y = start.y * size.height
            context.setStrokeColor(color(stroke.color))
            context.setLineWidth(width)
            context.beginPath()
            context.move(to: CGPoint(x: x, y: y))
            if stroke.points.count == 1 { context.addLine(to: CGPoint(x: x + 0.01, y: y)) }
            for point in stroke.points.dropFirst() {
                context.addLine(to: CGPoint(x: point.x * size.width, y: point.y * size.height))
            }
            context.strokePath()
        }
    }

    static func flatten(_ base: CGImage?, width: Int, height: Int, strokes: [InkStroke]) throws -> CGImage {
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: PhotoEditRenderer.sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw PhotoEditError.failed }
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        if let base { context.draw(base, in: rect) }
        else { context.setFillColor(CGColor(gray: 1, alpha: 1)); context.fill(rect) }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        paint(context, strokes: strokes, size: rect.size)
        guard let image = context.makeImage() else { throw PhotoEditError.failed }
        return image
    }

    static func png(_ image: CGImage) throws -> Data {
        let bytes = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(bytes, UTType.png.identifier as CFString, 1, nil) else {
            throw PhotoEditError.failed
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw PhotoEditError.failed }
        return bytes as Data
    }
}

struct SketchEditorView: View {
    let onCancel: () -> Void
    let onDone: (Data, DrawingVectors) -> Void
    @State private var strokes: [InkStroke] = []
    @State private var tools = DrawingToolsState()
    @AppStorage("sketchPenWidth") private var penWidth = SketchPenWidth.medium
    @State private var error: String?

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                button(L10n.Common.cancel, "xmark", primary: false, action: onCancel)
                Text(L10n.Drawing.sketch).font(.lexend(16, .semibold))
                Spacer()
                button(L10n.Drawing.addSketch, "checkmark", primary: true) {
                    do {
                        let image = try DrawingRendering.flatten(nil, width: 1440, height: 1080, strokes: strokes)
                        onDone(try DrawingRendering.png(image), DrawingVectors(strokes: strokes))
                    } catch { self.error = L10n.Drawing.saveFailed }
                }.disabled(strokes.isEmpty)
            }
            DrawingCanvas(strokes: $strokes, tools: $tools, zoomable: true, showsFit: true, penWidth: penWidth.width, canvasAspectRatio: 4.0 / 3.0) { Color.white }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            DrawingToolbar(tools: $tools, strokes: $strokes, penWidth: $penWidth)
            if let error { Text(error).font(.lexend(13)) }
        }
        .padding(14)
        .background(Color(white: 0.063).ignoresSafeArea())
        .foregroundStyle(.white)
        .onKeyPress(.escape) { onCancel(); return .handled }
        .accessibilityIdentifier("sketch-editor")
    }

    private func button(_ label: String, _ symbol: String, primary: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 19, weight: .semibold))
                .foregroundStyle(primary ? .black : .white)
                .frame(width: 44, height: 44)
                .background(primary ? .white : Color.white.opacity(0.14), in: Circle())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(label)
        .help(label)
    }
}
