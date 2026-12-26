// The full-screen viewer of the refined design: the picture's own colour, darkened, behind it; dark round
// buttons on it; the whole text; and the comments as a sheet below the picture, or as a panel beside it on
// wide windows. PostMediaViewer keeps gestures, playback and paging and uses these parts while the
// switch is on.
//
// Web counterparts: frontend/src/lib/components/PostMediaViewer.tsx, PostMediaViewer.css (refined)
import SwiftUI
import SocialHubKit

/// Where things are, by window size and whether the comments are open.
struct RefinedViewerLayout {
    let size: CGSize
    let safe: EdgeInsets
    let comments: Bool

    static let side: CGFloat = 16
    static let panelWidth: CGFloat = 404

    var wide: Bool { size.width >= 900 }
    var middle: Bool { size.width >= 700 }
    /// Phone and iPad: the comments lie over the text and buttons, which give way.
    var covered: Bool { comments && !wide }
    /// Wide windows: text and buttons move over to make room for the panel.
    var panelRoom: CGFloat { comments && wide ? Self.panelWidth + 2 * Self.side : 0 }
    var top: CGFloat { max(0, Self.side - safe.top) }
    var bottom: CGFloat { max(0, 28 - safe.bottom) }
    var drawerHeight: CGFloat { min(middle ? 460 : 430, size.height * 0.7) }

    /// The picture's room.
    var media: CGRect {
        if covered {
            let top: CGFloat = 84
            let height = size.height - top - min(446, size.height * 0.72)
            return CGRect(x: 0, y: top, width: size.width, height: max(120, height))
        }
        return CGRect(x: 0, y: 0, width: size.width - panelRoom, height: size.height)
    }

    /// Room for the text beside the buttons.
    func text(draft: Bool) -> EdgeInsets {
        if draft { return EdgeInsets(top: 90, leading: 18, bottom: bottom, trailing: 18) }
        if wide { return EdgeInsets(top: 90, leading: 90, bottom: bottom, trailing: 90 + panelRoom) }
        return EdgeInsets(top: 90, leading: middle ? 32 : 18, bottom: bottom, trailing: middle ? 148 : 84)
    }

    /// From the middle to an arrow: half the buttons, a gap, half the arrow.
    func arrow(buttons: Int) -> CGFloat {
        let half: CGFloat = buttons == 0 ? 0 : buttons > 2 ? 96 : 62
        return half + 12 + 24
    }
}

/// The picture's colour, darkened, between two near-black ends.
struct RefinedViewerBackdrop: View {
    @Environment(\.reducedMotion) private var reduced
    let tint: UInt32?

    var body: some View {
        let shade = Self.shade(tint)
        LinearGradient(stops: [
            .init(color: .hex(0x0a1214), location: 0),
            .init(color: shade, location: 0.35),
            .init(color: shade, location: 0.6),
            .init(color: .hex(0x0a1213), location: 1),
        ], startPoint: .top, endPoint: .bottom)
        .animation(reduced ? nil : .easeInOut(duration: 0.22), value: tint)
    }

    /// 32 % of the picture's colour (`0xRRGGBBAA`) in 0x081012.
    private static func shade(_ tint: UInt32?) -> Color {
        let picture = tint ?? 0x3a3a3aff
        func mix(_ shift: UInt32, _ base: Double) -> Double {
            (Double((picture >> shift) & 0xff) * 0.32 + base * 0.68) / 255
        }
        return Color(.sRGB, red: mix(24, 8), green: mix(16, 16), blue: mix(8, 18), opacity: 1)
    }
}

/// A round button on the picture; `count` stands under its icon.
struct RefinedViewerButton: View {
    let icon: LucideIcon
    let label: String
    var size: CGFloat = 56
    var iconSize: CGFloat = 23
    var count: Int? = nil
    let identifier: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 1) {
                RefinedIcon(icon, size: iconSize)
                if let count { Text(String(count)).font(.lexendFixed(12, .semibold)).monospacedDigit() }
            }
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(RefinedViewerColors.round, in: Circle())
            .contentShape(Circle())
        }
        .buttonStyle(.pressable)
        .refinedTooltip(label)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }
}

/// The whole text, always; only one taller than `maximum` scrolls.
struct RefinedViewerText: View {
    let text: AttributedString
    let size: CGFloat
    let maximum: CGFloat
    @State private var full: CGFloat = 0

    var body: some View {
        Group {
            if full > maximum {
                ScrollView { words }.frame(height: maximum)
            } else {
                words
            }
        }
        .background(alignment: .topLeading) {
            words.hidden().accessibilityHidden(true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { full = $0 }
        }
    }

    private var words: some View {
        Text(text)
            .font(.lexend(size))
            .lineSpacing(4)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("media-caption")
    }
}

/// Picture, name and one line (who can see it, time, place).
struct RefinedViewerAuthor: View {
    @Environment(\.theme) private var theme
    @Environment(\.searchHighlight) private var query
    let post: Post
    let author: Person?
    let name: String
    let time: String
    let open: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Avatar(path: author?.avatar, size: 48, id: author?.id, name: author?.name)
            VStack(alignment: .leading, spacing: 3) {
                Button(action: open) {
                    Text(SearchHighlight.text(name, query: query, theme: theme))
                        .font(RefinedText.bodyStrong).foregroundStyle(.white).lineLimit(1)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.pressableFlat)
                .accessibilityLabel([name, line].joined(separator: ", "))
                .accessibilityHint(L10n.Posts.a11yOpensProfile)
                .accessibilityIdentifier("media-author")
                HStack(spacing: 6) {
                    PostAudienceDetailsButton(post: post, small: true, ink: RefinedViewerColors.line)
                    Text(line).font(RefinedText.small).foregroundStyle(RefinedViewerColors.line).lineLimit(1)
                }
                .frame(minHeight: 18)
            }
            .padding(.top, 3)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minHeight: 48)
        .contentShape(Rectangle())
        .onTapGesture(perform: open)
    }

    private var line: String {
        [time, post.location.map(PostLocations.text) ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// Dark enough for white text from the first line on, also over a white picture.
struct RefinedViewerFooterSurface: ViewModifier {
    let insets: EdgeInsets

    func body(content: Content) -> some View {
        let dark = Color.hex(0x060a0a)
        content
            .foregroundStyle(.white)
            .padding(insets)
            .background {
                VStack(spacing: 0) {
                    LinearGradient(colors: [dark.opacity(0), dark.opacity(0.62)], startPoint: .top, endPoint: .bottom).frame(height: 90)
                    LinearGradient(colors: [dark.opacity(0.62), dark.opacity(0.92)], startPoint: .top, endPoint: .bottom)
                }
                .ignoresSafeArea(edges: [.bottom, .horizontal])
                .allowsHitTesting(false)
            }
    }
}

/// The comments over or beside the picture.
struct RefinedViewerComments: View {
    @Environment(\.theme) private var theme
    let post: Post
    let layout: RefinedViewerLayout
    let close: () -> Void

    var body: some View {
        let comments = PostComments(post: post, close: close, scrolls: true, lowEmoji: !layout.wide)
        if layout.wide {
            comments
                .frame(width: RefinedViewerLayout.panelWidth)
                .frame(maxHeight: .infinity, alignment: .top)
                .background(theme.surface, in: RoundedRectangle(cornerRadius: 32, style: .continuous))
                .clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
                .padding(RefinedViewerLayout.side)
        } else {
            comments
                .frame(maxWidth: .infinity)
                .frame(height: layout.drawerHeight, alignment: .top)
                .background(theme.surface.ignoresSafeArea(edges: .bottom))
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: 32, topTrailingRadius: 32, style: .continuous))
        }
    }
}

extension PictureLook {
    /// The colour of a post's picture, from the small copy on this device.
    @MainActor static func tint(of post: Post, attachment: PostAttachment?, store: LocalPostMediaStore) async -> UInt32? {
        if let attachment {
            let loaded = await Task.detached { LocalPostImage.load(store, attachment, .thumb) }.value
            return PlatformImage.image(loaded.top ?? loaded.base).flatMap { PictureLook.of($0)?.tint }
        }
        guard let path = post.image, !DemoMediaMode.replaces(path), let name = AssetName.forWebPath(path) else { return nil }
        return PictureLook.of(Image(name))?.tint
    }
}
