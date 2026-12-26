// The lockdown sheets in the refined design (docs/specs/lockdown.md; screens approved by Marco on
// 25 Dec 2026): the offer with six tiles, its steps (kit LockdownSheetFlow), the "Not in lockdown
// mode" sheet with one line why, and the Settings > Privacy row. Nothing changes before the last
// button of the sheet is pressed (LD-3).
//
// Web counterparts: frontend/src/lib/components/LockdownSheet.tsx, LockdownNotice.tsx,
// LockdownSetting.tsx, LockdownSheet.css, SheetArt.tsx (ShieldArt, IconArt)
import SocialHubKit
import SwiftUI

enum LockdownStyle {
    /// Web `LOCKDOWN_TINT`.
    static let tint = Color.hex(0x24505c)
}

/// One large icon in a round field on the sheet's colour (web `IconArt`).
struct LockdownIconArt: View {
    let icon: LucideIcon

    var body: some View {
        ZStack {
            LockdownStyle.tint
            RefinedIcon(icon, size: 50)
                .foregroundStyle(Color.hex(0xfff3e4))
                .frame(width: 96, height: 96)
                .background(Circle().fill(Color.hex(0x100e0e).opacity(0.28)))
        }
        .accessibilityHidden(true)
    }
}

struct LockdownSheet: View {
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var textSize
    let confirm: (LockdownPlaces) async -> Void
    let close: () -> Void
    @State private var flow: LockdownSheetFlow
    @State private var busy: Bool

    /// `confirm` runs while the sheet stays, its buttons off.
    init(mode: LockdownSheetMode, askPlaces: Bool = false, busy: Bool = false,
         confirm: @escaping (LockdownPlaces) async -> Void, close: @escaping () -> Void) {
        self.confirm = confirm
        self.close = close
        _flow = State(initialValue: LockdownSheetFlow(mode: mode, askPlaces: askPlaces))
        _busy = State(initialValue: busy)
    }

    var body: some View {
        RefinedSheet(title: flow.title, note: flow.note, picture: picture, pictureHeight: flow.step == .limits ? 130 : 150,
                     tint: LockdownStyle.tint, footer: AnyView(bar), closeDisabled: busy, closeIdentifier: "lockdown-close",
                     identifier: "lockdown-sheet", close: close) {
            LockdownStepView(flow: $flow, busy: busy)
        }
    }

    private var picture: AnyView {
        switch flow.step {
        case .intro, .confirmOff: AnyView(ZStack { LockdownStyle.tint; LockdownGraphic(size: 112) }.accessibilityHidden(true))
        case .limits: AnyView(LockdownIconArt(icon: .info))
        case .places: AnyView(LockdownIconArt(icon: .map))
        case .confirmDelete: AnyView(LockdownIconArt(icon: .trash2))
        }
    }

    /// The main button in the middle, on some steps with a round one on its left (web `Bar`).
    private var bar: some View {
        HStack(spacing: 12) {
            switch flow.step {
            case .intro:
                side(.info, L10n.Privacy.lockdownLimitsTitle, "lockdown-limits") { flow.showLimits() }
            case .confirmDelete, .confirmOff:
                side(.chevronLeft, L10n.Common.back, "lockdown-back") { flow.back() }
            case .limits, .places:
                EmptyView()
            }
            RefinedMainButton(title: flow.primaryTitle, icon: mainIcon, minWidth: textSize.isAccessibilitySize ? 0 : 200,
                              maxWidth: 280, height: 56, identifier: mainIdentifier, action: primary)
                .disabled(busy)
            if flow.step != .limits, flow.step != .places, !textSize.isAccessibilitySize {
                Color.clear.frame(minWidth: 0, maxWidth: 56).frame(height: 1).accessibilityHidden(true)
            }
        }
    }

    private func side(_ icon: LucideIcon, _ label: String, _ identifier: String, action: @escaping () -> Void) -> some View {
        RefinedRoundButton(icon: icon, label: label, tone: .soft, size: 56, identifier: identifier, action: action)
            .disabled(busy)
    }

    private var mainIcon: LucideIcon {
        switch flow.step {
        case .intro, .confirmOff: .shield
        case .limits: .check
        case .places: .arrowRight
        case .confirmDelete: .trash2
        }
    }

    private var mainIdentifier: String {
        switch flow.step {
        case .intro: flow.mode == .on ? "lockdown-turn-on" : "lockdown-turn-off"
        case .limits: "lockdown-got-it"
        case .places, .confirmOff: "lockdown-confirm"
        case .confirmDelete: "lockdown-delete"
        }
    }

    private func primary() {
        guard !busy, case .confirm(let places) = flow.primary() else { return }
        busy = true
        Task {
            await confirm(places)
            busy = false
        }
    }
}

/// What a step shows between its title and its buttons.
private struct LockdownStepView: View {
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.refinedField) private var field
    @Binding var flow: LockdownSheetFlow
    let busy: Bool

    private static var tiles: [(LucideIcon, String)] {
        [(.searchX, L10n.Privacy.lockdownTileSearch), (.heart, L10n.Privacy.lockdownTileLikes),
         (.mapPinOff, L10n.Privacy.lockdownTilePlaces), (.calendarX, L10n.Privacy.lockdownTileEvents),
         (.folderX, L10n.Privacy.lockdownTileProjects), (.lockKeyhole, L10n.Privacy.lockdownTileCode)]
    }
    private static var limits: [(LucideIcon, String)] {
        [(.imageOff, L10n.Privacy.lockdownLimitSaved), (.smartphone, L10n.Privacy.lockdownLimitPhone),
         (.server, L10n.Privacy.lockdownLimitIp)]
    }
    private static var places: [(LockdownPlaces, LucideIcon, String)] {
        [(.keep, .check, L10n.Privacy.lockdownPlacesKeep), (.blur, .building2, L10n.Privacy.lockdownPlacesBlur),
         (.delete, .trash2, L10n.Privacy.lockdownPlacesDelete)]
    }

    var body: some View {
        switch flow.step {
        case .intro: intro
        case .limits: limits
        case .places: places
        case .confirmDelete, .confirmOff: EmptyView()
        }
    }

    private func grid(_ count: Int) -> [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 10), count: textSize.isAccessibilitySize ? 1 : count)
    }

    private var fill: Color { field ?? theme.surfaceStrong }

    private func tile(_ icon: LucideIcon, _ label: String, chosen: Bool = false) -> some View {
        VStack(spacing: 9) {
            RefinedIcon(icon, size: 28).foregroundStyle(chosen ? theme.inverse : theme.accent)
            Text(label)
                .font(.lexend(14, .semibold))
                .foregroundStyle(chosen ? theme.inverse : theme.ink)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.8)
        }
        .padding(.top, 17).padding(.bottom, 14).padding(.horizontal, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(chosen ? theme.accent : fill, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private var intro: some View {
        VStack(spacing: 18) {
            LazyVGrid(columns: grid(3), spacing: 10) {
                ForEach(Array(Self.tiles.enumerated()), id: \.offset) { index, item in
                    tile(item.0, item.1)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("lockdown-tile-\(index)")
                }
            }
            if flow.mode == .on {
                Text(L10n.Privacy.lockdownUpdateApps)
                    .font(.lexend(15))
                    .foregroundStyle(theme.muted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("lockdown-update")
            }
        }
    }

    private var limits: some View {
        VStack(spacing: 0) {
            ForEach(Array(Self.limits.enumerated()), id: \.offset) { index, item in
                if index > 0 { Rectangle().fill(theme.ink.opacity(0.09)).frame(height: 1) }
                HStack(spacing: 14) {
                    RefinedIcon(item.0, size: 23).foregroundStyle(theme.accent)
                    Text(item.1).font(.lexend(16, .medium)).foregroundStyle(theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 16).padding(.vertical, 6)
                .frame(minHeight: 62)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("lockdown-limit-\(index)")
            }
        }
        .background(fill, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    private var places: some View {
        LazyVGrid(columns: grid(3), spacing: 10) {
            ForEach(Self.places, id: \.0) { value, icon, label in
                let chosen = flow.places == value
                Button { flow.places = value } label: { tile(icon, label, chosen: chosen) }
                    .buttonStyle(.pressableFlat)
                    .disabled(busy)
                    .accessibilityLabel(label)
                    .accessibilityAddTraits(chosen ? .isSelected : [])
                    .accessibilityIdentifier("lockdown-places-\(value.rawValue)")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Privacy.lockdownPlacesTitle)
    }
}

// MARK: Not in lockdown mode

/// "Not in lockdown mode": someone in lockdown tried what lockdown rules out (LD-20).
struct LockdownNotice: View {
    let reason: LockdownRefusal
    let close: () -> Void

    var body: some View {
        RefinedSheet(title: L10n.Privacy.lockdownNoTitle, note: reason.why, picture: AnyView(LockdownIconArt(icon: reason.icon)),
                     pictureHeight: 150, tint: LockdownStyle.tint, closeIdentifier: "lockdown-notice-close",
                     identifier: "lockdown-notice", close: close) {
            RefinedMainButton(title: L10n.Posts.gotIt, icon: .check, minWidth: 200, height: 56, identifier: "lockdown-notice-ok", action: close)
                .frame(maxWidth: .infinity)
        }
    }
}

extension View {
    /// Shows `model.lockdownNotice` here. The app has one host; a viewer that covers the whole
    /// window has its own, and the topmost one shows it.
    func showsLockdownNotice() -> some View { modifier(LockdownNoticeHost()) }
}

private struct LockdownNoticeHost: ViewModifier {
    @Environment(AppModel.self) private var model
    @State private var id = UUID()

    func body(content: Content) -> some View {
        let shown = Binding<LockdownRefusal?>(
            get: { model.lockdownNoticeHosts.last == id ? model.lockdownNotice : nil },
            set: { if $0 == nil { model.lockdownNotice = nil } })
        content
            .refinedSheet(item: shown) { reason in
                LockdownNotice(reason: reason) { model.lockdownNotice = nil }
            }
            .onAppear { if !model.lockdownNoticeHosts.contains(id) { model.lockdownNoticeHosts.append(id) } }
            .onDisappear { model.lockdownNoticeHosts.removeAll { $0 == id } }
    }
}

// MARK: Settings > Privacy

/// The first row of Settings > Privacy, with "Off" or "On". It only opens the sheet.
struct LockdownSettingView: View {
    @Environment(AppModel.self) private var model
    @State private var sheet: LockdownSheetMode?

    var body: some View {
        RefinedSettingsBlock(title: L10n.Privacy.lockdownSection, identifier: "privacy-lockdown") {
            RefinedLinkRow(tile: .icon(.shield), title: L10n.Privacy.lockdownSetting,
                           detail: model.lockdownOpen ? L10n.Privacy.lockdownOpen : nil,
                           value: model.lockdownOn ? L10n.Common.on : L10n.Common.off, identifier: "lockdown-setting") {
                sheet = model.lockdownOn ? .off : .on
            }
        }
        .refinedSheet(item: $sheet) { mode in
            LockdownSheet(mode: mode, askPlaces: true, confirm: { await confirm(mode, $0) }, close: { sheet = nil })
        }
    }

    private func confirm(_ mode: LockdownSheetMode, _ places: LockdownPlaces) async {
        let on = mode == .on
        guard await model.setLockdown(on, places: places) else {
            model.notify(L10n.Privacy.lockdownSaveFailed)
            return
        }
        sheet = nil
        if !on { model.notify(L10n.Privacy.lockdownOffPhoto) }
    }
}

// MARK: Bare previews (UI tests)

enum LockdownPreviews {
    /// This launch's bare preview: ("LockdownSheet" | "LockdownNotice", variant).
    static let launch = requested()

    static func requested(_ arguments: [String] = ProcessInfo.processInfo.arguments) -> (component: String, variant: String)? {
        guard arguments.contains("-SHUITest") else { return nil }
        for (flag, component) in [("-SHLockdownSheetPreview", "LockdownSheet"), ("-SHLockdownNoticePreview", "LockdownNotice")] {
            if let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) {
                return (component, arguments[index + 1])
            }
        }
        return nil
    }
}

/// The bare preview page: the component alone; actions only show which callback ran
/// (web `preview-action`).
struct LockdownPreviewLayer: View {
    @Environment(\.theme) private var theme
    let component: String
    let variant: String
    @State private var action = ""

    var body: some View {
        ZStack {
            theme.page.ignoresSafeArea()
            if action.isEmpty {
                if component == "LockdownNotice" {
                    LockdownNotice(reason: LockdownRefusal(rawValue: variant) ?? .comment) { action = "close" }
                } else {
                    // Web LockdownSheet.preview.ts: default (signup), settings, off, busy.
                    LockdownSheet(mode: variant == "off" ? .off : .on, askPlaces: variant == "settings", busy: variant == "busy",
                                  confirm: { action = "confirm:\($0.rawValue)" }, close: { action = "close" })
                }
            }
            Text(action)
                .font(.lexend(1))
                .opacity(0.01)
                .accessibilityIdentifier("preview-action")
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("lockdown-preview")
    }
}
