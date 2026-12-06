// The notification-permission card (docs/specs/notification-permission.md): a floating card
// above the tab bar with a bell, the moment's title ("Get notified when Anna replies"), the body,
// the primary ("Turn on notifications" → the system prompt, or "Turn on in Settings") and
// "Not now". Explanation and reminder cards look the same; only the body differs. And the chat
// list's "Notifications are off" banner with "Turn on" and ×. State and decisions:
// App/NotificationAskFlow.swift and SocialHubKit `NotificationAsk`.
//
// Web counterparts: frontend/src/lib/components/NotificationAskCard.tsx, NotificationAskCard.css
import SwiftUI
import SocialHubKit

/// The shell's layer: the card while one is shown (AppShell).
struct NotificationAskLayer: View {
    @Environment(\.reducedMotion) private var reduced
    private var flow: NotificationAskFlow { NotificationAskFlow.shared }

    var body: some View {
        ZStack(alignment: .bottom) {
            if let shown = flow.shown {
                NotificationAskCard(shown: shown,
                                    turnOn: { animate(reduced, Motion.small(reduced:)) { flow.turnOn() } },
                                    notNow: { animate(reduced, Motion.small(reduced:)) { flow.notNow() } })
                    .transition(reduced ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .animation(Motion.small(reduced: reduced), value: flow.shown)
    }
}

struct NotificationAskCard: View {
    @Environment(\.theme) private var theme
    let shown: NotificationAskShown
    let turnOn: () -> Void
    let notNow: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "bell.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(theme.accent)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(theme.accentSoft))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(shown.title)
                        .font(.lexend(16, .bold))
                        .foregroundStyle(theme.ink)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("notification-ask-title")
                    Text(shown.body)
                        .font(.lexend(13.6))
                        .foregroundStyle(theme.muted)
                        .accessibilityIdentifier("notification-ask-body")
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                Button(action: notNow) {
                    Text(NotificationAsk.notNow)
                        .font(.lexend(14, .semibold))
                        .foregroundStyle(theme.ink)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 44)
                        .contentShape(Capsule())
                }
                .buttonStyle(.pressableFlat)
                .accessibilityIdentifier("notification-ask-not-now")
                Button(action: turnOn) {
                    Text(NotificationAsk.primaryTitle(shown.primary))
                        .font(.lexend(14, .bold))
                        .foregroundStyle(theme.inverse)
                        .padding(.horizontal, 18)
                        .frame(minHeight: 44)
                        .background(Capsule().fill(theme.accent))
                        .contentShape(Capsule())
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("notification-ask-turn-on")
            }
        }
        .padding(16)
        .frame(maxWidth: 420)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
        .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
        .padding(.horizontal, 12)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(shown.title)
        .accessibilityIdentifier("notification-ask-\(shown.card.rawValue)")
    }
}

/// The chat list's banner while notifications are off after the explanation card.
struct NotificationsOffBanner: View {
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    private var flow: NotificationAskFlow { NotificationAskFlow.shared }

    var body: some View {
        if flow.bannerVisible {
            HStack(spacing: 8) {
                Image(systemName: "bell.slash.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(theme.muted)
                    .accessibilityHidden(true)
                Text(NotificationAsk.bannerText)
                    .font(.lexend(13))
                    .foregroundStyle(theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("notifications-off-text")
                Spacer(minLength: 4)
                Button { flow.bannerTurnOn() } label: {
                    Text(NotificationAsk.bannerAction)
                        .font(.lexend(12.8, .bold))
                        .foregroundStyle(theme.accent)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 36)
                        .background(Capsule().fill(theme.accentSoft))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.pressableFlat)
                .accessibilityIdentifier("notifications-off-turn-on")
                Button { animate(reduced, Motion.small(reduced:)) { flow.closeBanner() } } label: {
                    Text("×").font(.lexendFixed(18)).foregroundStyle(theme.muted)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(theme.surfaceSoft))
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                }
                .buttonStyle(.pressable)
                .accessibilityLabel("Close")
                .accessibilityIdentifier("notifications-off-close")
            }
            .padding(.leading, 14).padding(.trailing, 2).padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.surface))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
            .padding(.bottom, 14)
            .transition(.opacity)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("notifications-off-banner")
        }
    }
}
