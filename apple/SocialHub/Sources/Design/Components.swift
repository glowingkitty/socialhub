// Shared SocialHub primitives. Product UI is custom like the web (no stock List/Form,
// navigation bars, Picker, Toggle or default button styling); see apple/AGENTS.md.
//
// Web counterparts: frontend/src/lib/components/Icon.tsx, SectionList.tsx (group headings),
// frontend/src/lib/styles.css (button shadow/press feedback), ProfilePage.css (.back pill)
import SwiftUI
import SocialHubKit
#if canImport(UIKit)
import UIKit
#endif
#if canImport(AppKit)
import AppKit
#endif

// MARK: Buttons

/// 48pt round utility control (more, filter, map/list), `.utility` on web.
struct UtilityCircle<Content: View>: View {
    @Environment(\.theme) private var theme
    var size: CGFloat = 48
    var selected = false
    @ViewBuilder var content: () -> Content
    var body: some View {
        content()
            .foregroundStyle(selected ? theme.inverse : theme.accent)
            .frame(width: size, height: size)
            .background(Circle().fill(selected ? theme.accent : theme.surfaceStrong))
            .shadow(color: theme.shadow, radius: DesignTokens.shadow.blur / 2, x: DesignTokens.shadow.x, y: DesignTokens.shadow.y)
    }
}

/// Primary pill (accent background, inverse ink), `.button.primary`.
struct PrimaryPill: View {
    @Environment(\.theme) private var theme
    let title: String
    var icon: ShIcon?
    var body: some View {
        HStack(spacing: DesignTokens.space8) {
            if let icon { IconView(icon, size: 20) }
            Text(title).font(.lexend(DesignTokens.buttonLabelSize, LexendWeight(cssWeight: DesignTokens.buttonLabelWeight)))
        }
        .foregroundStyle(theme.inverse)
        .padding(.horizontal, DesignTokens.buttonPaddingInline)
        .padding(.vertical, DesignTokens.buttonPaddingBlock)
        .frame(minHeight: DesignTokens.touchTarget)
        .background(Capsule().fill(theme.accent))
    }
}

// MARK: Icons

/// The web's Figma icon artwork (template images that take the foreground colour).
enum ShIcon: String, CaseIterable {
    case settings = "figma-desktop-imgMaskGroup"
    case search = "figma-desktop-imgFaSearch"
    case people = "figma-people-imgFluentPeopleCommunity16Filled"
    case posts = "figma-people-imgFamiconsGlobeOutline"
    case events = "figma-people-imgBoxiconsCalendarEventFilled"
    case spaces = "figma-people-imgElMapMarker"
    case chats = "figma-people-imgBiChatDotsFill"
    case filter = "figma-people-imgAtIconsFilter"
    case more = "figma-people-imgGroup"
    case share = "figma-people-imgClarityShareSolid"
    case heart = "figma-posts-imgAntDesignHeartFilled"
    case comment = "figma-posts-imgBxsComment"
    case miniComment = "figma-posts-imgBxsComment1"
    case ai = "figma-posts-imgNrkAiSolid"
    case back = "figma-chats-detail-weui-back-filled"
    case chatFilter = "figma-chats-list-at-icons-filter"
    case camera = "figma-contact-form-group"
    case attachment = "figma-chats-detail-gridicons-attachment"
    case emoji = "figma-chats-detail-group1"
    case microphone = "figma-chats-detail-fa-solid-microphone"

    /// Intrinsic artwork size from Icon.tsx (width, height).
    var intrinsic: CGSize {
        switch self {
        case .settings: CGSize(width: 26.4, height: 26.4)
        case .search: CGSize(width: 25.2, height: 25.2)
        case .people, .posts, .events, .chats: CGSize(width: 35, height: 35)
        case .spaces: CGSize(width: 33, height: 33)
        case .filter, .chatFilter: CGSize(width: 32, height: 32)
        case .more: CGSize(width: 30, height: 6)
        case .share: CGSize(width: 18, height: 18)
        case .heart: CGSize(width: 27, height: 27)
        case .comment, .attachment: CGSize(width: 24, height: 24)
        case .miniComment: CGSize(width: 12, height: 12)
        case .ai: CGSize(width: 19, height: 19)
        case .back: CGSize(width: 13.5, height: 24)
        case .camera: CGSize(width: 49, height: 36.75)
        case .emoji: CGSize(width: 22.67, height: 22.67)
        case .microphone: CGSize(width: 15.2, height: 21.6)
        }
    }
}

struct IconView: View {
    let icon: ShIcon
    var width: CGFloat?
    var height: CGFloat?
    init(_ icon: ShIcon, size: CGFloat? = nil) {
        self.icon = icon
        if let size {
            let ratio = icon.intrinsic.height / max(icon.intrinsic.width, 0.01)
            width = ratio <= 1 ? size : size / ratio
            height = ratio <= 1 ? size * ratio : size
        }
    }
    init(_ icon: ShIcon, width: CGFloat, height: CGFloat) {
        self.icon = icon; self.width = width; self.height = height
    }
    var body: some View {
        Image(icon.rawValue)
            .renderingMode(.template)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: width ?? icon.intrinsic.width, height: height ?? icon.intrinsic.height)
            .accessibilityHidden(true)
    }
}

// MARK: Photos

/// A fixture photo by its web path ("/images/marco.jpg"), a saved contact's stored photo
/// ("contact-photo:<id>", `ContactPhotoFill`), a real account's profile picture
/// ("profile-image:<key>", `ProfileImageFill`), or a placeholder tint.
struct WebPhoto: View {
    @Environment(\.theme) private var theme
    let path: String?
    var contentMode: ContentMode = .fill
    var placeholderKey: String? = nil
    var shape: DemoPictureShape = .landscape
    var video = false
    var body: some View {
        if ProfileImageStore.isLoading(path) {
            // A private picture or background still on its way: never the public one.
            PrivateMediaLoadingFill()
        } else if let photoId = ContactBook.photoId(fromPath: path) {
            ContactPhotoFill(photoId: photoId, name: "", showsInitials: false)
        } else if let path, ProfileImageStore.isPath(path) {
            ProfileImageFill(path: path)
        } else if let path, DemoMediaMode.replaces(path) {
            if let sticker = DemoMediaMode.stickerID(path) {
                DemoSticker(id: sticker)
            } else {
                DemoPicture(key: placeholderKey ?? path, shape: shape, contentMode: contentMode, video: video)
            }
        } else if let path, let name = AssetName.forWebPath(path) {
            Image(name)
                .resizable()
                .aspectRatio(contentMode: contentMode)
        } else if let path, let url = URL(string: path), url.scheme == "https" || url.scheme == "http" {
            // Public pictures from the server (People directory, public profiles; web <img src>).
            AsyncImage(url: url) { phase in
                if let image = phase.image {
                    image.resizable().aspectRatio(contentMode: contentMode)
                } else {
                    Rectangle().fill(theme.surfaceStrong)
                }
            }
        } else {
            Rectangle().fill(theme.surfaceStrong)
        }
    }
}

/// A private picture or background that exists but is still on its way to this device
/// (docs/specs/profile-images.md "Own devices"; web `loadingAvatarSrc` / `loadingBackground`): a
/// neutral fill that breathes slowly, with a spinner. Never the public picture.
struct PrivateMediaLoadingFill: View {
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dim = false

    var body: some View {
        theme.surfaceStrong
            .opacity(dim ? 0.55 : 1)
            .overlay { ProgressView().controlSize(.small) }
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { dim = true }
            }
            .accessibilityElement()
            .accessibilityLabel(L10n.Watch.loadingPrivatePicture)
            .accessibilityIdentifier("private-media-loading")
    }
}

struct Avatar: View {
    @Environment(\.theme) private var theme
    let path: String?
    var size: CGFloat
    var ring: CGFloat = 0
    var id: String? = nil
    var name: String? = nil
    var body: some View {
        Group {
            if let path, DemoMediaMode.replaces(path) {
                DemoAvatar(id: id ?? path, name: name ?? "")
            } else if let path, let url = URL(string: path), url.scheme == "https" || url.scheme == "http" {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else if let id, GeneratedAvatars.shows(id) {
                        GeneratedAvatarFill(personId: id)
                    } else {
                        Circle().fill(theme.surfaceStrong)
                    }
                }
            } else if (path ?? "").isEmpty, let id, GeneratedAvatars.shows(id) {
                // No profile picture: the generated avatar of their public key (web avatarSrc).
                GeneratedAvatarFill(personId: id)
            } else {
                WebPhoto(path: path)
            }
        }
            .frame(width: size, height: size)
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(theme.surface, lineWidth: ring).opacity(ring > 0 ? 1 : 0))
            .accessibilityHidden(true)
    }
}

// MARK: Headings and breadcrumbs

/// Two-line group heading: kicker above (13/600 muted), title below (22/700).
struct GroupHeadingView: View {
    @Environment(\.theme) private var theme
    let heading: ListHeading
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let kicker = heading.kicker {
                Text(kicker).font(TextRole.kicker).foregroundStyle(theme.muted)
            }
            Text(heading.title).font(TextRole.groupTitle).foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// "‹ People" pill that returns to the section (sticky at the top of detail pages).
struct Breadcrumb: View {
    @Environment(\.theme) private var theme
    @Environment(\.scrollChrome) private var chrome
    @Environment(\.reducedMotion) private var reduced
    let title: String
    var identifier = "breadcrumb"
    let action: () -> Void
    /// Phone detail screens: the floating back button leaves and returns with the top bars
    /// (web bars-offset.css); reduced motion only fades.
    private var tucked: Bool { chrome.backAtTop && chrome.hidden }
    var body: some View {
        look
            .opacity(tucked ? 0 : 1)
            .offset(y: tucked && !reduced ? -80 : 0)
            .allowsHitTesting(!tucked)
            .accessibilityHidden(tucked)
            .animation(reduced ? .easeInOut(duration: 0.2) : Motion.chrome, value: tucked)
    }

    @ViewBuilder private var look: some View {
        if RefinedDesign.isOn {
            RefinedBackPill(title: title, action: action)
                .accessibilityLabel(L10n.A11y.backTo(label: title))
                .accessibilityIdentifier(identifier)
        } else {
            button
        }
    }

    private var button: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                IconView(.back, width: 11, height: 20)
                Text(title).font(.lexend(16, .bold))
            }
            .foregroundStyle(theme.accent)
            .padding(.leading, 14).padding(.trailing, 16)
            .frame(height: 40)
            .background(Capsule().fill(theme.surfaceSoft))
            .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(L10n.A11y.backTo(label: title))
        .accessibilityIdentifier(identifier)
    }
}

// MARK: Haptics

/// Native-only feedback for like/save/send. No-op where haptics are unavailable (macOS, iPad).
@MainActor
enum Haptics {
    static func tap() {
        #if os(iOS)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        #endif
    }
    static func like() {
        #if os(iOS)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred(intensity: 0.8)
        #endif
    }
    static func success() {
        #if os(iOS)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        #endif
    }

    // Swipe actions (chat list), like Signal: generators are created once and prepared when a
    // drag starts so the lock-in tick fires without latency. UIKit generators follow the
    // system haptics setting on their own.
    #if os(iOS)
    private static let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private static let soft = UIImpactFeedbackGenerator(style: .soft)
    private static let selection = UISelectionFeedbackGenerator()
    #endif

    /// A swipe started: wake the Taptic Engine for the ticks that may follow.
    static func prepareSwipe() {
        #if os(iOS)
        rigid.prepare(); soft.prepare(); selection.prepare()
        #endif
    }
    /// Past the full-swipe point: the lead action locks in ("release to trigger").
    static func threshold() {
        #if os(iOS)
        rigid.impactOccurred()
        rigid.prepare()
        #endif
    }
    /// Dragged back below the full-swipe point: a lighter tick as the action collapses.
    static func unlock() {
        #if os(iOS)
        soft.impactOccurred(intensity: 0.7)
        soft.prepare()
        #endif
    }
    /// A full minute of voice recording: `minute` short pulses (one at 1:00, two at 2:00 …). iOS
    /// UIKit generators follow the system haptics setting; a Mac with a Force Touch trackpad gets
    /// the generic alignment feedback; elsewhere (or in the background) nothing happens.
    static func minuteMark(_ minute: Int) {
        Task { @MainActor in
            for i in 0..<max(1, minute) {
                if i > 0 { try? await Task.sleep(for: .seconds(VoiceSessionLogic.pulseGap)) }
                #if os(iOS)
                let generator = UIImpactFeedbackGenerator(style: .medium)
                generator.prepare()
                generator.impactOccurred(intensity: 0.9)
                #elseif os(macOS)
                NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
                #endif
            }
        }
    }
    /// A row snapped open to show its buttons.
    static func snapOpen() {
        #if os(iOS)
        selection.selectionChanged()
        #endif
    }
}

// MARK: Voice minute pulse

/// A full minute of voice recording: the time swells and takes the accent colour for a moment, as
/// the haptic pulses (web `.voice-time[data-pulse]`). Driven by the elapsed time itself, so the
/// pulse and the haptic always belong together; reduced motion keeps the colour only.
struct VoiceMinutePulse: ViewModifier {
    let elapsed: Double
    @Environment(\.reducedMotion) private var reduced
    func body(content: Content) -> some View {
        let on = VoiceSessionLogic.pulseMinute(elapsed: elapsed) != nil
        content
            .scaleEffect(on && !reduced ? 1.35 : 1, anchor: .leading)
            .fontWeight(on ? .bold : nil)
            .animation(reduced ? nil : .easeOut(duration: 0.4), value: on)
    }
}
extension View {
    func voiceMinutePulse(elapsed: Double) -> some View { modifier(VoiceMinutePulse(elapsed: elapsed)) }
}
