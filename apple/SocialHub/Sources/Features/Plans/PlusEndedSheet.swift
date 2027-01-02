// When Plus ends (Guest and Plus): keep Plus, or go on as a guest on one device. The others are paused
// and keep everything; nothing is deleted. `DevicePausedView` is what a paused device shows instead of
// the app. Behind `GuestPlus`; the server decides (`BillingStatus.deviceChoice`).
//
// Web counterparts: frontend/src/lib/components/PlusEndedSheet.tsx, PlusEndedSheet.css
import SwiftUI
import SocialHubKit

struct PlusEndedSheet: View {
    @Environment(\.theme) private var theme
    let devices: [SecurityDevice]
    let hadPlus: Bool
    let price: String?
    let busy: Bool
    let error: String?
    let keep: () -> Void
    let choose: (SecurityDevice) -> Void
    /// Bring chats over from another device first.
    let history: () -> Void
    let close: () -> Void
    @State private var chosen: SecurityDevice?

    private var title: String {
        guard let chosen else { return hadPlus ? L10n.Billing.endedTitle : L10n.Billing.oneDeviceTitle }
        return chosen.current ? L10n.Billing.endedConfirmThis : L10n.Billing.endedConfirm(device: chosen.label)
    }

    private var note: String {
        if chosen != nil { return L10n.Billing.endedConfirmNote }
        return hadPlus ? L10n.Billing.endedNote : L10n.Billing.oneDeviceNote
    }

    var body: some View {
        RefinedSheet(title: title, note: note, tint: .hex(0x6b3a28),
                     closeDisabled: busy, closeIdentifier: "plus-ended-close", identifier: "plus-ended", close: close) {
            VStack(spacing: 10) {
                if let error { Text(error).font(.lexend(14)).foregroundStyle(theme.ink).multilineTextAlignment(.center) }
                if let chosen { confirm(chosen) } else { options }
            }
            .disabled(busy)
        }
    }

    @ViewBuilder private var options: some View {
        RefinedMainButton(title: hadPlus ? L10n.Billing.endedKeep : L10n.Billing.plusSignUp, icon: .sparkles, maxWidth: .infinity, height: 56, identifier: "plus-ended-keep", action: keep)
        if let price { Text(price).font(.lexend(14)).foregroundStyle(theme.ink.opacity(0.82)) }
        Text(L10n.Billing.endedGuest).font(.lexend(16, .semibold)).foregroundStyle(theme.ink).multilineTextAlignment(.center)
            .padding(.top, 4).accessibilityAddTraits(.isHeader)
        VStack(spacing: 8) {
            ForEach(devices) { device in
                Button { chosen = device } label: { row(device) }
                    .buttonStyle(PressableStyle())
                    .accessibilityIdentifier("plus-ended-device-\(device.id)")
            }
        }
        quiet(L10n.Onboarding.notNow, "plus-ended-later", close)
    }

    @ViewBuilder private func confirm(_ device: SecurityDevice) -> some View {
        RefinedMainButton(title: L10n.Billing.endedGoOn, icon: .check, maxWidth: .infinity, height: 56, identifier: "plus-ended-go-on") { choose(device) }
        if device.current {
            Button(action: history) {
                HStack(spacing: 10) { RefinedIcon(.messageCircle, size: 20); Text(L10n.Billing.endedHistory).font(.lexend(16, .semibold)) }
                    .foregroundStyle(theme.ink).padding(.horizontal, 20)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(Capsule().fill(field)).contentShape(Capsule())
            }
            .buttonStyle(PressableStyle())
            .accessibilityIdentifier("plus-ended-history")
        }
        quiet(L10n.Common.back, "plus-ended-back") { chosen = nil }
    }

    private var field: Color { theme.isDark ? Color.hex(0x100e0e).opacity(0.45) : theme.surface.opacity(0.72) }

    private func row(_ device: SecurityDevice) -> some View {
        HStack(spacing: 14) {
            RefinedIcon(.monitorSmartphone, size: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(device.label).font(.lexend(16))
                if let line = line(device) { Text(line).font(.lexend(14)).opacity(0.82) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            RefinedIcon(.chevronRight, size: 20)
        }
        .foregroundStyle(theme.ink)
        .padding(.horizontal, 18).padding(.vertical, 8)
        .frame(minHeight: 60)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(field))
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func line(_ device: SecurityDevice) -> String? {
        if device.current { return L10n.Settings.securityThisDevice }
        return device.lastSeenAt.map { L10n.Settings.deviceActive(day: SecurityCopy.day($0, now: Date())) }
    }

    private func quiet(_ title: String, _ identifier: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.lexend(16, .semibold)).foregroundStyle(theme.ink)
                .frame(maxWidth: .infinity, minHeight: 48).contentShape(Capsule())
        }
        .buttonStyle(PressableStyle())
        .accessibilityIdentifier(identifier)
    }
}

struct DevicePausedView: View {
    @Environment(\.theme) private var theme
    let price: String?
    let busy: Bool
    let error: String?
    let plus: () -> Void
    let useHere: () -> Void
    /// Get what was written meanwhile from the device in use, before this one takes over.
    let history: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                RefinedIcon(.monitorSmartphone, size: 44)
                Text(L10n.Billing.pausedTitle).font(.lexend(28, .semibold)).accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("device-paused-title")
                Text(L10n.Billing.pausedNote).font(.lexend(16))
                if let error { Text(error).font(.lexend(14)) }
                RefinedMainButton(title: L10n.Billing.pausedPlus, icon: .sparkles, maxWidth: .infinity, height: 56, identifier: "device-paused-plus", action: plus)
                if let price { Text(price).font(.lexend(14)).opacity(0.82) }
                Button(action: useHere) {
                    Text(L10n.Billing.pausedHere).font(.lexend(16, .semibold)).padding(.horizontal, 20)
                        .frame(minHeight: 48).background(Capsule().fill(theme.surfaceStrong)).contentShape(Capsule())
                }
                .buttonStyle(PressableStyle())
                .accessibilityIdentifier("device-paused-here")
                Button(action: history) {
                    Text(L10n.Billing.pausedHistory).font(.lexend(16)).underline().frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
                .accessibilityIdentifier("device-paused-history")
            }
            .foregroundStyle(theme.ink)
            .multilineTextAlignment(.center)
            .frame(maxWidth: 420)
            .padding(.horizontal, 20).padding(.vertical, 32)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center)
        .disabled(busy)
        .background(theme.page.ignoresSafeArea())
        .accessibilityAddTraits(.isModal)
    }
}

/// The sheet when one device has to be chosen, and the page of a paused device over the whole app.
struct PlusEndedHost: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase
    private var store: PlanStore { PlanStore.shared }
    /// The devices stay while the sheet slides away.
    @State private var last: [SecurityDevice] = []
    @State private var bringing = false
    @Environment(\.theme) private var theme

    private var price: String? { store.plusPrices.map { L10n.Billing.keepSafePrice(price: $0.month) } }

    func body(content: Content) -> some View {
        content
            .onChange(of: store.endedDevices, initial: true) { _, devices in if let devices { last = devices } }
            .refinedSheet(isPresented: Binding(get: { store.endedDevices != nil }, set: { if !$0 { store.closeEnded() } })) {
                PlusEndedSheet(devices: store.endedDevices ?? last, hadPlus: store.hadPlus, price: price, busy: store.choosingDevice, error: store.deviceError,
                               keep: { store.closeEnded(); store.startSignup() },
                               choose: { store.useOnly($0) },
                               history: { store.closeEnded(); model.overlay = .menu; model.settingsGroup = .backups },
                               close: store.closeEnded)
            }
            .overlay {
                if store.showsPaused {
                    DevicePausedView(price: price, busy: store.choosingDevice, error: store.deviceError,
                                     plus: store.startSignup, useHere: { store.useOnly(nil) }, history: { bringing = true })
                        .coverPresentation(isPresented: Binding(get: { bringing && model.history != nil }, set: { bringing = $0 })) {
                            if let history = model.history {
                                HistorySetupView(history: history, close: { bringing = false })
                                    .environment(model)
                                    .environment(\.theme, theme)
                                    .presentationBackground(.clear)
                            }
                        }
                        .transition(.opacity)
                        // Looks again by itself: Plus may be back, or this device chosen elsewhere.
                        .task(id: "\(phase == .active)\(store.signup == nil)") {
                            while phase == .active, !Task.isCancelled {
                                await store.refreshQuietly()
                                try? await Task.sleep(for: .seconds(30))
                            }
                        }
                }
            }
            .animation(Motion.fade, value: store.showsPaused)
    }
}
