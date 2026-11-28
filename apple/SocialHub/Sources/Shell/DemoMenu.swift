// The ••• demo menu: Verify your profile, Imprint, Terms of Use, Privacy Policy and Community Guidelines links, Export my data, Delete account, appearance, colour palette, sample
// population, people card style, palette swatches, shortcuts and reset. Choices are custom chips (no stock Picker).
//
// Web counterparts: frontend/src/lib/components/AppShell.tsx (.menu), AppShell.css,
// frontend/src/lib/appearance.ts, palettes.ts, demo-settings.ts, frontend/src/lib/legal/LegalDocument.tsx,
// frontend/src/lib/verification/state.ts (menu entry)
import SwiftUI
import SocialHubKit

struct DemoMenu: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    let close: () -> Void

    var body: some View {
        @Bindable var model = model
        ZStack(alignment: .topLeading) {
            Color.black.opacity(0.001)
                .ignoresSafeArea()
                .onTapGesture(perform: close)
                .accessibilityHidden(true)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .top) {
                        Text("Make yourself at home.").font(.lexend(16.8, .bold))
                        Spacer()
                        Button(action: close) {
                            Text("×").font(.lexend(20.8))
                                .frame(width: 34, height: 34)
                                .background(Circle().fill(theme.surfaceSoft))
                        }
                        .buttonStyle(.pressable)
                        .accessibilityLabel("Close settings")
                    }
                    FlowLayout(spacing: 14) {
                        ForEach(LegalDoc.allCases) { doc in
                            Button {
                                close()
                                model.guest.legalDoc = doc
                            } label: {
                                Text(doc.title).font(.lexend(13.6, .semibold)).foregroundStyle(theme.accent)
                                    .frame(minHeight: 28)
                            }
                            .buttonStyle(.pressableFlat)
                            .accessibilityIdentifier("menu-legal-\(doc.rawValue)")
                        }
                    }
                    ReminderSettingsView()
                    ChoiceRow(title: "Appearance", options: DemoSettings.Appearance.allCases.map { ($0, $0.label) },
                              selection: $model.settings.appearance, identifier: "appearance")
                    ChoiceRow(title: "Color palette", options: PaletteInfo.all.map { ($0.id, $0.name) },
                              selection: $model.settings.palette, identifier: "palette")
                    ChoiceRow(title: "Sample population", options: model.fixtures.populationOptions.map { ($0, "\($0) people") },
                              selection: $model.settings.nearbyPeople, identifier: "population")
                    ChoiceRow(title: "People card style",
                              options: [(DemoSettings.CardStyle.background, "Background with portrait"),
                                        (DemoSettings.CardStyle.portrait, "Full portrait · reveal background")],
                              selection: $model.settings.profileCards, identifier: "card-style")
                    HStack(spacing: 10) {
                        ForEach(PaletteInfo.all) { palette in
                            Button { model.settings.palette = palette.id } label: {
                                Circle().fill(palette.swatch)
                                    .frame(width: 23, height: 23)
                                    .padding(4)
                                    .background(Circle().fill(theme.surface))
                                    .overlay(Circle().strokeBorder(theme.ink, lineWidth: model.settings.palette == palette.id ? 1 : 0))
                            }
                            .buttonStyle(.pressable)
                            .accessibilityLabel("Use \(palette.name) palette")
                            .accessibilityHint(palette.description)
                        }
                    }
                    VStack(spacing: 0) {
                        // Profile verification (web AppShell menu "Verify your profile" / "Profile verified").
                        if model.showsVerificationMenu {
                            let verified = model.verificationStatus?.state == .verified
                            Button {
                                close()
                                model.openVerification()
                            } label: {
                                HStack(spacing: 6) {
                                    Text(verified ? "Profile verified" : "Verify your profile").font(.lexend(13.3))
                                    if verified { VerifiedBadgeView(size: 15) }
                                    Spacer()
                                }
                                .foregroundStyle(theme.ink)
                                .padding(.vertical, 10)
                                .overlay(alignment: .bottom) { Rectangle().fill(theme.line).frame(height: 1) }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.pressableFlat)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(verified ? "Profile verified" : "Verify your profile")
                            .accessibilityAddTraits(.isButton)
                            .accessibilityIdentifier("menu-verify")
                        }
                        MenuRow(title: "Search this section", trailing: "⌕") {
                            close(); model.overlay = .filter
                        }
                        MenuRow(title: "Add a contact", trailing: "+") {
                            close()
                            model.prepareSwitch(to: .addContact)
                            animate(reduced, Motion.page(reduced:)) { model.select(.addContact) }
                        }
                        MenuRow(title: "Import contacts", trailing: "") {
                            close()
                            AddContactLaunch.shared.importSignal = true
                            model.prepareSwitch(to: .addContact)
                            animate(reduced, Motion.page(reduced:)) { model.select(.addContact) }
                        }
                        MenuRow(title: "Contact data recovery", trailing: "") {
                            close()
                            AddContactLaunch.shared.recoverContacts = true
                            model.prepareSwitch(to: .addContact)
                            animate(reduced, Motion.page(reduced:)) { model.select(.addContact) }
                        }
                        // Your data (web AppShell `.menu-data`): for guests and accounts.
                        MenuRow(title: "Export my data", trailing: "") {
                            close(); model.guest.privacySheet = .export(auto: false)
                        }
                        .accessibilityIdentifier("menu-export-data")
                        MenuRow(title: "Delete account", trailing: "", accent: true) {
                            close(); model.guest.privacySheet = .delete
                        }
                        .accessibilityIdentifier("menu-delete-account")
                        MenuRow(title: "Reset demo data", trailing: "", accent: true) {
                            close(); model.resetDemo()
                        }
                        // Live mode: leave the account on this device (web AccountGate "Sign out").
                        if model.guest.live?.isSignedIn == true {
                            // Web AccountGate "Add a passkey".
                            MenuRow(title: "Add a passkey", trailing: "") {
                                close()
                                model.addPasskey()
                            }
                            .accessibilityIdentifier("menu-add-passkey")
                            MenuRow(title: "Log out", trailing: "", accent: true) {
                                close()
                                model.signOutLive()
                            }
                            .accessibilityIdentifier("menu-sign-out")
                        }
                    }
                    Text("Demo posts and media stay on this device.")
                        .font(.lexend(10.4)).foregroundStyle(theme.muted)
                }
                .padding(24)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(width: 340)
            .fixedSize(horizontal: false, vertical: true)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(theme.surface))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
            .shadow(color: Color.hex(0x182719, alpha: 0x29), radius: 35, x: 0, y: 18)
            .padding(.leading, 15)
            .padding(.top, 75)
            .padding(.trailing, 15)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Demo menu")
            .accessibilityIdentifier("demo-menu")
        }
    }
}

extension DemoSettings.Appearance {
    var label: String {
        switch self {
        case .light: "Light"
        case .dark: "Dark"
        case .system: "System"
        }
    }
}

/// Label above a wrap of choice chips (replaces the web <select>).
struct ChoiceRow<Value: Hashable>: View {
    @Environment(\.theme) private var theme
    let title: String
    let options: [(Value, String)]
    @Binding var selection: Value
    var identifier: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.lexend(12)).foregroundStyle(theme.ink)
            FlowLayout(spacing: 6) {
                ForEach(options.indices, id: \.self) { index in
                    let value = options[index].0
                    let label = options[index].1
                    let chosen = value == selection
                    Button { selection = value } label: {
                        Text(label)
                            .font(.lexend(14.4, chosen ? .semibold : .regular))
                            .foregroundStyle(chosen ? theme.inverse : theme.ink)
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(Capsule().fill(chosen ? theme.accent : theme.surfaceSoft))
                            .overlay(Capsule().strokeBorder(theme.line, lineWidth: chosen ? 0 : 1))
                    }
                    .buttonStyle(.pressable)
                    .accessibilityAddTraits(chosen ? .isSelected : [])
                    .accessibilityIdentifier("\(identifier)-\(index)")
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}

struct MenuRow: View {
    @Environment(\.theme) private var theme
    let title: String
    let trailing: String
    var accent = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack {
                Text(title).font(.lexend(13.3))
                Spacer()
                Text(trailing).font(.lexend(13.3)).foregroundStyle(theme.accent)
            }
            .foregroundStyle(accent ? theme.accent : theme.ink)
            .padding(.vertical, 10)
            .overlay(alignment: .bottom) { Rectangle().fill(theme.line).frame(height: 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
    }
}

/// Wrapping row layout for chips and tags.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let width = rows.map { $0.width }.max() ?? 0
        let height = rows.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = [Row()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let extra = rows[rows.count - 1].indices.isEmpty ? size.width : size.width + spacing
            if rows[rows.count - 1].width + extra > width, !rows[rows.count - 1].indices.isEmpty {
                rows.append(Row())
            }
            let last = rows.count - 1
            rows[last].width += rows[last].indices.isEmpty ? size.width : size.width + spacing
            rows[last].height = max(rows[last].height, size.height)
            rows[last].indices.append(index)
        }
        return rows.filter { !$0.indices.isEmpty }
    }
}
