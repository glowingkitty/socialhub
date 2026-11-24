// Desktop pointer and keyboard handling for shell chrome.
// Web counterpart: frontend/src/lib/components/AppShell.tsx.
import SwiftUI
#if os(macOS)
import AppKit
#endif

struct ShellControlInteraction {
    let focus: FocusState<String?>.Binding
    let hover: (String, Bool) -> Void
}

private struct ShellControlInteractionKey: EnvironmentKey {
    static let defaultValue: ShellControlInteraction? = nil
}

extension EnvironmentValues {
    var shellControlInteraction: ShellControlInteraction? {
        get { self[ShellControlInteractionKey.self] }
        set { self[ShellControlInteractionKey.self] = newValue }
    }
}

private struct ShellControlModifier: ViewModifier {
    @Environment(\.shellControlInteraction) private var interaction
    let id: String
    let focus: Bool

    @ViewBuilder func body(content: Content) -> some View {
        if let interaction {
            if focus {
                content.focused(interaction.focus, equals: id)
            } else {
                content.onHover { interaction.hover(id, $0) }
            }
        } else {
            content
        }
    }
}

extension View {
    func shellControlFocus(_ id: String) -> some View {
        modifier(ShellControlModifier(id: id, focus: true))
    }

    func shellControlHover(_ id: String) -> some View {
        modifier(ShellControlModifier(id: id, focus: false))
    }
}

#if os(macOS)
struct ShellPointerEvents: NSViewRepresentable {
    var edgeChanged: (Bool) -> Void
    var tabPressed: () -> Void

    func makeNSView(context: Context) -> MonitorView { MonitorView() }
    func updateNSView(_ view: MonitorView, context: Context) {
        view.edgeChanged = edgeChanged
        view.tabPressed = tabPressed
    }
    static func dismantleNSView(_ view: MonitorView, coordinator: ()) {
        view.stopMonitoring()
    }

    final class MonitorView: NSView {
        var edgeChanged: (Bool) -> Void = { _ in }
        var tabPressed: () -> Void = {}
        private var monitor: Any?
        private var tracking: NSTrackingArea?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stopMonitoring()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                // Tab and Shift-Tab let the regular focus chain continue after revealing the bars.
                if let self, event.window === window, event.keyCode == 48,
                   event.modifierFlags.intersection([.command, .control, .option]).isEmpty {
                    tabPressed()
                }
                return event
            }
        }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let tracking { removeTrackingArea(tracking) }
            let area = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeInKeyWindow, .mouseEnteredAndExited, .mouseMoved],
                                      owner: self)
            addTrackingArea(area)
            tracking = area
        }

        override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
        override func mouseExited(with event: NSEvent) { edgeChanged(false) }
        override func mouseMoved(with event: NSEvent) {
            let point = convert(event.locationInWindow, from: nil)
            edgeChanged(bounds.contains(point) && (point.y - bounds.minY < 90 || bounds.maxY - point.y <= 90))
        }

        func stopMonitoring() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }
    }
}
#endif
