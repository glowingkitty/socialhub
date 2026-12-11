// "Connection request sent.": after a scanned SocialHub QR (or a person found by username) was
// saved as a contact from the prefilled form, the request went out (there is no separate
// confirmation screen any more).
//
// Web counterparts: frontend/src/lib/pages/AddContactPage.tsx (requested section),
// frontend/src/lib/pages/AddContactPage.css (.saved, .primary-action, .secondary-action)
import SwiftUI
import SocialHubKit

private struct PrimaryAction: View {
    @Environment(\.theme) private var theme
    let title: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack {
                Text(title)
                Spacer(minLength: 24)
                Text("↗").accessibilityHidden(true)
            }
            .font(.lexend(13.6, .semibold))
            .foregroundStyle(theme.inverse)
            .padding(.horizontal, 20.8).padding(.vertical, 16)
            .background(Capsule().fill(theme.accent))
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(title)
    }
}

private struct SecondaryAction: View {
    @Environment(\.theme) private var theme
    let title: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.lexend(12.8, .semibold))
                .foregroundStyle(theme.ink)
                .frame(maxWidth: .infinity)
                .padding(16)
                .background(Capsule().fill(theme.surfaceSoft))
        }
        .buttonStyle(.pressable)
    }
}

private func firstName(_ person: Person) -> String {
    person.name.split(separator: " ").first.map(String.init) ?? person.name
}

struct ConnectionRequestedView: View {
    @Environment(\.theme) private var theme
    let person: Person
    /// Fixtures: nothing was sent to a server.
    var demo = true
    let onPeople: () -> Void
    let onAnother: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Text("✓")
                    .font(.lexend(32))
                    .foregroundStyle(theme.accent)
                    .frame(width: 80, height: 80)
                    .background(Circle().fill(theme.accentSoft))
                    .padding(.bottom, 24)
                    .accessibilityHidden(true)
                Text(L10n.AddContact.requestedEyebrow).font(.lexend(10.4, .semibold)).foregroundStyle(theme.accent)
                Text(L10n.AddContact.requestSent)
                    .font(.lexend(24, .bold)).foregroundStyle(theme.ink)
                    .padding(.vertical, 16)
                    .accessibilityAddTraits(.isHeader)
                Text(L10n.AddContact.requestedWaiting(name: firstName(person)))
                    .font(.lexend(13.6)).foregroundStyle(theme.muted)
                    .multilineTextAlignment(.center)
                    .padding(.bottom, 28.8)
                PrimaryAction(title: L10n.AddContact.backToPeople, action: onPeople)
                SecondaryAction(title: L10n.AddContact.addAnother, action: onAnother)
                    .padding(.top, 11.2)
                if demo {
                    Text(L10n.AddContact.demoNothingSent)
                        .font(.lexend(10.4)).foregroundStyle(theme.ink)
                        .padding(.top, 24)
                }
            }
            .padding(24)
            .padding(.top, 48)
            .frame(maxWidth: 528)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .background(theme.page.ignoresSafeArea())
        .accessibilityIdentifier("connection-requested")
    }
}
