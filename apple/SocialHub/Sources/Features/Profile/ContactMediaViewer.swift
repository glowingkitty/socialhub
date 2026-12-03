import PhotosUI
import SocialHubKit
import SwiftUI

struct ContactMediaSelection: Hashable {
    let contactId: String
    let kind: ProfileMediaKind
    var personId: String?
}

struct FullProfileMediaViewer<Content: View>: View {
    @Environment(\.theme) private var theme
    let title: String
    let close: () -> Void
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(title).font(.lexend(19, .semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                TextLink(title: "Close", action: close)
            }
            .padding(16)
            ScrollView {
                VStack(spacing: 16, content: content)
                    .padding(16)
                    .frame(maxWidth: 720)
                    .frame(maxWidth: .infinity)
            }
            .defaultScrollAnchor(.center)
            .scrollBounceBehavior(.basedOnSize)
        }
        .foregroundStyle(theme.ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.page.ignoresSafeArea())
        .accessibilityAddTraits(.isModal)
        .accessibilityIdentifier("profile-media-viewer")
        .onKeyPress(.escape) { close(); return .handled }
        #if os(macOS)
        .onExitCommand(perform: close)
        #endif
    }
}

struct ContactMediaViewer: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let selection: ContactMediaSelection
    let close: () -> Void

    @State private var item: PhotosPickerItem?
    @State private var savedPhoto = false
    @State private var busy = false
    @State private var error = ""

    var body: some View {
        FullProfileMediaViewer(title: selection.kind.title, close: close) {
            if let contact = model.savedContact(selection.contactId) {
                let photoID = selection.kind == .picture ? contact.photoId : contact.backgroundId
                let linked = selection.personId.flatMap { model.guest.live?.person($0) }
                if let linked {
                    HStack(spacing: 16) {
                        ProfileButton(title: "SocialHub picture", kind: savedPhoto ? .outline : .primary, identifier: "contact-account-picture") { savedPhoto = false }
                        ProfileButton(title: "Your saved picture", kind: savedPhoto ? .primary : .outline, identifier: "contact-saved-picture") { savedPhoto = true }
                    }
                    if !savedPhoto {
                        if let picture = linked.picture {
                            ProfileImageFill(path: picture).frame(width: 280, height: 280).clipShape(Circle())
                        } else {
                            GeneratedAvatarView(personId: linked.id, size: 280)
                        }
                    }
                }
                if linked == nil || savedPhoto {
                    preview(photoID)
                    HStack {
                        PhotosPicker(selection: $item, matching: .images) {
                            Text(photoID == nil ? "Add" : "Replace")
                                .font(.lexend(16, .semibold)).padding(12)
                        }
                        .disabled(busy)
                        if photoID != nil {
                            TextLink(title: "Remove") { Task { await save(contact: contact, photo: nil) } }
                                .disabled(busy)
                        }
                    }
                }
                if busy { ProgressView() }
                if !error.isEmpty { Text(error).font(.lexend(14, .semibold)).foregroundStyle(theme.accent) }
            }
        }
        .onChange(of: item) { _, picked in
            guard let picked, let contact = model.savedContact(selection.contactId) else { return }
            item = nil
            Task {
                do {
                    guard let bytes = try await picked.loadTransferable(type: Data.self),
                          let prepared = ContactPhotoImaging.prepared(bytes) else { throw ProfilePhotoError.unreadable }
                    await save(contact: contact, photo: prepared)
                } catch {
                    self.error = "Couldn’t open this picture. Choose another one."
                }
            }
        }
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
            var saved = contact
            let previous = selection.kind == .picture ? contact.photoId : contact.backgroundId
            if let live = model.guest.live {
                switch selection.kind {
                case .picture:
                    saved = try await live.saveContact(ContactDraft(contact: contact), id: contact.id, existing: contact,
                                                       photo: photo, removePhoto: photo == nil)
                case .background:
                    saved = try await live.saveContactBackground(contact.id, photo: photo)
                }
                let id = selection.kind == .picture ? saved.photoId : saved.backgroundId
                if let photo, let id { ContactPhotoStore.shared.put(id: id, data: photo) }
            } else {
                let id = photo.map { ContactPhotoStore.shared.put($0) }
                switch selection.kind {
                case .picture: saved.photoId = id
                case .background: saved.backgroundId = id
                }
            }
            let id = selection.kind == .picture ? saved.photoId : saved.backgroundId
            if let previous, previous != id { ContactPhotoStore.shared.delete(previous) }
            if let index = model.state.contacts.firstIndex(where: { $0.id == contact.id }) {
                model.state.contacts[index] = saved
            }
        } catch {
            self.error = CoreErrors.message(error, fallback: "Couldn’t save this change. Try again.")
        }
    }
}
