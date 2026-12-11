// The chat list's "Bring your chat history" banner after signing in to an existing account on this
// device (docs/specs/chat-history.md "New device"): "Choose" opens HistorySetupView, × closes it.
// Either way it is done (kept across launches until then; AppModel+History.swift).
//
// Web counterparts: frontend/src/lib/components/HistoryBanner.tsx, frontend/src/lib/history-prompt.ts,
// frontend/src/lib/components/NotificationAskBanner.css (`.notification-ask-banner`)
import SwiftUI
import SocialHubKit

/// The chat list's offer after signing in on a new device (web `HistoryBanner`): beside the list,
/// never over it, so the chats stay usable.
struct HistoryBannerView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(theme.accent)
                .frame(width: 32, height: 32)
                .background(Circle().fill(theme.surface))
                .accessibilityHidden(true)
            Text(HistoryCopy.bannerText)
                .font(.lexend(13))
                .foregroundStyle(theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("history-banner-text")
            Spacer(minLength: 4)
            Button { model.chooseHistorySource() } label: {
                Text(HistoryCopy.bannerChoose)
                    .font(.lexend(13.6, .bold))
                    .foregroundStyle(theme.inverse)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 36)
                    .background(Capsule().fill(theme.accent))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.pressableFlat)
            .accessibilityIdentifier("history-banner-choose")
            Button { animate(reduced, Motion.small(reduced:)) { model.historySetupDone() } } label: {
                Text("×").font(.lexendFixed(18)).foregroundStyle(theme.muted)
                    .frame(width: 32, height: 32)
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
            }
            .buttonStyle(.pressable)
            .accessibilityLabel(HistoryCopy.bannerClose)
            .accessibilityIdentifier("history-banner-close")
        }
        .padding(.leading, 10).padding(.trailing, 2).padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.accentSoft))
        .padding(.bottom, 14)
        .transition(.opacity)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(HistoryCopy.title)
        .accessibilityIdentifier("history-banner")
    }
}
