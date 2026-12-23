// Settings → Privacy → What others see → Check-ins (docs/specs/check-ins.md), a row with the
// current state that opens everything in the bottom sheet (owner, 23 Dec 2026): on/off, the default audience of space
// check-ins (People I've met, no notifications, until changed or first asked), notifications,
// suggestions near saved spaces (asks for Always location access only when turned on; the
// position stays on this device) and per-space "Don't suggest here".
//
// Web counterpart: frontend/src/lib/components/CheckinSettings.tsx
import SwiftUI
import SocialHubKit

struct CheckinSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var loaded = false

    var body: some View {
        let settings = model.checkins.settings
        SettingsSheetRow(icon: .here, label: L10n.Settings.psCheckins, value: value(settings),
                         heading: L10n.Settings.checkinsTitle, identifier: "checkins-row") { _ in
            sheet()
        }
        .task(id: model.guest.isLive) {
            await model.loadCheckins()
            loaded = true
        }
    }

    /// Off, or the default audience in short (web CheckinSettings `value`).
    private func value(_ settings: Checkins.Settings) -> String {
        guard settings.enabled else { return L10n.Settings.psCheckinsOff }
        return settings.audience == .met ? L10n.Settings.psAudienceMetShort : label(settings.audience)
    }

    @ViewBuilder
    private func sheet() -> some View {
        let settings = model.checkins.settings
        let saved = model.catalogSpaces.filter { $0.saved && !model.isFiller(space: $0) }
        VStack(alignment: .leading, spacing: 14) {
            SettingsCard {
                SettingsSwitchRow(.here, L10n.Settings.checkinsEnabled, detail: L10n.Settings.psCheckinsDetail,
                                  isOn: settings.enabled, disabled: !loaded, identifier: "checkins-enabled") { next in
                    change(["enabled": .bool(next)]) { $0.enabled = next }
                }
            }
            caption(L10n.Settings.checkinsAudience)
            SettingsCard {
                SettingsChoiceRows(label: L10n.Settings.checkinsAudience,
                                   options: Checkins.Audience.allCases.map { SettingsChoice($0, glyph($0), label($0)) },
                                   selection: settings.audience, disabled: !settings.enabled, grouped: true,
                                   identifier: "checkins-audience") { option in
                    var keys: [String: JSONValue] = ["audience": .string(option.rawValue)]
                    if option == .nobody { keys["notify"] = .bool(false) }
                    change(keys) { settings in
                        settings.audience = option
                        if option == .nobody { settings.notify = false }
                    }
                }
            }
            SettingsCard {
                SettingsSwitchRow(.bell, L10n.Settings.checkinsNotify, detail: L10n.Checkins.alsoNotifyHint, isOn: settings.notify,
                                  disabled: !settings.enabled || settings.audience == .nobody, identifier: "checkins-notify") { next in
                    change(["notify": .bool(next)]) { $0.notify = next }
                }
                SettingsSwitchRow(.here, L10n.Settings.checkinsNearby, detail: L10n.Settings.psNearbyDetail, isOn: settings.nearby,
                                  disabled: !settings.enabled, identifier: "checkins-nearby") { next in
                    change(["nearby": .bool(next)]) { $0.nearby = next }
                    #if os(iOS)
                    if next { CheckinRegions.shared.requestAccess() }
                    #endif
                }
            }
            if saved.isEmpty {
                note(L10n.Settings.checkinsNoSpaces)
            } else {
                caption(L10n.Settings.psMutedSpaces)
                SettingsCard {
                    ForEach(saved) { space in
                        let muted = settings.muted.contains(space.id)
                        SettingsSwitchRow(.eyeOff, space.title, detail: L10n.Settings.checkinsMuted, isOn: muted,
                                          disabled: !settings.enabled, identifier: "checkins-muted-\(space.id)") { next in
                            let list = next ? settings.muted + [space.id] : settings.muted.filter { $0 != space.id }
                            change(["muted": .array(list.map { .string($0) })]) { $0.muted = list }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("checkin-settings")
    }

    private func caption(_ text: String) -> some View {
        Text(text).font(.lexend(13.6, .bold)).foregroundStyle(theme.muted)
            .padding(.leading, 4).padding(.bottom, -6)
            .accessibilityAddTraits(.isHeader)
    }

    private func glyph(_ option: Checkins.Audience) -> SettingsGlyph {
        switch option {
        case .nobody: .lock
        case .met: .group
        case .close: .heart
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.lexend(12.8)).foregroundStyle(theme.muted)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func change(_ keys: [String: JSONValue], _ apply: @escaping (inout Checkins.Settings) -> Void) {
        Task { await model.setCheckinSettings(keys, apply: apply) }
    }

    private func label(_ option: Checkins.Audience) -> String {
        switch option {
        case .nobody: L10n.Checkins.audienceNobody
        case .met: L10n.Checkins.audienceMet
        case .close: L10n.Checkins.audienceClose
        }
    }
}
