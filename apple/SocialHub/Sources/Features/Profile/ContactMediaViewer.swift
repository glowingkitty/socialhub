import SocialHubKit
import SwiftUI

// Web counterparts: AvatarViewer.tsx, AvatarViewer.css and ContactMediaViewer.tsx.
private let profilePictureBackdrop = Color.hex(0x101013)

struct ContactMediaSelection {
    let contactId: String
    let kind: ProfileMediaKind
    var personId: String?
    var origin: CGRect?
}

struct VisibleProfileMedia {
    let path: String
    let kind: ProfileMediaKind
    let origin: CGRect?
    /// Whose picture (a real account's stored picture loads in its large size).
    var personId: String? = nil
    /// A background's header crop: full screen shows what the header shows (older backgrounds
    /// stored whole are cut to it; docs/specs/profile-images.md "Crop before upload").
    var crop: CropPoint? = nil
    /// Labelled AI generated (a public picture or a background; never a private picture).
    var ai = false
}

struct ReadOnlyProfileMediaViewer: View {
    @Environment(AppModel.self) private var model
    let selection: VisibleProfileMedia
    let close: () -> Void

    var body: some View {
        FullProfileMediaViewer(title: selection.kind == .picture ? L10n.AddContact.mediaPicture : L10n.AddContact.mediaProfileBackground,
                               picture: true, ai: selection.ai, origin: selection.origin, close: close) {
            if selection.kind == .picture, !selection.path.isEmpty, let personId = selection.personId, let person = model.person(personId) {
                // Their pictures, current first, with likes and the reply button
                // (docs/specs/profile-picture-history.md; ProfilePictureCarouselViews.swift).
                ProfilePictureCarouselView(person: person, shown: selection.path)
            } else {
                singlePicture
            }
        }
        .showsLockdownNotice()
    }

    private var singlePicture: some View {
        Group {
            FullscreenProfilePicture { expanded in
                if selection.kind == .background {
                    CroppedProfileMedia(path: selection.path, shape: .header, point: selection.crop ?? .center)
                } else if selection.kind == .picture, ProfileImageStore.isPath(selection.path), let person = selection.personId {
                    // A real account's picture in its large size (docs/specs/profile-images.md "Sizes").
                    SizedProfileImageFill(live: model.guest.live, person: person, shown: selection.path, size: .large,
                                          contentMode: expanded ? .fit : .fill)
                } else if selection.path.isEmpty, let person = selection.personId {
                    // Somebody shown as a drawing.
                    GeneratedAvatarFill(personId: person).aspectRatio(1, contentMode: .fit)
                } else if let url = URL(string: selection.path), url.scheme == "https" || url.scheme == "http" {
                    AsyncImage(url: url) { phase in
                        if let image = phase.image { image.resizable().aspectRatio(contentMode: expanded ? .fit : .fill) }
                        else { ProgressView() }
                    }
                } else {
                    WebPhoto(path: selection.path, contentMode: expanded ? .fit : .fill)
                }
            }
        }
    }
}

struct ProfilePictureFlight {
    let origin: CGRect?
    let expanded: Bool
}

private struct ProfilePictureFlightKey: EnvironmentKey {
    static let defaultValue: ProfilePictureFlight? = nil
}

extension EnvironmentValues {
    var profilePictureFlight: ProfilePictureFlight? {
        get { self[ProfilePictureFlightKey.self] }
        set { self[ProfilePictureFlightKey.self] = newValue }
    }
}

struct FullProfileMediaViewer<Content: View>: View {
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    let title: String
    var picture = false
    /// "AI generated" (owner, 5 Dec 2026): the post viewer's label (`AiLabel`, PostMediaViewer),
    /// top right, level with Close (web `ViewerAiLabel` in the `.av-heading` row).
    var ai = false
    var origin: CGRect?
    let close: () -> Void
    @ViewBuilder var content: () -> Content
    @State private var expanded = false
    @State private var closing = false

    var body: some View {
        Group {
            if picture {
                content()
                    .environment(\.profilePictureFlight, ProfilePictureFlight(origin: reduced ? nil : origin, expanded: expanded))
                    .background(profilePictureBackdrop.opacity(expanded ? 1 : 0).ignoresSafeArea())
                    .overlay(alignment: .top) {
                        header
                            .foregroundStyle(.white)
                            .background(LinearGradient(colors: [profilePictureBackdrop.opacity(0.85), .clear], startPoint: .top, endPoint: .bottom))
                            .opacity(expanded ? 1 : 0)
                    }
            } else {
                VStack(spacing: 0) {
                    header
                    ScrollView {
                        VStack(spacing: 16, content: content)
                            .padding(16)
                            .frame(maxWidth: 720)
                            .frame(maxWidth: .infinity)
                    }
                    .defaultScrollAnchor(.center)
                    .scrollBounceBehavior(.basedOnSize)
                }
                .background(theme.page.ignoresSafeArea())
            }
        }
        .foregroundStyle(theme.ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityIdentifier("profile-media-viewer")
        .onKeyPress(.escape) { dismiss(); return .handled }
        #if os(macOS)
        .onExitCommand(perform: dismiss)
        #endif
        .task {
            guard picture else { return }
            await Task.yield()
            withAnimation(origin == nil ? Motion.fade : Motion.page(reduced: reduced)) { expanded = true }
        }
    }

    private var header: some View {
        HStack {
            Text(title).font(.lexend(19, .semibold)).accessibilityAddTraits(.isHeader)
            Spacer()
            if picture, ai {
                AiLabel().allowsHitTesting(false).padding(.trailing, 4)
            }
            if picture {
                ProfileButton(title: L10n.Common.close, kind: .outline, action: dismiss)
            } else {
                TextLink(title: L10n.Common.close, action: dismiss)
            }
        }
        .padding(16)
    }

    private func dismiss() {
        guard picture else { close(); return }
        guard !closing else { return }
        closing = true
        withAnimation(origin == nil ? Motion.fade : Motion.page(reduced: reduced)) {
            expanded = false
        } completion: {
            close()
        }
    }
}

/// Uses the portrait's frame in the underlying profile as the start of the full-window image.
struct FullscreenProfilePicture<Picture: View>: View {
    @Environment(\.profilePictureFlight) private var flight
    var hasPicture = true
    @ViewBuilder var picture: (Bool) -> Picture

    /// Opened by a pinch on the profile circle or background: its zoom carries on (ViewerZoom,
    /// like posts and chats; web ProfileZoomImage `takePinchOpen`).
    @State private var scale: CGFloat = CGFloat(ViewerZoom.takeOpening() ?? 1)
    @State private var position: CGSize = .zero
    @GestureState private var pinch: CGFloat = 1
    @GestureState private var movement: CGSize = .zero

    private func bounded(_ value: CGSize, size: CGSize, zoom: CGFloat) -> CGSize {
        let limits = CGSize(width: size.width * (zoom - 1) / 2, height: size.height * (zoom - 1) / 2)
        return CGSize(width: max(-limits.width, min(limits.width, value.width)),
                      height: max(-limits.height, min(limits.height, value.height)))
    }

    var body: some View {
        GeometryReader { proxy in
            let frame = proxy.frame(in: .global)
            let source = hasPicture ? flight?.origin : nil
            let origin = source.flatMap { frame.intersects($0) ? $0.offsetBy(dx: -frame.minX, dy: -frame.minY) : nil }
            let expanded = flight?.expanded == true
            let collapsed = !expanded && origin != nil
            let rect = collapsed ? origin ?? CGRect(origin: .zero, size: proxy.size) : CGRect(origin: .zero, size: proxy.size)
            let zoom = expanded ? CGFloat(ViewerZoom.clamp(Double(scale * pinch))) : 1
            let translation = bounded(CGSize(width: position.width + movement.width,
                                             height: position.height + movement.height), size: proxy.size, zoom: zoom)
            picture(!collapsed)
                .frame(width: rect.width, height: rect.height)
                .scaleEffect(zoom)
                .offset(translation)
                .contentShape(Rectangle())
                .gesture(MagnifyGesture()
                    .updating($pinch) { value, state, _ in if expanded { state = value.magnification } }
                    .onEnded { value in
                        scale = CGFloat(ViewerZoom.clamp(Double(scale * value.magnification)))
                        position = bounded(position, size: proxy.size, zoom: scale)
                    })
                .simultaneousGesture(DragGesture()
                    .updating($movement) { value, state, _ in if scale > 1 { state = value.translation } }
                    .onEnded { value in
                        guard scale > 1 else { return }
                        position = bounded(CGSize(width: position.width + value.translation.width,
                                                  height: position.height + value.translation.height), size: proxy.size, zoom: scale)
                    })
                .onTapGesture(count: 2) {
                    scale = CGFloat(ViewerZoom.toggled(Double(scale)))
                    position = .zero
                }
                .clipShape(RoundedRectangle(cornerRadius: collapsed ? rect.width / 2 : 0))
                .position(x: rect.midX, y: rect.midY)
                .opacity(origin == nil && !expanded ? 0 : 1)
        }
        .ignoresSafeArea()
    }
}

struct ProfilePictureControls<Content: View>: View {
    @Environment(\.profilePictureFlight) private var flight
    var top = false
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(spacing: 8, content: content)
            .padding(.horizontal, 16)
            .padding(.top, top ? 56 : 16)
            .padding(.bottom, top ? 8 : 16)
            .frame(maxWidth: .infinity)
            .foregroundStyle(.white)
            .background {
                if !top {
                    LinearGradient(colors: [.clear, profilePictureBackdrop.opacity(0.85)], startPoint: .top, endPoint: .bottom)
                        .ignoresSafeArea(edges: .bottom)
                }
            }
            .opacity(flight?.expanded == true ? 1 : 0)
    }
}

struct ContactMediaViewer: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let selection: ContactMediaSelection
    let close: () -> Void

    @State private var choosing = false
    @State private var savedPhoto = false
    @State private var busy = false
    @State private var error = ""

    var body: some View {
        FullProfileMediaViewer(title: selection.kind == .picture ? L10n.AddContact.mediaPicture : L10n.AddContact.mediaBackground,
                               picture: true, origin: selection.origin, close: close) {
            if let contact = model.savedContact(selection.contactId) {
                let linkedPhoto = selection.personId.flatMap { model.guest.live?.person($0)?.picture }
                if selection.kind == .picture {
                    let showLinked = linkedPhoto != nil && !savedPhoto
                    let photo = PlatformImage.image(ContactPhotoStore.shared.data(contact.photoId))
                    FullscreenProfilePicture(hasPicture: showLinked || photo != nil) { expanded in
                        let mode: ContentMode = expanded ? .fit : .fill
                        if showLinked, let linkedPhoto {
                            ProfileImageFill(path: linkedPhoto, contentMode: mode).accessibilityLabel(L10n.AddContact.mediaPicture)
                        } else if let photo {
                            photo.resizable().aspectRatio(contentMode: mode).accessibilityLabel(L10n.AddContact.mediaPicture)
                        } else {
                            Text(L10n.AddContact.mediaNoPicture).font(.lexend(14)).foregroundStyle(.white)
                        }
                    }
                    .overlay(alignment: .top) {
                        if linkedPhoto != nil {
                            ProfilePictureControls(top: true) {
                                HStack(spacing: 16) {
                                    ProfileButton(title: L10n.AddContact.mediaTheirPhoto, kind: savedPhoto ? .outline : .primary, identifier: "contact-account-picture") { savedPhoto = false }
                                        .accessibilityAddTraits(savedPhoto ? [] : .isSelected)
                                    ProfileButton(title: L10n.AddContact.mediaSavedPhoto, kind: savedPhoto ? .primary : .outline, identifier: "contact-saved-picture") { savedPhoto = true }
                                        .accessibilityAddTraits(savedPhoto ? .isSelected : [])
                                }
                            }
                        }
                    }
                    .overlay(alignment: .bottom) {
                        if !showLinked || !error.isEmpty {
                            ProfilePictureControls {
                                status
                                if !showLinked { actions(contact, id: contact.photoId) }
                            }
                        }
                    }
                } else {
                    FullscreenProfilePicture(hasPicture: contact.backgroundId != nil) { _ in
                        if let image = PlatformImage.image(ContactPhotoStore.shared.data(contact.backgroundId)) {
                            image.resizable().scaledToFit()
                        } else {
                            Text(L10n.AddContact.mediaNoBackground).font(.lexend(14)).foregroundStyle(.white)
                        }
                    }
                    .overlay(alignment: .bottom) {
                        ProfilePictureControls { actions(contact, id: contact.backgroundId); status }
                    }
                }
            }
        }
        .modifier(ImageCropUpload(choosing: $choosing, shape: selection.kind == .picture ? .picture : .header) { photo in
            guard let contact = model.savedContact(selection.contactId) else { return }
            try await model.saveContactMedia(contact, kind: selection.kind, photo: photo)
        })
    }

    private func actions(_ contact: SavedContact, id: String?) -> some View {
        HStack {
            let label = id == nil ? (selection.kind == .picture ? L10n.AddContact.mediaAddPicture : L10n.Common.add) : L10n.AddContact.mediaReplace
            Button { choosing = true } label: {
                Label { Text(label) } icon: { UploadGlyph() }
                    .font(.lexend(14.4, .medium))
                    .foregroundStyle(theme.ink)
                    .padding(.horizontal, 19)
                    .frame(minHeight: 44)
                    .background(Capsule().fill(theme.page))
                    .overlay(Capsule().strokeBorder(theme.line, lineWidth: 1))
            }
            .buttonStyle(.pressable)
            .disabled(busy)
            if id != nil {
                ProfileButton(title: L10n.Common.remove, kind: .outline) { Task { await save(contact: contact, photo: nil) } }
                    .disabled(busy)
            }
        }
    }

    @ViewBuilder private var status: some View {
        if busy { ProgressView() }
        if !error.isEmpty { Text(error).font(.lexend(14, .semibold)).foregroundStyle(theme.accent) }
    }

    private func preview(_ id: String?) -> some View {
        Group {
            if let image = PlatformImage.image(ContactPhotoStore.shared.data(id)) {
                image.resizable().scaledToFit()
            } else {
                Image(systemName: selection.kind == .picture ? "person.crop.circle" : "photo")
                    .font(.system(size: 64)).foregroundStyle(theme.muted)
                    .frame(maxWidth: .infinity, minHeight: 180)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: 500)
        .background(theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private func save(contact: SavedContact, photo: Data?) async {
        guard !busy else { return }
        busy = true
        error = ""
        defer { busy = false }
        do {
            try await model.saveContactMedia(contact, kind: selection.kind, photo: photo)
        } catch {
            self.error = CoreErrors.message(error, fallback: L10n.AddContact.mediaChangeFailed)
        }
    }
}
