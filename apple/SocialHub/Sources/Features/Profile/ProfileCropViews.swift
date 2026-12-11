// Crop before upload (docs/specs/profile-images.md "Crop before upload", owner request of
// 5 Dec 2026):
// - `ProfileCropEditor`: one editor for both shapes. A profile picture gets a square frame with
//   its circle; a background gets the header's wide frame with its curved bottom edge and the
//   dashed portrait hint. The whole picture stays visible around the frame: dimmed outside the
//   frame, more lightly in the frame's corners outside the circle or the curve. Drag to move,
//   pinch or the zoom slider to zoom, arrow keys and +/− with a keyboard; VoiceOver adjusts the
//   zoom and has actions to move. Only what is inside the frame is prepared and uploaded
//   (ProfileImageProcessing.preparePicture / prepareBackground with the crop).
// - `CroppedProfileMedia`: full screen shows exactly what the circle or the header shows. New
//   pictures are the crop already; older ones stored whole are cut to the stored crop here.
//
// Web counterparts: frontend/src/lib/components/ProfileCropEditor.tsx/.css,
// frontend/src/lib/profile-crop.ts, frontend/src/lib/use-cropped-image.ts
import CoreGraphics
import SwiftUI
import SocialHubKit

/// Web `.pce` overlay fills: #101013 at b8 outside the frame, at 66 in its corners.
private let cropShade = Color.hex(0x101013)

struct ProfileCropEditor: View {
    @Environment(\.theme) private var theme
    let path: String
    let shape: CropShape
    @Binding var point: CropPoint
    let label: String
    let zoomLabel: String
    var disabled = false
    var annotation: Binding<[InkStroke]>? = nil
    @State private var drawing = false
    @State private var tools = DrawingToolsState()
    private var drawingEnabled: Bool { drawing && annotation != nil && !disabled }
    @State private var dragStart: CropPoint?
    @State private var pinchStart: CropPoint?

    private var image: CGImage? { BackgroundImageCache.image(path) }

    var body: some View {
        VStack(spacing: 8) {
            stage
            if annotation != nil {
                Button {
                    tools.resetHistory()
                    drawing.toggle()
                } label: {
                    Label(L10n.Profile.draw, systemImage: "pencil")
                        .font(.lexend(14, .medium)).padding(.horizontal, 12).frame(height: 44)
                        .background(theme.surfaceStrong, in: Capsule())
                }
                .buttonStyle(.pressable)
                .disabled(disabled || image == nil)
                .accessibilityAddTraits(drawingEnabled ? .isSelected : [])
                .accessibilityIdentifier("profile-draw")
            }
            if drawingEnabled, let image {
                DrawingToolbar(tools: $tools, strokes: projected(image))
            } else {
                ZoomSlider(value: Binding(get: { point.zoom }, set: { point = CropPoint(x: point.x, y: point.y, zoom: $0).cleaned }),
                       label: zoomLabel, disabled: disabled, identifier: "profile-crop-zoom-\(shape.rawValue)")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("profile-crop-editor-\(shape.rawValue)")
    }

    /// Web: the picture stage is square (max-height min(70dvh, 520px)), the header one 16:11
    /// (max-height min(60dvh, 460px)).
    private var stage: some View {
        Color.clear
            .aspectRatio(shape == .picture ? 1 : 16.0 / 11.0, contentMode: .fit)
            .frame(maxHeight: shape == .picture ? 520 : 460)
            .overlay {
                GeometryReader { proxy in
                    let stageSize = (width: Double(proxy.size.width), height: Double(proxy.size.height))
                    let frame = ProfileCrop.frame(in: stageSize, aspect: shape.aspect)
                    ZStack(alignment: .topLeading) {
                        if let image {
                            let natural = (width: Double(image.width), height: Double(image.height))
                            let layout = ProfileCrop.layout(natural: natural, frame: (frame.width, frame.height), point: point)
                            Image(decorative: image, scale: 1)
                                .resizable()
                                .frame(width: layout.image.width, height: layout.image.height)
                                .offset(x: frame.x + layout.image.x, y: frame.y + layout.image.y)
                            if annotation != nil {
                                let strokes = projected(image)
                                Group {
                                    if drawingEnabled {
                                        DrawingCanvas(strokes: strokes, tools: $tools, zoomable: true) {
                                            Image(decorative: image, scale: 1).resizable()
                                                .frame(width: layout.image.width, height: layout.image.height)
                                                .position(x: layout.image.x + layout.image.width / 2,
                                                          y: layout.image.y + layout.image.height / 2)
                                        }
                                    } else {
                                        Canvas { context, size in
                                            context.withCGContext { DrawingRendering.paint($0, strokes: strokes.wrappedValue, size: size) }
                                        }.allowsHitTesting(false)
                                    }
                                }
                                .frame(width: frame.width, height: frame.height)
                                .clipped()
                                .offset(x: frame.x, y: frame.y)
                            }
                        }
                        overlay(frame: frame)
                    }
                    .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
                    .contentShape(Rectangle())
                    .gesture(drag(frame: frame), including: disabled ? .none : drawingEnabled ? .subviews : .all)
                    .simultaneousGesture(pinch, including: disabled ? .none : drawingEnabled ? .subviews : .all)
                }
            }
            .background(cropShade)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .opacity(disabled ? 0.7 : 1)
            .accessibilityElement(children: drawingEnabled ? .contain : .ignore)
            .accessibilityLabel(label)
            .accessibilityHint(ProfileCrop.hint)
            .accessibilityValue("\(point.zoomPercent) %")
            .accessibilityAddTraits(.isImage)
            .accessibilityAdjustableAction { direction in
                guard !disabled, !drawingEnabled else { return }
                switch direction {
                case .increment: point = point.nudged(zoom: 0.1)
                case .decrement: point = point.nudged(zoom: -0.1)
                @unknown default: break
                }
            }
            .accessibilityAction(named: "Move left") { if !disabled { point = point.nudged(dx: -0.1) } }
            .accessibilityAction(named: "Move right") { if !disabled { point = point.nudged(dx: 0.1) } }
            .accessibilityAction(named: "Move up") { if !disabled { point = point.nudged(dy: -0.1) } }
            .accessibilityAction(named: "Move down") { if !disabled { point = point.nudged(dy: 0.1) } }
            .accessibilityIdentifier("profile-crop-\(shape.rawValue)")
            .focusable(!disabled)
            .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow, "+", "=", "-", "_"]) { press in
                guard !disabled, !drawingEnabled else { return .ignored }
                let step = press.modifiers.contains(.shift) ? 0.1 : 0.02
                switch press.key {
                case .leftArrow: point = point.nudged(dx: -step)
                case .rightArrow: point = point.nudged(dx: step)
                case .upArrow: point = point.nudged(dy: -step)
                case .downArrow: point = point.nudged(dy: step)
                case "+", "=": point = point.nudged(zoom: 0.1)
                default: point = point.nudged(zoom: -0.1)
                }
                return .handled
            }
    }

    private func projected(_ image: CGImage) -> Binding<[InkStroke]> {
        let width = Double(image.width), height = Double(image.height)
        let rect = ProfileCrop.rect(width: width, height: height, aspect: shape.aspect, point: point)
        return Binding {
            (annotation?.wrappedValue ?? []).map { $0.projected(width: width, height: height, crop: rect) }
        } set: { strokes in
            annotation?.wrappedValue = strokes.map { $0.projected(width: width, height: height, crop: rect, inverse: true) }
        }
    }

    /// Dimmed outside the frame, lighter in the frame's corners outside the circle or curve;
    /// white outlines; the dashed portrait hint in the header (web `data-overlay` paths).
    private func overlay(frame: CropRect) -> some View {
        let box = CGRect(x: frame.x, y: frame.y, width: frame.width, height: frame.height)
        let inner = innerShape(box)
        return Canvas { context, size in
            var outside = Path(CGRect(origin: .zero, size: size))
            outside.addRect(box)
            context.fill(outside, with: .color(cropShade.opacity(0xb8 / 255)), style: FillStyle(eoFill: true))
            var corners = context
            corners.clip(to: Path(box))
            var cornerPath = Path(box)
            cornerPath.addPath(inner)
            corners.fill(cornerPath, with: .color(cropShade.opacity(0x66 / 255)), style: FillStyle(eoFill: true))
            context.stroke(Path(box), with: .color(.white.opacity(0.9)), lineWidth: 1.5)
            var edge = context
            edge.clip(to: Path(box))
            edge.stroke(inner, with: .color(.white), lineWidth: 2)
            if shape == .header {
                let hint = ProfileHeaderCircle.editorPortrait(in: box.size).offsetBy(dx: box.minX, dy: box.minY)
                context.stroke(Path(ellipseIn: hint), with: .color(.white.opacity(0.8)), style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// The circle a picture shows, or the header's curved bottom edge.
    private func innerShape(_ box: CGRect) -> Path {
        if shape == .picture { return Path(ellipseIn: box) }
        return Path(ellipseIn: ProfileHeaderCircle.editorEllipse(in: box.size).offsetBy(dx: box.minX, dy: box.minY))
    }

    private func drag(frame: CropRect) -> some Gesture {
        DragGesture(minimumDistance: 1)
            .onChanged { value in
                guard let image else { return }
                let start = dragStart ?? point
                if dragStart == nil { dragStart = point }
                point = ProfileCrop.moved(start, dx: value.translation.width, dy: value.translation.height,
                                          natural: (Double(image.width), Double(image.height)), frame: (frame.width, frame.height))
            }
            .onEnded { _ in dragStart = nil }
    }

    private var pinch: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                let start = pinchStart ?? point
                if pinchStart == nil { pinchStart = point }
                point = CropPoint(x: start.x, y: start.y, zoom: start.zoom * value.magnification).cleaned
            }
            .onEnded { _ in pinchStart = nil }
    }
}

// MARK: Full screen

/// Decoded crops of stored pictures for full screen (older pictures stored whole).
@MainActor
private enum CroppedImageCache {
    private static let cache = NSCache<NSString, CGImage>()

    static func image(_ image: CGImage, key: String, shape: CropShape, point: CropPoint) -> CGImage {
        let id = "\(key)|\(shape.rawValue)|\(point.x),\(point.y),\(point.zoom)" as NSString
        if let hit = cache.object(forKey: id) { return hit }
        guard let rect = ProfileCrop.displayRect(width: Double(image.width), height: Double(image.height), shape: shape, point: point),
              let cut = image.cropping(to: CGRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height).integral) else { return image }
        cache.setObject(cut, forKey: id)
        return cut
    }
}

/// Exactly what the header (or the circle) shows of a stored background or picture, fitted to
/// the screen: `point` is the stored crop of an older picture saved whole (new ones are the crop).
struct CroppedProfileMedia: View {
    let path: String
    let shape: CropShape
    var point: CropPoint = .center
    @State private var remote: CGImage?

    var body: some View {
        Group {
            if ProfileImageStore.isPath(path), let image = BackgroundImageCache.image(path) {
                fitted(CroppedImageCache.image(image, key: path, shape: shape, point: point))
            } else if let url = URL(string: path), url.scheme == "https" || url.scheme == "http" {
                Group {
                    if let remote { fitted(CroppedImageCache.image(remote, key: path, shape: shape, point: point)) } else { ProgressView() }
                }
                .task(id: path) {
                    guard let (data, response) = try? await URLSession.shared.data(from: url),
                          (response as? HTTPURLResponse)?.statusCode == 200 else { return }
                    remote = ProfileImageProcessing.whole(data, pixels: ProfileBackgrounds.headerEdge)
                }
            } else {
                // A demo cover or drawn picture: its centred crop of the shape.
                Color.clear
                    .aspectRatio(shape.aspect, contentMode: .fit)
                    .overlay { WebPhoto(path: path) }
                    .clipped()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isImage)
        .accessibilityIdentifier("profile-media-full-\(shape.rawValue)")
    }

    private func fitted(_ image: CGImage) -> some View {
        Image(decorative: image, scale: 1)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .accessibilityValue("\(image.width) × \(image.height)")
    }
}
