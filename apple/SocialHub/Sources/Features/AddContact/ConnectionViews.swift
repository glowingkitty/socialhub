// A SocialHub person found by scan or username search: "You found …" with the connection
// request, and the "Connection request sent." confirmation.
//
// Web counterparts: frontend/src/lib/pages/AddContactPage.tsx (confirm / requested sections),
// frontend/src/lib/pages/AddContactPage.css (.confirmation, .saved, .primary-action,
// .secondary-action, .consent-note)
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

struct ConfirmConnectionView: View {
    @Environment(\.theme) private var theme
    let person: Person
    let onBack: () -> Void
    let onSend: () -> Void
    let onViewProfile: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Button(action: onBack) {
                    Text("← Back to scan").font(.lexend(16)).foregroundStyle(theme.ink)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.pressableFlat)
                .padding(.bottom, 16)
                .accessibilityIdentifier("confirm-back")
                Text("A FAMILIAR FACE?").font(.lexend(10.4, .semibold)).foregroundStyle(theme.accent)
                PersonPhoto(person: person, size: 160)
                    .padding(.vertical, 24)
                Text("You found \(firstName(person)).")
                    .font(.lexend(24, .bold))
                    .foregroundStyle(theme.ink)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                // A scanned live code carries only the username (no location).
                Text([person.handle.isEmpty ? "" : "@\(person.handle)", person.location]
                    .filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.lexend(12)).foregroundStyle(theme.muted)
                    .padding(.top, 10.4)
                Text(person.tagline)
                    .font(.lexend(14.4)).foregroundStyle(theme.ink)
                    .multilineTextAlignment(.center)
                    .padding(.top, 20.8)
                VStack(alignment: .leading, spacing: 9.6) {
                    Text("Make the connection yours.").font(.lexend(16, .bold)).foregroundStyle(theme.ink)
                    Text("A scan only opens a profile. Send a request if you’d like to connect in this demo. They must accept before personal details are shared. No private contact details are shared.")
                        .font(.lexend(12.8)).foregroundStyle(theme.muted).lineSpacing(3)
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 17.6, style: .continuous).fill(theme.accentSoft))
                .padding(.vertical, 25.6)
                PrimaryAction(title: "Send connection request", action: onSend)
                    .accessibilityIdentifier("send-request")
                SecondaryAction(title: "Not now", action: onBack)
                    .padding(.top, 11.2)
                Button(action: onViewProfile) {
                    Text("View SocialHub profile").font(.lexend(12)).underline().foregroundStyle(theme.ink)
                }
                .buttonStyle(.pressableFlat)
                .padding(.top, 24)
            }
            .padding(24)
            .padding(.top, 44)
            .frame(maxWidth: 528)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .background(theme.page.ignoresSafeArea())
        .accessibilityIdentifier("confirm-connection")
    }
}

struct ConnectionRequestedView: View {
    @Environment(\.theme) private var theme
    let person: Person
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
                Text("ONE MORE CONNECTION").font(.lexend(10.4, .semibold)).foregroundStyle(theme.accent)
                Text("Connection request sent.")
                    .font(.lexend(24, .bold)).foregroundStyle(theme.ink)
                    .padding(.vertical, 16)
                    .accessibilityAddTraits(.isHeader)
                Text("Waiting for \(firstName(person)) to accept. Personal details stay private until then.")
                    .font(.lexend(13.6)).foregroundStyle(theme.muted)
                    .multilineTextAlignment(.center)
                    .padding(.bottom, 28.8)
                PrimaryAction(title: "Back to people", action: onPeople)
                SecondaryAction(title: "Add another contact", action: onAnother)
                    .padding(.top, 11.2)
                Text("Demo only · Nothing was sent to a server.")
                    .font(.lexend(10.4)).foregroundStyle(theme.ink)
                    .padding(.top, 24)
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
