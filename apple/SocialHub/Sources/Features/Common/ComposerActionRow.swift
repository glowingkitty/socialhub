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
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .font(.system(size: 18, weight: .medium))
            .foregroundStyle(active ? theme.accent : theme.ink)
            .frame(width: 44, height: 44)
            .background(Circle().fill(theme.surfaceStrong))
            .contentShape(Circle())
    }
}

struct ComposerFieldSurface: ViewModifier {
    @Environment(\.theme) private var theme
    let radius: CGFloat
    let focused: Bool
    var flagged = false
    var invalid = false

    func body(content: Content) -> some View {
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
            .overlay(shape.strokeBorder(focused ? theme.focusRing : .clear, lineWidth: 2).padding(-4))
    }
}

struct ComposerActionRow: View {
    @Environment(\.reducedMotion) private var reduced
    @Binding var open: Bool
    let identifier: String
    let actions: [ComposerAction]
    var disabled = false
    let normal: AnyView

    var body: some View {
        HStack(alignment: .bottom, spacing: 6) {
            toggle
            Group {
                if open {
                    options
                } else {
                    normal
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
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
                Image(systemName: "plus")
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
        .frame(height: 52)
        .accessibilityIdentifier("composer-action-options")
    }

    private var actionButtons: some View {
        HStack(spacing: 6) {
            ForEach(actions) { item in
                Button {
                    open = false
                    item.perform()
                } label: {
                    ComposerCircle {
                        Group {
                            if item.icon == "rocket" { ProjectRocketGlyph() }
                            else { Image(systemName: item.icon) }
                        }
                        .opacity(item.unavailable ? 0.45 : 1)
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
        .padding(.vertical, 4)
    }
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
