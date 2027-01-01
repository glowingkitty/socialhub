// The one profile header: big curved accent-soft circle, 170pt portrait, name (with the
// verified badge; the own profile shows the private name with "@username" small below),
// "Lives in …", "You met at …", tagline and the actions row (wide accent
// "Message" between a Follow/Invite side action and the Met / "Close ▾" connection menu, each
// with its audience icon: people = Met, star = Close friend; Design/AudienceIconView.swift).
// Also the small pieces every profile screen shares: stroke glyphs, side actions, the
// connection menu, centred dialogs and buttons.
// Profile backgrounds (docs/specs/profile-images.md "Backgrounds"): the background fills the
// visible part of the big circle, cut by that circle (the accent colour shows until it is
// decoded; no layout shift), with "AI generated" small in the left corner below the back button.
// On your own profile (accounts) the picture and the background are tap targets for the
// Profile pictures / Backgrounds sheets, each hinted by a small camera badge (never on other
// people's profiles); your name is a tap target that edits it in place in About me (owner
// request, 5 Dec 2026). There is no Edit profile button any more.
//
// Web counterparts: frontend/src/lib/components/ProfileHeader.tsx, ProfileHeader.css,
// BackgroundImage.tsx,
// frontend/src/lib/styles.css (.button, .modal, .close, .panel, .pill)
import SwiftUI
import SocialHubKit

// MARK: Glyphs (the web's inline 24×24 stroke SVGs)

enum ProfileGlyphKind {
    case follow, following, message, invite, met, pending, chevron, check, share, call
}

/// Stroke part of a glyph, drawn in its own viewBox (24, chevron 12, check 16).
struct ProfileGlyphShape: Shape {
    let kind: ProfileGlyphKind
    var filledPart = false

    static func viewBox(_ kind: ProfileGlyphKind) -> CGFloat {
        switch kind {
        case .chevron: 12
        case .check: 16
        default: 24
        }
    }

    func path(in rect: CGRect) -> Path {
        var p = Path()
        if filledPart { fills(&p) } else { strokes(&p) }
        let scale = min(rect.width, rect.height) / Self.viewBox(kind)
        return p.applying(CGAffineTransform(scaleX: scale, y: scale))
    }

    private func circle(_ p: inout Path, _ x: CGFloat, _ y: CGFloat, _ r: CGFloat) {
        p.addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
    }

    private func person(_ p: inout Path) {
        p.move(to: CGPoint(x: 3, y: 19.5))
        p.addCurve(to: CGPoint(x: 9.5, y: 14.2), control1: CGPoint(x: 3.7, y: 16.1), control2: CGPoint(x: 6.3, y: 14.2))
        p.addCurve(to: CGPoint(x: 16, y: 19.5), control1: CGPoint(x: 12.7, y: 14.2), control2: CGPoint(x: 15.3, y: 16.1))
    }

    private func pair(_ p: inout Path) {
        p.move(to: CGPoint(x: 2.8, y: 19))
        p.addCurve(to: CGPoint(x: 8, y: 14.4), control1: CGPoint(x: 3.3, y: 16.1), control2: CGPoint(x: 5.4, y: 14.4))
        p.addCurve(to: CGPoint(x: 11.4, y: 15.6), control1: CGPoint(x: 9.3, y: 14.4), control2: CGPoint(x: 10.5, y: 14.8))
        p.move(to: CGPoint(x: 12.9, y: 15.6))
        p.addCurve(to: CGPoint(x: 16.3, y: 14.4), control1: CGPoint(x: 13.8, y: 14.8), control2: CGPoint(x: 15, y: 14.4))
        p.addCurve(to: CGPoint(x: 21.5, y: 19), control1: CGPoint(x: 18.9, y: 14.4), control2: CGPoint(x: 21, y: 16.1))
    }

    private func fills(_ p: inout Path) {
        switch kind {
        case .following: circle(&p, 9.5, 8, 3.6)
        default: break
        }
    }

    private func strokes(_ p: inout Path) {
        switch kind {
        case .call: break
        case .follow:
            circle(&p, 9.5, 8, 3.6)
            person(&p)
            p.move(to: CGPoint(x: 18.5, y: 7.5)); p.addLine(to: CGPoint(x: 18.5, y: 13.5))
            p.move(to: CGPoint(x: 15.5, y: 10.5)); p.addLine(to: CGPoint(x: 21.5, y: 10.5))
        case .following:
            circle(&p, 9.5, 8, 3.6)
            person(&p)
            p.move(to: CGPoint(x: 15.6, y: 10.6))
            p.addLine(to: CGPoint(x: 17.6, y: 12.6))
            p.addLine(to: CGPoint(x: 21.5, y: 8.5))
        case .message:
            p.move(to: CGPoint(x: 4.5, y: 18.8))
            p.addLine(to: CGPoint(x: 4.5, y: 6.5))
            p.addArc(center: CGPoint(x: 7, y: 6.5), radius: 2.5, startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
            p.addLine(to: CGPoint(x: 17, y: 4))
            p.addArc(center: CGPoint(x: 17, y: 6.5), radius: 2.5, startAngle: .degrees(270), endAngle: .degrees(360), clockwise: false)
            p.addLine(to: CGPoint(x: 19.5, y: 13.7))
            p.addArc(center: CGPoint(x: 17, y: 13.7), radius: 2.5, startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false)
            p.addLine(to: CGPoint(x: 8.3, y: 16.2))
            p.closeSubpath()
        case .invite:
            p.move(to: CGPoint(x: 4, y: 7.5))
            p.addLine(to: CGPoint(x: 12, y: 13))
            p.addLine(to: CGPoint(x: 20, y: 7.5))
            p.addRoundedRect(in: CGRect(x: 3.5, y: 5, width: 17, height: 14), cornerSize: CGSize(width: 2.5, height: 2.5))
        case .met:
            circle(&p, 8, 8.3, 3)
            circle(&p, 16.3, 8.3, 3)
            pair(&p)
        case .pending:
            circle(&p, 12, 12, 8.2)
            p.move(to: CGPoint(x: 12, y: 7.6))
            p.addLine(to: CGPoint(x: 12, y: 12))
            p.addLine(to: CGPoint(x: 15, y: 14))
        case .chevron:
            p.move(to: CGPoint(x: 2.5, y: 4.5))
            p.addLine(to: CGPoint(x: 6, y: 8))
            p.addLine(to: CGPoint(x: 9.5, y: 4.5))
        case .check:
            p.move(to: CGPoint(x: 3.5, y: 8.5))
            p.addLine(to: CGPoint(x: 6.5, y: 11.5))
            p.addLine(to: CGPoint(x: 12.5, y: 4.5))
        case .share:
            // Web ProfileHeader `icons.share`: an arrow up out of an open box.
            p.move(to: CGPoint(x: 12, y: 14.5)); p.addLine(to: CGPoint(x: 12, y: 4))
            p.move(to: CGPoint(x: 8, y: 8)); p.addLine(to: CGPoint(x: 12, y: 4)); p.addLine(to: CGPoint(x: 16, y: 8))
            p.move(to: CGPoint(x: 7.5, y: 11))
            p.addLine(to: CGPoint(x: 6.5, y: 11))
            p.addArc(center: CGPoint(x: 6.5, y: 13), radius: 2, startAngle: .degrees(270), endAngle: .degrees(180), clockwise: true)
            p.addLine(to: CGPoint(x: 4.5, y: 18.5))
            p.addArc(center: CGPoint(x: 6.5, y: 18.5), radius: 2, startAngle: .degrees(180), endAngle: .degrees(90), clockwise: true)
            p.addLine(to: CGPoint(x: 17.5, y: 20.5))
            p.addArc(center: CGPoint(x: 17.5, y: 18.5), radius: 2, startAngle: .degrees(90), endAngle: .degrees(0), clockwise: true)
            p.addLine(to: CGPoint(x: 19.5, y: 13))
            p.addArc(center: CGPoint(x: 17.5, y: 13), radius: 2, startAngle: .degrees(0), endAngle: .degrees(270), clockwise: true)
            p.addLine(to: CGPoint(x: 16.5, y: 11))
        }
    }
}

struct ProfileGlyph: View {
    let kind: ProfileGlyphKind
    var size: CGFloat = 22

    private var lineWidth: CGFloat {
        let box = ProfileGlyphShape.viewBox(kind)
        let stroke: CGFloat = kind == .check ? 2 : (kind == .chevron ? 1.8 : 1.9)
        return stroke * size / box
    }

    var body: some View {
        ZStack {
            if kind == .call {
                Image(systemName: "phone.fill").font(.system(size: size * 0.8, weight: .semibold))
            } else {
                ProfileGlyphShape(kind: kind, filledPart: true).fill()
                ProfileGlyphShape(kind: kind)
                    .stroke(style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: Header

struct ProfileHeaderView<Actions: View>: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    /// A phone on its side: compact header (LandscapeLayout.compactProfileHeader; web landscape.css).
    @Environment(\.screenLayout) private var screen
    let name: String
    /// The own profile: "@username" small under the private name (web `data-profile-handle`).
    var handle: String? = nil
    /// Rough last seen (docs/specs/last-seen.md): "Active today"… for someone met in person
    /// (web ProfileHeader `lastSeen`, `.profile-last-seen`).
    var lastSeen: String? = nil
    /// A short label under the name, e.g. "Guest" (someone without an account; web ProfileHeader `tag`).
    var tag: String? = nil
    let photo: String?
    var personId: String? = nil
    /// A saved contact's on-device photo (ContactPhotoStore); wins over `photo`.
    var photoData: Data? = nil
    /// Accessibility label of the portrait ("Photo of Robin" for saved contacts).
    var portraitLabel: String? = nil
    var dummy = false
    /// Profile verification of the shown private photo (yourself and connections; never public).
    var badge: VerifiedBadge? = nil
    var photoConfirmation: PhotoConfirmationView? = nil
    var photoConfirmed = false
    /// The shown picture is a public profile image labelled AI generated (icon-only label).
    var photoAi = false
    var lives = ""
    var metAt: String?
    /// Refined design: the place on the card "You met here in June 2025".
    var metPlace: MeetingPlace? = nil
    var bio = ""
    /// Space above the header (under the 80pt top bar on phones, 0 in the context pane).
    var topOffset: CGFloat = 0
    /// Web ≥ 900pt viewport: wider, flatter curve and a taller header.
    var wide = false
    var onMetAt: () -> Void = {}
    /// The space between the header and the top edge of the screen (status bar, and a pull down).
    @State private var pull: CGFloat = 0
    /// The background this viewer sees (`ProfileBackgrounds.shown`); nil: the plain accent circle.
    var background: ProfileBackground? = nil
    /// Own profile (accounts): tapping the picture or the background opens its sheet.
    var backgroundContactPhotoId: String? = nil
    var mediaEditable = true
    var onEditPicture: ((CGRect) -> Void)? = nil
    var onEditBackground: (() -> Void)? = nil
    /// Upload badges on media that can be changed.
    var badges = false
    /// Own profile: tapping the name edits it in place in About me.
    var onEditName: (() -> Void)? = nil
    var onShare: (() -> Void)? = nil
    /// Below the top bar's back button (72, or 118 under a top offset); the background's "AI generated"
    /// icon sits 46 higher, level with the back button (web `.header-ai` top 26 px).
    var cornerTop: CGFloat = 72
    /// Refined design: the page's colour, seen as the ring around the portrait.
    var ground: Color? = nil
    @ViewBuilder var actions: () -> Actions

    private var compact: Bool { screen.shortLandscape }
    private var refined: Bool { RefinedDesign.isOn }
    private var portraitSize: CGFloat { compact ? 110 : refined ? (wide ? 172 : 156) : 170 }
    private var topPadding: CGFloat {
        if compact { return CGFloat(LandscapeLayout.compactProfileHeader(width: 0).topPadding) }
        return refined ? (wide ? 130 : 118) : topOffset + (wide ? 269 : 82)
    }

    var body: some View {
        VStack(spacing: 0) {
            // Short landscape: the 170pt photo at 110pt (LandscapeLayout.compactProfileHeader).
            portrait
                .scaleEffect(portraitSize / 170)
                .frame(width: portraitSize, height: portraitSize)
                .background { if refined { Circle().fill(ground ?? theme.page).padding(wide ? -6 : -5) } }
                .overlay(alignment: .bottomTrailing) {
                    if let onShare {
                        Button(action: onShare) {
                            ProfileGlyph(kind: .share, size: 20)
                                .foregroundStyle(theme.ink)
                                .frame(width: 44, height: 44)
                                .background(theme.surface, in: Circle())
                                .overlay(Circle().strokeBorder(theme.line))
                                .shadow(color: theme.shadow, radius: 5, y: 2)
                        }
                        .buttonStyle(.pressable)
                        .accessibilityLabel(L10n.Profile.a11ySharePublicProfile(name: ProfileInfo.firstName(name)))
                        .accessibilityIdentifier("profile-share-open")
                    }
                }
            photoConfirmation
            HStack(alignment: .center, spacing: 6) {
                if let onEditName {
                    Button(action: onEditName) { nameText.padding(.horizontal, 4) }
                        .buttonStyle(.pressableFlat)
                        .accessibilityLabel(name)
                        .accessibilityHint(L10n.Profile.editYourName)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("profile-name")
                } else {
                    nameText
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("profile-name")
                }
                // Profile verification (web VerifiedBadge in ProfileHeader's h1).
                if photoConfirmed { VerifiedBadgeView(size: 21) }
            }
            .padding(.top, refined ? 14 : wide ? 18 : 13)
            .padding(.horizontal, 14)
            if let tag {
                // Web `.profile-tag`: a small muted pill, 0.8rem semibold.
                Text(tag)
                    .font(.lexend(12.8, .semibold))
                    .foregroundStyle(theme.muted)
                    .padding(.vertical, 2.4).padding(.horizontal, 10.4)
                    .background(Capsule().fill(theme.surfaceSoft))
                    .overlay(Capsule().strokeBorder(theme.line, lineWidth: 1))
                    .padding(.top, 2.4)
                    .accessibilityIdentifier("profile-tag")
            }
            if let handle {
                // Web `.profile-handle`: 0.85rem muted, centred, margin -6px 0 8px (8px collapses
                // with the 6pt above "Lives in", so 2 more here).
                Text(handle)
                    .font(.lexend(13.6))
                    .foregroundStyle(theme.muted)
                    .multilineTextAlignment(.center)
                    .padding(.top, refined ? 0 : -6)
                    .padding(.bottom, refined ? 0 : 2)
                    .padding(.horizontal, 24)
                    .accessibilityIdentifier("profile-handle")
            }
            if let lastSeen {
                // Web `.profile-last-seen`: 0.85rem muted, centred, margin -4px 0 8px.
                Text(lastSeen)
                    .font(.lexend(13.6))
                    .foregroundStyle(theme.muted)
                    .multilineTextAlignment(.center)
                    .padding(.top, refined ? 0 : -4)
                    .padding(.bottom, refined ? 0 : 2)
                    .padding(.horizontal, 24)
                    .accessibilityIdentifier("profile-last-seen")
            }
            if !lives.isEmpty && refined {
                home
            } else if !lives.isEmpty {
                Text(L10n.Profile.livesIn(place: lives))
                    .font(.lexend(13.6))
                    .foregroundStyle(theme.muted)
                    .multilineTextAlignment(.center)
                    .padding(.top, 6)
                    .padding(.horizontal, 24)
            }
            if refined, let metPlace {
                RefinedMetCard(place: metPlace, edit: onMetAt).padding(.top, 14).padding(.horizontal, 16)
            } else if !refined, let metAt {
                Button(action: onMetAt) {
                    Text(metAt)
                        .font(.lexend(13.6))
                        .foregroundStyle(theme.accent)
                        .multilineTextAlignment(.center)
                        .padding(.vertical, 4).padding(.horizontal, 2)
                        .frame(minHeight: 28)
                }
                .buttonStyle(.pressableFlat)
                .padding(.horizontal, 24)
                .accessibilityIdentifier("profile-met-at")
            }
            if !bio.isEmpty && !refined {
                Text(bio)
                    .font(.lexend(12, .bold))
                    .foregroundStyle(theme.ink)
                    .multilineTextAlignment(.center)
                    .lineSpacing(0.5)
                    .frame(maxWidth: 245)
                    .padding(.top, 12)
            }
            actions()
                .padding(.top, refined ? 20 : wide ? 13 : 18)
                .padding(.horizontal, refined ? 16 : 14)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, topPadding)
        .padding(.bottom, refined ? 14 : wide ? 28 : 25)
        .background(alignment: .top) { curve }
    }

    /// The house already says that they live there.
    private var home: some View {
        HStack(spacing: 7) {
            RefinedIcon(.house, size: 19).foregroundStyle(theme.accent)
            Text(lives.components(separatedBy: ", ").first ?? lives).font(RefinedText.bodyMedium).foregroundStyle(theme.ink)
        }
        .padding(.top, 6)
        .padding(.horizontal, 24)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.Profile.livesIn(place: lives))
        .accessibilityAddTraits(.isStaticText)
        .accessibilityIdentifier("profile-lives")
    }

    private var nameText: some View {
        Text(name)
            .font(refined ? .lexend(32, .semibold, relativeTo: .title) : .lexend(25, .bold, relativeTo: .title))
            .foregroundStyle(theme.ink)
            .multilineTextAlignment(.center)
            .lineSpacing(2)
    }

    /// The oversized circle crossing the top and both sides (Figma 144:1577), with the background
    /// in its visible part and, on your own profile, the background's tap target.
    private var curve: some View {
        return GeometryReader { proxy in
            let circle = compact ? Self.compactCircle(width: proxy.size.width) : wide ? (refined ? ProfileHeaderCircle.refinedWide : .wide)
                : refined ? .refinedPhone : .phone
            let offset = compact || refined ? 0 : topOffset
            let rect = circle.rect(boxWidth: proxy.size.width, topOffset: offset)
            let visible = CGFloat(circle.visibleHeight(topOffset: offset))
            ZStack(alignment: .topLeading) {
                Ellipse()
                    .fill(theme.accentSoft)
                    .frame(width: rect.width, height: rect.height)
                    .offset(x: rect.minX, y: rect.minY)
                    .accessibilityHidden(true)
                let display = ProfileBackgrounds.display(id: personId ?? name, background: background,
                                                         contactPhotoId: backgroundContactPhotoId)
                ProfileBackgroundSurface(display: display, isHeader: true,
                                         placeholderKey: personId.map { "cover/\($0)" })
                    // The picture fills the circle up to the top edge of the screen, also pulled down.
                    .frame(width: proxy.size.width, height: visible + pull)
                    .clipShape(FixedEllipse(rect: rect.offsetBy(dx: 0, dy: pull)))
                    .offset(y: -pull)
                    .accessibilityIdentifier(display == .placeholder(personId ?? name)
                                             ? "profile-header-background-placeholder" : "profile-header-background")
                if let onEditBackground {
                    Button(action: onEditBackground) {
                        Color.clear.contentShape(FixedEllipse(rect: rect))
                    }
                    .buttonStyle(.plain)
                    .frame(width: proxy.size.width, height: visible)
                    // A pinch-out opens it like a tap, zoomed (web `data-pinch-open`; iPhone/iPad
                    // pinch, Mac trackpad magnify).
                    .onPinchOpen(onEditBackground)
                    .accessibilityLabel(mediaEditable ? ProfileMediaKind.background.editLabel : L10n.Profile.viewProfileBackground)
                    .accessibilityIdentifier("profile-change-background")
                }
                if onEditBackground != nil && badges {
                    // Just inside the curved bottom edge, towards the right (web ProfileHeader
                    // `--bg-badge-x/y`: dx = min(width/2 − 30, rx·0.72), 44 above the edge).
                    let rx = rect.width / 2, ry = rect.height / 2
                    let dx = min(proxy.size.width / 2 - 30, rx * 0.72)
                    let edge = rect.midY + ry * sqrt(max(0, 1 - pow(dx / max(rx, 1), 2)))
                    ProfileEditBadge()
                        .offset(x: proxy.size.width / 2 + dx - 40, y: max(8, edge - 44))
                        .accessibilityIdentifier("profile-background-badge")
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        }
        .onGeometryChange(for: CGFloat.self) { max(0, $0.frame(in: .global).minY) } action: { pull = $0 }
        // Landscape: the curve still reaches both screen edges, under the notch.
        .ignoresSafeArea(.container, edges: .horizontal)
    }

    private static func compactCircle(width: CGFloat) -> ProfileHeaderCircle {
        let header = LandscapeLayout.compactProfileHeader(width: Double(width))
        return ProfileHeaderCircle(width: header.circleWidth, height: header.circleHeight, top: header.circleTop)
    }

    private var portrait: some View {
        ZStack(alignment: .bottomTrailing) {
            if let personId, DrawnPictures.shared.picture(personId) != nil {
                // A drawing (Lockdown mode) stands in for every picture.
                GeneratedAvatarView(personId: personId, size: 170)
                    .accessibilityIdentifier("profile-generated-avatar")
            } else if let image = PlatformImage.image(photoData) {
                image.resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 170, height: 170)
                    .clipShape(Circle())
            } else if let photo, ProfileImageStore.isPath(photo) {
                // A real account's profile picture (theirs or your own).
                SizedProfileImageFill(live: model.guest.live, person: personId ?? "me", shown: photo, size: .medium)
                    .frame(width: 170, height: 170)
                    .clipShape(Circle())
            } else if let photo, !photo.isEmpty {
                Avatar(path: photo, size: 170, id: personId, name: name)
            } else if personId == "me", !GeneratedAvatars.shows("me") {
                // An own profile before this device has an identity: the person glyph, never a
                // fixture picture.
                PersonGlyphCircle(size: 170, inset: 0.18)
            } else if let personId, GeneratedAvatars.shows(personId) {
                // No photo: the generated avatar of their public key (web ProfileHeader avatarSrc).
                GeneratedAvatarView(personId: personId, size: 170)
                    .accessibilityIdentifier("profile-generated-avatar")
            } else {
                Circle().fill(theme.surfaceStrong)
                    .frame(width: 170, height: 170)
                    .overlay(Text(ProfileInfo.initials(name)).font(.lexend(48, .semibold)).foregroundStyle(theme.accent))
            }
        }
        .frame(width: 170, height: 170)
        .overlay(alignment: .topLeading) {
            if dummy { GuestPreviewLabel(overlay: true).padding(10) }
        }
        .shadow(color: refined ? .clear : theme.shadow, radius: 9, x: 0, y: 5)
        .accessibilityElement(children: .combine)
        .accessibilityLabel((portraitLabel ?? name) + (dummy ? L10n.Profile.a11yDummySuffix : ""))
        .overlay(alignment: .bottomTrailing) {
            // Own profile: the picture opens the Profile pictures sheet (web `.portrait-edit`).
            if let onEditPicture {
                GeometryReader { proxy in
                    Button { onEditPicture(proxy.frame(in: .global)) } label: {
                        Circle().fill(Color.clear).contentShape(Circle())
                    }
                    .buttonStyle(.pressable)
                    // A pinch-out opens it exactly like a tap (web `data-pinch-open`).
                    .onPinchOpen { onEditPicture(proxy.frame(in: .global)) }
                    .accessibilityLabel(mediaEditable ? ProfileMediaKind.picture.editLabel : L10n.Profile.viewProfilePicture)
                    .accessibilityIdentifier("profile-change-pictures")
                }
            }
        }
        .overlay(alignment: .bottomTrailing) {
            // At the circle's 45° point (web `.portrait-badge`: right/bottom 14.6% − 16px).
            if onEditPicture != nil && badges {
                ProfileEditBadge()
                    .padding(.trailing, 170 * 0.146 - 16)
                    .padding(.bottom, 170 * 0.146 - 16)
                    .accessibilityIdentifier("profile-picture-badge")
            }
        }
    }
}


// MARK: Actions row pieces

/// A smaller secondary action: icon above a short label (Follow, We've met, Invite…).
/// With Share in the row (Follow, Share, Message, We've met): narrower side buttons so Message
/// keeps room (web ProfileHeader `.actions.with-share`).
private struct ProfileActionsCompactKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var profileActionsCompact: Bool {
        get { self[ProfileActionsCompactKey.self] }
        set { self[ProfileActionsCompactKey.self] = newValue }
    }
}

struct ProfileSideAction: View {
    @Environment(\.theme) private var theme
    @Environment(\.profileActionsCompact) private var compact
    let label: String
    let glyph: ProfileGlyphKind
    var pressed = false
    var identifier: String
    var accessibility: String?
    var width: CGFloat? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                ProfileGlyph(kind: glyph)
                Text(label).font(.lexendFixed(12, .bold)).lineLimit(1).fixedSize()
            }
            .foregroundStyle(theme.ink)
            .padding(.vertical, 6).padding(.horizontal, compact ? 4 : 8)
            .frame(minWidth: width ?? (compact ? 60 : 72), maxWidth: width, minHeight: 56)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(pressed ? theme.surfaceStrong : theme.accentSoft))
            .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
        }
        .buttonStyle(.pressable)
        .fixedSize()
        .accessibilityLabel(accessibility ?? label)
        .accessibilityAddTraits(pressed ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }
}

/// The wide accent "Message" button in the middle of the actions row.
struct ProfilePrimaryAction: View {
    @Environment(\.theme) private var theme
    @Environment(\.profileActionsCompact) private var compact
    var title = L10n.Profile.message
    var identifier = "profile-message"
    var accessibility: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                ProfileGlyph(kind: .message)
                Text(title).font(.lexendFixed(16, .bold)).lineLimit(1)
            }
            .foregroundStyle(theme.inverse)
            .padding(.vertical, 10).padding(.horizontal, compact ? 12 : 18)
            .frame(maxWidth: 210, minHeight: 56)
            .background(Capsule().fill(theme.accent))
            .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(accessibility ?? title)
        .accessibilityIdentifier(identifier)
    }
}

/// Icon-only Invite (person-plus) left of Message, for contacts who are not on SocialHub yet.
struct ProfileInviteAction: View {
    @Environment(\.theme) private var theme
    let label: String
    let hint: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ProfileGlyph(kind: .follow)
                .foregroundStyle(theme.accent)
                .frame(width: 56, height: 56)
                .background(Circle().fill(theme.accentSoft))
                .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(label)
        .accessibilityHint(hint)
        .accessibilityIdentifier("contact-invite")
    }
}

/// Upload affordance on the picture and background.
struct ProfileEditBadge: View {
    @Environment(\.theme) private var theme
    var body: some View {
        UploadGlyph()
            .foregroundStyle(theme.ink)
            .frame(width: 32, height: 32)
            .background(Circle().fill(theme.surface))
            .overlay(Circle().strokeBorder(theme.page, lineWidth: 2))
            .shadow(color: .black.opacity(0.2), radius: 2, x: 0, y: 1)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// The outline camera in a 24pt viewBox: body `M4 8h3l1.6-2.2h6.8L17 8h3v11H4z`, lens r 3.4.
struct CameraGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 4, y: 8))
        p.addLine(to: CGPoint(x: 7, y: 8))
        p.addLine(to: CGPoint(x: 8.6, y: 5.8))
        p.addLine(to: CGPoint(x: 15.4, y: 5.8))
        p.addLine(to: CGPoint(x: 17, y: 8))
        p.addLine(to: CGPoint(x: 20, y: 8))
        p.addLine(to: CGPoint(x: 20, y: 19))
        p.addLine(to: CGPoint(x: 4, y: 19))
        p.closeSubpath()
        p.addEllipse(in: CGRect(x: 12 - 3.4, y: 13.2 - 3.4, width: 6.8, height: 6.8))
        let scale = min(rect.width, rect.height) / 24
        return p.applying(CGAffineTransform(scaleX: scale, y: scale).translatedBy(x: rect.minX / scale, y: rect.minY / scale))
    }
}

/// Where the connection trigger sits, so the page can place the menu under it.
struct ProfileRelationAnchorKey: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? { nil }
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}

/// "Met ▾" / "Close ▾": opens the connection menu (drawn by the page, over everything).
struct ProfileRelationTrigger: View {
    @Environment(\.theme) private var theme
    @Environment(\.profileActionsCompact) private var compact
    let relation: ProfileRelation
    let open: Bool
    var width: CGFloat? = nil
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            VStack(spacing: 3) {
                AudienceIconView(kind: AudienceKind(relation: relation), size: 22)
                HStack(spacing: 3) {
                    Text(relation.label).font(.lexendFixed(12, .bold))
                    ProfileGlyph(kind: .chevron, size: 12)
                        .rotationEffect(.degrees(open ? 180 : 0))
                }
                .fixedSize()
            }
            .foregroundStyle(theme.ink)
            .padding(.vertical, 6).padding(.horizontal, compact ? 4 : 8)
            .frame(minWidth: width ?? (compact ? 60 : 72), maxWidth: width, minHeight: 56)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(theme.accentSoft))
            .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
        }
        .buttonStyle(.pressable)
        .fixedSize()
        .anchorPreference(key: ProfileRelationAnchorKey.self, value: .bounds) { $0 }
        .accessibilityLabel(L10n.Profile.a11yConnectionState(status: relation.name))
        .audienceGlyphHook(AudienceKind(relation: relation))
        .accessibilityHint(open ? L10n.Profile.closesConnectionMenu : L10n.Profile.opensConnectionMenu)
        .accessibilityIdentifier("profile-relation")
    }
}

/// The connection menu: Met / Close friend (current one checked) and, for SocialHub
/// people, "Remove connection".
struct ProfileRelationMenu: View {
    @Environment(\.theme) private var theme
    let relation: ProfileRelation
    var canRemove = true
    let choose: (ProfileRelation) -> Void
    let remove: () -> Void
    /// "Stop catch-up reminders for <name>": the person's catch-up key and first name.
    var catchUp: (key: String, name: String)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(ProfileRelation.allCases, id: \.self) { value in
                item(value.name, icon: AudienceKind(relation: value), checked: relation == value,
                     identifier: "relation-\(value.rawValue)", danger: false) {
                    choose(value)
                }
                .audienceGlyphHook(AudienceKind(relation: value))
                .accessibilityAddTraits(relation == value ? .isSelected : [])
            }
            if let catchUp {
                let scheduler = CatchUpScheduler.shared
                let never = scheduler.isNever(catchUp.key)
                Rectangle().fill(theme.line).frame(height: 1).padding(.vertical, 4).padding(.horizontal, 6)
                item(never ? L10n.Notifications.catchUpResumeName(name: catchUp.name) : L10n.Notifications.catchUpStopName(name: catchUp.name),
                     checked: false, identifier: "relation-catch-up", danger: false, glyph: ActionGlyph.bell) {
                    scheduler.setNever(catchUp.key, !never)
                }
            }
            if canRemove {
                Rectangle().fill(theme.line).frame(height: 1).padding(.vertical, 4).padding(.horizontal, 6)
                item(L10n.Profile.removeConnection, checked: false, identifier: "relation-remove", danger: true, action: remove)
            }
        }
        .padding(6)
        .frame(minWidth: 210, alignment: .leading)
        .fixedSize()
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.page))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
        .shadow(color: theme.ink.opacity(0.22), radius: 18, x: 0, y: 12)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Profile.connectionMenu)
        .accessibilityIdentifier("relation-menu")
    }

    private func item(_ title: String, icon: AudienceKind? = nil, checked: Bool, identifier: String, danger: Bool,
                      glyph: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                ZStack {
                    if checked { ProfileGlyph(kind: .check, size: 16).foregroundStyle(theme.accent) }
                }
                .frame(width: 18)
                if let icon {
                    AudienceIconView(kind: icon, size: 16).foregroundStyle(theme.ink)
                } else if let glyph {
                    ActionGlyph(path: glyph, color: theme.ink, size: 16)
                } else {
                    StrokeGlyph(path: MenuActionIcon.unlink.path, size: 16).foregroundStyle(Color.hex(0xc0392b))
                }
                Text(title).font(.lexend(14.4, .semibold))
                    .foregroundStyle(danger ? Color.hex(0xc0392b) : theme.ink)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 8).padding(.leading, 8).padding(.trailing, 12)
            .frame(minWidth: 198, minHeight: 44, alignment: .leading)
            .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.pressableFlat)
        .accessibilityIdentifier(identifier)
    }
}

// MARK: Buttons, panels and dialogs

enum ProfileButtonKind { case plain, primary, outline, danger }

/// `.button` pills: 44pt, 11/19 padding, 14.4 medium.
struct ProfileButton: View {
    @Environment(\.theme) private var theme
    let title: String
    var kind: ProfileButtonKind = .plain
    var identifier: String?
    var fillsRow = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.lexend(14.4, .medium))
                .foregroundStyle(ink)
                .padding(.vertical, 11).padding(.horizontal, 19)
                .frame(maxWidth: fillsRow ? .infinity : nil, minHeight: 44)
                .background(Capsule().fill(fill))
                .overlay(Capsule().strokeBorder(theme.line, lineWidth: kind == .outline ? 1 : 0))
        }
        .buttonStyle(.pressable)
        .accessibilityIdentifier(identifier ?? title)
    }

    private var ink: Color {
        switch kind {
        case .primary: theme.inverse
        case .danger: .white
        default: theme.ink
        }
    }

    private var fill: Color {
        switch kind {
        case .primary: theme.accent
        case .danger: .hex(0xc0392b)
        case .outline: theme.page
        case .plain: theme.surfaceStrong
        }
    }
}

/// `.panel`: soft surface, line border, 23pt corners, 24pt padding.
struct ProfilePanel<Content: View>: View {
    @Environment(\.theme) private var theme
    var spacing: CGFloat = 18
    var accented = false
    @ViewBuilder var content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: spacing, content: content)
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 23, style: .continuous).fill(accented ? theme.accentSoft : theme.surfaceSoft))
            .overlay(RoundedRectangle(cornerRadius: 23, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
    }
}

/// `.modal`: a centred dialog over a dimmed, tap-to-close backdrop, with the round × close.
struct ProfileDialog<Content: View>: View {
    @Environment(\.theme) private var theme
    let label: String
    var closeLabel: String?
    var maxWidth: CGFloat = 480
    let onClose: () -> Void
    @ViewBuilder var content: () -> Content
    @State private var contentHeight: CGFloat = 1

    var body: some View {
        ZStack {
            Color.hex(0x17231f, alpha: 0x66)
                .background(.ultraThinMaterial)
                .ignoresSafeArea()
                .onTapGesture(perform: onClose)
                .accessibilityHidden(true)
            GeometryReader { proxy in
                card(maxHeight: max(120, proxy.size.height - 36))
                    .frame(width: proxy.size.width, height: proxy.size.height)
            }
        }
        .transition(.opacity)
    }

    private func card(maxHeight: CGFloat) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20, content: content)
                .padding(30)
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { geometry in
                    geometry.size.height
                } action: { height in
                    contentHeight = height
                }
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
        .frame(height: min(contentHeight, maxHeight))
        .background(RoundedRectangle(cornerRadius: 25, style: .continuous).fill(theme.page))
        .clipShape(RoundedRectangle(cornerRadius: 25, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 25, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
        .overlay(alignment: .topTrailing) { closeButton }
        .shadow(color: .black.opacity(0.2), radius: 40, x: 0, y: 25)
        .frame(maxWidth: maxWidth)
        .padding(.horizontal, 18)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(.isModal)
    }

    @ViewBuilder private var closeButton: some View {
        if let closeLabel {
            Button(action: onClose) {
                Text("×").font(.lexendFixed(20.8)).foregroundStyle(theme.ink)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(theme.surfaceSoft))
            }
            .buttonStyle(.pressable)
            .padding(.top, 10).padding(.trailing, 13)
            .accessibilityLabel(closeLabel)
            .accessibilityIdentifier("dialog-close")
        }
    }
}

/// Small confirmation dialog (web ConfirmSheet): title, body, Cancel + confirm.
struct ProfileConfirmDialog: View {
    @Environment(\.theme) private var theme
    let title: String
    let message: String
    let confirm: String
    var danger = false
    let onConfirm: () -> Void
    let onCancel: () -> Void

    var body: some View {
        ProfileDialog(label: title, maxWidth: 420, onClose: onCancel) {
            Text(title).font(.lexend(18.4, .bold)).foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
            Text(message).font(.lexend(14.4)).foregroundStyle(theme.muted)
            HStack(spacing: 10) {
                Spacer(minLength: 0)
                ProfileButton(title: L10n.Common.cancel, kind: .outline, identifier: "confirm-cancel", action: onCancel)
                ProfileButton(title: confirm, kind: danger ? .danger : .primary, identifier: "confirm-ok", action: onConfirm)
            }
        }
    }
}
