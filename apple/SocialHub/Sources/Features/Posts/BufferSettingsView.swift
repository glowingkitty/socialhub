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
    @State private var adding: CrosspostProvider?
    @State private var target = ""
    private var provider: CrosspostProvider { adding ?? .buffer }

    private static let bufferKeyURL = URL(string: "https://publish.buffer.com/settings/api")!

    var body: some View {
        if Self.connectionPreview == nil && model.bufferSession == nil && !Self.formPreview {
            // Not available here: the section heading and one notice; the explanation behind
            // Learn more (web BufferSettings.tsx `unavailable`).
            SettingsSection(icon: .link, title: Crosspost.settingsTitle,
                            more: [SettingsMore(label: Crosspost.settingsTitle, text: Crosspost.unavailableIntro)]) {
                SettingsNotice(text: model.guest.live == nil ? Crosspost.notInDemo : Crosspost.needsAccount)
                    .accessibilityIdentifier("buffer-unavailable")
            }
        } else {
            available
        }
    }

    private var available: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(Crosspost.settingsTitle)
                .font(.lexend(15.2, .bold))
                .foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
            if let preview = Self.connectionPreview {
                connected(model.buffer ?? preview)
            } else if model.bufferSession == nil && !Self.formPreview {
                note(Crosspost.unavailableIntro)
                note(model.guest.live == nil ? Crosspost.notInDemo : Crosspost.needsAccount)
                    .accessibilityIdentifier("buffer-unavailable")
            } else if let buffer = model.buffer, buffer.connected {
                connected(buffer)
            } else {
                if provider == .buffer { noticeBox }
                connect
                if adding != nil { cancelAdd } else { directActions(count: 0) }
                feedback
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
            if provider == .buffer {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(Crosspost.steps.enumerated()), id: \.offset) { index, step in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text("\(index + 1).").font(.lexend(13.6, .semibold))
                            if index == 0 {
                                RichText(L10n.Crosspost.step1, links: ["link": Self.bufferKeyURL])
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
            } else {
                note((provider == .discord
                      ? L10n.Crosspost.discordSetup
                      : L10n.Crosspost.telegramSetup)
                     + " " + L10n.Crosspost.directNotice)
            }
            Text(credentialLabel).font(.lexend(13.6)).foregroundStyle(theme.muted)
            SecureField(provider == .discord ? L10n.Crosspost.pasteWebhook : L10n.Crosspost.keyPlaceholder, text: $key)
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
                .accessibilityLabel(credentialLabel)
                .accessibilityIdentifier("buffer-key")
            if provider == .telegram {
                Text(L10n.Crosspost.telegramChannel).font(.lexend(13.6)).foregroundStyle(theme.muted)
                TextField(L10n.Crosspost.telegramChannelHint, text: $target)
                    .font(.lexend(16)).textFieldStyle(.plain)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif
                    .disabled(!busy.isEmpty)
                    .padding(.vertical, 11).padding(.horizontal, 12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(theme.surface))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme.line, lineWidth: 1))
                    .accessibilityLabel(L10n.Crosspost.telegramChannel)
                    .accessibilityIdentifier("crosspost-telegram-channel")
            }
            HStack(spacing: 8) {
                // The system paste button (web L10n.Crosspost.pasteFromClipboard): one tap, no paste prompt.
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
                    Text(working ? L10n.Crosspost.checking : L10n.Crosspost.connect)
                        .font(.lexend(14.4, .semibold))
                        .foregroundStyle(theme.accent)
                        .padding(.horizontal, 18)
                        .frame(minHeight: 44)
                        .background(Capsule().fill(theme.surfaceStrong))
                }
                .buttonStyle(.pressable)
                .disabled(Crosspost.cleanKey(key).isEmpty || (provider == .telegram && target.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) || !busy.isEmpty)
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
        error = provider == .buffer ? Crosspost.keyProblem(clean) : ""
    }

    /// UI tests only (`-SHBufferForm`): the connect form without an account, so the key field, Paste
    /// and the format check can be tried in the simulator. Connect then only checks the format.
    static let formPreview = ProcessInfo.processInfo.arguments.contains("-SHUITest")
        && ProcessInfo.processInfo.arguments.contains("-SHBufferForm")

    static var connectionPreview: BufferConnection? {
        let arguments = ProcessInfo.processInfo.arguments
        guard arguments.contains("-SHUITest") else { return nil }
        if arguments.contains("-SHCrosspostDirect") { return PostComposerModel.previewDirectChannels }
        return arguments.contains("-SHBufferAccounts") ? PostComposerModel.previewMultiAccountBuffer : nil
    }

    private var credentialLabel: String {
        switch provider {
        case .buffer: L10n.Crosspost.keyLabel
        case .discord: L10n.Crosspost.discordUrl
        case .telegram: L10n.Crosspost.telegramToken
        }
    }

    private func startConnection(_ provider: CrosspostProvider?) {
        adding = provider
        key = ""
        target = ""
        error = ""
    }

    private var cancelAdd: some View {
        Button { startConnection(nil) } label: { CrosspostPill(title: L10n.Crosspost.cancelAdding) }
            .buttonStyle(.pressable)
            .disabled(!busy.isEmpty)
    }

    private func directActions(count: Int) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { directButton(.discord); directButton(.telegram) }
            VStack(alignment: .leading, spacing: 8) { directButton(.discord); directButton(.telegram) }
        }
        .disabled(!busy.isEmpty || count >= 5)
    }

    private func directButton(_ provider: CrosspostProvider) -> some View {
        Button { startConnection(provider) } label: { CrosspostPill(title: provider == .discord ? L10n.Crosspost.connectDiscord : L10n.Crosspost.connectTelegram) }
            .buttonStyle(.pressable)
            .accessibilityIdentifier("crosspost-connect-\(provider.rawValue)")
    }

    private func submit(_ trimmed: String) {
        guard !trimmed.isEmpty, busy.isEmpty else { return }
        let nextProvider = provider
        let destination = target.trimmingCharacters(in: .whitespacesAndNewlines)
        guard nextProvider != .telegram || !destination.isEmpty else { return }
        let problem = nextProvider == .buffer ? Crosspost.keyProblem(trimmed) : ""
        guard problem.isEmpty else { error = problem; return }
        if Self.formPreview, model.bufferSession == nil { status = "Key format OK."; return } // i18n-ignore: form preview only
        guard let live = model.bufferSession else { return }
        run("connect", done: "\(nextProvider.name) connected.") {
            try await live.connectBuffer(key: trimmed, provider: nextProvider, target: destination)
        } after: { ok in
            if ok { startConnection(nil) }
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
            if adding != nil {
                connect
                cancelAdd
            } else {
                let title = buffer.accounts.contains { $0.provider == .buffer }
                    ? L10n.Crosspost.addBuffer : L10n.Crosspost.connectBuffer
                Button { startConnection(.buffer) } label: {
                    CrosspostPill(title: title).frame(maxWidth: .infinity)
                }
                .buttonStyle(.pressable)
                .disabled(locked || buffer.accounts.count >= 5)
                .accessibilityIdentifier("buffer-add-account")
                directActions(count: buffer.accounts.count)
            }
            Text(L10n.Crosspost.defaultChannels).font(.lexend(14.4, .semibold)).foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
            note(Crosspost.defaultsHint)
            if buffer.choosable.isEmpty {
                note(Crosspost.noChannels)
            } else {
                // Shared switch rows (web BufferSettings): the service badge, the channel, its detail.
                SettingsCard {
                    ForEach(buffer.choosable) { channel in
                        let detail = Crosspost.channelDetail(channel)
                        SettingsSwitchRow(path: SettingsGlyph.send.path, channel.displayName, detail: detail,
                                          isOn: buffer.defaults.contains(channel.id), disabled: locked,
                                          identifier: "buffer-default-\(channel.id)",
                                          name: detail.isEmpty ? channel.displayName : "\(channel.displayName) · \(detail)",
                                          badge: AnyView(ServiceBadge(service: channel.service))) { on in
                            save(defaults: Crosspost.toggled(buffer.defaults, channel.id, on: on))
                        }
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
            let hasDirect = buffer.channels.contains { Crosspost.isDirect($0.service) }
            Text(hasDirect ? L10n.Crosspost.delivery : L10n.Crosspost.sendTo).font(.lexend(14.4, .semibold)).foregroundStyle(theme.ink)
                .padding(.top, 4)
                .accessibilityAddTraits(.isHeader)
            if hasDirect { note(L10n.Crosspost.directNowOnlyHint) }
            SettingsCard {
                SettingsChoiceRows(label: hasDirect ? L10n.Crosspost.delivery : L10n.Crosspost.sendTo,
                                   options: CrosspostMode.allCases.map { SettingsChoice($0, $0 == .now ? .send : .clock, Crosspost.modeLabel($0)) },
                                   selection: buffer.mode, disabled: locked, grouped: true,
                                   identify: { "buffer-mode-\($0.rawValue)" }) { save(mode: $0) }
            }
            feedback
        }
    }

    private func accountRow(_ account: BufferAccount) -> some View {
        let accountId = account.id.isEmpty ? nil : account.id
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Circle().fill(theme.success).frame(width: 8, height: 8)
                Text(account.provider == .buffer ? L10n.Crosspost.connectedLabel : account.provider.name).font(.lexend(14.4, .semibold)).foregroundStyle(theme.ink)
                Text(account.provider == .buffer ? L10n.Crosspost.keyEnding(hint: account.keyHint) : "· " + (account.name ?? L10n.Crosspost.channel)).font(.lexend(12.8)).foregroundStyle(theme.muted)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("buffer-connected")
            HStack(spacing: 8) {
                if confirm != account.id {
                    Button {
                        guard let live = model.bufferSession else { return }
                        run("refresh", done: L10n.Crosspost.channelsUpdated) { try await live.refreshBuffer(accountId: accountId) }
                    } label: { CrosspostPill(title: busy == "refresh" ? L10n.Crosspost.refreshing : L10n.Crosspost.refreshChannels) }
                        .buttonStyle(.pressable)
                        .accessibilityIdentifier("buffer-refresh")
                    Button { confirm = account.id } label: { CrosspostPill(title: L10n.Crosspost.disconnectEllipsis) }
                        .buttonStyle(.pressable)
                        .accessibilityIdentifier("buffer-disconnect")
                } else {
                    Button {
                        guard let live = model.bufferSession else { return }
                        run("disconnect", done: account.provider == .buffer ? Crosspost.disconnected : "\(account.provider.name) disconnected.") {
                            try await live.disconnectBuffer(accountId: accountId)
                        } after: { _ in confirm = nil }
                    } label: {
                        Text(L10n.Crosspost.disconnectProvider(provider: account.provider.name)).font(.lexend(13.6, .semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 14).frame(minHeight: 40)
                            .background(Capsule().fill(Color.hex(0xB3261E)))
                    }
                    .buttonStyle(.pressable)
                    .accessibilityIdentifier("buffer-disconnect-confirm")
                    Button { confirm = nil } label: { CrosspostPill(title: L10n.Common.cancel) }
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
