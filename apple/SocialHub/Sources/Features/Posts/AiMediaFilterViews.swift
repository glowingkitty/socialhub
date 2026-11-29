// "Hide AI-generated media" (owner request, 29 Nov 2026): the switch in the Posts filter panel (feed
// and every profile's Posts tab), the "N posts with AI media hidden · Show them" line above the
// list, and the pinned latest own post collapsed instead of hidden. Rules: SocialHubKit
// AiMediaFilter.swift; state and sync: AppModel+AiFilter.swift.
//
// Web counterparts: frontend/src/lib/components/AiMediaToggle.tsx, FilterPanel.css
// (.ai-media-toggle), PostsOverview.tsx and PostsOverview.css (.ai-hidden-note,
// .latest-own-collapsed), frontend/src/lib/ai-filter.ts.
import SwiftUI
import SocialHubKit

/// The filter panel's switch (web `AiMediaToggle`: a 20 pt accent checkbox and its label, 44 pt tall).
struct AiMediaToggle: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    var body: some View {
        let on = model.hideAiMedia
        Button {
            model.setHideAiMedia(!on)
        } label: {
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(on ? theme.accent : theme.page)
                    .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .strokeBorder(on ? theme.accent : theme.muted, lineWidth: 1.5))
                    .overlay {
                        if on {
                            Image(systemName: "checkmark")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(theme.inverse)
                        }
                    }
                    .frame(width: 20, height: 20)
                Text(AiMediaFilter.toggleLabel)
                    .font(.lexend(14.4))
                    .foregroundStyle(theme.ink)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(AiMediaFilter.toggleLabel)
        .accessibilityAddTraits(on ? [.isToggle, .isSelected] : [.isToggle])
        .accessibilityIdentifier("hide-ai-media")
    }
}

/// "3 posts with AI media hidden  Show them" (web `.ai-hidden-note`): muted, centred, the button
/// turns the filter off.
struct AiHiddenNote: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let count: Int

    var body: some View {
        HStack(spacing: 6) {
            Text(AiMediaFilter.hiddenText(count))
                .font(.lexend(13.6))
                .foregroundStyle(theme.muted)
                .accessibilityIdentifier("ai-hidden-text")
            Button { model.setHideAiMedia(false) } label: {
                Text(AiMediaFilter.showThem)
                    .font(.lexend(13.6, .medium))
                    .foregroundStyle(theme.accent)
                    .underline()
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.pressableFlat)
            .accessibilityIdentifier("ai-hidden-show")
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 10)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(AiMediaFilter.hiddenText(count))
        .accessibilityIdentifier("ai-hidden-note")
    }
}

/// The pinned latest own post while the filter hides its AI media (web `.latest-own-collapsed`):
/// the AI label, the reason and "Show post".
struct LatestOwnCollapsed: View {
    @Environment(\.theme) private var theme
    let show: () -> Void

    var body: some View {
        // Wraps like the web's flex-wrap row: all on one line, then the button below, then each part on its own line.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { label; reason.fixedSize(); button }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) { label; reason.fixedSize() }
                button
            }
            VStack(alignment: .leading, spacing: 6) { label; reason.fixedSize(horizontal: false, vertical: true); button }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("pinned-collapsed")
    }

    private var label: some View { AiLabel() }

    private var reason: some View {
        Text(AiMediaFilter.collapsedText)
            .font(.lexend(13.6))
            .foregroundStyle(theme.muted)
    }

    private var button: some View {
        Button(action: show) {
            Text(AiMediaFilter.showPost)
                .font(.lexend(13.6, .medium))
                .foregroundStyle(theme.accent)
                .underline()
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityIdentifier("pinned-show-post")
    }
}
