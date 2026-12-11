// Settings → Connected accounts → Buffer (docs/specs/crossposting.md): paste a personal Buffer API
// key, check it, see the Buffer channels it can post to, choose the default channels and "Post now"
// or "Add to my Buffer queue", refresh or disconnect (asked first). It says plainly what SocialHub
// sends to Buffer and when. The key goes into the shared core (end-to-end encrypted settings) and
// is never shown again, only its last four characters. Guests and the demo get the reason instead.
//
// Web counterparts: frontend/src/lib/components/BufferSettings.tsx, BufferSettings.css,
// frontend/src/lib/components/AppShell.tsx (the "Connected accounts" group).
import SwiftUI
import SocialHubKit

struct BufferSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var key = ""
    @State private var busy = ""
    @State private var status = ""
    /// The key "Paste" just filled in, so its format note isn't cleared by the change it causes.
    @State private var pasted = ""
    @State private var error = ""
    @State private var confirm = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(Crosspost.settingsTitle)
                .font(.lexend(15.2, .bold))
                .foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
            if model.bufferSession == nil && !Self.formPreview {
                note(Crosspost.unavailableIntro)
                note(model.guest.live == nil ? Crosspost.notInDemo : Crosspost.needsAccount)
                    .accessibilityIdentifier("buffer-unavailable")
            } else if let buffer = model.buffer, buffer.connected {
                connected(buffer)
            } else {
                connect
            }
        }
        .padding(.top, 6)
        .task(id: model.bufferSession != nil) {
            guard let live = model.bufferSession else { return }
            do { model.buffer = try await live.bufferConnection() } catch {
                self.error = Crosspost.errorText(error, fallback: L10n.Crosspost.loadError)
            }
        }
    }

    // MARK: Not connected

    private var connect: some View {
        let working = busy == "connect"
        return VStack(alignment: .leading, spacing: 8) {
            note(Crosspost.intro)
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(Crosspost.steps.enumerated()), id: \.offset) { index, step in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(index + 1).").font(.lexend(13.6, .semibold))
                        if index == 0 {
                            (Text(L10n.Crosspost.step1Before + " ")
                             + Text("[Settings → API](https://publish.buffer.com/settings/api)").underline() // i18n-ignore: Buffer's own menu path
                             + Text(" " + L10n.Crosspost.step1After))
                        } else {
                            Text(step)
                        }
                    }
                    .font(.lexend(13.6))
                    .foregroundStyle(theme.ink)
                    .tint(theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            noticeBox
            Text(L10n.Crosspost.keyLabel).font(.lexend(13.6)).foregroundStyle(theme.muted)
            SecureField(L10n.Crosspost.keyPlaceholder, text: $key)
                .font(.lexend(16))
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                .textContentType(nil)
                #endif
                .disabled(working)
                .padding(.vertical, 11).padding(.horizontal, 12)
                .background(RoundedRectangle(cornerRadius: 12).fill(theme.surface))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(error.isEmpty ? theme.line : theme.accent, lineWidth: 1))
                .onChange(of: key) { _, value in if value != pasted { error = ""; status = "" } }
                .onSubmit { submit(Crosspost.cleanKey(key)) }
                .accessibilityLabel(L10n.Crosspost.keyLabel)
                .accessibilityIdentifier("buffer-key")
            HStack(spacing: 8) {
                // The system paste button (web "Paste from clipboard"): one tap, no paste prompt.
                PasteButton(payloadType: String.self) { strings in
                    guard let text = strings.first else { return }
                    Task { @MainActor in fill(text) }
                }
                .buttonBorderShape(.capsule)
                .labelStyle(.titleAndIcon)
                .tint(theme.ink)
                .disabled(working)
                .accessibilityIdentifier("buffer-paste")
                Spacer(minLength: 0)
                Button { submit(Crosspost.cleanKey(key)) } label: {
                    Text(working ? L10n.Crosspost.checking : L10n.Crosspost.connect)
                        .font(.lexend(14.4, .semibold))
                        .foregroundStyle(theme.accent)
                        .padding(.horizontal, 18)
                        .frame(minHeight: 44)
                        .background(Capsule().fill(theme.surfaceStrong))
                }
                .buttonStyle(.pressable)
                .disabled(Crosspost.cleanKey(key).isEmpty || working)
                .accessibilityIdentifier("buffer-connect")
            }
            errorLine
            if !status.isEmpty {
                note(status).accessibilityIdentifier("buffer-status")
            }
        }
    }

    /// A pasted key, cleaned (whitespace, quotes) and checked at once (web `fill`).
    private func fill(_ text: String) {
        let clean = Crosspost.cleanKey(text)
        pasted = clean
        key = clean
        status = ""
        error = Crosspost.keyProblem(clean)
    }

    /// UI tests only (`-SHBufferForm`): the connect form without an account, so the key field, Paste
    /// and the format check can be tried in the simulator. Connect then only checks the format.
    static let formPreview = ProcessInfo.processInfo.arguments.contains("-SHUITest")
        && ProcessInfo.processInfo.arguments.contains("-SHBufferForm")

    private func submit(_ trimmed: String) {
        guard !trimmed.isEmpty, busy.isEmpty else { return }
        let problem = Crosspost.keyProblem(trimmed)
        guard problem.isEmpty else { error = problem; return }
        if Self.formPreview, model.bufferSession == nil { status = "Key format OK."; return } // i18n-ignore: form preview only
        guard let live = model.bufferSession else { return }
        run("connect", done: "Buffer connected.") { try await live.connectBuffer(key: trimmed) } after: { ok in
            if ok { key = "" }
        }
    }

    // MARK: Connected

    private func connected(_ buffer: BufferConnection) -> some View {
        let locked = busy == "refresh" || busy == "disconnect"
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Circle().fill(theme.success).frame(width: 8, height: 8)
                Text(L10n.Crosspost.connectedLabel).font(.lexend(14.4, .semibold)).foregroundStyle(theme.ink)
                Text(L10n.Crosspost.keyEnding(hint: buffer.keyHint)).font(.lexend(12.8)).foregroundStyle(theme.muted)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("buffer-connected")
            noticeBox
            Text(L10n.Crosspost.defaultChannels).font(.lexend(14.4, .semibold)).foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
            note(Crosspost.defaultsHint)
            if buffer.choosable.isEmpty {
                note(Crosspost.noChannels)
            } else {
                ForEach(buffer.choosable) { channel in
                    ChannelCheckRow(channel: channel, on: buffer.defaults.contains(channel.id),
                                    detail: Crosspost.channelDetail(channel), disabled: locked,
                                    identifier: "buffer-default-\(channel.id)") { on in
                        save(defaults: Crosspost.toggled(buffer.defaults, channel.id, on: on))
                    }
                }
            }
            if !buffer.other.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(buffer.other) { channel in
                        HStack(spacing: 10) {
                            ServiceBadge(service: channel.service)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(channel.displayName).font(.lexend(14.4))
                                Text(Crosspost.channelDetail(channel)).font(.lexend(12))
                            }
                            .foregroundStyle(theme.muted)
                        }
                        .frame(minHeight: 40)
                        .padding(.leading, 30)
                        .opacity(0.75)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(L10n.Crosspost.a11yUnsupportedChannels)
                .accessibilityIdentifier("buffer-other")
            }
            Text(L10n.Crosspost.sendTo).font(.lexend(14.4, .semibold)).foregroundStyle(theme.ink)
                .padding(.top, 4)
                .accessibilityAddTraits(.isHeader)
            ForEach(CrosspostMode.allCases, id: \.self) { value in
                Button { save(mode: value) } label: {
                    HStack(spacing: 10) {
                        Circle().strokeBorder(buffer.mode == value ? theme.accent : theme.muted, lineWidth: 1.5)
                            .overlay { if buffer.mode == value { Circle().fill(theme.accent).padding(5) } }
                            .frame(width: 20, height: 20)
                        Text(Crosspost.modeLabel(value)).font(.lexend(14.4)).foregroundStyle(theme.ink)
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.pressableFlat)
                .disabled(locked)
                .accessibilityAddTraits(buffer.mode == value ? [.isSelected] : [])
                .accessibilityIdentifier("buffer-mode-\(value.rawValue)")
            }
            HStack(spacing: 8) {
                Button {
                    guard let live = model.bufferSession else { return }
                    run("refresh", done: L10n.Crosspost.channelsUpdated) { try await live.refreshBuffer() }
                } label: { CrosspostPill(title: busy == "refresh" ? L10n.Crosspost.refreshing : L10n.Crosspost.refreshChannels) }
                    .buttonStyle(.pressable)
                    .disabled(!busy.isEmpty)
                    .accessibilityIdentifier("buffer-refresh")
                if confirm {
                    Button {
                        guard let live = model.bufferSession else { return }
                        run("disconnect", done: Crosspost.disconnected) { try await live.disconnectBuffer() } after: { _ in confirm = false }
                    } label: {
                        Text(L10n.Crosspost.disconnectBuffer).font(.lexend(13.6, .semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 14).frame(minHeight: 40)
                            .background(Capsule().fill(Color.hex(0xB3261E)))
                    }
                    .buttonStyle(.pressable)
                    .disabled(!busy.isEmpty)
                    .accessibilityIdentifier("buffer-disconnect-confirm")
                    Button { confirm = false } label: { CrosspostPill(title: L10n.Common.cancel) }
                        .buttonStyle(.pressable)
                        .disabled(!busy.isEmpty)
                } else {
                    Button { confirm = true } label: { CrosspostPill(title: L10n.Crosspost.disconnectEllipsis) }
                        .buttonStyle(.pressable)
                        .disabled(!busy.isEmpty)
                        .accessibilityIdentifier("buffer-disconnect")
                }
            }
            .padding(.top, 4)
            if confirm { note(Crosspost.disconnectNote) }
            errorLine
            if !status.isEmpty {
                note(status).accessibilityIdentifier("buffer-status")
            }
        }
    }

    /// Show the choice at once; go back if it couldn't be saved (web `save`).
    private func save(defaults: [String]? = nil, mode: CrosspostMode? = nil) {
        guard let live = model.bufferSession, let before = model.buffer else { return }
        var next = before
        if let defaults { next.defaults = defaults }
        if let mode { next.mode = mode }
        model.buffer = next
        run("save", done: L10n.Crosspost.saved) { try await live.chooseBuffer(defaults: defaults, mode: mode) } after: { ok in
            if !ok { model.buffer = before }
        }
    }

    private func run(_ kind: String, done: String, _ action: @escaping () async throws -> BufferConnection,
                     after: @escaping (Bool) -> Void = { _ in }) {
        busy = kind
        error = ""
        status = ""
        Task {
            do {
                model.buffer = try await action()
                status = done
                after(true)
            } catch {
                self.error = Crosspost.errorText(error)
                after(false)
            }
            busy = ""
        }
    }

    // MARK: Pieces

    private var noticeBox: some View {
        Text(Crosspost.notice)
            .font(.lexend(12.8))
            .foregroundStyle(theme.muted)
            .fixedSize(horizontal: false, vertical: true)
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.surfaceSoft))
            .accessibilityIdentifier("buffer-notice")
    }

    @ViewBuilder private var errorLine: some View {
        if !error.isEmpty {
            Text(error)
                .font(.lexend(13.6, .semibold))
                .foregroundStyle(theme.accent)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("buffer-error")
                .onAppear { AccessibilityNotification.Announcement(error).post() }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.lexend(12.8))
            .foregroundStyle(theme.muted)
            .fixedSize(horizontal: false, vertical: true)
    }
}
