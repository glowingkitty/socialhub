// Optional profile verification: consent, the live camera check with random head-movement
// prompts (oval guide, progress ring and bar, arrow, live hints), the on-device match, the result
// and the errors, plus the status screen ("Remove verification", "Verify again"). Same copy and
// steps as the web. Opened from the "Verify your profile" card and the settings menu.
//
// Web counterparts: frontend/src/lib/components/VerificationFlow.tsx, VerificationFlow.css,
// frontend/src/lib/verification/state.ts (formatDate)
import AVFoundation
import SwiftUI
import SocialHubKit
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

struct VerificationFlowView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    let close: () -> Void

    @State private var runner: VerificationRunner
    @State private var consent = false

    init(initial: VerificationStep? = nil, verified: Bool, close: @escaping () -> Void) {
        self.close = close
        _runner = State(initialValue: VerificationRunner(initial: initial ?? (verified ? .status : .intro)))
    }

    var body: some View {
        CompactSheet(label: title, maxWidth: 480, onClose: cancel) {
            HStack(alignment: .top) {
                Spacer()
                Button(action: cancel) {
                    Text("×").font(.lexend(20.8)).frame(width: 36, height: 36)
                        .background(Circle().fill(theme.surfaceSoft))
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(L10n.Verification.a11yClose)
                .accessibilityIdentifier("verify-close")
            }
            .frame(height: 0, alignment: .top)
            content
        }
        .accessibilityIdentifier("verify-flow")
        .accessibilityValue(runner.step.name)
        .onChange(of: runner.check?.prompt) { _, prompt in
            // Announce each prompt for VoiceOver users.
            if let prompt { AccessibilityNotification.Announcement(VerificationText.prompt(prompt)).post() }
        }
    }

    private var title: String {
        switch runner.step {
        case .intro: L10n.Verification.introTitle
        case .status, .done: L10n.Verification.verifiedTitle
        case .preparing: L10n.Verification.preparingTitle
        case .camera: L10n.Verification.faceCheck
        case .matching: L10n.Verification.matchingTitle
        case .error(let code): code == "no_match" ? L10n.Verification.noMatchTitle : L10n.Verification.notVerifiedTitle
        }
    }

    private func cancel() {
        runner.cancel()
        close()
    }

    @ViewBuilder private var content: some View {
        switch runner.step {
        case .intro: intro
        case .status: status
        case .preparing: busy(L10n.Verification.preparingTitle, L10n.Verification.preparingBody, cancel: true)
        case .camera: camera
        case .matching: busy(L10n.Verification.matchingTitle, L10n.Verification.matchingBody, cancel: false)
        case let .done(_, expires, demo): done(expires: expires, demo: demo)
        case .error(let code): failure(code)
        }
    }

    private func heading(_ text: String, badge: Bool = false) -> some View {
        HStack(spacing: 6) {
            Text(text).font(.lexend(20, .bold)).foregroundStyle(theme.ink)
            if badge { VerifiedBadgeView(at: model.ownVerifiedBadge?.at) }
        }
        .padding(.trailing, 36)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("verify-title")
    }

    private func paragraph(_ text: String, small: Bool = false) -> some View {
        Text(text).font(.lexend(small ? 14 : 16)).foregroundStyle(small ? theme.muted : theme.ink)
            .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
    }

    private func actions<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 10) {
            Spacer(minLength: 0)
            content()
        }
        .padding(.top, 6)
    }

    // MARK: Steps

    @ViewBuilder private var intro: some View {
        heading(L10n.Verification.introTitle)
        paragraph(L10n.Verification.introBody)
        VStack(alignment: .leading, spacing: 6) {
            ForEach(points, id: \.self) { line in
                HStack(alignment: .top, spacing: 8) {
                    Text("•").foregroundStyle(theme.muted)
                    Text(line).font(.lexend(15)).foregroundStyle(theme.ink).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("verify-points")
        Button { consent.toggle() } label: {
            HStack(alignment: .top, spacing: 10) {
                RoundedRectangle(cornerRadius: 5)
                    .fill(consent ? theme.accent : theme.page)
                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(consent ? theme.accent : theme.muted, lineWidth: 1.5))
                    .overlay { if consent { Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(theme.inverse) } }
                    .frame(width: 20, height: 20)
                    .padding(.top, 2)
                Text(demo ? L10n.Verification.consentDemo : L10n.Verification.consent)
                    .font(.lexend(15, .semibold)).foregroundStyle(theme.ink)
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14).fill(theme.surfaceSoft))
        }
        .buttonStyle(.pressableFlat)
        .accessibilityAddTraits(consent ? [.isSelected] : [])
        .accessibilityValue(consent ? L10n.Verification.a11yChecked : L10n.Verification.a11yUnchecked)
        .accessibilityIdentifier("verify-consent")
        paragraph(L10n.Verification.optional, small: true)
        actions {
            ProfileButton(title: L10n.Common.cancel, kind: .outline, identifier: "verify-cancel", action: cancel)
            ProfileButton(title: L10n.Verification.startCamera, kind: .primary, identifier: "verify-start") {
                if consent { runner.start(model: model) }
            }
            .opacity(consent ? 1 : 0.5)
            .disabled(!consent)
        }
    }

    private var demo: Bool { model.verificationIsDemo }

    private var points: [String] {
        [
            L10n.Verification.pointCamera,
            demo ? L10n.Verification.pointDemo : L10n.Verification.pointCompare,
            L10n.Verification.pointNothingSaved,
            L10n.Verification.pointExpiry,
        ]
    }

    @ViewBuilder private var status: some View {
        heading(L10n.Verification.verifiedTitle, badge: true)
        if let s = model.verificationStatus, let at = s.verifiedAt, let until = s.expiresAt {
            paragraph(L10n.Verification.statusBody(date: VerificationDates.format(at), until: VerificationDates.format(until)))
        }
        actions {
            ProfileButton(title: L10n.Verification.remove, kind: .outline, identifier: "verify-remove") {
                Task {
                    await model.removeVerification()
                    close()
                }
            }
            ProfileButton(title: L10n.Verification.verifyAgain, kind: .primary, identifier: "verify-again") { runner.step = .intro }
        }
    }

    @ViewBuilder private func busy(_ title: String, _ text: String, cancel showCancel: Bool) -> some View {
        heading(title)
        paragraph(text)
        ProgressView().tint(theme.accent).padding(.vertical, 6)
            .accessibilityLabel(title)
        if showCancel {
            actions { ProfileButton(title: L10n.Common.cancel, kind: .outline, identifier: "verify-cancel", action: cancel) }
        }
    }

    @ViewBuilder private var camera: some View {
        let check = runner.check
        let say = Self.instruction(check)
        ZStack {
            if let head = runner.fakeHead {
                SyntheticHeadView(head: head)
            } else {
                CameraPreview(session: runner.camera.session)
            }
            OvalGuide(progress: runner.progress, accent: theme.accent)
            if let prompt = check?.prompt {
                DirectionArrow(direction: prompt, reduced: reduced)
            }
        }
        .aspectRatio(3 / 4, contentMode: .fit)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityHidden(true)
        Text(say)
            .font(.lexend(20, .bold)).foregroundStyle(theme.ink)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 52)
            .accessibilityAddTraits(.updatesFrequently)
            .accessibilityIdentifier("verify-say")
        Text(check?.hint.map(VerificationText.hint) ?? " ")
            .font(.lexend(14.4, .semibold)).foregroundStyle(Color.hex(0xc0392b))
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 22)
            .accessibilityIdentifier("verify-hint")
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(theme.surfaceSoft)
                Capsule().fill(theme.accent).frame(width: proxy.size.width * runner.progress)
            }
        }
        .frame(height: 8)
        .accessibilityElement()
        .accessibilityLabel(L10n.Verification.a11yProgress)
        .accessibilityValue(L10n.Verification.a11yPercent(percent: percentText))
        .accessibilityIdentifier("verify-progress")
        actions { ProfileButton(title: L10n.Common.cancel, kind: .outline, identifier: "verify-cancel", action: cancel) }
    }

    private var percentText: String { String(Int((runner.progress * 100).rounded())) }

    /// Web `instruction`.
    static func instruction(_ check: LivenessCheck?) -> String {
        guard let check else { return L10n.Verification.startingCamera }
        switch check.phase {
        case .warmup: return L10n.Verification.warmup
        case let .center(index, _): return index >= check.challenges.count ? L10n.Verification.lookStraightFinish : L10n.Verification.lookStraight
        case .waiting: return L10n.Verification.holdStill
        case let .prompt(index, _, _, _): return VerificationText.prompt(check.challenges[index].direction)
        case .passed: return L10n.Common.done
        case .failed: return ""
        }
    }

    @ViewBuilder private func done(expires: Date, demo: Bool) -> some View {
        heading(L10n.Verification.verifiedTitle, badge: true)
        paragraph(L10n.Verification.doneBody(until: VerificationDates.format(expires)))
        if demo {
            paragraph(L10n.Verification.doneDemoDevice, small: true)
        }
        actions { ProfileButton(title: L10n.Common.done, kind: .primary, identifier: "verify-done", action: close) }
    }

    @ViewBuilder private func failure(_ code: String) -> some View {
        heading(code == "no_match" ? L10n.Verification.noMatchTitle : L10n.Verification.notVerifiedTitle)
        paragraph(VerificationText.error(code))
            .accessibilityIdentifier("verify-error")
        actions {
            ProfileButton(title: L10n.Common.close, kind: .outline, identifier: "verify-error-close", action: cancel)
            if code != "no_private_photo", code != "camera_missing" {
                ProfileButton(title: L10n.Common.retry, kind: .primary, identifier: "verify-try-again") { runner.step = .intro }
            }
        }
    }
}

/// UI tests: `-SHVerificationPreview no_match|matching|done` opens the flow at that step
/// (the screenshots that pair with the web component previews).
enum VerificationPreview {
    static var launch: VerificationStep? {
        let args = ProcessInfo.processInfo.arguments
        guard args.contains("-SHUITest"), let i = args.firstIndex(of: "-SHVerificationPreview"), args.indices.contains(i + 1) else { return nil }
        switch args[i + 1] {
        case "matching": return .matching
        case "done":
            let at = Date(timeIntervalSince1970: 1_795_824_000 - 365 * 86400)
            return .done(verifiedAt: at, expiresAt: Date(timeIntervalSince1970: 1_795_824_000), demo: false)
        case let code: return .error(code)
        }
    }
}

enum VerificationDates {
    /// Web `formatDate` ("28 November 2026").
    static func format(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.wide).year().locale(L10n.locale))
    }
}

// MARK: Camera stage

/// The oval guide with the dimmed surround and the progress ring.
private struct OvalGuide: View {
    let progress: Double
    let accent: Color

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width, h = proxy.size.height
            let oval = CGRect(x: w * 0.15, y: h * 0.125, width: w * 0.7, height: h * 0.7)
            let ring = oval.insetBy(dx: -w * 0.023, dy: -w * 0.023)
            ZStack {
                Path { p in
                    p.addRect(CGRect(origin: .zero, size: proxy.size))
                    p.addEllipse(in: oval)
                }
                .fill(Color.black.opacity(0.5), style: FillStyle(eoFill: true))
                Ellipse().path(in: ring).stroke(Color.white.opacity(0.35), lineWidth: 5)
                Ellipse().path(in: ring)
                    .trimmedPath(from: 0, to: max(0, min(1, progress)))
                    .stroke(accent, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90), anchor: UnitPoint(x: ring.midX / max(w, 1), y: ring.midY / max(h, 1)))
            }
        }
    }
}

/// The prompt's arrow at the matching edge (mirrored preview: your left is the screen's left).
private struct DirectionArrow: View {
    @Environment(\.theme) private var theme
    let direction: HeadDirection
    let reduced: Bool
    @State private var nudge = false

    var body: some View {
        let alignment: Alignment = switch direction {
        case .left: .leading
        case .right: .trailing
        case .up: .top
        case .down: .bottom
        }
        let offset: CGSize = switch direction {
        case .left: CGSize(width: -6, height: 0)
        case .right: CGSize(width: 6, height: 0)
        case .up: CGSize(width: 0, height: -6)
        case .down: CGSize(width: 0, height: 6)
        }
        Text(VerificationText.arrow(direction))
            .font(.system(size: 35, weight: .bold))
            .foregroundStyle(theme.inverse)
            .frame(width: 64, height: 64)
            .background(Circle().fill(theme.accent))
            .shadow(color: theme.buttonShadow, radius: 2, y: 2)
            .offset(nudge && !reduced ? offset : .zero)
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
            .accessibilityIdentifier("verify-arrow-\(direction.rawValue)")
            .onAppear {
                guard !reduced else { return }
                withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { nudge = true }
            }
    }
}

/// UI tests: a simple drawn head following the synthetic pose (mirrored like the preview).
private struct SyntheticHeadView: View {
    let head: FakeHead

    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.hex(0x2f3b4a)))
            guard head.faces > 0 else { return }
            let cx = size.width / 2, cy = size.height * 0.48, s = size.width / 640
            // Mirrored: a turn to the person's left moves the face to the screen's left.
            let dx = -sin(head.yaw * .pi / 180) * 70 * s, dy = -sin(head.pitch * .pi / 180) * 60 * s
            context.fill(Path(ellipseIn: CGRect(x: cx - 160 * s, y: cy - 205 * s, width: 320 * s, height: 410 * s)), with: .color(.hex(0xd9a877)))
            for ex in [-60.0, 60.0] {
                context.fill(Path(ellipseIn: CGRect(x: cx + ex * s + dx * 0.6 - 18 * s, y: cy - 45 * s + dy * 0.6 - 12 * s, width: 36 * s, height: 24 * s)), with: .color(.hex(0x3a2a20)))
            }
            context.fill(Path(ellipseIn: CGRect(x: cx + dx - 20 * s, y: cy + 20 * s + dy - 30 * s, width: 40 * s, height: 60 * s)), with: .color(.hex(0xc18a5c)))
            var mouth = Path()
            mouth.addArc(center: CGPoint(x: cx + dx * 0.7, y: cy + 80 * s + dy * 0.7), radius: 50 * s,
                         startAngle: .degrees(27), endAngle: .degrees(153), clockwise: false)
            context.stroke(mouth, with: .color(.hex(0x8a4b3a)), lineWidth: 7 * s)
        }
    }
}

/// The live front-camera preview, mirrored like a mirror.
private struct CameraPreview {
    let session: AVCaptureSession
}

#if canImport(UIKit)
extension CameraPreview: UIViewRepresentable {
    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.preview.session = session
        view.preview.videoGravity = .resizeAspectFill
        view.backgroundColor = .black
        return view
    }
    func updateUIView(_ view: PreviewView, context: Context) {}
}
#elseif canImport(AppKit)
extension CameraPreview: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        // macOS doesn't mirror the preview by default: mirror it like the iOS front camera.
        if let connection = layer.connection, connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = true
        }
        view.layer = layer
        view.wantsLayer = true
        return view
    }
    func updateNSView(_ view: NSView, context: Context) {}
}
#endif
