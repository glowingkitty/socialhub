// What the refined post box shows under its text: the lines about the post (place, time), the other
// profiles it goes to, and the bottom row with +, microphone, who can see it, the place and Post.
// All behaviour stays in PostComposer and PostComposerModel.
//
// Web counterpart: frontend/src/lib/components/PostBox.tsx, PostBox.css
import SwiftUI
import SocialHubKit

/// One quiet line about the post with its own ×.
struct PostBoxLine: View {
    @Environment(\.theme) private var theme
    let icon: LucideIcon
    let text: String
    var detail: String? = nil
    let label: String
    let removeLabel: String
    let identifier: String
    let open: () -> Void
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button(action: open) {
                HStack(spacing: 7) {
                    RefinedIcon(icon, size: 17).foregroundStyle(theme.accent)
                    words.multilineTextAlignment(.leading)
                }
                .padding(.horizontal, 6)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressableFlat)
            .accessibilityLabel(detail.map { "\(label), \($0)" } ?? label)
            .accessibilityIdentifier(identifier)
            Button(action: remove) {
                RefinedIcon(.x, size: 15).foregroundStyle(theme.muted)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.pressableFlat)
            .accessibilityLabel(removeLabel)
            .accessibilityIdentifier("\(identifier)-remove")
            Spacer(minLength: 0)
        }
    }

    private var words: Text {
        let main = Text(text).font(.lexend(14, .semibold)).foregroundStyle(theme.ink)
        guard let detail else { return main }
        return main + Text(" · " + detail).font(.lexend(13)).foregroundStyle(theme.muted)
    }
}

/// Which of your other profiles also get this post: a tap turns one on or off for this post only.
struct PostBoxNetworks: View {
    @Environment(\.theme) private var theme
    let channels: [BufferChannel]
    let selected: [String]
    let problems: [String: [CrosspostProblem]]
    let mode: CrosspostMode
    let toggle: (String, Bool) -> Void
    @State private var tapped = ""

    private struct Note: Identifiable { let id: String; let channel: String; let text: String }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            FlowLayout(spacing: 8) {
                ForEach(channels) { button($0) }
                if let shown = channels.first(where: { $0.id == tapped }) { username(shown) }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(L10n.Crosspost.alsoVia)
            ForEach(notes) { note in
                Text(note.text).font(.lexend(13, .semibold)).foregroundStyle(theme.error)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 6)
                    .accessibilityIdentifier("post-network-note-\(note.channel)")
            }
        }
        .onChange(of: notes.map(\.text)) { _, texts in
            if let first = texts.first { AccessibilityNotification.Announcement(first).post() }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("post-networks")
    }

    private func isBlocked(_ channel: BufferChannel) -> Bool {
        if mode == .queue && Crosspost.isDirect(channel.service) { return true }
        return (problems[channel.id] ?? []).contains { $0.blocks && $0.constraint != "text" }
    }

    /// What a chosen profile would refuse, said once per problem.
    private var notes: [Note] {
        let overflow = TextOverflow.of(channels: channels, selected: selected, problems: problems)
        var list: [Note] = []
        for channel in channels where selected.contains(channel.id) {
            let blocked = isBlocked(channel)
            let service = Crosspost.serviceName(channel.service)
            var texts: [String] = []
            for problem in problems[channel.id] ?? [] where problem.blocks || !blocked {
                if problem.constraint == "text", let over = problem.overBy, over > 0 {
                    let account = overflow?.channel.id == channel.id ? overflow?.account ?? service : service
                    texts.append(L10n.Crosspost.overBy(count: over, account: account))
                } else {
                    texts.append(problem.text)
                }
            }
            if mode == .queue && Crosspost.isDirect(channel.service) { texts.append("\(service): \(L10n.Crosspost.requiredNow)") }
            for (index, text) in texts.enumerated() { list.append(Note(id: "\(channel.id)-\(index)", channel: channel.id, text: text)) }
        }
        return list
    }

    private func name(_ channel: BufferChannel) -> String { BufferChannelHandle.of(channel) ?? channel.displayName }

    private func button(_ channel: BufferChannel) -> some View {
        let chosen = selected.contains(channel.id)
        let on = chosen && !isBlocked(channel)
        let wrong = notes.filter { $0.channel == channel.id }.map(\.text)
        let title = [channel.displayName, BufferChannelHandle.of(channel)].compactMap { $0 }.joined(separator: " ")
        return Button {
            tapped = channel.id
            toggle(channel.id, !chosen)
        } label: {
            NetworkMark(service: channel.service, size: 21)
                .foregroundStyle(on ? theme.inverse : theme.muted)
                .frame(width: 44, height: 44)
                .background(Circle().fill(on ? theme.accent : theme.surfaceStrong))
                .overlay(alignment: .topTrailing) {
                    if !wrong.isEmpty { warning }
                }
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(L10n.Crosspost.channelRow(name: title, service: Crosspost.serviceName(channel.service)))
        .accessibilityValue(on ? L10n.Common.on : L10n.Common.off)
        .accessibilityHint(wrong.joined(separator: " "))
        .accessibilityAddTraits(.isToggle)
        .accessibilityIdentifier("post-network-\(channel.id)")
    }

    private var warning: some View {
        Text(verbatim: "!").font(.system(size: 11, weight: .bold))
            .foregroundStyle(theme.surface)
            .frame(width: 17, height: 17)
            .background(Circle().fill(theme.error))
            .accessibilityHidden(true)
    }

    @ViewBuilder private func username(_ channel: BufferChannel) -> some View {
        let label = Text(name(channel)).font(.lexend(14, .semibold)).foregroundStyle(theme.ink)
        if let url = NetworkProfile.url(service: channel.service, handle: channel.handle) {
            Link(destination: url) {
                HStack(spacing: 6) {
                    label.lineLimit(1)
                    RefinedIcon(.externalLink, size: 15).foregroundStyle(theme.accent)
                }
                .frame(minHeight: 44)
            }
            .accessibilityLabel(L10n.Composer.openProfile(name: name(channel), service: Crosspost.serviceName(channel.service)))
            .accessibilityIdentifier("post-network-username")
        } else {
            label.lineLimit(1).frame(minHeight: 44)
                .accessibilityIdentifier("post-network-username")
        }
    }
}

/// A network's mark in the colour around it, like every other icon of the refined design.
struct NetworkMark: View {
    let service: String
    var size: CGFloat = 21

    var body: some View {
        let asset = "crosspost-\(service == "twitter" ? "x" : service)"
        Group {
            if PlatformImage.hasAsset(asset) {
                Image(asset).renderingMode(.template).resizable().scaledToFit()
            } else {
                RefinedIcon(.globe, size: size)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct PostBoxAudience: Identifiable {
    let value: String
    let label: String
    var paused = false
    var id: String { value }
}

/// The bottom row. Post always stays in it: where the audience buttons don't fit beside Post (a small
/// phone, large text, a long word), they become one button that opens "Who can see it?".
struct PostBoxTools<Submit: View>: View {
    private enum Fit { case full, tight, small }

    @Environment(\.theme) private var theme
    let open: Bool
    /// From the smallest circle to the largest.
    let audiences: [PostBoxAudience]
    let audience: String
    let chooseAudience: (String) -> Void
    let openAudience: () -> Void
    let add: () -> Void
    let record: () -> Void
    var recording = false
    var recordDisabled = false
    var placeLabel: String?
    var placeImage: AnyView?
    let openPlace: () -> Void
    /// The chosen profiles while the box is closed: only their marks.
    var compact: [BufferChannel] = []
    @ViewBuilder let submit: () -> Submit

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(.full)
            row(.tight)
            row(.small)
            wrapped
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Composer.a11yTools)
        .accessibilityIdentifier("post-tool-row")
    }

    private func size(_ fit: Fit) -> CGFloat { fit == .small ? 36 : open ? 40 : 42 }

    private func row(_ fit: Fit) -> some View {
        HStack(spacing: fit == .small ? 0 : open ? 2 : 4) {
            leading(fit)
            Spacer(minLength: 0)
            trailing(fit)
            submit()
        }
    }

    /// Very large text: Post takes a line of its own.
    private var wrapped: some View {
        VStack(alignment: .trailing, spacing: 6) {
            HStack(spacing: 0) {
                leading(.small)
                Spacer(minLength: 0)
                trailing(.small)
            }
            submit()
        }
    }

    @ViewBuilder private func leading(_ fit: Fit) -> some View {
        round(.plus, 21, L10n.Composer.addToPost, id: "post-more", fit: fit, action: add)
        round(.mic, 19, L10n.Composer.recordAudio, id: "post-record-audio", fit: fit, on: recording, action: record)
            .disabled(recordDisabled)
            .opacity(recordDisabled ? 0.45 : 1)
    }

    /// Like `RefinedRoundButton`, with the icon in the accent colour.
    private func round(_ icon: LucideIcon, _ iconSize: CGFloat, _ label: String, id: String, fit: Fit, on: Bool = false,
                       action: @escaping () -> Void) -> some View {
        Button(action: action) {
            RefinedIcon(icon, size: iconSize)
                .foregroundStyle(on ? theme.inverse : theme.accent)
                .frame(width: size(fit), height: size(fit))
                .background(Circle().fill(on ? theme.accent : theme.surfaceStrong))
                .frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(.pressableFlat)
        .refinedTooltip(label)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }

    @ViewBuilder private func trailing(_ fit: Fit) -> some View {
        if !compact.isEmpty { marks }
        if fit == .full { group } else { single(fit) }
        place(fit)
    }

    private var marks: some View {
        HStack(spacing: 8) {
            ForEach(compact) { NetworkMark(service: $0.service, size: 15) }
        }
        .foregroundStyle(theme.muted)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.Crosspost.alsoViaCompact(names: compactNames))
        .accessibilityIdentifier("post-networks-compact")
    }

    private var compactNames: String {
        compact.map { "\($0.displayName) (\(Crosspost.serviceName($0.service)))" }.joined(separator: ", ")
    }

    private var group: some View {
        HStack(spacing: 0) {
            ForEach(audiences) { reach($0) }
        }
        .padding(3)
        .background(Capsule().fill(theme.surfaceStrong))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Posts.audienceLegend)
        .accessibilityIdentifier("post-audience")
    }

    private func reach(_ item: PostBoxAudience) -> some View {
        let on = item.value == audience
        return Button {
            if item.paused { openAudience() } else { chooseAudience(item.value) }
        } label: {
            PostBoxIconView(icon: .reach(item.value), size: item.value == "met" ? 20 : 18)
                .foregroundStyle(on ? theme.inverse : theme.muted)
                .frame(width: open ? 34 : 38, height: open ? 34 : 36)
                .background(Capsule().fill(on ? theme.accent : .clear))
                // As tall to touch as the other buttons.
                .contentShape(Rectangle().inset(by: -5))
        }
        .buttonStyle(.pressableFlat)
        .refinedTooltip(item.label)
        .accessibilityLabel(item.label)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("audience-\(item.value)")
    }

    private func single(_ fit: Fit) -> some View {
        let current = audiences.first { $0.value == audience }?.label ?? ""
        let side = size(fit)
        return Button(action: openAudience) {
            PostBoxIconView(icon: .reach(audience), size: 19)
                .foregroundStyle(theme.accent)
                .frame(width: side, height: side)
                .background(Circle().fill(theme.surfaceStrong))
                .frame(minWidth: 40, minHeight: 44)
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(L10n.Composer.a11yAudience(audience: current))
        .accessibilityIdentifier("post-audience")
    }

    private func place(_ fit: Fit) -> some View {
        let side = size(fit)
        return Button(action: openPlace) {
            Group {
                if let placeImage { placeImage } else { RefinedSheetArtView(art: .map) }
            }
            .frame(width: side, height: side)
            .clipShape(Circle())
            .overlay {
                if placeLabel != nil { Circle().inset(by: -3).stroke(theme.accent, lineWidth: 2) }
            }
            .frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(.pressableFlat)
        .refinedTooltip(placeLabel ?? L10n.Composer.a11yAddLocation)
        .accessibilityLabel(placeLabel.map { L10n.Composer.a11yChangeLocation(place: $0) } ?? L10n.Composer.a11yAddLocation)
        .accessibilityIdentifier("post-location")
    }
}
