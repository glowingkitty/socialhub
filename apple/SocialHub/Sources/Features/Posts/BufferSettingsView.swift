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
    @State private var confirm: String?
    @State private var adding = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(Crosspost.settingsTitle)
                .font(.lexend(15.2, .bold))
                .foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
            if Self.accountsPreview {
                connected(model.buffer ?? PostComposerModel.previewMultiAccountBuffer)
            } else if model.bufferSession == nil && !Self.formPreview {
                note(Crosspost.unavailableIntro)
                note(model.guest.live == nil ? Crosspost.notInDemo : Crosspost.needsAccount)
                    .accessibilityIdentifier("buffer-unavailable")
            } else if let buffer = model.buffer, buffer.connected {
                connected(buffer)
            } else {
                noticeBox
                connect
                feedback
            }
        }
        .padding(.top, 6)
        .task(id: model.bufferSession != nil) {
            guard let live = model.bufferSession else { return }
            do { model.buffer = try await live.bufferConnection() } catch {
                self.error = Crosspost.errorText(error, fallback: "Couldn’t load your Buffer connection.")
            }
        }
    }

    // MARK: Not connected

    private var connect: some View {
        let working = busy == "connect"
        return VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(Crosspost.steps.enumerated()), id: \.offset) { index, step in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(index + 1).").font(.lexend(13.6, .semibold))
                        if index == 0 {
                            (Text("In Buffer, open ") + Text("[Settings → API](https://publish.buffer.com/settings/api)").underline()
                             + Text(" and create a new key."))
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
            Text("Buffer API key").font(.lexend(13.6)).foregroundStyle(theme.muted)
            SecureField("Paste your key", text: $key)
                .font(.lexend(16))
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                .textContentType(nil)
                #endif
                .disabled(!busy.isEmpty)
                .padding(.vertical, 11).padding(.horizontal, 12)
                .background(RoundedRectangle(cornerRadius: 12).fill(theme.surface))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(error.isEmpty ? theme.line : theme.accent, lineWidth: 1))
                .onChange(of: key) { _, value in if value != pasted { error = ""; status = "" } }
                .onSubmit { submit(Crosspost.cleanKey(key)) }
                .accessibilityLabel("Buffer API key")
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
                .disabled(!busy.isEmpty)
                .accessibilityIdentifier("buffer-paste")
                Spacer(minLength: 0)
                Button { submit(Crosspost.cleanKey(key)) } label: {
                    Text(working ? "Checking…" : "Connect")
                        .font(.lexend(14.4, .semibold))
                        .foregroundStyle(theme.accent)
                        .padding(.horizontal, 18)
                        .frame(minHeight: 44)
                        .background(Capsule().fill(theme.surfaceStrong))
                }
                .buttonStyle(.pressable)
                .disabled(Crosspost.cleanKey(key).isEmpty || !busy.isEmpty)
                .accessibilityIdentifier("buffer-connect")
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

    static let accountsPreview = ProcessInfo.processInfo.arguments.contains("-SHUITest")
        && ProcessInfo.processInfo.arguments.contains("-SHBufferAccounts")

    private func submit(_ trimmed: String) {
        guard !trimmed.isEmpty, busy.isEmpty else { return }
        let problem = Crosspost.keyProblem(trimmed)
        guard problem.isEmpty else { error = problem; return }
        if Self.formPreview, model.bufferSession == nil { status = "Key format OK."; return }
        guard let live = model.bufferSession else { return }
        run("connect", done: "Buffer connected.") { try await live.connectBuffer(key: trimmed) } after: { ok in
            if ok { key = ""; adding = false }
        }
    }

    // MARK: Connected

    private func connected(_ buffer: BufferConnection) -> some View {
        let locked = !busy.isEmpty
        return VStack(alignment: .leading, spacing: 8) {
            noticeBox
            ForEach(buffer.accounts) { account in
                accountRow(account)
            }
            if adding {
                connect
                Button {
                    adding = false
                    key = ""
                    error = ""
                } label: { CrosspostPill(title: "Cancel adding account") }
                    .buttonStyle(.pressable)
                    .disabled(locked)
            } else {
                Button { adding = true } label: {
                    CrosspostPill(title: "Add another Buffer account").frame(maxWidth: .infinity)
                }
                .buttonStyle(.pressable)
                .disabled(locked || buffer.accounts.count >= 5)
                .accessibilityIdentifier("buffer-add-account")
            }
            Text("Default channels").font(.lexend(14.4, .semibold)).foregroundStyle(theme.ink)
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
                .accessibilityLabel("Channels SocialHub can’t post to")
                .accessibilityIdentifier("buffer-other")
            }
            Text("Send to Buffer").font(.lexend(14.4, .semibold)).foregroundStyle(theme.ink)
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
            feedback
        }
    }

    private func accountRow(_ account: BufferAccount) -> some View {
        let accountId = account.id.isEmpty ? nil : account.id
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Circle().fill(theme.success).frame(width: 8, height: 8)
                Text("Connected").font(.lexend(14.4, .semibold)).foregroundStyle(theme.ink)
                Text("· key ending \(account.keyHint)").font(.lexend(12.8)).foregroundStyle(theme.muted)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("buffer-connected")
            HStack(spacing: 8) {
                if confirm != account.id {
                    Button {
                        guard let live = model.bufferSession else { return }
                        run("refresh", done: "Channels updated.") { try await live.refreshBuffer(accountId: accountId) }
                    } label: { CrosspostPill(title: busy == "refresh" ? "Refreshing…" : "Refresh channels") }
                        .buttonStyle(.pressable)
                        .accessibilityIdentifier("buffer-refresh")
                    Button { confirm = account.id } label: { CrosspostPill(title: "Disconnect…") }
                        .buttonStyle(.pressable)
                        .accessibilityIdentifier("buffer-disconnect")
                } else {
                    Button {
                        guard let live = model.bufferSession else { return }
                        run("disconnect", done: Crosspost.disconnected) {
                            try await live.disconnectBuffer(accountId: accountId)
                        } after: { _ in confirm = nil }
                    } label: {
                        Text("Disconnect Buffer").font(.lexend(13.6, .semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 14).frame(minHeight: 40)
                            .background(Capsule().fill(Color.hex(0xB3261E)))
                    }
                    .buttonStyle(.pressable)
                    .accessibilityIdentifier("buffer-disconnect-confirm")
                    Button { confirm = nil } label: { CrosspostPill(title: "Cancel") }
                        .buttonStyle(.pressable)
                }
            }
            .disabled(!busy.isEmpty)
            if confirm == account.id { note(Crosspost.disconnectNote) }
        }
    }

    @ViewBuilder private var feedback: some View {
        errorLine
        if !status.isEmpty { note(status).accessibilityIdentifier("buffer-status") }
    }

    /// Show the choice at once; go back if it couldn't be saved (web `save`).
    private func save(defaults: [String]? = nil, mode: CrosspostMode? = nil) {
        guard let live = model.bufferSession, let before = model.buffer else { return }
        var next = before
        if let defaults { next.defaults = defaults }
        if let mode { next.mode = mode }
        model.buffer = next
        run("save", done: "Saved.") { try await live.chooseBuffer(defaults: defaults, mode: mode) } after: { ok in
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
