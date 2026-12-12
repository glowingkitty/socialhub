// Cross-posting through Buffer (docs/specs/crossposting.md): the original service badge (a letter,
// no platform logos), the composer's L10n.Crosspost.buttonLabel glyph, its compact channel picker with what
// each platform would refuse and "Post now" / "Add to queue", and the author-only results on the
// own post with Retry. Copy and rules: SocialHubKit Crosspost.swift; state: AppModel+Crosspost.swift.
//
// Web counterparts: frontend/src/lib/components/CrosspostPicker.tsx, CrosspostPicker.css,
// CrosspostStatus.tsx, CrosspostStatus.css, BufferSettings.tsx (`ServiceBadge`).
import SwiftUI
import SocialHubKit

private struct CrosspostPlatformIcon: View {
    @Environment(\.theme) private var theme
    let service: String

    private var color: Color {
        switch service {
        case "bluesky": .hex(0x1185FE)
        case "mastodon": .hex(0x6364FF)
        case "facebook": .hex(0x0866FF)
        case "linkedin": .hex(0x0A66C2)
        case "discord": .hex(0x5865F2)
        case "telegram": .hex(0x26A5E4)
        default: theme.isDark ? .white : .black
        }
    }

    var body: some View {
        let asset = "crosspost-\(service == "twitter" ? "x" : service)"
        Group {
            if !DemoMediaMode.off, PlatformImage.hasAsset(asset) {
                Image(asset).resizable().scaledToFit().foregroundStyle(color)
                    .frame(width: 30, height: 30)
            } else {
                ServiceBadge(service: service)
            }
        }
        .frame(width: 32)
        .accessibilityHidden(true)
    }
}

private struct CrosspostOpenButton: View {
    @Environment(\.openURL) private var openURL
    let url: URL
    let destination: String

    var body: some View {
        Button { openURL(url) } label: {
            CrosspostPill(title: L10n.Crosspost.open, minHeight: 44)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(L10n.Crosspost.a11yOpen(destination: destination))
    }
}

struct PublicCrosspostLinks: View {
    @Environment(\.theme) private var theme
    let links: [PublicCrosspostLink]

    var body: some View {
        let destinations = links.compactMap { link -> (String, URL)? in
            Crosspost.postPermalink(link.url).map { (link.service, $0) }
        }
        if !destinations.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(L10n.Crosspost.alsoPostedOn).font(.lexend(13.6, .semibold))
                    .accessibilityAddTraits(.isHeader)
                VStack(spacing: 4) {
                    ForEach(destinations.indices, id: \.self) { index in
                        let (service, url) = destinations[index]
                        let platform = Crosspost.serviceName(service)
                        if index > 0 { Rectangle().fill(theme.line).frame(height: 1) }
                        HStack(spacing: 10) {
                            CrosspostPlatformIcon(service: service)
                            Text(platform).font(.lexend(13.6, .medium))
                                .frame(maxWidth: .infinity, alignment: .leading)
                            CrosspostOpenButton(url: url, destination: platform)
                        }
                        .frame(minHeight: 48)
                    }
                }
            }
            .foregroundStyle(theme.ink)
            .padding(.vertical, 10).padding(.horizontal, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.surfaceSoft, in: RoundedRectangle(cornerRadius: 14))
            .padding(.vertical, 8)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("public-crosspost-links")
        }
    }
}

/// The small original badge per service (web `.service-badge`, 28 pt).
struct ServiceBadge: View {
    @Environment(\.theme) private var theme
    let service: String
    var body: some View {
        Text(Crosspost.badge(service))
            .font(.lexend(12, .bold))
            .foregroundStyle(theme.ink)
            .frame(width: 28, height: 28)
            .background(Circle().fill(theme.surfaceStrong))
            .accessibilityHidden(true)
    }
}

/// "A post with an arrow leaving it" (web `CrosspostIcon`, same path).
struct CrosspostGlyph: View {
    var size: CGFloat = 20
    var body: some View {
        StrokeGlyph(path: "M13 4.5H6.5a2 2 0 0 0-2 2v11a2 2 0 0 0 2 2h11a2 2 0 0 0 2-2V11M15 3.5h5.5V9M20.5 3.5 11 13", // i18n-ignore: svg path
                    size: size, lineWidth: 1.8)
    }
}

/// A small outlined pill button with shadow and press feedback (web `.button.outline`).
struct CrosspostPill: View {
    @Environment(\.theme) private var theme
    let title: String
    var selected = false
    var minHeight: CGFloat = 40
    var body: some View {
        Text(title)
            .font(.lexend(13.6, .medium))
            .foregroundStyle(selected ? theme.inverse : theme.ink)
            .padding(.horizontal, 14)
            .frame(minHeight: minHeight)
            .background(Capsule().fill(selected ? theme.ink : theme.page))
    }
}

/// A Buffer channel with its checkbox, badge, name and network (web `.crosspost-channel`,
/// `.buffer-channel`).
struct ChannelCheckRow: View {
    @Environment(\.theme) private var theme
    let channel: BufferChannel
    let on: Bool
    var detail: String?
    var disabled = false
    let identifier: String
    let change: (Bool) -> Void

    var body: some View {
        Button { change(!on) } label: {
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(on ? theme.accent : theme.page)
                    .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .strokeBorder(on ? theme.accent : theme.muted, lineWidth: 1.5))
                    .overlay {
                        if on { StrokeGlyph(path: "M5 12.5l4.5 4.5L19 7.5", size: 16, lineWidth: 3).foregroundStyle(theme.inverse) } // i18n-ignore: svg path
                    }
                    .frame(width: 20, height: 20)
                ComposerCrosspostIcon(service: channel.service)
                VStack(alignment: .leading, spacing: 0) {
                    Text(channel.displayName).font(.lexend(14.4)).foregroundStyle(theme.ink).lineLimit(1)
                    Text(detail ?? Crosspost.channelNetwork(channel)).font(.lexend(12)).foregroundStyle(theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .disabled(disabled)
        .accessibilityLabel("\(channel.displayName), \(detail ?? Crosspost.channelNetwork(channel))")
        .accessibilityValue(on ? L10n.Common.on : L10n.Common.off)
        .accessibilityAddTraits(on ? [.isToggle, .isSelected] : [.isToggle])
        .accessibilityIdentifier(identifier)
    }
}

/// The audience sheet’s destination toggles and attachment restrictions (web `CrosspostPicker`).
struct CrosspostPickerView: View {
    @Environment(\.theme) private var theme
    let channels: [BufferChannel]
    let selected: [String]
    let media: [PreparedPostMedia]
    let problems: [String: [CrosspostProblem]]
    let mode: CrosspostMode
    let toggle: (String, Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.Crosspost.pickerHeading).font(.lexend(14.4, .semibold))
                .foregroundStyle(theme.ink).accessibilityAddTraits(.isHeader)
            if channels.isEmpty {
                Text(Crosspost.pickerEmpty).font(.lexend(12.5)).foregroundStyle(theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(channels) { channel in row(channel) }
                }
            }
        }
        .padding(.vertical, 10).padding(.horizontal, 12)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(theme.surfaceSoft))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Crosspost.pickerHeading)
        .accessibilityIdentifier("crosspost-picker")
    }

    private func row(_ channel: BufferChannel) -> some View {
        let on = selected.contains(channel.id)
        let all = problems[channel.id] ?? []
        let queueBlocked = mode == .queue && Crosspost.isDirect(channel.service)
        let detail = queueBlocked ? Crosspost.channelNetwork(channel) + " · " + L10n.Crosspost.requiredNow : nil
        let blocked = queueBlocked || all.contains { $0.blocks && $0.constraint != "text" }
        let note = Crosspost.attachmentNotes(channels: [channel], selected: selected, problems: problems, media: media).first
        let list = on ? all.filter { !$0.blocks || (note == nil && $0.constraint != "text") } : []
        return VStack(alignment: .leading, spacing: 2) {
            ChannelCheckRow(channel: channel, on: on && !blocked, detail: detail, disabled: blocked, identifier: "crosspost-channel-\(channel.id)") { toggle(channel.id, $0) }
            if let note {
                Text(note).font(.lexend(12.8))
                    .foregroundStyle(Color.hex(theme.isDark ? 0xFF9C8F : 0xA52A2A))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 30)
                    .accessibilityIdentifier("post-crosspost-attachment")
            }
            ForEach(Array(list.enumerated()), id: \.offset) { _, problem in
                Text(problem.text)
                    .font(.lexend(12.5))
                    .foregroundStyle(problem.blocks ? Color.hex(theme.isDark ? 0xFF9C8F : 0xA52A2A)
                                                    : Color.hex(theme.isDark ? 0xF2C46B : 0x8A5A00))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 30)
                    .accessibilityIdentifier("crosspost-problem-\(channel.id)")
            }
        }
    }
}

/// On the author's own public post (web `CrosspostStatus`): where it went and how, with Retry.
struct CrosspostStatusView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let postId: String
    let rows: [CrosspostRow]
    @State private var busy: String?
    @State private var error = ""

    var body: some View {
        let shown = model.crosspostResults[postId] ?? rows
        let heading = shown.contains { Crosspost.isDirect($0.service) } ? L10n.Crosspost.statusTitleDirect : Crosspost.statusTitle
        let failed = shown.filter { $0.status == .failed }
        if !shown.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) { headingLabel(heading); privacyLabel }
                    VStack(alignment: .leading, spacing: 2) { headingLabel(heading); privacyLabel }
                }
                VStack(spacing: 4) {
                    ForEach(shown) { row in
                        if row.id != shown.first?.id { Rectangle().fill(theme.line).frame(height: 1) }
                        line(row)
                    }
                }
                if failed.count > 1, model.bufferSession != nil {
                    Button { retry(failed.map(\.channelId), key: "all") } label: {
                        Text(busy == "all" ? L10n.Crosspost.retrying : L10n.Crosspost.retryAllFailed)
                            .font(.lexend(13.6, .medium)).foregroundStyle(theme.accent).underline()
                    }
                    .buttonStyle(.pressableFlat)
                    .disabled(busy != nil)
                    .accessibilityIdentifier("crosspost-retry-all")
                }
                if !error.isEmpty {
                    Text(error).font(.lexend(12.5)).foregroundStyle(Color.hex(theme.isDark ? 0xFF9C8F : 0xA52A2A))
                }
            }
            .padding(.vertical, 10).padding(.horizontal, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(theme.surfaceSoft))
            .padding(.vertical, 8)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(shown.contains { Crosspost.isDirect($0.service) } ? L10n.Crosspost.a11yStatusDirect : L10n.Crosspost.a11yStatus)
            .accessibilityIdentifier("crosspost-status")
        }
    }

    private func headingLabel(_ title: String) -> some View {
        Text(title).font(.lexend(13.6, .semibold)).foregroundStyle(theme.ink)
            .accessibilityAddTraits(.isHeader)
    }

    private var privacyLabel: some View {
        Text(Crosspost.statusOnlyYou).font(.lexend(12)).foregroundStyle(theme.muted)
    }

    private func line(_ row: CrosspostRow) -> some View {
        let platform = Crosspost.serviceName(row.service)
        let account = Crosspost.accountLabel(row)
        return HStack(spacing: 10) {
            CrosspostPlatformIcon(service: row.service)
            VStack(alignment: .leading, spacing: 1) {
                Text(account ?? platform).font(.lexend(13.6, .medium)).foregroundStyle(theme.ink)
                if account != nil {
                    Text(platform).font(.lexend(12)).foregroundStyle(theme.muted)
                }
                if let state = Crosspost.statusText(row) {
                    Text(state).font(.lexend(12))
                        .foregroundStyle(row.status == .failed ? Color.hex(theme.isDark ? 0xFF9C8F : 0xA52A2A) : theme.muted)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            if row.status == .sent, let url = Crosspost.postPermalink(row.url) {
                CrosspostOpenButton(url: url, destination: account.map { "\(platform) · \($0)" } ?? platform)
                    .accessibilityIdentifier("crosspost-open-\(row.channelId)")
            }
            if row.status == .failed, model.bufferSession != nil {
                Button { retry([row.channelId], key: row.channelId) } label: {
                    CrosspostPill(title: busy == row.channelId ? L10n.Crosspost.retrying : L10n.Crosspost.retry, minHeight: 44)
                }
                .buttonStyle(.pressable)
                .disabled(busy != nil)
                .accessibilityLabel(L10n.Crosspost.a11yRetry(channel: row.label))
                .accessibilityIdentifier("crosspost-retry-\(row.channelId)")
            }
        }
        .frame(minHeight: 48)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("crosspost-row-\(row.channelId)")
    }

    private func retry(_ channels: [String], key: String) {
        busy = key
        error = ""
        Task {
            error = await model.retryCrossposts(postId: postId, channels: channels) ?? ""
            busy = nil
        }
    }
}

private struct ComposerCrosspostIcon: View {
    @Environment(\.theme) private var theme
    let service: String

    private var color: Color {
        switch service {
        case "bluesky": .hex(0x1185FE)
        case "mastodon": .hex(0x6364FF)
        case "facebook": .hex(0x0866FF)
        case "linkedin": .hex(0x0A66C2)
        case "discord": .hex(0x5865F2)
        case "telegram": .hex(0x26A5E4)
        default: theme.isDark ? .white : .black
        }
    }

    var body: some View {
        let asset = "crosspost-\(service == "twitter" ? "x" : service)"
        Group {
            if !DemoMediaMode.off, PlatformImage.hasAsset(asset) {
                Image(asset).resizable().scaledToFit().foregroundStyle(color)
                    .frame(width: 30, height: 30)
            } else {
                ServiceBadge(service: service)
            }
        }
        .frame(width: 32)
        .accessibilityHidden(true)
    }
}
