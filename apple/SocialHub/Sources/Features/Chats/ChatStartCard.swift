// Web counterpart: frontend/src/lib/components/ChatStart.tsx.
// The start of a one-to-one chat: who this is, how you met, encryption and the chat settings.
// The meeting place is read on this device only (docs/specs/chat-where-met.md).
// The Learn more page (LearnMoreView.swift) shows it with an invented person and meeting
// (`sample`), like the web's ChatStart with its own props.

import SocialHubKit
import SwiftUI

struct ChatStartCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let conversation: Conversation
    let openProfile: () -> Void
    let openSettings: () -> Void
    /// Learn more: this person and meeting instead of the chat's, the post-quantum note and no
    /// chat settings (web ChatStart with `meeting`, `encryption: { postQuantum: true }`, no `settings`).
    var sample: ChatStartSample? = nil
    @State private var navigating = false

    private var meeting: MeetingPlace? {
        if let sample { return sample.meeting }
        return ChatMet.meetingPlace(conversation, people: model.state.people, contacts: model.state.contacts)
    }

    private var partner: Person? { sample?.person ?? model.chatPartner(conversation) }

    var body: some View {
        VStack(spacing: 12) {
            Button(action: openProfile) {
                VStack(spacing: 8) {
                    if let person = partner {
                        PersonPhoto(person: person, size: 104)
                    } else {
                        Avatar(path: nil, size: 104)
                    }
                    Text(conversation.title).font(.lexend(20, .bold)).foregroundStyle(theme.ink)
                        .multilineTextAlignment(.center)
                }
            }
            .buttonStyle(.pressableFlat)
            .accessibilityIdentifier("chat-start-person")
            if let meeting { metCard(meeting) }
            encryption
            if conversation.request == nil && sample == nil { settings }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8).padding(.bottom, 20)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chat-start")
    }

    @ViewBuilder private func metCard(_ meeting: MeetingPlace) -> some View {
        let city = meeting.city?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let name = meeting.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let place = name.isEmpty ? city : name
        if !place.isEmpty {
            let date = meeting.date.flatMap { $0.count >= 4 ? MeetingDate.detail($0) : nil }
            VStack(alignment: .leading, spacing: 3) {
                Text(L10n.Chats.howYouMet.uppercased()).font(.lexend(10.4, .semibold)).foregroundStyle(theme.muted)
                Text(L10n.Chats.youMetAt(place: place) + (date.map { " · \($0)" } ?? ""))
                    .font(.lexend(12.8)).foregroundStyle(theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("chat-meeting-date")
                if !city.isEmpty && city != place {
                    Text(city).font(.lexend(11.5)).foregroundStyle(theme.muted)
                }
                // The place is an event or space on SocialHub: its page (docs/specs/met-default.md).
                if sample == nil, let target = model.metTarget(meeting) {
                    TextLink(title: L10n.Places.metOpen(place: place), size: 12.8) { model.openMetTarget(target) }
                        .accessibilityIdentifier("chat-start-open-met")
                }
                if let latitude = meeting.latitude, let longitude = meeting.longitude {
                    let destination = MapDestination(name: place, address: city, latitude: latitude, longitude: longitude)
                    Button { navigating = true } label: {
                        MapPreviewView(point: GeoPoint(latitude: latitude, longitude: longitude), small: true, span: 1_200)
                    }
                    .buttonStyle(.pressable)
                    .padding(.top, 6)
                    .accessibilityLabel(L10n.Spaces.navigate)
                    .accessibilityIdentifier("chat-start-map")
                    .navigateSheet(isPresented: $navigating, place: destination)
                }
            }
            .padding(11)
            .frame(maxWidth: 320, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12).fill(theme.surface))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme.line))
        }
    }

    @ViewBuilder private var encryption: some View {
        if conversation.community?.moderation?.tier != .cloudReview {
            let pq = conversation.postQuantum == true
            VStack(spacing: 3) {
                HStack(spacing: 5) {
                    Image(systemName: "lock").accessibilityHidden(true)
                    Text(sample != nil ? L10n.Privacy.chatStartPq
                         : !model.guest.isLive ? L10n.Chats.demoNote : pq ? L10n.Privacy.chatStartPq : L10n.Privacy.chatStartClassic)
                }
                if sample == nil, model.guest.isLive, !pq, conversation.request == nil {
                    Text(EncryptionLabel.upgradeHint).frame(maxWidth: 352)
                }
            }
            .font(.lexend(10.9))
            .foregroundStyle(theme.muted)
            .multilineTextAlignment(.center)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("chat-encryption")
            .accessibilityValue(sample != nil || model.guest.isLive ? EncryptionLabel.state(postQuantum: pq) : "demo")
        }
    }

    private var settings: some View {
        let timer = conversation.disappearing ?? 0
        let muted = ChatActions.isMuted(conversation, now: Date())
        return VStack(spacing: 0) {
            row("timer", L10n.Chats.disappearingTitle, DisappearingTimer.label(conversation.disappearing),
                on: timer != 0, identifier: "disappearing-top")
            Rectangle().fill(theme.line).frame(height: 1)
            row(muted ? "bell.slash" : "bell", L10n.Chats.startNotifications,
                muted ? L10n.Chats.startMuted : L10n.Chats.startOn, on: false, identifier: "chat-start-notifications")
        }
        .frame(maxWidth: 320)
        .background(RoundedRectangle(cornerRadius: 12).fill(theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme.line))
    }

    private func row(_ symbol: String, _ title: String, _ value: String, on: Bool, identifier: String) -> some View {
        Button(action: openSettings) {
            HStack(spacing: 10) {
                Image(systemName: symbol).foregroundStyle(on ? theme.accent : theme.ink).frame(width: 18)
                    .accessibilityHidden(true)
                Text(title).foregroundStyle(theme.ink).frame(maxWidth: .infinity, alignment: .leading)
                Text(value).foregroundStyle(on ? theme.accent : theme.muted)
            }
            .font(.lexend(12.5))
            .padding(.horizontal, 11)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityValue(value)
        .accessibilityIdentifier(identifier)
    }
}

/// The invented person and meeting of the Learn more picture (SocialHubKit `LearnMoreSamples`).
struct ChatStartSample {
    let person: Person
    let meeting: MeetingPlace
}
