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
// Profile pictures / Backgrounds sheets, hinted by a camera and a pencil badge.
//
// Web counterparts: frontend/src/lib/components/ProfileHeader.tsx, ProfileHeader.css,
// BackgroundImage.tsx,
// frontend/src/lib/styles.css (.button, .modal, .close, .panel, .pill)
import SwiftUI
import SocialHubKit

// MARK: Glyphs (the web's inline 24×24 stroke SVGs)

enum ProfileGlyphKind {
    case follow, following, message, invite, met, connected, pending, chevron, check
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
        case .connected:
            circle(&p, 8, 8.3, 3)
            circle(&p, 16.3, 8.3, 3)
        default: break
        }
    }

    private func strokes(_ p: inout Path) {
        switch kind {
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
        case .met, .connected:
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
            ProfileGlyphShape(kind: kind, filledPart: true).fill()
            ProfileGlyphShape(kind: kind)
                .stroke(style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: Header

struct ProfileHeaderView<Actions: View>: View {
    @Environment(\.theme) private var theme
    let name: String
    /// The own profile: "@username" small under the private name (web `data-profile-handle`).
    var handle: String? = nil
    let photo: String?
    var personId: String? = nil
    /// A saved contact's on-device photo (ContactPhotoStore); wins over `photo`.
    var photoData: Data? = nil
    /// Accessibility label of the portrait ("Photo of Robin" for saved contacts).
    var portraitLabel: String? = nil
    var dummy = false
    /// Profile verification of the shown private photo (yourself and connections; never public).
    var badge: VerifiedBadge? = nil
    /// The shown picture is a public profile image labelled AI generated (icon-only label).
    var photoAi = false
    var lives = ""
    var metAt: String?
    var bio = ""
    /// Space above the header (under the 80pt top bar on phones, 0 in the context pane).
    var topOffset: CGFloat = 0
    /// Web ≥ 900pt viewport: wider, flatter curve and a taller header.
    var wide = false
    var onMetAt: () -> Void = {}
    /// The background this viewer sees (`ProfileBackgrounds.shown`); nil: the plain accent circle.
    var background: ProfileBackground? = nil
    /// Own profile (accounts): tapping the picture or the background opens its sheet.
    var onEditPicture: (() -> Void)? = nil
    var onEditBackground: (() -> Void)? = nil
    /// Top of the "AI generated" corner label (below the back button); the pencil badge sits 12 lower.
    var cornerTop: CGFloat = 72
    @ViewBuilder var actions: () -> Actions

    var body: some View {
        VStack(spacing: 0) {
            portrait
            HStack(alignment: .center, spacing: 6) {
                Text(name)
                    .font(.lexend(25, .bold, relativeTo: .title))
                    .foregroundStyle(theme.ink)
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("profile-name")
                // Profile verification (web VerifiedBadge in ProfileHeader's h1).
                if let badge { VerifiedBadgeView(at: badge.at, size: 21) }
            }
            .padding(.top, wide ? 18 : 13)
            .padding(.horizontal, 14)
            if let handle {
                // Web `.profile-handle`: 0.85rem muted, centred, margin -6px 0 8px (8px collapses
                // with the 6pt above "Lives in", so 2 more here).
                Text(handle)
                    .font(.lexend(13.6))
                    .foregroundStyle(theme.muted)
                    .multilineTextAlignment(.center)
                    .padding(.top, -6)
                    .padding(.bottom, 2)
                    .padding(.horizontal, 24)
                    .accessibilityIdentifier("profile-handle")
            }
            if !lives.isEmpty {
                Text("Lives in \(lives)")
                    .font(.lexend(13.6))
                    .foregroundStyle(theme.muted)
                    .multilineTextAlignment(.center)
                    .padding(.top, 6)
                    .padding(.horizontal, 24)
            }
            if let metAt {
                Button(action: onMetAt) {
                    Text("You met at \(metAt)")
                        .font(.lexend(13.6))
                        .underline(true, color: theme.accent)
                        .foregroundStyle(theme.accent)
                        .multilineTextAlignment(.center)
                        .padding(.vertical, 4).padding(.horizontal, 2)
                        .frame(minHeight: 28)
                }
                .buttonStyle(.pressableFlat)
                .padding(.horizontal, 24)
                .accessibilityIdentifier("profile-met-at")
            }
            if !bio.isEmpty {
                Text(bio)
                    .font(.lexend(12, .bold))
                    .foregroundStyle(theme.ink)
                    .multilineTextAlignment(.center)
                    .lineSpacing(0.5)
                    .frame(maxWidth: 245)
                    .padding(.top, 12)
            }
            actions()
                .padding(.top, wide ? 13 : 18)
                .padding(.horizontal, 14)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, topOffset + (wide ? 269 : 82))
        .padding(.bottom, wide ? 28 : 25)
        .background(alignment: .top) { curve }
        .overlay(alignment: .topLeading) {
            if background?.ai == true {
                AiLabel(compact: true)
                    .padding(.leading, 16)
                    .padding(.top, cornerTop)
                    .accessibilityIdentifier("profile-header-ai")
            }
        }
    }

    /// The oversized circle crossing the top and both sides (Figma 144:1577), with the background
    /// in its visible part and, on your own profile, the background's tap target.
    private var curve: some View {
        let circle = wide ? ProfileHeaderCircle.wide : ProfileHeaderCircle.phone
        return GeometryReader { proxy in
            let rect = circle.rect(boxWidth: proxy.size.width, topOffset: topOffset)
            let visible = CGFloat(circle.visibleHeight(topOffset: topOffset))
            ZStack(alignment: .topLeading) {
                Ellipse()
                    .fill(theme.accentSoft)
                    .frame(width: rect.width, height: rect.height)
                    .offset(x: rect.minX, y: rect.minY)
                    .accessibilityHidden(true)
                if let background {
                    BackgroundFill(path: background.header, crop: background.crop.header,
                                   placeholderKey: personId.map { "cover/\($0)" })
                        .frame(width: proxy.size.width, height: visible)
                        .clipShape(FixedEllipse(rect: rect))
                        .accessibilityIdentifier("profile-header-background")
                }
                if let onEditBackground {
                    Button(action: onEditBackground) {
                        Color.clear.contentShape(FixedEllipse(rect: rect))
                    }
                    .buttonStyle(.plain)
                    .frame(width: proxy.size.width, height: visible)
                    .accessibilityLabel(ProfileMediaKind.background.editLabel)
                    .accessibilityIdentifier("profile-change-background")
                    Button(action: onEditBackground) { EditBadge(icon: .pencil) }
                        .buttonStyle(.pressable)
                        .offset(x: proxy.size.width - 16 - EditBadge.side, y: cornerTop + 12)
                        .accessibilityHidden(true)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        }
    }

    private var portrait: some View {
        ZStack(alignment: .bottomTrailing) {
            if let image = PlatformImage.image(photoData) {
                image.resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 170, height: 170)
                    .clipShape(Circle())
            } else if let photo, ProfileImageStore.isPath(photo) {
                // A real account's profile picture (theirs or your own).
                ProfileImageFill(path: photo)
                    .frame(width: 170, height: 170)
                    .clipShape(Circle())
            } else if let photo, DemoMediaMode.replaces(photo) || AssetName.forWebPath(photo) != nil {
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
        .overlay(alignment: .topTrailing) {
            // On the circle's top-right edge (web `.portrait-ai`: 14.6% − 14px).
            if photoAi, ProfileImageStore.isPath(photo) {
                AiLabel(compact: true).padding(.top, 170 * 0.146 - 14).padding(.trailing, 170 * 0.146 - 14)
            }
        }
        .overlay(alignment: .topLeading) {
            if dummy { GuestPreviewLabel(overlay: true).padding(10) }
        }
        .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
        .accessibilityElement(children: .combine)
        .accessibilityLabel((portraitLabel ?? name) + (dummy ? ", dummy profile" : ""))
        .overlay(alignment: .bottomTrailing) {
            // Own profile: the picture opens the Profile pictures sheet (web `.portrait-edit`).
            if let onEditPicture {
                Button(action: onEditPicture) {
                    Circle().fill(Color.clear).contentShape(Circle())
                        .frame(width: 170, height: 170)
                        .overlay(alignment: .bottomTrailing) { EditBadge(icon: .camera).padding(170 * 0.06) }
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(ProfileMediaKind.picture.editLabel)
                .accessibilityIdentifier("profile-change-pictures")
            }
        }
    }
}

/// The small round hint on your own picture (camera) and background (pencil): web `.edit-badge`.
struct EditBadge: View {
    enum Icon { case camera, pencil }
    static let side: CGFloat = 30
    @Environment(\.theme) private var theme
    let icon: Icon

    var body: some View {
        EditBadgeGlyph(icon: icon)
            .stroke(theme.ink, style: StrokeStyle(lineWidth: 2 * 16 / 24, lineCap: .round, lineJoin: .round))
            .frame(width: 16, height: 16)
            .frame(width: Self.side, height: Self.side)
            .background(Circle().fill(theme.page.opacity(0.88)))
            .shadow(color: theme.shadow, radius: 6, x: 0, y: 3)
            .accessibilityHidden(true)
    }
}

/// The web's 24×24 camera and pencil stroke icons (ProfileHeader.tsx `icons.camera` / `icons.pencil`).
private struct EditBadgeGlyph: Shape {
    let icon: EditBadge.Icon

    func path(in rect: CGRect) -> Path {
        var p = Path()
        switch icon {
        case .camera:
            p.move(to: CGPoint(x: 4, y: 8.5))
            p.addArc(center: CGPoint(x: 6.5, y: 8.5), radius: 2.5, startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
            p.addLine(to: CGPoint(x: 8.1, y: 6))
            p.addLine(to: CGPoint(x: 9.5, y: 4))
            p.addLine(to: CGPoint(x: 14.5, y: 4))
            p.addLine(to: CGPoint(x: 15.9, y: 6))
            p.addLine(to: CGPoint(x: 17.5, y: 6))
            p.addArc(center: CGPoint(x: 17.5, y: 8.5), radius: 2.5, startAngle: .degrees(270), endAngle: .degrees(360), clockwise: false)
            p.addLine(to: CGPoint(x: 20, y: 16.5))
            p.addArc(center: CGPoint(x: 17.5, y: 16.5), radius: 2.5, startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false)
            p.addLine(to: CGPoint(x: 6.5, y: 19))
            p.addArc(center: CGPoint(x: 6.5, y: 16.5), radius: 2.5, startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false)
            p.closeSubpath()
            p.addEllipse(in: CGRect(x: 12 - 3.4, y: 12.5 - 3.4, width: 6.8, height: 6.8))
        case .pencil:
            p.move(to: CGPoint(x: 4, y: 20))
            p.addLine(to: CGPoint(x: 8, y: 20))
            p.addLine(to: CGPoint(x: 19, y: 9))
            p.addCurve(to: CGPoint(x: 15, y: 5), control1: CGPoint(x: 20.5, y: 7.5), control2: CGPoint(x: 16.5, y: 3.5))
            p.addLine(to: CGPoint(x: 4, y: 16))
            p.closeSubpath()
            p.move(to: CGPoint(x: 13.5, y: 6.5))
            p.addLine(to: CGPoint(x: 17.5, y: 10.5))
        }
        let scale = min(rect.width, rect.height) / 24
        return p.applying(CGAffineTransform(scaleX: scale, y: scale).translatedBy(x: rect.minX / scale, y: rect.minY / scale))
    }
}

// MARK: Actions row pieces

/// A smaller secondary action: icon above a short label (Follow, We've met, Invite…).
struct ProfileSideAction: View {
    @Environment(\.theme) private var theme
    let label: String
    let glyph: ProfileGlyphKind
    var pressed = false
    var identifier: String
    var accessibility: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                ProfileGlyph(kind: glyph)
                Text(label).font(.lexendFixed(12, .bold)).lineLimit(1).fixedSize()
            }
            .foregroundStyle(theme.ink)
            .padding(.vertical, 6).padding(.horizontal, 8)
            .frame(minWidth: 72, minHeight: 56)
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
    var title = "Message"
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
            .padding(.vertical, 10).padding(.horizontal, 18)
            .frame(maxWidth: 210, minHeight: 56)
            .background(Capsule().fill(theme.accent))
            .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(accessibility ?? title)
        .accessibilityIdentifier(identifier)
    }
}

/// Own profile: "Edit profile".
struct ProfileEditButton: View {
    @Environment(\.theme) private var theme
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text("Edit profile")
                .font(.lexend(16, .bold))
                .foregroundStyle(theme.ink)
                .padding(.vertical, 8).padding(.horizontal, 7)
                .frame(width: 168)
                .frame(minHeight: 44)
                .background(RoundedRectangle(cornerRadius: 13.6, style: .continuous).fill(theme.accentSoft))
                .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
        }
        .buttonStyle(.pressable)
        .accessibilityIdentifier("edit-profile")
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
    let relation: ProfileRelation
    let open: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            VStack(spacing: 3) {
                ProfileGlyph(kind: .connected)
                HStack(spacing: 3) {
                    AudienceIconView(kind: AudienceKind(relation: relation), size: 16)
                    Text(relation.label).font(.lexendFixed(12, .bold))
                    ProfileGlyph(kind: .chevron, size: 12)
                        .rotationEffect(.degrees(open ? 180 : 0))
                }
                .fixedSize()
            }
            .foregroundStyle(theme.ink)
            .padding(.vertical, 6).padding(.horizontal, 8)
            .frame(minWidth: 72, minHeight: 56)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(theme.accentSoft))
            .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
        }
        .buttonStyle(.pressable)
        .fixedSize()
        .anchorPreference(key: ProfileRelationAnchorKey.self, value: .bounds) { $0 }
        .accessibilityLabel("Connection: \(relation.name)")
        .audienceGlyphHook(AudienceKind(relation: relation))
        .accessibilityHint(open ? "Closes the connection menu" : "Opens the connection menu")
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
            if canRemove {
                Rectangle().fill(theme.line).frame(height: 1).padding(.vertical, 4).padding(.horizontal, 6)
                item("Remove connection", checked: false, identifier: "relation-remove", danger: true, action: remove)
            }
        }
        .padding(6)
        .frame(minWidth: 210, alignment: .leading)
        .fixedSize()
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.page))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
        .shadow(color: theme.ink.opacity(0.22), radius: 18, x: 0, y: 12)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Connection")
        .accessibilityIdentifier("relation-menu")
    }

    private func item(_ title: String, icon: AudienceKind? = nil, checked: Bool, identifier: String, danger: Bool,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                ZStack {
                    if checked { ProfileGlyph(kind: .check, size: 16).foregroundStyle(theme.accent) }
                }
                .frame(width: 18)
                if let icon { AudienceIconView(kind: icon, size: 16).foregroundStyle(theme.ink) }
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
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.lexend(14.4, .medium))
                .foregroundStyle(ink)
                .padding(.vertical, 11).padding(.horizontal, 19)
                .frame(minHeight: 44)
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
    @ViewBuilder var content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: spacing, content: content)
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 23, style: .continuous).fill(theme.surfaceSoft))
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
                ProfileButton(title: "Cancel", kind: .outline, identifier: "confirm-cancel", action: onCancel)
                ProfileButton(title: confirm, kind: danger ? .danger : .primary, identifier: "confirm-ok", action: onConfirm)
            }
        }
    }
}
