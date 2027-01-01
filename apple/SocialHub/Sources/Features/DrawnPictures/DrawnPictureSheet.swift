// The picture step without a photo as a full screen: during signup after "I'd rather not", and
// later from the own profile while Lockdown mode is on (docs/specs/drawn-pictures.md). Using a
// drawing turns Lockdown mode on; adding a picture instead leaves it.
//
// Web counterparts: frontend/src/lib/components/DrawnPictureSheet.tsx, ProfileMediaSheet.tsx
// (DrawingSlot)
import SwiftUI
import SocialHubKit

struct DrawnPictureSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let close: () -> Void
    @State private var sheet: LockdownSheetMode?

    var body: some View {
        DrawnPicturePicker(saved: DrawnPictures.shared.own, turnsOnLockdown: !model.lockdownOn,
                           lockdownInfo: { sheet = .on },
                           use: { picture in
                               guard await model.useDrawing(picture) else { return false }
                               close()
                               return true
                           },
                           addPicture: { if model.lockdownOn { sheet = .off } else { close() } })
            .overlay(alignment: .topLeading) {
                Button(action: close) {
                    RefinedIcon(.x, size: 22).foregroundStyle(theme.ink)
                        .frame(width: 44, height: 44).background(Circle().fill(theme.page))
                }
                .buttonStyle(.pressable)
                .padding(14)
                .accessibilityLabel(L10n.Common.close)
                .accessibilityIdentifier("drawn-close")
            }
            #if os(macOS)
            .onExitCommand(perform: close)
            #endif
            .refinedSheet(item: $sheet) { mode in
                LockdownSheet(mode: mode, confirm: { places in
                    guard await model.setLockdown(mode == .on, places: places) else {
                        model.notify(L10n.Privacy.lockdownSaveFailed)
                        return
                    }
                    sheet = nil
                    if mode == .off { close() }
                }, close: { sheet = nil })
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(L10n.Drawings.sheetName)
    }
}

/// The private picture in "Profile pictures" while Lockdown mode is on.
struct DrawnPictureSlot: View {
    let live: LiveSession
    @State private var choosing = false

    var body: some View {
        let drawing = DrawnPictures.shared.own
        FullscreenProfilePicture { expanded in
            if drawing == nil, let path = live.ownProfileImages[.private]?.path {
                SizedProfileImageFill(live: live, person: "me", shown: path, size: .large, contentMode: expanded ? .fit : .fill)
            } else {
                GeneratedAvatarFill(personId: "me").aspectRatio(1, contentMode: .fit)
            }
        }
        .accessibilityElement()
        .accessibilityAddTraits(.isImage)
        .accessibilityLabel(drawing.flatMap { DrawnArt.bundled?.name($0) } ?? ProfileImageCopy.alt(.private))
        .overlay(alignment: .bottom) {
            ProfilePictureControls {
                Text(ProfileBackgroundCopy.audience(.private)).font(.lexend(14, .semibold))
                ProfileButton(title: drawing == nil ? L10n.Drawings.chooseDrawing : L10n.Drawings.changeDrawing, kind: .primary,
                              identifier: "drawing-change") { choosing = true }
            }
        }
        .coverPresentation(isPresented: $choosing) { DrawnPictureSheet { choosing = false } }
    }
}
