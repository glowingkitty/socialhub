// Settings → Privacy → Check-ins (docs/specs/check-ins.md): on/off, the default audience of space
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
        let saved = model.catalogSpaces.filter { $0.saved && !model.isFiller(space: $0) }
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.Settings.checkinsTitle)
                .font(.lexend(15.2, .bold)).foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
            SettingsCheckbox(title: L10n.Settings.checkinsEnabled, on: settings.enabled, disabled: !loaded,
                             identifier: "checkins-enabled") { next in
                change(["enabled": .bool(next)]) { $0.enabled = next }
            }
            note(L10n.Settings.checkinsEnabledHint)
            Text(L10n.Settings.checkinsAudience).font(.lexend(14.4, .semibold)).foregroundStyle(theme.ink)
                .padding(.top, 4)
            ForEach(Checkins.Audience.allCases, id: \.self) { option in
                audienceRow(option, selected: settings.audience == option, disabled: !settings.enabled)
            }
            SettingsCheckbox(title: L10n.Settings.checkinsNotify, on: settings.notify,
                             disabled: !settings.enabled || settings.audience == .nobody, identifier: "checkins-notify") { next in
                change(["notify": .bool(next)]) { $0.notify = next }
            }
            note(L10n.Checkins.alsoNotifyHint)
            SettingsCheckbox(title: L10n.Settings.checkinsNearby, on: settings.nearby, disabled: !settings.enabled,
                             identifier: "checkins-nearby") { next in
                change(["nearby": .bool(next)]) { $0.nearby = next }
                #if os(iOS)
                if next { CheckinRegions.shared.requestAccess() }
                #endif
            }
            note(L10n.Settings.checkinsNearbyHint)
            if saved.isEmpty {
                note(L10n.Settings.checkinsNoSpaces)
            } else {
                ForEach(saved) { space in
                    let muted = settings.muted.contains(space.id)
                    SettingsCheckbox(title: "\(space.title): \(L10n.Settings.checkinsMuted)", on: muted, // i18n-ignore: joins two translated parts
                                     disabled: !settings.enabled, identifier: "checkins-muted-\(space.id)") { next in
                        let list = next ? settings.muted + [space.id] : settings.muted.filter { $0 != space.id }
                        change(["muted": .array(list.map { .string($0) })]) { $0.muted = list }
                    }
                }
            }
        }
        .padding(.top, 18)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("checkin-settings")
        .task(id: model.guest.isLive) {
            await model.loadCheckins()
            loaded = true
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.lexend(12.8)).foregroundStyle(theme.muted)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func change(_ keys: [String: JSONValue], _ apply: @escaping (inout Checkins.Settings) -> Void) {
        Task { await model.setCheckinSettings(keys, apply: apply) }
    }

    private func audienceRow(_ option: Checkins.Audience, selected: Bool, disabled: Bool) -> some View {
        Button {
            var keys: [String: JSONValue] = ["audience": .string(option.rawValue)]
            if option == .nobody { keys["notify"] = .bool(false) }
            change(keys) { settings in
                settings.audience = option
                if option == .nobody { settings.notify = false }
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(selected ? theme.accent : theme.muted)
                    .accessibilityHidden(true)
                Group {
                    switch option {
                    case .nobody: StrokeGlyph(path: MenuActionIcon.lock.path, size: 16)
                    case .met: AudienceIconView(kind: .met, size: 16)
                    case .close: AudienceIconView(kind: .close, size: 16)
                    }
                }
                .foregroundStyle(theme.accent)
                Text(label(option)).font(.lexend(14.4)).foregroundStyle(theme.ink)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.5 : 1)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .accessibilityIdentifier("checkins-audience-\(option.rawValue)")
    }

    private func label(_ option: Checkins.Audience) -> String {
        switch option {
        case .nobody: L10n.Checkins.audienceNobody
        case .met: L10n.Checkins.audienceMet
        case .close: L10n.Checkins.audienceClose
        }
    }
}
