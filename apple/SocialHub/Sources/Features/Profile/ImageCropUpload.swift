// Web counterparts: ImageUpload.tsx, ContactImageCrop.tsx, ProfileCropEditor.tsx.
import PhotosUI
import SocialHubKit
import SwiftUI

struct UploadGlyph: View {
    var body: some View {
        Path { path in
            path.move(to: CGPoint(x: 12, y: 16))
            path.addLine(to: CGPoint(x: 12, y: 3))
            path.move(to: CGPoint(x: 7, y: 8))
            path.addLine(to: CGPoint(x: 12, y: 3))
            path.addLine(to: CGPoint(x: 17, y: 8))
            path.move(to: CGPoint(x: 4, y: 16))
            path.addLine(to: CGPoint(x: 4, y: 21))
            path.addLine(to: CGPoint(x: 20, y: 21))
            path.addLine(to: CGPoint(x: 20, y: 16))
        }
        .stroke(style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        .frame(width: 24, height: 24)
        .scaleEffect(0.75)
        .frame(width: 18, height: 18)
        .accessibilityHidden(true)
    }
}

struct ImageCropUpload: ViewModifier {
    @Environment(\.theme) private var theme
    @Binding var choosing: Bool
    var shape: CropShape = .picture
    var cropLabel = L10n.Profile.cropContactPhoto
    var testPhoto = false
    let save: (Data) async throws -> Void

    @State private var picked: PhotosPickerItem?
    @State private var showingCrop = false
    @State private var offeredTestPhoto = false
    @State private var source: Data?
    @State private var preview: String?
    @State private var point = CropPoint.center
    @State private var strokes: [InkStroke] = []
    @State private var error = ""
    @State private var saving = false

    func body(content: Content) -> some View {
        content
            .disabled(picked != nil)
            .overlay {
                if picked != nil {
                    ProgressView(L10n.Profile.preparingPhotoShort)
                        .padding(16)
                        .background(theme.surface, in: RoundedRectangle(cornerRadius: 16))
                }
            }
            .photosPicker(isPresented: $choosing, selection: $picked, matching: .images)
            .task(id: picked) {
                guard let picked else { return }
                do {
                    guard let data = try await picked.loadTransferable(type: Data.self) else {
                        throw ProfilePhotoError.unreadable
                    }
                    try Task.checkCancellation()
                    try prepare(data)
                } catch is CancellationError {
                    return
                } catch {
                    self.error = L10n.Profile.openPictureFailed
                }
                self.picked = nil
                showingCrop = true
            }
            .task {
                if testPhoto, !offeredTestPhoto, let data = ContactPhotoImaging.testJPEG() {
                    offeredTestPhoto = true
                    showingCrop = true
                    do { try prepare(data) }
                    catch { self.error = L10n.Profile.openPictureFailed }
                }
            }
            .coverPresentation(isPresented: $showingCrop, onDismiss: reset) {
                ZStack {
                    Color.black.opacity(0.6).ignoresSafeArea()
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(L10n.Profile.cropPhoto)
                                .font(.lexend(20, .bold))
                                .accessibilityAddTraits(.isHeader)
                            if let preview {
                                ProfileCropEditor(path: preview, shape: shape, point: $point,
                                                  label: cropLabel, zoomLabel: L10n.Profile.a11yZoomOf(label: cropLabel), disabled: saving, annotation: $strokes)
                            } else if error.isEmpty {
                                ProgressView(L10n.Profile.preparingPhotoShort)
                            }
                            if !error.isEmpty { Text(error).font(.lexend(14)).foregroundStyle(theme.accent) }
                            HStack {
                                Spacer()
                                ProfileButton(title: L10n.Common.cancel, kind: .outline) { showingCrop = false }
                                    .disabled(saving)
                                ProfileButton(title: L10n.Profile.useThisPhoto, kind: .primary, identifier: "contact-crop-save") {
                                    Task { await saveCrop() }
                                }
                                .disabled(source == nil || saving)
                            }
                        }
                        .padding(16)
                        .background(theme.surface, in: RoundedRectangle(cornerRadius: 16))
                        .frame(maxWidth: 480)
                        .padding(12)
                        .frame(maxWidth: .infinity)
                    }
                    .defaultScrollAnchor(.center)
                    .scrollBounceBehavior(.basedOnSize)
                }
                .foregroundStyle(theme.ink)
                .presentationBackground(.clear)
                .accessibilityIdentifier("contact-image-crop")
                .interactiveDismissDisabled(saving)
            }
            .onDisappear {
                if !showingCrop { reset() }
            }
    }

    private func prepare(_ data: Data) throws {
        try ProfileImageProcessing.validate(data)
        source = data
        preview = ProfileImageStore.shared.add(data, name: "contact-crop")
    }

    private func reset() {
        ProfileImageStore.shared.remove(preview)
        preview = nil
        source = nil
        point = .center
        strokes = []
        error = ""
        picked = nil
    }

    private func saveCrop() async {
        guard let source, !saving else { return }
        saving = true
        error = ""
        defer { saving = false }
        do {
            let photo = try await ProfileImageProcessing.prepareContact(source, shape: shape, crop: point, strokes: strokes)
            try await save(photo)
            showingCrop = false
        } catch {
            self.error = CoreErrors.message(error, fallback: L10n.Profile.savePictureFailed)
        }
    }
}

extension AppModel {
    func saveContactMedia(_ contact: SavedContact, kind: ProfileMediaKind, photo: Data?) async throws {
        var saved = contact
        let previous = kind == .picture ? contact.photoId : contact.backgroundId
        if let live = guest.live {
            switch kind {
            case .picture:
                saved = try await live.saveContact(ContactDraft(contact: contact), id: contact.id, existing: contact,
                                                   photo: photo, removePhoto: photo == nil)
            case .background:
                saved = try await live.saveContactBackground(contact.id, photo: photo)
            }
            let id = kind == .picture ? saved.photoId : saved.backgroundId
            if let photo, let id { ContactPhotoStore.shared.put(id: id, data: photo) }
        } else {
            let id = photo.map { ContactPhotoStore.shared.put($0) }
            switch kind {
            case .picture: saved.photoId = id
            case .background: saved.backgroundId = id
            }
        }
        let id = kind == .picture ? saved.photoId : saved.backgroundId
        if let previous, previous != id { ContactPhotoStore.shared.delete(previous) }
        if let index = state.contacts.firstIndex(where: { $0.id == contact.id }) {
            state.contacts[index] = saved
        }
    }
}
