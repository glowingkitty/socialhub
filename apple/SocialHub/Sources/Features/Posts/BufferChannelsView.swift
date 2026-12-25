// "Also posting via Buffer:" under the post composer (docs/specs/crossposting.md): one row per
// connected account (platform icon, name, handle), so it's clear which of several profiles get
// the post. A tap leaves an account out of (or adds it to) this post only; the saved defaults
// stay. Problems from the core's checks show on their row. Empty and not focused: just the icons
// of the chosen accounts in one line.
//
// Web counterparts: frontend/src/lib/components/BufferChannels.tsx, BufferChannels.css.
import SwiftUI
import SocialHubKit

enum BufferChannelHandle {
    private static let withAt: Set<String> = ["mastodon", "bluesky", "instagram", "threads", "twitter"]

    /// "@ada.example.org": the account as people know it on that platform (web `channelHandle`).
    static func of(_ channel: BufferChannel) -> String? {
        guard let handle = channel.handle?.trimmingCharacters(in: .whitespaces), !handle.isEmpty else { return nil }
        return withAt.contains(channel.service) && !handle.hasPrefix("@") ? "@" + handle : handle
    }
}

struct BufferChannelsView: View {
    @Environment(\.theme) private var theme
    let channels: [BufferChannel]
    /// The channels this post goes to (the saved defaults until changed here).
    let selected: [String]
    let problems: [String: [CrosspostProblem]]
    let media: [PreparedPostMedia]
    var mode: CrosspostMode = .now
    /// An empty composer that isn't being written in: only the icons in one line.
    let compact: Bool
    /// What Buffer gets, when it differs from the post's text (the core's buffer_text).
    var sentAs: String?
    var notes: [String] = []
    /// For this post only; the saved defaults stay.
    let toggle: (String, Bool) -> Void

    private var choosable: [BufferChannel] { channels.filter(\.usable) }

    private func blocked(_ channel: BufferChannel) -> Bool {
        (mode == .queue && Crosspost.isDirect(channel.service))
            || (problems[channel.id] ?? []).contains { $0.blocks && $0.constraint != "text" }
    }

    var body: some View {
        if !choosable.isEmpty {
            if compact { compactLine } else { full }
        }
    }

    @ViewBuilder private var compactLine: some View {
        let on = choosable.filter { selected.contains($0.id) && !blocked($0) }
        if !on.isEmpty {
            HStack(spacing: 6) {
                Text(L10n.Crosspost.alsoVia).font(.lexend(12.8)).foregroundStyle(theme.muted)
                ForEach(on) { channel in
                    CrosspostPlatformIcon(service: channel.service).scaleEffect(0.7).frame(width: 24, height: 24)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L10n.Crosspost.alsoViaCompact(names: on.map { "\($0.displayName) (\(Crosspost.serviceName($0.service)))" }.joined(separator: ", ")))
            .accessibilityIdentifier("buffer-channels-compact")
        }
    }

    private var full: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L10n.Crosspost.alsoVia).font(.lexend(13.6, .semibold)).foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 2) {
                ForEach(choosable) { channel in row(channel) }
            }
            ForEach(Crosspost.attachmentNotes(channels: choosable, selected: selected, problems: problems, media: media), id: \.self) { note in
                Text(note).font(.lexend(12.5)).foregroundStyle(warning(blocks: true))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("buffer-channels-attachment")
            }
            if let sentAs, !sentAs.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.Crosspost.sentAs).font(.lexend(12, .semibold)).foregroundStyle(theme.muted)
                    Text(sentAs).font(.lexend(13)).foregroundStyle(theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("buffer-channels-sent-as")
            }
            ForEach(notes, id: \.self) { note in
                Text(note).font(.lexend(12)).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true)
            }
            Text(L10n.Crosspost.thisPostOnly).font(.lexend(12)).foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 10).padding(.horizontal, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(theme.surfaceSoft))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("buffer-channels")
    }

    private func warning(blocks: Bool) -> Color {
        blocks ? Color.hex(theme.isDark ? 0xFF9C8F : 0xA52A2A) : Color.hex(theme.isDark ? 0xF2C46B : 0x8A5A00)
    }

    private func row(_ channel: BufferChannel) -> some View {
        let isBlocked = blocked(channel)
        let checked = selected.contains(channel.id) && !isBlocked
        let handle = BufferChannelHandle.of(channel)
        let issues = (problems[channel.id] ?? []).filter { checked || $0.blocks }
        let service = Crosspost.serviceName(channel.service)
        let detail = [handle ?? service,
                      mode == .queue && Crosspost.isDirect(channel.service) ? L10n.Crosspost.requiredNow : "",
                      channel.accountHint.map { L10n.Crosspost.accountKeyEnding(hint: $0) } ?? ""]
            .filter { !$0.isEmpty }.joined(separator: " · ")
        return VStack(alignment: .leading, spacing: 2) {
            Button { toggle(channel.id, !checked) } label: {
                HStack(spacing: 10) {
                    CrosspostPlatformIcon(service: channel.service)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(channel.displayName).font(.lexend(14.4, .medium)).foregroundStyle(theme.ink).lineLimit(1)
                        Text(detail).font(.lexend(12)).foregroundStyle(theme.muted).lineLimit(2)
                    }
                    Spacer(minLength: 0)
                    Circle()
                        .fill(checked ? theme.accent : .clear)
                        .overlay(Circle().strokeBorder(checked ? theme.accent : theme.muted, lineWidth: 1.5))
                        .overlay {
                            if checked {
                                StrokeGlyph(path: "m5 12 5 5 9-10", size: 14, lineWidth: 3).foregroundStyle(theme.inverse) // i18n-ignore: svg path
                            }
                        }
                        .frame(width: 22, height: 22)
                }
                .frame(minHeight: 48)
                .opacity(isBlocked ? 0.55 : checked ? 1 : 0.7)
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressableFlat)
            .disabled(isBlocked)
            .accessibilityLabel(L10n.Crosspost.channelRow(name: [channel.displayName, handle].compactMap { $0 }.joined(separator: " "), service: service))
            .accessibilityValue(checked ? L10n.Common.on : L10n.Common.off)
            .accessibilityAddTraits(checked ? [.isToggle, .isSelected] : [.isToggle])
            .accessibilityIdentifier("buffer-channel-\(channel.id)")
            ForEach(Array(issues.enumerated()), id: \.offset) { _, problem in
                Text(problem.text).font(.lexend(12.5)).foregroundStyle(warning(blocks: problem.blocks))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 42)
                    .accessibilityIdentifier("buffer-channel-problem-\(channel.id)")
            }
        }
    }
}
