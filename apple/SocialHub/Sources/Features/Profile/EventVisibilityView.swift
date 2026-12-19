import SwiftUI
import SocialHubKit

/// About me → "Who sees which events I'm going to or interested in": Only me / People I've met /
/// Close friends (default People I've met). End-to-end encrypted, shared only with that audience
/// inside their encrypted card. Web counterpart: components/EventVisibility.tsx.
struct EventVisibilityView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var audience = EventMarks.Audience.standard
    @State private var error = ""
    private static let demoKey = "socialhub-demo-event-audience"

    var body: some View {
        ProfilePanel(spacing: 14, accented: false) {
            Text(L10n.Events.visibilityHeading)
                .font(.lexend(20, .bold))
                .accessibilityAddTraits(.isHeader)
            Menu {
                ForEach(EventMarks.Audience.allCases, id: \.self) { option in
                    Button(option.title) { Task { await save(option) } }
                }
            } label: {
                HStack {
                    Text(audience.title).foregroundStyle(theme.ink)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down").foregroundStyle(theme.muted)
                }
                .font(.lexend(15))
            }
            .accessibilityIdentifier("event-audience")
            Text(L10n.Events.visibilityNote)
                .font(.lexend(13)).foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            if !error.isEmpty {
                Text(error).font(.lexend(13)).foregroundStyle(theme.accent).accessibilityIdentifier("event-audience-error")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Events.visibilityHeading)
        .accessibilityIdentifier("event-visibility")
        .task { await load() }
    }

    private func load() async {
        if let live = model.guest.live, live.isSignedIn { audience = (try? await live.loadEventAudience()) ?? audience }
        else { audience = UserDefaults.standard.string(forKey: Self.demoKey).flatMap(EventMarks.Audience.init(rawValue:)) ?? .standard }
    }

    private func save(_ next: EventMarks.Audience) async {
        error = ""
        if let live = model.guest.live, live.isSignedIn {
            do { audience = try await live.setEventAudience(next) }
            catch { self.error = CoreErrors.message(error, fallback: L10n.Events.visibilitySaveFailed) }
        } else {
            audience = next
            UserDefaults.standard.set(next.rawValue, forKey: Self.demoKey)
        }
    }
}
