// Photos of saved contacts wherever a contact appears: People grid cards (both card styles),
// People map pins and clusters, the profile header, chats and other avatars. A contact's
// `Person` carries its photo as the path "contact-photo:<photoId>" (SocialHubKit
// `ContactBook.photoPath`), so path-based views (`WebPhoto`, `Avatar`) resolve it too.
// Thumbnails are downsampled with ImageIO to the frame's pixel size and cached
// (`ContactPhotoThumbnails` in AddContact/ContactSupport.swift); decoding runs off the main
// thread, and a cached thumbnail shows in the first frame.
//
// API:
// - `ContactPhotoView(photoId:name:size:)`: round photo, else initials (profile header, rows).
// - `ContactPhotoFill(photoId:name:)`: fills its frame (cards, pins); no clipping.
// - `PersonPhoto(person:size:)`: round photo of any person (contact photo, fixture photo, the
//   contact's initials, or the generated avatar of anyone else without a photo);
//   `PersonPhotoFill(id:name:avatar:)` fills its frame.
//
// Web counterparts: frontend/src/lib/photo-store.ts (photoUrl, cached object URLs),
// frontend/src/lib/contact-cards.ts (contactPerson avatar/cover, placeholderAvatar),
// frontend/src/lib/media.ts (avatarSrc: the generated avatar without a photo)
import SwiftUI
import SocialHubKit

/// Fills its frame with a stored contact photo; initials (or just the placeholder colour)
/// when there is no photo. `sharpness` > 1 decodes larger for views drawn with a scale effect.
struct ContactPhotoFill: View {
    @Environment(\.displayScale) private var displayScale
    let photoId: String?
    let name: String
    var showsInitials = true
    var sharpness: CGFloat = 1

    var body: some View {
        GeometryReader { proxy in
            let side = max(proxy.size.width, proxy.size.height) * sharpness
            ContactPhotoContent(photoId: photoId, name: name, showsInitials: showsInitials,
                                pixels: ContactPhotoThumbnails.pixels(points: side, scale: displayScale))
                .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .accessibilityHidden(true)
    }
}

/// Round contact photo of a fixed size, else initials (web placeholder portrait colours).
struct ContactPhotoView: View {
    @Environment(\.displayScale) private var displayScale
    let photoId: String?
    let name: String
    var size: CGFloat

    var body: some View {
        ContactPhotoContent(photoId: photoId, name: name, showsInitials: true,
                            pixels: ContactPhotoThumbnails.pixels(points: size, scale: displayScale))
            .frame(width: size, height: size)
            .clipShape(Circle())
            .accessibilityHidden(true)
    }
}

/// Shows the cached thumbnail at once, else loads it in the background (`.task(id:)` restarts
/// when the photo id or size changes, so an edited photo appears immediately).
struct ContactPhotoContent: View {
    // MapKit can mount annotation content in a separate SwiftUI host.
    @Environment(AppModel.self) private var model: AppModel?
    let photoId: String?
    let name: String
    let showsInitials: Bool
    let pixels: Int

    private struct Loaded {
        let key: String
        let image: CGImage?
    }

    @State private var loaded: Loaded?

    private var key: String { "\(photoId ?? "")@\(pixels)" }

    var body: some View {
        // The placeholder colour takes the offered size; the photo fills it and is clipped.
        Color.hex(0xeee6d9)
            .overlay { face }
            .clipped()
            .task(id: "\(key):\(model?.contactPhotoRevision ?? 0)") { await load() }
    }

    @ViewBuilder
    private var face: some View {
        if let image = currentImage {
            Image(decorative: image, scale: 1)
                .resizable()
                .aspectRatio(contentMode: .fill)
        } else if showsInitials && (photoId == nil || loaded?.key == key) {
            // No photo, or it is gone; while a photo loads only the colour shows.
            ContactInitials(name: name)
        }
    }

    /// Cached for this id and size, else the last load if it was for this key.
    private var currentImage: CGImage? {
        guard let photoId, !photoId.isEmpty else { return nil }
        if let hit = ContactPhotoThumbnails.shared.cached(photoId, pixels: pixels) { return hit }
        return (loaded?.key == key ? loaded?.image : nil)
            ?? ContactPhotoThumbnails.shared.cached(photoId, pixels: ContactPhotoThumbnails.listPixels)
    }

    private func load() async {
        let wanted = key
        guard let photoId, !photoId.isEmpty else { return }
        if ContactPhotoThumbnails.shared.cached(photoId, pixels: pixels) != nil { return }
        let image = await ContactPhotoThumbnails.shared.thumbnail(photoId, pixels: pixels)
        guard !Task.isCancelled, wanted == key else { return }
        loaded = Loaded(key: wanted, image: image)
    }
}

/// Initials on the warm grey placeholder (web `placeholderAvatar`: 58/160 semibold).
struct ContactInitials: View {
    let name: String
    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color.hex(0xeee6d9)
                Text(PeopleDirectory.initials(name))
                    .font(.lexendFixed(max(8, proxy.size.width * 58 / 160), .semibold))
                    .foregroundStyle(Color.hex(0x6b5d50))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Fills its frame with a person's photo: a saved contact's stored photo, a contact's
/// initials, the generated avatar of anyone without a photo, or the fixture photo by web path.
struct PersonPhotoFill: View {
    let id: String
    let name: String
    let avatar: String
    var sharpness: CGFloat = 1

    init(person: Person, sharpness: CGFloat = 1) {
        id = person.id; name = person.name; avatar = person.avatar; self.sharpness = sharpness
    }

    init(id: String, name: String, avatar: String, sharpness: CGFloat = 1) {
        self.id = id; self.name = name; self.avatar = avatar; self.sharpness = sharpness
    }

    var body: some View {
        if let photoId = ContactBook.photoId(fromPath: avatar) {
            ContactPhotoFill(photoId: photoId, name: name, sharpness: sharpness)
        } else if id.hasPrefix(PeopleDirectory.contactPrefix), avatar.isEmpty {
            ContactInitials(name: name)
        } else if avatar.isEmpty, GeneratedAvatars.shows(id) {
            // No profile picture: the generated avatar of their public key (web avatarSrc).
            GeneratedAvatarFill(personId: id)
        } else if DemoMediaMode.replaces(avatar) {
            DemoAvatar(id: id, name: name)
        } else {
            WebPhoto(path: avatar)
        }
    }
}

/// Round photo of any person (chats, search results, rows).
struct PersonPhoto: View {
    @Environment(\.theme) private var theme
    let person: Person
    var size: CGFloat
    var ring: CGFloat = 0

    var body: some View {
        PersonPhotoFill(person: person)
            .frame(width: size, height: size)
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(theme.surface, lineWidth: ring).opacity(ring > 0 ? 1 : 0))
            .accessibilityHidden(true)
    }
}

enum PersonPhotoState {
    /// "photo" when the person shows a real photo, "initials" for a contact without one (or a
    /// media-off placeholder), "generated" for the generated avatar (accessibility value read by
    /// UI tests).
    static func value(id: String, avatar: String) -> String {
        if let photoId = ContactBook.photoId(fromPath: avatar) {
            return ContactPhotoStore.shared.has(photoId) ? "photo" : "initials"
        }
        if id.hasPrefix(PeopleDirectory.contactPrefix), avatar.isEmpty { return "initials" }
        if avatar.isEmpty, GeneratedAvatars.shows(id) { return "generated" }
        if DemoMediaMode.replaces(avatar) { return "initials" }
        return "photo"
    }
}

/// Who shows a generated avatar when their avatar is empty (web media.ts `avatarSrc`): everyone
/// but saved contacts (their initials), and your own profile only once this device has an
/// identity (before that the person glyph).
enum GeneratedAvatars {
    static func shows(_ personId: String) -> Bool {
        if personId.hasPrefix(PeopleDirectory.contactPrefix) { return false }
        return personId != "me" || IdentityKeys.shared.has("me") || DrawnPictures.shared.own != nil
    }
}
