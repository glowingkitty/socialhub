// Web counterparts: ComposerActionRow.tsx and ComposerActionRow.css.
import SocialHubKit
import SwiftUI

struct ComposerAction: Identifiable {
    let id: String
    let icon: String
    let label: String
    var disabled = false
    var unavailable = false
    let perform: @MainActor () -> Void
}


struct ComposerCircle<Content: View>: View {
    @Environment(\.theme) private var theme
    var active = false
    /// Refined: the microphone is filled.
    var primary = false
    @ViewBuilder let content: () -> Content

    private var filled: Bool { primary && RefinedDesign.isOn }
    private var ink: Color {
        guard RefinedDesign.isOn else { return theme.accent }
        return filled ? theme.inverse : active ? theme.accent : theme.ink
    }
    private var size: CGFloat { RefinedDesign.isOn ? 48 : 44 }

    var body: some View {
        content()
            .font(.system(size: 18, weight: .medium))
            // Same accent as the sticker button in the field; an active circle gets the soft fill.
            .foregroundStyle(ink)
            .frame(width: size, height: size)
            .background(Circle().fill(filled ? theme.accent : active ? theme.accentSoft : theme.surfaceStrong))
            .contentShape(Circle())
    }
}

/// The composer's icons: Lucide lines in the refined design, else the system's.
struct ComposerGlyph: View {
    let name: String

    private static let lucide: [String: LucideIcon] = [
        "plus": .plus, "photo.on.rectangle": .image, "paperclip": .fileText, "mappin.circle.fill": .mapPin,
        "chart.bar": .chartColumn, "pencil": .pencil, "rocket": .folderKanban, "clock": .clock,
        "camera.fill": .camera, "mic.fill": .mic
    ]

    var body: some View {
        if RefinedDesign.isOn, let icon = Self.lucide[name] {
            RefinedIcon(icon, size: 22)
        } else if name == "rocket" {
            ProjectRocketGlyph()
        } else {
            Image(systemName: name)
        }
    }
}

struct ComposerFieldSurface: ViewModifier {
    @Environment(\.theme) private var theme
    let radius: CGFloat
    let focused: Bool
    var flagged = false
    var invalid = false

    @ViewBuilder func body(content: Content) -> some View {
        if RefinedDesign.isOn {
            let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
            content
                .background(shape.fill(flagged ? theme.accentSoft : theme.surface))
                .overlay(shape.strokeBorder(invalid ? theme.error : flagged ? theme.accent : .clear, lineWidth: 1))
                .focusEffectDisabled()
        } else {
            current(content)
        }
    }

    private func current(_ content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let elevation = DesignTokens.buttonShadow
        let surface = theme.isDark ? theme.surfaceStrong : theme.surface
        let border = invalid ? theme.error : flagged ? theme.accent : theme.muted
        return content
            .background {
                shape.fill(flagged ? theme.accentSoft : surface)
                    .shadow(color: theme.buttonShadow, radius: elevation.blur / 2, x: elevation.x, y: elevation.y)
            }
            .overlay(shape.strokeBorder(border, lineWidth: 1))
            .overlay(shape.strokeBorder(flagged ? theme.accentSoft : .clear, lineWidth: 2).padding(-2))
            // No focus ring around the pill (owner, 20 Dec 2026): the caret and keyboard show focus.
            .focusEffectDisabled()
    }
}

struct ComposerActionRow: View {
    @Environment(\.reducedMotion) private var reduced
    @Binding var open: Bool
    let identifier: String
    let actions: [ComposerAction]
    var disabled = false
    /// Refined: a recording takes the whole row.
    var hidesToggle = false
    let normal: AnyView
    @State private var closedHeight: CGFloat = ComposerActionRow.rowHeight

    /// One minimum height for the closed tools and the open actions, so the + never resizes the
    /// composer (owner, 22 Dec 2026): 44 pt circles, the 48 pt Post capsule. The chat's text field
    /// may still grow the closed row.
    static let rowHeight: CGFloat = 48
    static var gap: CGFloat { RefinedDesign.isOn ? 8 : 6 }

    var body: some View {
        HStack(alignment: .bottom, spacing: Self.gap) {
            if !hidesToggle { toggle }
            // While the + is open the normal tools leave the view tree and an empty box of their
            // last height keeps the row still. Hidden but mounted, the chat's text field (a UIKit
            // view) still won the touches and the accessibility hit test under the actions, so Photo,
            // File and Share a place could not be tapped in a chat (iOS Tier 1, 22 Dec 2026).
            ZStack(alignment: .bottomLeading) {
                if open {
                    Color.clear
                        .frame(height: closedHeight)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                } else {
                    normal
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { closedHeight = $0 }
                        .transition(.opacity)
                }
                if open {
                    options
                        .transition(.opacity)
                        .zIndex(1)
                }
            }
            .frame(maxWidth: .infinity, minHeight: Self.rowHeight, alignment: .bottomLeading)
        }
        .animation(Motion.small(reduced: reduced), value: open)
        .onKeyPress(.escape) {
            guard open else { return .ignored }
            open = false
            return .handled
        }
    }

    private var toggle: some View {
        Button { open.toggle() } label: {
            ComposerCircle {
                ComposerGlyph(name: "plus")
                    .rotationEffect(.degrees(open ? 45 : 0))
                    .transaction { if reduced { $0.animation = nil } }
            }
        }
        .buttonStyle(.pressable)
        .disabled(disabled && !open)
        .accessibilityLabel(open ? L10n.Common.close : L10n.Common.add)
        .accessibilityIdentifier(identifier)
    }

    private var options: some View {
        ScrollView(.horizontal) {
            actionButtons
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: Self.rowHeight)
        .accessibilityIdentifier("composer-action-options")
    }

    private var actionButtons: some View {
        HStack(spacing: Self.gap) {
            // Every action acts directly: no intermediate chooser (owner design rule). Photo and File
            // are separate actions that open the system picker straight away.
            ForEach(actions) { item in
                Button {
                    open = false
                    item.perform()
                } label: {
                    ComposerCircle {
                        ComposerGlyph(name: item.icon).opacity(item.unavailable ? 0.45 : 1)
                    }
                }
                .buttonStyle(.pressable)
                .disabled(item.disabled)
                .accessibilityLabel(item.label)
                .accessibilityValue(item.unavailable ? L10n.Sharing.unavailableShort : "")
                .accessibilityIdentifier(item.id)
                .help(item.label)
            }
        }
        .padding(.horizontal, 2)
        .padding(.top, RefinedDesign.isOn ? 0 : Self.rowHeight - 44)  // circles sit on the same baseline as the closed row's
    }
    /// The attachment circle opens its choices in the shared bottom sheet.
}

struct ComposerProjectRow<Trailing: View>: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let title: String
    let project: Project?
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let project, (project.mediaCount ?? 0) > 0, let cover = model.itemAttachments(project.id).first {
                    LocalPostImage(attachment: cover, thumbnail: true)
                } else if let project, !project.image.isEmpty {
                    WebPhoto(path: project.image, placeholderKey: "project/\(project.id)", shape: .square)
                } else {
                    ProjectRocketGlyph().frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(theme.accentSoft)
                }
            }
            .frame(width: 48, height: 48)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .accessibilityHidden(true)
            Text(title).font(.lexend(15, .semibold)).foregroundStyle(theme.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
            trailing()
        }
        .padding(8)
        .background(theme.surfaceSoft, in: RoundedRectangle(cornerRadius: 12))
    }
}
