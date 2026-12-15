// Web counterparts: ComposerActionRow.tsx and ComposerActionRow.css.
import SocialHubKit
import SwiftUI
#if os(iOS)
import UIKit
#endif

struct ComposerAction: Identifiable {
    let id: String
    let icon: String
    let label: String
    var disabled = false
    var unavailable = false
    var menu: [ComposerMenuAction] = []
    let perform: @MainActor () -> Void
}

struct ComposerMenuAction: Identifiable {
    let icon: String
    let label: String
    let perform: @MainActor () -> Void
    var id: String { icon }
}

#if os(iOS)
/// The attachment circle opens UIKit's menu on a normal tap.
private struct ComposerMenuButton: UIViewRepresentable {
    @Environment(\.theme) private var theme
    let item: ComposerAction
    let select: @MainActor (ComposerMenuAction) -> Void

    func makeUIView(context: Context) -> UIButton {
        let button = UIButton(type: .system)
        button.showsMenuAsPrimaryAction = true
        button.layer.cornerRadius = 22
        return button
    }

    func updateUIView(_ button: UIButton, context: Context) {
        let symbol = UIImage.SymbolConfiguration(pointSize: 18, weight: .medium)
        button.setImage(UIImage(systemName: item.icon, withConfiguration: symbol), for: .normal)
        button.tintColor = UIColor(theme.ink)
        button.backgroundColor = UIColor(theme.surfaceStrong)
        let elevation = DesignTokens.buttonShadow
        button.layer.shadowColor = UIColor(theme.ink).cgColor
        button.layer.shadowOpacity = Float(elevation.opacity)
        button.layer.shadowRadius = elevation.blur / 2
        button.layer.shadowOffset = CGSize(width: elevation.x, height: elevation.y)
        button.isEnabled = !item.disabled
        button.accessibilityIdentifier = item.id
        button.accessibilityLabel = item.label
        button.menu = UIMenu(children: item.menu.map { action in
            UIAction(title: action.label, image: UIImage(systemName: action.icon)) { _ in
                Task { @MainActor in select(action) }
            }
        })
    }
}
#endif

struct ComposerCircle<Content: View>: View {
    @Environment(\.theme) private var theme
    var active = false
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .font(.system(size: 18, weight: .medium))
            // Same accent as the sticker button in the field; an active circle gets the soft fill.
            .foregroundStyle(theme.accent)
            .frame(width: 44, height: 44)
            .background(Circle().fill(active ? theme.accentSoft : theme.surfaceStrong))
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
                if item.menu.isEmpty {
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
                } else {
                    attachmentMenu(item)
                }
            }
        }
        .padding(.horizontal, 2)
        .padding(.vertical, 4)
    }
    @ViewBuilder
    private func attachmentMenu(_ item: ComposerAction) -> some View {
        #if os(iOS)
        ComposerMenuButton(item: item) { action in
            open = false
            action.perform()
        }
        .frame(width: 44, height: 44)
        #else
        Menu {
            ForEach(item.menu) { action in
                Button {
                    open = false
                    action.perform()
                } label: {
                    Label(action.label, systemImage: action.icon)
                }
            }
        } label: {
            ComposerCircle { Image(systemName: item.icon) }
        }
        .buttonStyle(.pressable)
        .menuIndicator(.hidden)
        .disabled(item.disabled)
        .accessibilityLabel(item.label)
        .accessibilityIdentifier(item.id)
        #endif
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
