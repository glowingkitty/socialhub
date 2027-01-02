// "Introduce yourself" (owner, 1 Jan 2027): the one sheet for whenever someone without an account
// does something that needs a guest profile. Asked once; the button finishes the action. A face
// picture is needed unless Lockdown mode is on. The picture is cropped and checked on this device
// and only kept in the end-to-end encrypted private profile.
//
// Web counterparts: frontend/src/lib/components/IntroduceYourselfSheet.tsx, IntroduceYourselfSheet.css,
// frontend/src/lib/guest-picture.ts
import ImageIO
import PhotosUI
import SocialHubKit
import SwiftUI

enum GuestPicture {
    /// The private profile's own limit for a picture, decoded.
    static let maxBytes = 48 * 1024

    /// The chosen picture, cropped around the face, checked, and small enough for the sealed introduction.
    static func prepare(_ data: Data) async throws -> Data {
        let crop = await ProfileImageProcessing.suggestFaceCrop(data)
        let picture = try await ProfileImageProcessing.preparePicture(data, crop: crop)
        try await PrivatePhotoChecks.shared.check(picture.large)
        return try await Task.detached(priority: .userInitiated) { try fit(picture.medium) }.value
    }

    static func fit(_ square: Data) throws -> Data {
        guard let source = CGImageSourceCreateWithData(square as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw ProfilePhotoError.unreadable }
        for edge in [512, 400, 320, 240] {
            let jpeg = try PostMediaProcessing.encodeJPEG(try PostMediaProcessing.scaled(image, maxEdge: edge), maxBytes: maxBytes)
            if jpeg.count <= maxBytes { return jpeg }
        }
        throw ProfilePhotoError.tooLarge
    }
}

struct IntroduceYourselfSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let action: ProfileAction

    @State private var name = ""
    @State private var agreed = false
    @State private var picture: Data?
    @State private var choosing = false
    @State private var picked: PhotosPickerItem?
    @State private var checking = false
    @State private var refused: ProfileImageRejection?
    @State private var lockdownSheet = false

    /// Web `IntroduceYourselfSheet.css`: the warm sheet.
    private static let tint = Color.hex(0x6b3a28)
    private var lockdown: Bool { model.lockdownOn }
    private var ready: Bool {
        PrivateName.problem(name, required: !lockdown).isEmpty && agreed && (picture != nil || lockdown) && !checking
    }

    var body: some View {
        RefinedSheet(title: L10n.Profile.introduceTitle, note: L10n.Profile.introduceOnce, tint: Self.tint,
                     footer: AnyView(footer), closeIdentifier: "introduce-close", identifier: "introduce-sheet",
                     close: model.guest.dismissPrompt) { SheetContent(sheet: self) }
            .onAppear { name = model.guest.name }
            .photosPicker(isPresented: $choosing, selection: $picked, matching: .images)
            .task(id: picked) { await usePicked() }
            .refinedSheet(isPresented: $lockdownSheet) {
                LockdownSheet(mode: .on, confirm: { places in
                    if await model.setLockdown(true, places: places) { lockdownSheet = false } else { model.notify(L10n.Privacy.lockdownSaveFailed) }
                }, close: { lockdownSheet = false })
            }
    }

    private struct SheetContent: View {
        let sheet: IntroduceYourselfSheet
        var body: some View {
            VStack(alignment: .leading, spacing: 14) {
                if !sheet.lockdown { sheet.portrait.frame(maxWidth: .infinity) }
                sheet.status
                IntroduceNameField(name: sheet.$name)
                sheet.notes
                sheet.consent
            }
        }
    }

    private var portrait: some View {
        ZStack(alignment: .bottomTrailing) {
            Group {
                if let image = PlatformImage.image(picture) {
                    image.resizable().aspectRatio(contentMode: .fill)
                        .accessibilityLabel(L10n.Profile.introducePictureAlt)
                        .accessibilityIdentifier("introduce-picture")
                } else {
                    RefinedIcon(.user, size: 46).foregroundStyle(theme.muted)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(theme.surfaceStrong.opacity(0.7))
                        .accessibilityHidden(true)
                }
            }
            .frame(width: 104, height: 104)
            .clipShape(Circle())
            .opacity(checking ? 0.55 : 1)
            RefinedRoundButton(icon: .camera, label: picture == nil ? L10n.Profile.choosePrivatePhotoShort : L10n.Profile.changePhoto,
                               tone: .primary, size: 40, identifier: "introduce-choose-picture") {
                #if DEBUG
                if AppLockController.testing { return useTestPicture() }
                #endif
                choosing = true
            }
            .disabled(checking)
            .offset(x: 6, y: 4)
        }
    }

    @ViewBuilder private var status: some View {
        if checking {
            Text(L10n.Profile.checkingPhoto).font(.lexend(15)).foregroundStyle(theme.ink)
                .frame(maxWidth: .infinity).accessibilityAddTraits(.updatesFrequently)
        } else if let refused {
            Text(refused.text).font(.lexend(15)).foregroundStyle(theme.ink).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity)
                .accessibilityIdentifier("introduce-picture-refused")
        }
    }

    private var notes: some View {
        VStack(alignment: .leading, spacing: 8) {
            note(.lock, L10n.Profile.introduceEncrypted)
            note(.eye, L10n.Profile.introduceSeen)
        }
    }

    private func note(_ icon: LucideIcon, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            RefinedIcon(icon, size: 18).foregroundStyle(theme.accent).accessibilityHidden(true)
            Text(text).font(.lexend(15)).foregroundStyle(theme.ink).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private var consent: some View {
        HStack(alignment: .top, spacing: 12) {
            Button { agreed.toggle() } label: {
                RoundedRectangle(cornerRadius: 6)
                    .fill(agreed ? theme.accent : theme.surface)
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(agreed ? theme.accent : theme.line, lineWidth: 1.5))
                    .overlay { if agreed { RefinedIcon(.check, size: 16).foregroundStyle(theme.inverse) } }
                    .frame(width: 24, height: 24)
                    .frame(minWidth: 44, minHeight: 44, alignment: .topLeading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.pressableFlat)
            .accessibilityLabel(ConsentCopy.label)
            .accessibilityValue(agreed ? L10n.Common.on : L10n.Common.off)
            .accessibilityAddTraits(agreed ? .isSelected : [])
            .accessibilityIdentifier("introduce-consent")
            LegalLinksText().font(.lexend(15)).foregroundStyle(theme.ink).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var footer: some View {
        VStack(spacing: 4) {
            RefinedMainButton(title: action.label, icon: action.kind == .call ? .phone : .send, minWidth: 200, maxWidth: 320, height: 56,
                              identifier: "introduce-submit") {
                Haptics.success()
                model.guest.accept(name: name.trimmingCharacters(in: .whitespacesAndNewlines), picture: lockdown ? nil : picture)
            }
            .disabled(!ready)
            if !lockdown {
                Button { lockdownSheet = true } label: {
                    Text(L10n.Profile.introduceLockdown).font(.lexend(15, .semibold)).foregroundStyle(theme.accent)
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.pressableFlat)
                .accessibilityIdentifier("introduce-lockdown")
            }
        }
    }

    private func usePicked() async {
        guard let picked else { return }
        checking = true
        refused = nil
        do {
            guard let data = try await picked.loadTransferable(type: Data.self) else { throw ProfilePhotoError.unreadable }
            let prepared = try await GuestPicture.prepare(data)
            try Task.checkCancellation()
            picture = prepared
        } catch is CancellationError {
            return
        } catch {
            refused = error is ProfilePhotoError ? .invalid : ProfileImageRejection.from(error)
        }
        checking = false
        self.picked = nil
    }

    #if DEBUG
    private func useTestPicture() {
        picture = ContactPhotoImaging.testJPEG().flatMap { try? GuestPicture.fit($0) }
    }
    #endif
}

private struct IntroduceNameField: View {
    @Environment(\.theme) private var theme
    @Environment(\.refinedField) private var field
    @Binding var name: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.Profile.introduceName).font(.lexend(17, .semibold)).foregroundStyle(theme.ink).accessibilityHidden(true)
            TextField("", text: Binding(get: { name }, set: { name = String($0.prefix(PrivateName.maxLength)) }))
                .font(.lexend(17, .medium)).foregroundStyle(theme.ink)
                .textFieldStyle(.plain)
                #if os(iOS)
                .textInputAutocapitalization(.words)
                .textContentType(.givenName)
                #endif
                .submitLabel(.done)
                .padding(.horizontal, 18)
                .frame(minHeight: 54)
                .background(RoundedRectangle(cornerRadius: 27).fill(field ?? theme.surfaceStrong.opacity(0.7)))
                .accessibilityLabel(L10n.Profile.introduceName)
                .accessibilityHint(L10n.Profile.introduceNameHelp)
                .accessibilityIdentifier("introduce-name")
            Text(L10n.Profile.introduceNameHelp).font(.lexend(15)).foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true).accessibilityHidden(true)
        }
    }
}
