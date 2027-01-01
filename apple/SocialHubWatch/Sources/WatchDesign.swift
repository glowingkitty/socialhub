// The watch's look: the iOS dark palette (Terracotta, Design/Theme.swift) on the watch's black
// page, Lexend Deca (iOS Typography) at watch sizes, the SocialHub Figma icons (shared asset
// catalog) and the pieces every Figma WATCH frame repeats: the section pill, the "‹ Back"
// header, the curved header, round buttons, stacked avatars and small map cards.
import ImageIO
import MapKit
import SocialHubKit
import SwiftUI
import WatchKit
#if canImport(UIKit)
import UIKit
#endif

enum WatchColor {
    static let page = Color.black
    static let surface = Color.hex(0x241b17)
    static let surfaceStrong = Color.hex(0x35271f)
    static let surfaceSoft = Color.hex(0x201814)
    static let ink = Color.hex(0xfff1e7)
    static let muted = Color.hex(0xd4bfb0)
    static let line = Color.hex(0x8c7464)
    static let accent = Color.hex(0xf6b18e)
    static let accentSoft = Color.hex(0x4a2c20)
    static let inverse = Color.hex(0x24130a)
    static let success = Color.hex(0x9bd5a9)
    /// The pill and round controls (light on black, like the frames).
    static let control = Color.hex(0xeee6d9)
}

extension Color {
    static func hex(_ value: UInt32, alpha: Double = 1) -> Color {
        Color(.sRGB, red: Double((value >> 16) & 0xff) / 255, green: Double((value >> 8) & 0xff) / 255,
              blue: Double(value & 0xff) / 255, opacity: alpha)
    }
}

enum WatchFont {
    enum Weight { case regular, medium, semibold, bold }
    static func lexend(_ size: CGFloat, _ weight: Weight = .regular) -> Font {
        let name = switch weight {
        case .regular: "LexendDeca-Regular"
        case .medium: "LexendDeca-Medium"
        case .semibold: "LexendDeca-SemiBold"
        case .bold: "LexendDeca-Bold"
        }
        return .custom(name, size: size, relativeTo: .body)
    }
    static let title = lexend(17, .bold)
    static let name = lexend(15, .bold)
    static let body = lexend(14, .medium)
    static let meta = lexend(12, .medium)
    static let small = lexend(11, .medium)
}

/// The SocialHub Figma icons (template images from the shared asset catalog, iOS `ShIcon`).
enum WatchIcon: String {
    case people = "figma-people-imgFluentPeopleCommunity16Filled"
    case posts = "figma-people-imgFamiconsGlobeOutline"
    case events = "figma-people-imgBoxiconsCalendarEventFilled"
    case spaces = "figma-people-imgElMapMarker"
    case chats = "figma-people-imgBiChatDotsFill"
    case filter = "figma-people-imgAtIconsFilter"
    case share = "figma-people-imgClarityShareSolid"
    case heart = "figma-posts-imgAntDesignHeartFilled"
    case comment = "figma-posts-imgBxsComment"
    case ai = "figma-posts-imgNrkAiSolid"
    case search = "figma-desktop-imgFaSearch"
    case microphone = "figma-chats-detail-fa-solid-microphone"
    case sticker = "figma-chats-detail-group1"
    case back = "figma-chats-detail-weui-back-filled"

    static func of(_ tab: WatchTab) -> WatchIcon {
        switch tab {
        case .people: .people
        case .posts: .posts
        case .events: .events
        case .spaces: .spaces
        case .chats: .chats
        case .search: .search
        }
    }
}

struct WatchIconView: View {
    let icon: WatchIcon
    var size: CGFloat = 20
    init(_ icon: WatchIcon, size: CGFloat = 20) { self.icon = icon; self.size = size }
    var body: some View {
        Image(icon.rawValue)
            .renderingMode(.template)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

// MARK: Photos

/// A fixture photo by its web path ("/images/marco.jpg"), a server picture (https), a picture
/// read on this watch, or the generated initials avatar (media-off mode and people without one).
extension WatchPhoto {
    /// Whether a picture can show for this path (decrypted data, a bundled photo, a web address,
    /// or a live post picture the core can fetch); else callers show a map or a placeholder.
    @MainActor static func canShow(_ path: String?, model: WatchModel) -> Bool {
        guard let path, !path.isEmpty else { return false }
        if model.imageData[path] != nil || path.hasPrefix("post-media:") || path.hasPrefix("chat-media:") || ProfileImageStore.isPath(path) { return true }
        if !WatchMedia.off, let asset = AssetName.forWebPath(path), WatchMedia.hasAsset(asset) { return true }
        if let url = URL(string: path), url.scheme == "https" { return true }
        return false
    }
}

struct WatchPhoto: View {
    @Environment(WatchModel.self) private var model
    let path: String?
    var name: String = ""
    var initials = true
    /// A picture still on its way shows nothing (the caller draws its own tile) instead of a gradient.
    var placeholderClear = false

    var body: some View {
        // Fill exactly the frame the caller gives (a fill-scaled image must not widen its card).
        Color.clear.overlay { content }
            .clipped()
            .task(id: path) { if let path { await model.loadImage(path) } }
    }

    @ViewBuilder private var content: some View {
        Group {
            if ProfileImageStore.isLoading(path) {
                // The own private picture is still on its way (iOS PrivateMediaLoadingFill): never
                // the public one.
                Color.gray.opacity(0.3)
                    .overlay { ProgressView() }
                    .accessibilityLabel(L10n.Watch.loadingPrivatePicture)
            } else if ProfileImageStore.isPath(path), let data = ProfileImageStore.shared.data(path), let image = WatchImage.decode(data) {
                Image(decorative: image, scale: 1).resizable().scaledToFill()
            } else if let path, let data = model.imageData[path], let image = WatchImage.decode(data) {
                Image(decorative: image, scale: 1).resizable().scaledToFill()
            } else if let path, !WatchMedia.off, let asset = AssetName.forWebPath(path), WatchMedia.hasAsset(asset) {
                Image(asset).resizable().scaledToFill()
            } else if let path, let url = URL(string: path), url.scheme == "https" {
                AsyncImage(url: url) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() } else { placeholder }
                }
            } else if placeholderClear {
                Color.clear
            } else {
                placeholder
            }
        }
    }

    private var placeholder: some View {
        let key = name.isEmpty ? (path ?? "") : name
        let (first, second) = DemoMedia.avatarColors(key)
        return GeometryReader { proxy in
            LinearGradient(colors: [.hex(first), .hex(second)], startPoint: .topLeading, endPoint: .bottomTrailing)
                .overlay {
                    if initials, !name.isEmpty {
                        Text(DemoMedia.initials(name))
                            .font(.system(size: min(proxy.size.width, proxy.size.height) * 0.38, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                    }
                }
        }
    }
}

enum WatchMedia {
    /// Media-off mode (docs/specs/media-placeholders.md): `-SHMedia none` or no bundled photos.
    static let off: Bool = {
        let arguments = ProcessInfo.processInfo.arguments
        if let flag = arguments.firstIndex(of: "-SHMedia"), arguments.indices.contains(flag + 1) {
            return arguments[flag + 1] == "none"
        }
        return !hasAsset("photo-marco")
    }()

    static func hasAsset(_ name: String) -> Bool { UIImage(named: name) != nil }

    /// A bundled demo video ("/media/studio-moment.mp4").
    static func videoURL(_ path: String?) -> URL? {
        guard let path, !off else { return nil }
        if let url = URL(string: path), url.scheme == "https" || url.scheme == "file" { return url }
        let file = (path as NSString).lastPathComponent
        let base = (file as NSString).deletingPathExtension, ext = (file as NSString).pathExtension
        return Bundle.main.url(forResource: base, withExtension: ext, subdirectory: "Media/demo-posts")
            ?? Bundle.main.url(forResource: base, withExtension: ext, subdirectory: "Media")
            ?? Bundle.main.url(forResource: base, withExtension: ext)
    }
}

enum WatchImage {
    static func decode(_ data: Data, maxPixels: Int = 480) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ] as CFDictionary)
    }
}

/// A person's picture, or their drawing (Lockdown mode), filling its frame.
struct WatchPersonPicture: View {
    let person: Person?
    var body: some View {
        if let person, person.avatar.isEmpty, let drawing = DrawnPictures.shared.picture(person.id) {
            DrawnPictureFill(picture: drawing)
        } else {
            WatchPhoto(path: person?.avatar.isEmpty == false ? person?.avatar : nil, name: person?.name ?? "")
        }
    }
}

/// A round profile picture.
struct WatchAvatar: View {
    let person: Person?
    var size: CGFloat = 34
    var body: some View {
        WatchPersonPicture(person: person)
            .frame(width: size, height: size)
            .clipShape(Circle())
            .accessibilityHidden(true)
    }
}

/// Up to three overlapping round pictures ("stacked avatars" in the frames).
struct StackedAvatars: View {
    let people: [Person?]
    var size: CGFloat = 20
    var body: some View {
        HStack(spacing: -size * 0.45) {
            ForEach(Array(people.prefix(3).enumerated()), id: \.offset) { _, person in
                WatchAvatar(person: person, size: size)
                    .overlay(Circle().strokeBorder(WatchColor.page, lineWidth: 1.5))
            }
        }
        .accessibilityHidden(true)
    }
}

/// The "Verified" badge on a round picture.
struct VerifiedBadge: View {
    var body: some View {
        Text(L10n.Watch.verified)
            .font(WatchFont.lexend(8, .bold))
            .foregroundStyle(WatchColor.inverse)
            .padding(.horizontal, 5)
            .frame(height: 22)
            .background(Circle().fill(WatchColor.accent).frame(width: 30, height: 30))
            .accessibilityLabel(L10n.Watch.verified)
    }
}

// MARK: Headers

/// The section pill at the top left of every main screen: the section's icon and ▾.
struct SectionPill: View {
    let tab: WatchTab
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                WatchIconView(.of(tab), size: 17)
                Image(systemName: "arrowtriangle.down.fill").font(.system(size: 8, weight: .bold))
            }
            .foregroundStyle(WatchColor.inverse)
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background(Capsule().fill(WatchColor.control))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L10n.Watch.a11ySwitchSection(section: tab.title))
        .accessibilityIdentifier("watch-section-pill")
    }
}

/// "‹ People" at the top left of a detail screen (the frames' back header).
struct BackHeader: ViewModifier {
    @Environment(\.dismiss) private var dismiss
    let title: String
    var compact = false
    var action: (() -> Void)?
    func body(content: Content) -> some View {
        content
            .navigationBarBackButtonHidden(true)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { if let action { action() } else { dismiss() } } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.left.circle.fill")
                                .font(.system(size: compact ? 14 : 17, weight: .semibold))
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(WatchColor.page, WatchColor.ink)
                            Text(title).font(WatchFont.lexend(compact ? 13 : 15, .medium)).foregroundStyle(WatchColor.ink)
                                .lineLimit(1)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.Watch.a11yBackTo(title: title))
                    .accessibilityIdentifier("watch-back")
                }
            }
    }
}

extension View {
    func backHeader(_ title: String, compact: Bool = false, action: (() -> Void)? = nil) -> some View {
        modifier(BackHeader(title: title, compact: compact, action: action))
    }

    func watchCard(_ fill: Color = WatchColor.surface, radius: CGFloat = 16) -> some View {
        background(fill, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

/// The curved band behind the top of a profile (contact and public profile frames).
struct CurvedHeader: View {
    var height: CGFloat = 60
    var body: some View {
        GeometryReader { proxy in
            Path { path in
                let w = proxy.size.width
                path.move(to: .zero)
                path.addLine(to: CGPoint(x: w, y: 0))
                path.addLine(to: CGPoint(x: w, y: height * 0.55))
                path.addQuadCurve(to: CGPoint(x: 0, y: height * 0.55), control: CGPoint(x: w / 2, y: height * 1.15))
                path.closeSubpath()
            }
            .fill(WatchColor.surfaceStrong)
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

// MARK: Controls

/// A round light control (••• , filter, cards, +, messenger buttons).
struct RoundButton<Label: View>: View {
    var size: CGFloat = 42
    var fill: Color = WatchColor.surfaceStrong
    var ink: Color = WatchColor.ink
    let label: String
    var identifier: String = ""
    let action: () -> Void
    @ViewBuilder var content: () -> Label

    var body: some View {
        Button(action: action) {
            content()
                .foregroundStyle(ink)
                .frame(width: size, height: size)
                .background(Circle().fill(fill))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }
}

/// A wide primary pill ("We have met", "Join event", Save).
struct PrimaryButton: View {
    let title: String
    var filled = true
    var identifier = ""
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(WatchFont.lexend(16, .semibold))
                .foregroundStyle(filled ? WatchColor.inverse : WatchColor.ink)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(Capsule().fill(filled ? WatchColor.accent : WatchColor.surfaceStrong))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }
}

/// A place chip on a small map ("xHain hack & m…").
struct PlaceChip: View {
    let name: String
    var body: some View {
        Text(name)
            .font(WatchFont.lexend(13, .medium))
            .foregroundStyle(WatchColor.ink)
            .lineLimit(1)
            .truncationMode(.tail)
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(Capsule().fill(WatchColor.surface.opacity(0.94)))
    }
}

/// A small, non-interactive map card with one pin and an optional place chip.
struct MapCard: View {
    let point: GeoPoint?
    var title: String = ""
    var chip: String?
    var height: CGFloat = 96

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            if let point {
                let coordinate = CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude)
                Map(initialPosition: .region(MKCoordinateRegion(center: coordinate, latitudinalMeters: 1_400, longitudinalMeters: 1_400)),
                    interactionModes: []) {
                    Marker(title, coordinate: coordinate)
                }
            } else {
                WatchColor.surfaceStrong
                Image(systemName: "map").font(.title3).foregroundStyle(WatchColor.muted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if let chip, !chip.isEmpty { PlaceChip(name: chip).padding(6) }
        }
        .frame(height: height)
        .watchCard(radius: 14)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(chip.map { L10n.Watch.a11yMapOf(place: $0) } ?? (title.isEmpty ? L10n.Watch.map : L10n.Watch.a11yMapOf(place: title)))
    }
}

/// The map above Events and Spaces ("Map with events"): a card below the section pill, never
/// under the top bar. A tap opens the full-screen map with every pin.
struct MapHeader: View {
    let points: [(String, GeoPoint)]
    var height: CGFloat = 112
    var label = L10n.Watch.map
    @State private var full = false

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
                if points.isEmpty {
                    WatchColor.surfaceStrong.overlay(Text(label).font(WatchFont.small).foregroundStyle(WatchColor.muted))
                } else if !full {
                    Map(interactionModes: []) { markers(limit: 25) }
                        .allowsHitTesting(false)
                }
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 11, weight: .bold)).foregroundStyle(WatchColor.ink)
                    .padding(6).background(Circle().fill(.black.opacity(0.55))).padding(6)
            }
        .frame(height: height)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        // One tap area over the whole card (a Map inside a Button can take the tap itself).
        .overlay { Color.clear.contentShape(Rectangle()).onTapGesture { if !points.isEmpty { full = true } } }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { if !points.isEmpty { full = true } }
        .accessibilityLabel(label)
        .accessibilityHint(L10n.Watch.a11yOpensMap)
        .accessibilityIdentifier("watch-map-header")
        .fullScreenCover(isPresented: $full) {
            // watchOS gives the cover its ✕ close button.
            Map { markers(limit: 200) }
                .ignoresSafeArea(edges: .bottom)
                .accessibilityIdentifier("watch-map-full")
        }
    }

    @MapContentBuilder private func markers(limit: Int) -> some MapContent {
        ForEach(Array(points.prefix(limit).enumerated()), id: \.offset) { _, item in
            Marker(item.0, coordinate: CLLocationCoordinate2D(latitude: item.1.latitude, longitude: item.1.longitude))
                .tint(WatchColor.accent)
        }
    }
}

/// The SF Symbol for a post's audience (iOS AudienceIconView: globe, met, close friends).
enum AudienceSymbol {
    static func name(_ audience: String?) -> String? {
        switch AudienceKind(audience: audience) {
        case .public: "globe"
        case .met: "person.2.fill"
        case .close: "star.fill"
        case nil: nil
        }
    }
}


// MARK: Haptic ticks while a list scrolls

/// A light tick each time a list moves by about one row (Crown or swipe), like the section
/// switcher's Crown detents.
struct ScrollTicks: ViewModifier {
    var step: CGFloat = 64
    func body(content: Content) -> some View {
        content.onScrollGeometryChange(for: Int.self, of: { Int(($0.contentOffset.y / step).rounded(.down)) }) { old, new in
            guard old != new else { return }
            WKInterfaceDevice.current().play(.click)
        }
    }
}

extension View {
    func scrollTicks(step: CGFloat = 64) -> some View { modifier(ScrollTicks(step: step)) }
}
