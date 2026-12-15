// Web counterpart for manual entry: frontend/src/lib/components/Diagnostics.tsx.
import SocialHubKit
import SwiftUI
#if os(iOS)
import CoreMotion
import UIKit

@MainActor
private final class DiagnosticShakeDetector {
    private let motion = CMMotionManager()
    private var lastPeak: TimeInterval = 0

    func start(onShake: @escaping @MainActor () -> Void) {
        guard motion.isAccelerometerAvailable, !motion.isAccelerometerActive else { return }
        motion.accelerometerUpdateInterval = 0.06
        motion.startAccelerometerUpdates(to: .main) { [weak self] data, _ in
            guard let data else { return }
            let a = data.acceleration
            guard a.x * a.x + a.y * a.y + a.z * a.z > 7.3 else { return }
            let now = data.timestamp
            Task { @MainActor in
                guard let self, self.motion.isAccelerometerActive else { return }
                if (0.12...0.55).contains(now - self.lastPeak) {
                    self.lastPeak = now + 2
                    onShake()
                } else if now > self.lastPeak {
                    self.lastPeak = now
                }
            }
        }
    }

    func stop() {
        motion.stopAccelerometerUpdates()
        lastPeak = 0
    }
}
#endif

struct DiagnosticTriggers: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @Environment(\.theme) private var theme
    #if os(iOS)
    @State private var shake = DiagnosticShakeDetector()
    @State private var hint: UUID?
    #endif

    private var presentingForm: Bool {
        model.sectionModalOpen || model.section == .addContact || model.communitySheet != nil || model.itemSheet != nil || model.mapClusterSheet != nil
            || !model.chromeHolds.isEmpty || model.guest.signupOpen || model.appLock.locked
    }

    func body(content: Content) -> some View {
        content
            .task(id: phase) {
                let diagnostics = Diagnostics.shared
                if phase == .active {
                    await diagnostics.environment()
                    while !Task.isCancelled {
                        try? await diagnostics.log.flush()
                        do { try await Task.sleep(for: .seconds(30)) } catch { break }
                    }
                } else {
                    try? await diagnostics.log.flush()
                }
            }
            #if os(iOS)
            .onChange(of: phase, initial: true) { _, value in
                if value == .active {
                    shake.start { if !presentingForm { model.openProblemReport() } }
                }
                else { shake.stop(); hint = nil }
            }
            .onDisappear { shake.stop() }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.userDidTakeScreenshotNotification)) { _ in
                if !presentingForm { hint = UUID() }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
                Diagnostics.record(.console, [1])
            }
            .onChange(of: presentingForm) { _, open in if open { hint = nil } }
            .task(id: hint) {
                guard let current = hint else { return }
                do { try await Task.sleep(for: .seconds(6)) } catch { return }
                if hint == current { hint = nil }
            }
            .overlay(alignment: .top) {
                if hint != nil && !presentingForm && model.settingsGroup != .reportProblem {
                    Button {
                        hint = nil
                        model.openProblemReport()
                    } label: {
                        Text(L10n.Settings.diagnosticsScreenshotHint)
                            .font(.lexend(13, .semibold))
                            .foregroundStyle(theme.ink)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .background(theme.surfaceSoft, in: Capsule())
                    }
                    .buttonStyle(.pressable)
                    .padding(.top, 56)
                    .accessibilityIdentifier("diagnostics-screenshot-hint")
                }
            }
            #endif
    }
}
