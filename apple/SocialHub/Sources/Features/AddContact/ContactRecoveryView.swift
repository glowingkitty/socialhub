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
                    Text(L10n.AddContact.recoveryTitle).font(.lexend(21, .bold)).accessibilityAddTraits(.isHeader)
                    Spacer()
                    action(L10n.Common.close, perform: close)
                }
                Text(L10n.AddContact.recoveryBody)
                if confirm {
                    Text(L10n.AddContact.recoveryConfirm)
                    HStack {
                        action(L10n.Common.cancel) { confirm = false }
                        Spacer()
                        action(L10n.AddContact.recoveryRemoveImported, primary: true) { recover(reset: true) }
                    }
                } else {
                    HStack {
                        action(L10n.AddContact.recoveryRepair, primary: true) { recover(reset: false) }
                        Spacer()
                        action(L10n.AddContact.recoveryReset) { status = ""; confirm = true }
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
        let kept = reset ? contacts.filter { !ContactBook.wasImported($0) } : contacts
        model.state.contacts = kept
        if reset {
            let photos = Set(kept.compactMap(\.photoId))
            for contact in contacts where ContactBook.wasImported(contact) {
                if let photo = contact.photoId, !photos.contains(photo) {
                    ContactPhotoStore.shared.delete(photo)
                }
            }
        }
        confirm = false
        status = reset ? L10n.AddContact.recoveryResetDone : L10n.AddContact.recoveryRepairDone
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
