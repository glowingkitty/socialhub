// The map and its loading surface adopt the same app appearance.
// Web counterparts: frontend/src/lib/map-theme.ts and themes.css.
import SwiftUI

private struct MapSurface: ViewModifier {
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity)
            .background(theme.isDark ? Color.hex(0x1d2124) : Color.hex(0xf2efe9))
            .environment(\.colorScheme, theme.isDark ? .dark : .light)
    }
}

extension View {
    func themedMapSurface() -> some View { modifier(MapSurface()) }
}
