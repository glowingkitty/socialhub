import Foundation

/// Where the message long-press menu and its lifted message preview go
/// (web counterpart: frontend/src/lib/message-menu-layout.ts, same rules and numbers).
///
/// The preview is a copy of the message, at most `previewShare` of the visible height; a longer
/// message shows its start with a fade (`previewClipped`), never a hard slice. Preview and menu
/// stay inside `area` (the visible region: safe areas, header room and tab bar already removed).
/// The menu goes below or above the preview, wherever the preview has to move least; when even
/// a capped preview and the whole menu don't fit, the menu gets the remaining height and scrolls
/// (`menuScrolls`). Photos and videos on wide screens keep the menu beside the preview.
public struct MessageMenuLayout: Equatable, Sendable {
    public var preview: CGRect
    public var previewClipped: Bool
    public var menu: CGRect
    public var menuScrolls: Bool

    public static let gap: CGFloat = 6
    public static let previewShare: CGFloat = 0.4

    public init(preview: CGRect, previewClipped: Bool, menu: CGRect, menuScrolls: Bool) {
        self.preview = preview
        self.previewClipped = previewClipped
        self.menu = menu
        self.menuScrolls = menuScrolls
    }

    /// - Parameters:
    ///   - message: the message's frame where it is drawn (may extend past `area`).
    ///   - menuSize: the menu's natural size.
    ///   - area: the visible region the preview and menu must stay in.
    ///   - own: own messages align the menu to the right edge of the message.
    ///   - media: photos and videos may put the menu beside the preview.
    public static func place(message: CGRect, menuSize: CGSize, in area: CGRect, own: Bool, media: Bool) -> MessageMenuLayout {
        let gap = Self.gap
        let width = min(menuSize.width, area.width)
        let cap = (area.height * previewShare).rounded(.down)
        let previewHeight = min(message.height, cap)
        let clipped = message.height > previewHeight + 0.5
        let previewX = message.minX
        let originalTop = clamp(message.minY, area.minY, area.maxY - previewHeight)

        func menuX(_ x: CGFloat) -> CGFloat { clamp(x, area.minX, area.maxX - width) }

        // Beside a photo or video, when there is room next to it.
        let side = own ? message.minX - width + 10 : message.maxX - 10
        if media && side >= area.minX && side + width <= area.maxX {
            let height = min(menuSize.height, area.height)
            let top = clamp(originalTop, area.minY, area.maxY - height)
            return MessageMenuLayout(
                preview: CGRect(x: previewX, y: originalTop, width: message.width, height: previewHeight),
                previewClipped: clipped,
                menu: CGRect(x: side, y: top, width: width, height: height),
                menuScrolls: height < menuSize.height - 0.5)
        }

        let x = menuX(own ? message.maxX - width : message.minX)
        let room = area.height - previewHeight - gap
        let menuHeight = max(0, min(menuSize.height, room))
        let scrolls = menuHeight < menuSize.height - 0.5
        // Two candidates: menu below the preview or above it, each moved as little as possible.
        let belowTop = clamp(originalTop, area.minY, area.maxY - previewHeight - gap - menuHeight)
        let aboveTop = clamp(originalTop, area.minY + menuHeight + gap, area.maxY - previewHeight)
        let below = abs(belowTop - originalTop) <= abs(aboveTop - originalTop)
        let previewTop = below ? belowTop : aboveTop
        let menuTop = below ? previewTop + previewHeight + gap : previewTop - gap - menuHeight
        return MessageMenuLayout(
            preview: CGRect(x: previewX, y: previewTop, width: message.width, height: previewHeight),
            previewClipped: clipped,
            menu: CGRect(x: x, y: menuTop, width: width, height: menuHeight),
            menuScrolls: scrolls)
    }

    private static func clamp(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat {
        high < low ? low : min(max(value, low), high)
    }
}
