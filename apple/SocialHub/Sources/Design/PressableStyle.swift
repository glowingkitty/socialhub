// The press style of every button (also compiled into the share extension).
//
// Web counterpart: frontend/src/lib/styles.css (button shadow/press feedback).
import SwiftUI
import SocialHubKit

/// Every button casts a drop shadow and gives press feedback (scale .97, 90 ms), like the web.
struct PressableStyle: ButtonStyle {
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    var shadow = true

    func makeBody(configuration: Configuration) -> some View {
        let elevation = configuration.isPressed ? DesignTokens.buttonShadowPressed : DesignTokens.buttonShadow
        return configuration.label
            .scaleEffect(configuration.isPressed && !reduced ? DesignTokens.scalePressed : 1)
            .shadow(color: shadow ? theme.ink.opacity(elevation.opacity) : .clear,
                    radius: elevation.blur / 2, x: elevation.x, y: elevation.y)
            .animation(reduced ? nil : Motion.press, value: configuration.isPressed)
            .contentShape(Rectangle())
    }
}

extension ButtonStyle where Self == PressableStyle {
    static var pressable: PressableStyle { PressableStyle() }
    static var pressableFlat: PressableStyle { PressableStyle(shadow: false) }
}
