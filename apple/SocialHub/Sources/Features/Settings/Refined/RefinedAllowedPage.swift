// Settings → Account → What you've allowed: the device's permissions and the networks posts also go to.
// The first tap asks; afterwards only the system's own settings can change it, so a tap opens those.
//
// Web counterpart: frontend/src/lib/components/refined-settings/AccountPages.tsx (AllowedPage)
import AVFoundation
import Contacts
import CoreLocation
import SwiftUI
import UserNotifications
import SocialHubKit
#if os(iOS)
import UIKit
#endif

enum DevicePermission: String, CaseIterable, Identifiable {
    case location, contacts, camera, microphone, notifications

    enum State { case unasked, on, off }

    var id: String { rawValue }
    var icon: LucideIcon {
        switch self {
        case .location: .mapPin
        case .contacts: .bookUser
        case .camera: .camera
        case .microphone: .mic
        case .notifications: .bell
        }
    }
    var title: String {
        switch self {
        case .location: L10n.Account.location
        case .contacts: L10n.Account.contacts
        case .camera: L10n.Account.camera
        case .microphone: L10n.Account.microphone
        case .notifications: L10n.Account.notifications
        }
    }
    var why: String {
        switch self {
        case .location: L10n.Account.locationWhy
        case .contacts: L10n.Account.contactsWhy
        case .camera: L10n.Account.cameraWhy
        case .microphone: L10n.Account.microphoneWhy
        case .notifications: L10n.Account.notificationsWhy
        }
    }

    @MainActor func state() -> State {
        switch self {
        case .location:
            let status = CLLocationManager().authorizationStatus
            return status == .notDetermined ? .unasked : status == .denied || status == .restricted ? .off : .on
        case .contacts:
            let status = CNContactStore.authorizationStatus(for: .contacts)
            return status == .notDetermined ? .unasked : status == .denied || status == .restricted ? .off : .on
        case .camera: return Self.capture(.video)
        case .microphone: return Self.capture(.audio)
        case .notifications:
            switch ChatReminders.shared.permission {
            case .notDetermined: return .unasked
            case .denied: return .off
            default: return .on
            }
        }
    }

    private static func capture(_ type: AVMediaType) -> State {
        switch AVCaptureDevice.authorizationStatus(for: type) {
        case .notDetermined: .unasked
        case .authorized: .on
        default: .off
        }
    }

    /// The system's own question, shown by the system only once.
    @MainActor func ask() async {
        switch self {
        case .location: _ = try? await LocationFetcher().current()
        case .contacts: _ = try? await CNContactStore().requestAccess(for: .contacts)
        case .camera: _ = await AVCaptureDevice.requestAccess(for: .video)
        case .microphone: _ = await AVCaptureDevice.requestAccess(for: .audio)
        case .notifications:
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
            await ChatReminders.shared.refreshPermission()
            if state() == .on { AlertPushes.shared.registerAgain() }
        }
    }

    var settingsURL: URL? {
        #if os(iOS)
        return URL(string: self == .notifications ? UIApplication.openNotificationSettingsURLString : UIApplication.openSettingsURLString)
        #else
        switch self {
        case .location: return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices") // i18n-ignore: system URL
        case .contacts: return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Contacts") // i18n-ignore: system URL
        case .camera: return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") // i18n-ignore: system URL
        case .microphone: return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") // i18n-ignore: system URL
        case .notifications: return URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") // i18n-ignore: system URL
        }
        #endif
    }
}

struct RefinedAllowedPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var phase
    @State private var states: [DevicePermission: DevicePermission.State] = [:]
    @State private var stopping: BufferAccount?
    @State private var busy = false
    @State private var error = ""

    private static let testing = ProcessInfo.processInfo.arguments.contains("-SHUITest")

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            RefinedFacts([(.hand, L10n.Account.allowedIntro)]).padding(.horizontal, 6)
            RefinedSettingsSection(title: L10n.Account.onThisDevice) {
                RefinedCard {
                    ForEach(DevicePermission.allCases) { permission in
                        RefinedSettingsSwitch(tile: .icon(permission.icon), permission.title, detail: permission.why,
                                              isOn: states[permission] == .on, identifier: "allowed-\(permission.rawValue)") { _ in change(permission) }
                    }
                }
            }
            if let buffer = model.buffer, buffer.connected, model.bufferSession != nil { networks(buffer) }
        }
        .refinedHue(.safety)
        .task {
            await refresh()
            if model.buffer == nil, let live = model.bufferSession { model.buffer = try? await live.bufferConnection() }
        }
        // Back from the system's settings.
        .onChange(of: phase) { _, next in if next == .active { Task { await refresh() } } }
    }

    @ViewBuilder private func networks(_ buffer: BufferConnection) -> some View {
        RefinedSettingsSection(title: L10n.Account.otherNetworks) {
            RefinedCard {
                ForEach(buffer.accounts, id: \.id) { account in
                    RefinedSettingsSwitch(tile: .icon(.target), L10n.Account.postTo(network: account.provider.name), detail: L10n.Account.connected,
                                          isOn: true, disabled: busy, identifier: "allowed-network-\(account.provider.rawValue)") { _ in stopping = account }
                }
            }
            RefinedSettingsStatus(text: error, identifier: "allowed-error")
        }
        .refinedSheet(item: $stopping) { account in
            RefinedSheet(title: L10n.Account.stopTitle(network: account.provider.name), identifier: "stop-network-sheet", close: { stopping = nil }) {
                VStack(alignment: .leading, spacing: 16) {
                    RefinedSettingsNote(Crosspost.disconnectNote)
                    RefinedWideButton(title: L10n.Crosspost.disconnectProvider(provider: account.provider.name), kind: .danger,
                                      identifier: "stop-network-confirm") { stop(account) }
                }
            }
        }
    }

    private func refresh() async {
        await ChatReminders.shared.refreshPermission()
        states = Dictionary(uniqueKeysWithValues: DevicePermission.allCases.map { ($0, $0.state()) })
    }

    private func change(_ permission: DevicePermission) {
        guard !Self.testing else { return }
        Task {
            if permission.state() == .unasked { await permission.ask() } else if let url = permission.settingsURL { openURL(url) }
            await refresh()
        }
    }

    private func stop(_ account: BufferAccount) {
        stopping = nil
        guard let live = model.bufferSession else { return }
        busy = true
        error = ""
        Task {
            do { model.buffer = try await live.disconnectBuffer(accountId: account.id.isEmpty ? nil : account.id) } catch {
                self.error = Crosspost.errorText(error, fallback: L10n.Common.errorGeneric)
            }
            busy = false
        }
    }
}
