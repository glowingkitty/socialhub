// Landscape layout rules shared by the app's shell and screens (owner request, 5 Dec 2026).
//
// The web decides its layout from the viewport, which with viewport-fit=cover is the whole
// screen, safe-area insets included; the app measures inside the safe area. These rules turn the
// app's measurements back into the web's, so the same width gets the same layout:
// - side by side (list column + context pane) from a 900pt screen width, so a 932/956pt landscape
//   Pro Max phone splits like a ≥ 900px browser window;
// - "short landscape" (landscape, screen height ≤ 500pt: every iPhone on its side) gets the compact
//   profile header, capped event/space covers, a two-column share screen and a smaller call photo.
//
// Web counterparts: frontend/src/lib/landscape.css, frontend/src/lib/components/AppShell.css
// (900px breakpoint), frontend/tests/flows/landscape.spec.ts.
import Foundation

public enum LandscapeLayout {
    /// Web `@media (min-width: 900px)`.
    public static let wideBreakpoint: Double = 900
    /// Chats side by side below the wide layout (owner request from iPad testing, 22 Dec 2026; web
    /// `frontend/src/lib/chat-split.ts` CHAT_SPLIT_MIN_WIDTH): from this screen width up to
    /// `wideBreakpoint` (iPad portrait, half-screen windows) an open chat in Chats sits in the
    /// rounded pane beside a `chatSplitListColumn` list. The width decides, never the orientation.
    public static let chatSplitBreakpoint: Double = 700
    /// The list column beside an open chat in the chat split (web `--chat-split-list-width`).
    public static let chatSplitListColumn: Double = 320
    /// The Chats list without an open chat in that range: one centred column (web 40rem).
    public static let chatSplitListMaxWidth: Double = 640
    /// Web `@media (orientation: landscape) and (max-height: 500px)`.
    public static let shortHeight: Double = 500

    /// The screen width the web would see: the safe area's width plus the side insets.
    public static func screenWidth(safeWidth: Double, leading: Double, trailing: Double) -> Double {
        safeWidth + max(0, leading) + max(0, trailing)
    }

    /// Side-by-side layout (web ≥ 900px).
    public static func isWide(safeWidth: Double, leading: Double = 0, trailing: Double = 0) -> Bool {
        screenWidth(safeWidth: safeWidth, leading: leading, trailing: trailing) >= wideBreakpoint
    }

    /// A phone on its side: landscape and at most 500pt tall (whole screen, insets included).
    /// True when a screen `width` pt wide (insets included) shows an open chat beside the list in
    /// the chat split (not the wide layout, which keeps its 430pt column).
    public static func isChatSplit(width: Double) -> Bool {
        width >= chatSplitBreakpoint && width < wideBreakpoint
    }

    public static func isShortLandscape(width: Double, height: Double) -> Bool {
        width > height && height <= shortHeight
    }

    /// The share screen puts its QR code beside the photo and name (full-screen, short landscape).
    public static func shareTwoColumns(width: Double, height: Double) -> Bool {
        isShortLandscape(width: width, height: height) && width < wideBreakpoint
    }

    /// Share screen sizes in short landscape (web landscape.css). Full screen: the QR code fills
    /// the left column's height; the photo is ≤ 120pt. The side pane (≥ 900pt): one column with a
    /// 160pt code and a 96pt photo that scrolls.
    public static func shareSizes(height: Double, wide: Bool, canInvite: Bool, pending: Bool) -> ShareLayout {
        func clamp(_ value: Double, _ range: ClosedRange<Double>) -> Double { min(range.upperBound, max(range.lowerBound, value)) }
        if wide {
            return ShareLayout(top: 58, qr: 160, portrait: 96, bottom: pending ? 100 : 12)
        }
        let top = 52.0, bottom: Double = pending ? 86 : 12
        let qr = clamp(height - top - ShareLayout.caption - (canInvite ? ShareLayout.inviteRow : 0) - bottom - 8, ShareLayout.qrRange)
        return ShareLayout(top: top, qr: qr, portrait: clamp(height * 0.32, 56...120), bottom: bottom)
    }

    /// Event and space cover height: at most 45% of the screen in short landscape.
    public static func coverHeight(regular: Double, screenHeight: Double, short: Bool) -> Double {
        short ? min(regular, (screenHeight * 0.45).rounded(.down)) : regular
    }

    /// Profile header geometry for short landscape (web landscape.css): the photo's centre sits on
    /// the edge of a wide, flat circle, like the portrait layout.
    public struct ProfileHeader: Equatable, Sendable {
        public var topPadding: Double
        public var portrait: Double
        public var circleWidth: Double
        public var circleHeight: Double
        /// The circle's top edge, relative to the header's top (negative: above it).
        public var circleTop: Double
        /// Where the circle ends: the photo's vertical centre.
        public var circleBottom: Double { circleTop + circleHeight }
    }

    public static func compactProfileHeader(width: Double) -> ProfileHeader {
        let top = 64.0, portrait = 110.0, height = 760.0
        return ProfileHeader(topPadding: top, portrait: portrait,
                             circleWidth: max(1400, width * 1.6), circleHeight: height,
                             circleTop: top + portrait / 2 - height)
    }
}
