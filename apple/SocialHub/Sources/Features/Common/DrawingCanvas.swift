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
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Drawing.tools)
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
    @ViewBuilder var background: () -> Background
    @State private var draft: [InkPoint] = []
    @State private var erased: Set<Int> = []
    @State private var scale: CGFloat = 1
    @State private var offset = CGPoint.zero
    @State private var pinchStart: (scale: CGFloat, offset: CGPoint)?

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack(alignment: .topLeading) {
                ZStack {
                    background()
                    Canvas { context, canvasSize in
                        context.withCGContext { cg in
                            var visible = strokes.enumerated().filter { !erased.contains($0.offset) }.map(\.element)
                            if !draft.isEmpty { visible.append(InkStroke(color: tools.color, width: 0.012, points: draft)) }
                            DrawingRendering.paint(cg, strokes: visible, size: canvasSize)
                        }
                    }
                }
                .frame(width: size.width, height: size.height)
                .scaleEffect(scale, anchor: .topLeading)
                .offset(x: offset.x, y: offset.y)
                .allowsHitTesting(false)
                #if os(iOS)
                DrawingTouchSurface(
                    point: { add($0, size: size) },
                    end: { finish(save: $0, size: size) },
                    pinch: { phase, center, start, ratio in
                        if !zoomable { return }
                        switch phase {
                        case .began:
                            finish(save: false, size: size)
                            pinchStart = (scale, offset)
                        case .changed: magnify(ratio, at: start, toward: center, size: size)
                        default: pinchStart = nil
                        }
                    })
                #else
                DrawingPointerSurface(point: { add($0, size: size) }, end: { finish(save: true, size: size) },
                                      zoom: zoomable ? { zoomBy($0, at: $1, size: size) } : nil)
                #endif
            }
            .clipped()
            .onKeyPress(keys: ["+", "-", "0"]) { press in
                guard zoomable else { return .ignored }
                if press.key == "0" { scale = 1; offset = .zero }
                else { zoomBy(press.key == "+" ? 1.25 : 0.8, at: CGPoint(x: size.width / 2, y: size.height / 2), size: size) }
                return .handled
            }
        }
        #if os(macOS)
        .accessibilityElement()
        .accessibilityLabel(L10n.Drawing.canvas)
        .accessibilityIdentifier("drawing-canvas")
        .focusable(zoomable)
        #endif
    }

    private func zoomBy(_ ratio: CGFloat, at anchor: CGPoint, size: CGSize) {
        pinchStart = (scale, offset)
        magnify(ratio, at: anchor, toward: anchor, size: size)
        pinchStart = nil
    }

    private func magnify(_ ratio: CGFloat, at start: CGPoint, toward center: CGPoint, size: CGSize) {
        guard let previous = pinchStart else { return }
        let next = max(1, min(5, previous.scale * ratio))
        func position(_ a: CGFloat, _ b: CGFloat, _ old: CGFloat, _ length: CGFloat) -> CGFloat {
            max(length * (1 - next), min(0, b - (a - old) * next / previous.scale))
        }
        scale = next
        offset = CGPoint(x: position(start.x, center.x, previous.offset.x, size.width),
                         y: position(start.y, center.y, previous.offset.y, size.height))
    }

    private func add(_ location: CGPoint, size: CGSize) {
        guard pinchStart == nil, size.width > 0, size.height > 0 else { return }
        let point = InkPoint(x: min(1, max(0, (location.x - offset.x) / (size.width * scale))),
                             y: min(1, max(0, (location.y - offset.y) / (size.height * scale))))
        if tools.eraser {
            func pixel(_ p: InkPoint) -> InkPoint { InkPoint(x: p.x * size.width, y: p.y * size.height) }
            let hit = pixel(point)
            for (index, stroke) in strokes.enumerated() where !erased.contains(index) {
                let radius = min(size.width, size.height) * (stroke.width / 2 + 0.025 / scale)
                if stroke.points.indices.contains(where: {
                    hit.distance(toSegment: pixel(stroke.points[max(0, $0 - 1)]), pixel(stroke.points[$0])) < radius
                }) { erased.insert(index) }
            }
        } else if draft.count < 1024, draft.last.map({ $0.distance(to: point) > 0.0005 }) ?? true {
            draft.append(point)
        }
    }

    private func finish(save: Bool, size: CGSize) {
        defer { draft.removeAll(); erased.removeAll() }
        guard save else { return }
        if tools.eraser, !erased.isEmpty {
            tools.record(strokes)
            strokes = strokes.enumerated().filter { !erased.contains($0.offset) }.map(\.element)
        } else if !tools.eraser, !draft.isEmpty {
            let w = size.width * scale, h = size.height * scale
            let points = tools.correction && w > 0 && h > 0
                ? ShapeCorrection.correct(draft.map { InkPoint(x: $0.x * w, y: $0.y * h) }).map { InkPoint(x: $0.x / w, y: $0.y / h) }
                : draft
            tools.record(strokes)
            strokes.append(InkStroke(color: tools.color, width: 0.012, points: points))
        }
    }
}

#if os(iOS)
private struct DrawingTouchSurface: UIViewRepresentable {
    let point: (CGPoint) -> Void
    let end: (Bool) -> Void
    let pinch: (UIGestureRecognizer.State, CGPoint, CGPoint, CGFloat) -> Void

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
        var point: ((CGPoint) -> Void)?
        var end: ((Bool) -> Void)?
        var pinch: ((UIGestureRecognizer.State, CGPoint, CGPoint, CGFloat) -> Void)?
        private var tracked: UITouch?
        private var origin = CGPoint.zero

        init() {
            super.init(frame: .zero)
            isMultipleTouchEnabled = true
            let gesture = UIPinchGestureRecognizer(target: self, action: #selector(zoom(_:)))
            gesture.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
            addGestureRecognizer(gesture)
        }

        required init?(coder: NSCoder) { nil }

        @objc private func zoom(_ gesture: UIPinchGestureRecognizer) {
            let center = gesture.location(in: self)
            if gesture.state == .began { origin = center; tracked = nil }
            pinch?(gesture.state, center, origin, gesture.scale)
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard tracked == nil, let touch = touches.first(where: { $0.type == .pencil }) ?? touches.first else { return }
            tracked = touch
            point?(touch.location(in: self))
        }
        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard let touch = tracked, touches.contains(touch) else { return }
            for sample in event?.coalescedTouches(for: touch) ?? [touch] { point?(sample.location(in: self)) }
        }
        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard let touch = tracked, touches.contains(touch) else { return }
            tracked = nil
            point?(touch.location(in: self))
            end?(true)
        }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard let touch = tracked, touches.contains(touch) else { return }
            tracked = nil
            end?(false)
        }
    }
}
#else
private struct DrawingPointerSurface: NSViewRepresentable {
    let point: (CGPoint) -> Void
    let end: () -> Void
    let zoom: ((CGFloat, CGPoint) -> Void)?

    func makeNSView(context: Context) -> InputView { InputView() }
    func updateNSView(_ view: InputView, context: Context) {
        view.point = point
        view.end = end
        view.zoom = zoom
    }
    final class InputView: NSView {
        var point: ((CGPoint) -> Void)?
        var end: (() -> Void)?
        var zoom: ((CGFloat, CGPoint) -> Void)?
        override var isFlipped: Bool { true }
        private func location(_ event: NSEvent) -> CGPoint { convert(event.locationInWindow, from: nil) }
        override func mouseDown(with event: NSEvent) { point?(location(event)) }
        override func mouseDragged(with event: NSEvent) { point?(location(event)) }
        override func mouseUp(with event: NSEvent) { point?(location(event)); end?() }
        override func magnify(with event: NSEvent) {
            guard let zoom else { super.magnify(with: event); return }
            zoom(1 + event.magnification, location(event))
        }
        override func scrollWheel(with event: NSEvent) {
            guard let zoom else { super.scrollWheel(with: event); return }
            zoom(exp(event.scrollingDeltaY / 400), location(event))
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
            DrawingCanvas(strokes: $strokes, tools: $tools) { Color.white }
                .aspectRatio(4.0 / 3.0, contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            DrawingToolbar(tools: $tools, strokes: $strokes)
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
