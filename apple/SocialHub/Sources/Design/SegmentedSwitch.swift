// A small pill switch between two or three views of the same list (Upcoming / Past): a track
// with the chosen option raised. Small and leading-aligned above the list it switches.
//
// Web counterparts: frontend/src/lib/components/SegmentedSwitch.tsx, SegmentedSwitch.css,
// frontend/src/lib/pages/EventsPage.tsx (`EventTimeSwitch`)
import SwiftUI
import SocialHubKit

struct SegmentedOption<Value: Hashable>: Identifiable {
    let id: Value
    let title: String
}

struct SegmentedSwitch<Value: Hashable>: View {
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    /// What the choice is about, for VoiceOver ("Upcoming or past events").
    let label: String
    let options: [SegmentedOption<Value>]
    @Binding var value: Value
    /// Each option's accessibility identifier is `"\(identifier)-\(key(option))"`.
    let identifier: String
    let key: (Value) -> String

    var body: some View {
        HStack(spacing: 4) {
            ForEach(options) { option in
                let chosen = option.id == value
                Button {
                    guard !chosen else { return }
                    animate(reduced, Motion.small(reduced:)) { value = option.id }
                } label: {
                    Text(option.title)
                        .font(.lexend(14, .semibold))
                        .lineLimit(1)
                        .foregroundStyle(chosen ? theme.accent : theme.muted)
                        .padding(.horizontal, 14)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background {
                            if chosen {
                                Capsule().fill(theme.surface)
                                    .shadow(color: theme.ink.opacity(0.2), radius: 1, x: 0, y: 2)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.pressableFlat)
                .accessibilityAddTraits(chosen ? [.isSelected] : [])
                .accessibilityIdentifier("\(identifier)-\(key(option.id))")
            }
        }
        .padding(3)
        .frame(maxWidth: 320)
        .background(Capsule().fill(theme.surfaceSoft))
        .overlay(Capsule().strokeBorder(theme.line, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}

/// Upcoming or past events (a profile's Events tab, My events).
enum EventTimeScope: String, Hashable {
    case upcoming, past
}

/// The Upcoming / Past switch above a profile's events and My events (web `EventTimeSwitch`).
struct EventTimeSwitch: View {
    @Binding var value: EventTimeScope

    var body: some View {
        SegmentedSwitch(label: L10n.Events.timeScope,
                        options: [SegmentedOption(id: .upcoming, title: L10n.Events.timeUpcoming),
                                  SegmentedOption(id: .past, title: L10n.Events.timePast)],
                        value: $value, identifier: "events-time", key: \.rawValue)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
