// The page of an opened event or space: the picture's colour flows down behind its head, the way back
// stays at the top, and everything on the coloured part lies on a little glass.
//
// Web counterparts: frontend/src/lib/components/OpenedItem.tsx (`OpenedPage`, `OpenedBlock`), OpenedItem.css
import SwiftUI
import SocialHubKit

/// The colours on top of the picture's own colour.
struct OpenedColours {
    let top: Color
    let glass: Color
    let soft: Color

    init(theme: Theme, tint: UInt32) {
        let colour = Color.rgba(tint)
        let top = theme.isDark ? colour : theme.page.mix(with: colour, by: 0.3, in: .device)
        self.top = top
        glass = theme.isDark ? Color.rgba(0x100e0e7a) : theme.surface.opacity(0.78)
        soft = theme.ink.mix(with: top, by: 0.18, in: .device)
    }
}

/// What a page's content needs to know about its place.
struct OpenedFrame {
    let width: CGFloat
    /// Free space at the top for the back pill.
    let top: CGFloat
    /// The status bar above the content.
    let safeTop: CGFloat

    var inner: CGFloat { max(0, width - 2 * CGFloat(RefinedTokens.gutter)) }
    /// More room: taller pictures and two cards beside each other.
    var wide: Bool { width >= 700 }
}

struct OpenedPage<Content: View>: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    @Environment(\.scrollChrome) private var chrome
    @Environment(\.inContextPane) private var beside
    let identifier: String
    let tint: UInt32
    @ViewBuilder let content: (OpenedFrame, OpenedColours) -> Content

    private var pillTop: CGFloat { beside ? 14 : 70 }
    /// The pill's place while the bars show; the content doesn't move when they leave.
    private var restingTop: CGFloat { !beside && chrome.backAtTop ? 20 : pillTop }

    var body: some View {
        let colours = OpenedColours(theme: theme, tint: tint)
        GeometryReader { proxy in
            let frame = OpenedFrame(width: proxy.size.width, top: restingTop + 44, safeTop: proxy.safeAreaInsets.top)
            ScrollView {
                content(frame, colours)
                    .frame(width: proxy.size.width)
                    .padding(.bottom, beside ? 40 : 130)
                    .background(alignment: .top) { glow(colours) }
            }
            .collapsesViewOptions(onCollapse: chrome.collapse)
            .scrollIndicators(.hidden)
        }
        .overlay(alignment: .topLeading) {
            Breadcrumb(title: model.breadcrumbTitle, action: back)
                .padding(.leading, RefinedTokens.gutter)
                .padding(.top, chrome.breadcrumbTop(pillTop))
                .animation(reduced ? nil : Motion.chrome, value: chrome.hidden)
        }
        .foregroundStyle(theme.ink)
        .background(theme.page)
        .onPinchClose(enabled: true, back)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(identifier)
    }

    private func back() {
        animate(reduced, Motion.page(reduced:)) { model.pop() }
    }

    /// Also above the content: under the status bar and while it is pulled down.
    private func glow(_ colours: OpenedColours) -> some View {
        let middle = colours.top.mix(with: theme.page, by: 0.28, in: .device)
        return VStack(spacing: 0) {
            colours.top.frame(height: 600)
            LinearGradient(stops: [.init(color: colours.top, location: 0), .init(color: middle, location: 0.38),
                                   .init(color: theme.page, location: 1)], startPoint: .top, endPoint: .bottom)
                .frame(height: 640)
        }
        .offset(y: -600)
        .accessibilityHidden(true)
    }
}

/// One section under the titles, as wide as the text should be.
struct OpenedSection<Content: View>: View {
    let layout: OpenedFrame
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 26) { content() }
            .frame(maxWidth: 640, alignment: .leading)
            .padding(.top, 6)
            .padding(.bottom, 24)
            .padding(.horizontal, RefinedTokens.gutter)
            .frame(width: layout.width)
    }
}

/// A heading with its content.
struct OpenedBlock<Content: View>: View {
    let icon: LucideIcon
    let title: String
    var kicker: String? = nil
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            RefinedSectionHeader(icon: icon, title: title, kicker: kicker)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The description, with the lines a search found under it.
struct OpenedText: View {
    @Environment(\.theme) private var theme
    let text: String
    var query = ""
    var found: [String] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(SearchHighlight.text(text, query: query, theme: theme)).lineSpacing(4.8)
            ForEach(found, id: \.self) { line in
                Text(SearchHighlight.text(line, query: query, theme: theme))
            }
        }
        .font(RefinedText.body)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// A quiet line, e.g. when nobody you know is going.
struct OpenedNote: View {
    @Environment(\.theme) private var theme
    let text: String

    var body: some View {
        Text(text).font(RefinedText.value).foregroundStyle(theme.muted)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Date, time, "Ticket required": an icon and a few words on glass.
struct OpenedFact: View {
    @Environment(\.theme) private var theme
    var icon: LucideIcon? = nil
    let text: String
    let glass: Color

    var body: some View {
        HStack(spacing: 8) {
            if let icon { RefinedIcon(icon, size: 18).foregroundStyle(theme.accent) }
            Text(text).font(RefinedText.choiceOn)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(theme.ink)
        .padding(.leading, icon == nil ? 16 : 12)
        .padding(.trailing, 16)
        .padding(.vertical, 6)
        .frame(minHeight: 44)
        .background(glass, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// An icon or a face, a small line and a name: the host, a session's room, the website.
struct OpenedPill<Leading: View>: View {
    @Environment(\.theme) private var theme
    var kicker: String? = nil
    let title: String
    @ViewBuilder let leading: () -> Leading

    var body: some View {
        HStack(spacing: 11) {
            leading().frame(width: 46, height: 46).clipShape(Circle())
            VStack(alignment: .leading, spacing: 1) {
                if let kicker { Text(kicker).font(RefinedText.small).foregroundStyle(theme.muted) }
                Text(title).font(RefinedText.choiceOn).foregroundStyle(theme.ink)
            }
            .multilineTextAlignment(.leading)
        }
        .padding(.vertical, 6)
        .padding(.leading, 6)
        .padding(.trailing, 18)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

extension OpenedPill where Leading == OpenedPillIcon {
    init(icon: LucideIcon, kicker: String? = nil, title: String) {
        self.init(kicker: kicker, title: title) { OpenedPillIcon(icon: icon) }
    }
}

struct OpenedPillIcon: View {
    @Environment(\.theme) private var theme
    let icon: LucideIcon

    var body: some View {
        RefinedIcon(icon, size: 22)
            .foregroundStyle(theme.accent)
            .frame(width: 46, height: 46)
            .background(theme.accentSoft)
    }
}

/// A round button on both sides of the main one; with very large text the main one stands above them.
struct OpenedActions<Leading: View, Main: View, Trailing: View>: View {
    @Environment(\.dynamicTypeSize) private var textSize
    @ViewBuilder let leading: () -> Leading
    @ViewBuilder let main: () -> Main
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        if textSize.isAccessibilitySize {
            VStack(spacing: 12) {
                main()
                HStack(spacing: 12) { leading(); trailing() }
            }
        } else {
            HStack(spacing: 12) { leading(); main(); trailing() }
        }
    }
}

/// What else one can do in a section: a quiet line and its button, after the section's cards.
struct OpenedExplainer<Action: View>: View {
    @Environment(\.theme) private var theme
    let text: String
    let identifier: String
    @ViewBuilder let action: () -> Action

    var body: some View {
        VStack(spacing: 10) {
            Text(text).font(RefinedText.value).foregroundStyle(theme.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            action()
        }
        .padding(.horizontal, 12)
        .padding(.top, 6)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(identifier)
    }
}
