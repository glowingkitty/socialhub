// Web counterpart: frontend/src/lib/components/ContactRecovery.tsx.
import SwiftUI
import SocialHubKit

struct ContactRecoveryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var confirm = false
    @State private var status = ""
    let close: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Contact data recovery").font(.lexend(21, .bold)).accessibilityAddTraits(.isHeader)
                    Spacer()
                    action("Close", perform: close)
                }
                Text("Repair your local contacts or remove contacts identified as a Signal import.")
                if confirm {
                    Text("Remove imported contacts from this device? Your other contacts are kept.")
                    HStack {
                        action("Cancel") { confirm = false }
                        Spacer()
                        action("Remove imported contacts", primary: true) { recover(reset: true) }
                    }
                } else {
                    HStack {
                        action("Repair data", primary: true) { recover(reset: false) }
                        Spacer()
                        action("Reset imported contacts") { status = ""; confirm = true }
                    }
                }
                if !status.isEmpty { Text(status) }
            }
            .font(.lexend(16))
            .foregroundStyle(theme.ink)
            .padding(21)
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(theme.page.ignoresSafeArea())
    }

    private func recover(reset: Bool) {
        var ids = Set<String>()
        let contacts = model.state.contacts.filter { !$0.id.isEmpty && ids.insert($0.id).inserted }
        let kept = reset ? contacts.filter { !ContactBook.wasImportedFromSignal($0) } : contacts
        model.state.contacts = kept
        if reset {
            let photos = Set(kept.compactMap(\.photoId))
            for contact in contacts where ContactBook.wasImportedFromSignal(contact) {
                if let photo = contact.photoId, !photos.contains(photo) {
                    ContactPhotoStore.shared.delete(photo)
                }
            }
        }
        confirm = false
        status = reset ? "Imported contacts reset." : "Local contacts checked and repaired."
    }

    private func action(_ title: String, primary: Bool = false, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Text(title).font(.lexend(14))
                .foregroundStyle(primary ? Color.white : theme.ink)
                .padding(.vertical, 9).padding(.horizontal, 12)
                .background(RoundedRectangle(cornerRadius: 12).fill(primary ? theme.accent : theme.surface))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme.line))
                .shadow(color: theme.buttonShadow, radius: 2, x: 0, y: 2)
        }
        .buttonStyle(.pressable)
    }
}
