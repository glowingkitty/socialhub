// Generated default avatars (docs/specs/generated-avatars.md): the identicon of a person's public
// key (SocialHubKit `GeneratedAvatar`), drawn natively with the web SVG's geometry: palette
// background, white 20 × 20 cells from (30, 30) on a 160 × 160 tile, all cells in one path.
// Shown only if the drawings are missing; otherwise the automatic drawing of the same key.
// Like the web `<img>` with `object-fit: cover`, the tile covers its frame, centred.
//
// Web counterparts: frontend/src/lib/generated-avatar.ts (generatedAvatarSvg),
// frontend/src/lib/media.ts (avatarSrc), frontend/src/styles .avatar / .portrait (object-fit)
import SwiftUI
import SocialHubKit

/// The white cells of a generated avatar, scaled to cover `rect` like the web image.
struct GeneratedAvatarCells: Shape {
    let avatar: GeneratedAvatar

    func path(in rect: CGRect) -> Path {
        let tile = CGFloat(GeneratedAvatar.tile), start = CGFloat(GeneratedAvatar.origin), side = CGFloat(GeneratedAvatar.cell)
        let scale = max(rect.width, rect.height) / tile
        let originX = rect.midX - tile / 2 * scale
        let originY = rect.midY - tile / 2 * scale
        var path = Path()
        for cell in avatar.drawnCells {
            path.addRect(CGRect(x: originX + (start + side * CGFloat(cell.column)) * scale,
                                y: originY + (start + side * CGFloat(cell.row)) * scale,
                                width: side * scale, height: side * scale))
        }
        return path
    }
}

/// Fills its frame with the drawing of `personId`: the chosen one (Lockdown mode), else the
/// automatic one of their key (version 2, docs/specs/drawn-pictures.md) (the host clips it, like a photo).
struct GeneratedAvatarFill: View {
    let personId: String

    var body: some View {
        if let picture = DrawnPictures.shared.picture(personId)
            ?? DrawnArt.bundled?.automatic(IdentityKeys.shared.keyBytes(personId) ?? GeneratedAvatar.fallbackKey(personId)) {
            DrawnPictureFill(picture: picture).clipped()
        } else {
            let avatar = GeneratedAvatar.forPerson(personId)
            Color.hex(avatar.backgroundRGB)
                .overlay { GeneratedAvatarCells(avatar: avatar).fill(Color.white) }
                .clipped()
                .accessibilityHidden(true)
        }
    }
}

/// A round generated avatar of a fixed size with an optional surface ring.
struct GeneratedAvatarView: View {
    @Environment(\.theme) private var theme
    let personId: String
    var size: CGFloat
    var ring: CGFloat = 0

    var body: some View {
        GeneratedAvatarFill(personId: personId)
            .frame(width: size, height: size)
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(theme.surface, lineWidth: ring).opacity(ring > 0 ? 1 : 0))
            .accessibilityHidden(true)
    }
}
