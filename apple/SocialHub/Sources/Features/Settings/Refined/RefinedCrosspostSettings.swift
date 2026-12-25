// Settings → Cross-posting, refined: the accounts public posts are also sent to, the channels chosen from
// the start, and when they go out.
//
// Web counterpart: frontend/src/lib/components/refined-settings/BufferSettings.tsx
import SwiftUI
import SocialHubKit

struct RefinedBufferSettingsView: View {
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
        if BufferSettingsView.connectionPreview == nil && model.bufferSession == nil && !BufferSettingsView.formPreview {
            // Not available here: the section heading and one notice; the explanation behind
            // Learn more (web BufferSettings.tsx `unavailable`).
            RefinedSettingsBlock(title: Crosspost.settingsTitle,
                            more: [RefinedSettingsMore(label: Crosspost.settingsTitle, text: Crosspost.unavailableIntro)]) {
                RefinedNotice(text: model.guest.live == nil ? Crosspost.notInDemo : Crosspost.needsAccount)
                    .accessibilityIdentifier("buffer-unavailable")
            }
        } else {
            available
        }
    }

    private var available: some View {
        VStack(alignment: .leading, spacing: 12) {
            caption(Crosspost.settingsTitle)
            if let preview = BufferSettingsView.connectionPreview {
                connected(model.buffer ?? preview)
            } else if let buffer = model.buffer, buffer.connected {
                connected(buffer)
            } else {
                if provider == .buffer { noticeBox }
                connect
                if adding != nil { cancelAdd } else { directActions(count: 0) }
                feedback
            }
        }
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
                            Text("\(index + 1).").font(RefinedText.smallStrong)
                            if index == 0 {
                                RichText(L10n.Crosspost.step1, links: ["link": Self.bufferKeyURL])
                            } else {
                                Text(step)
                            }
                        }
                        .font(RefinedText.small)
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
            Text(credentialLabel).font(RefinedText.small).foregroundStyle(theme.muted)
            SecureField(provider == .discord ? L10n.Crosspost.pasteWebhook : L10n.Crosspost.keyPlaceholder, text: $key)
                .font(RefinedText.body)
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                .textContentType(nil)
                #endif
                .disabled(!busy.isEmpty)
                .padding(.vertical, 11).padding(.horizontal, 12)
                .background(theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(theme.error, lineWidth: error.isEmpty ? 0 : 1))
                .onChange(of: key) { _, value in if value != pasted { error = ""; status = "" } }
                .onSubmit { submit(Crosspost.cleanKey(key)) }
                .accessibilityLabel(credentialLabel)
                .accessibilityIdentifier("buffer-key")
            if provider == .telegram {
                Text(L10n.Crosspost.telegramChannel).font(RefinedText.small).foregroundStyle(theme.muted)
                TextField(L10n.Crosspost.telegramChannelHint, text: $target)
                    .font(RefinedText.body).textFieldStyle(.plain)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif
                    .disabled(!busy.isEmpty)
                    .padding(.vertical, 11).padding(.horizontal, 12)
                    .background(theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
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
                RefinedSmallButton(title: working ? L10n.Crosspost.checking : L10n.Crosspost.connect, kind: .primary,
                                   identifier: "buffer-connect") { submit(Crosspost.cleanKey(key)) }
                .disabled(Crosspost.cleanKey(key).isEmpty || (provider == .telegram && target.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) || !busy.isEmpty)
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
        RefinedSmallButton(title: L10n.Crosspost.cancelAdding) { startConnection(nil) }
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
        RefinedSmallButton(title: provider == .discord ? L10n.Crosspost.connectDiscord : L10n.Crosspost.connectTelegram,
                           identifier: "crosspost-connect-\(provider.rawValue)") { startConnection(provider) }
    }

    private func submit(_ trimmed: String) {
        guard !trimmed.isEmpty, busy.isEmpty else { return }
        let nextProvider = provider
        let destination = target.trimmingCharacters(in: .whitespacesAndNewlines)
        guard nextProvider != .telegram || !destination.isEmpty else { return }
        let problem = nextProvider == .buffer ? Crosspost.keyProblem(trimmed) : ""
        guard problem.isEmpty else { error = problem; return }
        if BufferSettingsView.formPreview, model.bufferSession == nil { status = "Key format OK."; return } // i18n-ignore: form preview only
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
                RefinedSmallButton(title: title, wide: true, identifier: "buffer-add-account") { startConnection(.buffer) }
                    .disabled(locked || buffer.accounts.count >= 5)
                directActions(count: buffer.accounts.count)
            }
            caption(L10n.Crosspost.defaultChannels).padding(.top, 10)
            note(Crosspost.defaultsHint)
            if buffer.choosable.isEmpty {
                note(Crosspost.noChannels)
            } else {
                RefinedCard {
                    ForEach(buffer.choosable) { channel in
                        let detail = Crosspost.channelDetail(channel)
                        RefinedSettingsSwitch(tile: .network(channel.service), channel.displayName, detail: detail,
                                          isOn: buffer.defaults.contains(channel.id), disabled: locked,
                                          identifier: "buffer-default-\(channel.id)",
                                          name: detail.isEmpty ? channel.displayName : "\(channel.displayName) · \(detail)") { on in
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
                                Text(channel.displayName).font(RefinedText.value)
                                Text(Crosspost.channelDetail(channel)).font(RefinedText.small)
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
            caption(hasDirect ? L10n.Crosspost.delivery : L10n.Crosspost.sendTo).padding(.top, 10)
            if hasDirect { note(L10n.Crosspost.directNowOnlyHint) }
            RefinedSettingsChoices(label: hasDirect ? L10n.Crosspost.delivery : L10n.Crosspost.sendTo,
                                   options: CrosspostMode.allCases.map { RefinedChoice($0, $0 == .now ? .send : .clock, Crosspost.modeLabel($0)) },
                                   selection: buffer.mode, disabled: locked,
                                   identify: { "buffer-mode-\($0.rawValue)" }) { save(mode: $0) }
            feedback
        }
    }

    private func accountRow(_ account: BufferAccount) -> some View {
        let accountId = account.id.isEmpty ? nil : account.id
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Circle().fill(theme.success).frame(width: 8, height: 8)
                Text(account.provider == .buffer ? L10n.Crosspost.connectedLabel : account.provider.name).font(RefinedText.caption).foregroundStyle(theme.ink)
                Text(account.provider == .buffer ? L10n.Crosspost.keyEnding(hint: account.keyHint) : "· " + (account.name ?? L10n.Crosspost.channel)).font(RefinedText.small).foregroundStyle(theme.muted)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("buffer-connected")
            HStack(spacing: 8) {
                if confirm != account.id {
                    RefinedSmallButton(title: busy == "refresh" ? L10n.Crosspost.refreshing : L10n.Crosspost.refreshChannels,
                                       identifier: "buffer-refresh") {
                        guard let live = model.bufferSession else { return }
                        run("refresh", done: L10n.Crosspost.channelsUpdated) { try await live.refreshBuffer(accountId: accountId) }
                    }
                    RefinedSmallButton(title: L10n.Crosspost.disconnectEllipsis, identifier: "buffer-disconnect") { confirm = account.id }
                } else {
                    RefinedSmallButton(title: L10n.Crosspost.disconnectProvider(provider: account.provider.name), kind: .danger,
                                       identifier: "buffer-disconnect-confirm") {
                        guard let live = model.bufferSession else { return }
                        run("disconnect", done: account.provider == .buffer ? Crosspost.disconnected : "\(account.provider.name) disconnected.") {
                            try await live.disconnectBuffer(accountId: accountId)
                        } after: { _ in confirm = nil }
                    }
                    RefinedSmallButton(title: L10n.Common.cancel) { confirm = nil }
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
        RefinedNotice(text: Crosspost.notice).accessibilityIdentifier("buffer-notice")
    }

    @ViewBuilder private var errorLine: some View {
        if !error.isEmpty {
            Text(error)
                .font(RefinedText.small)
                .foregroundStyle(theme.error)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("buffer-error")
                .onAppear { AccessibilityNotification.Announcement(error).post() }
        }
    }

    private func note(_ text: String) -> some View { RefinedSettingsNote(text) }

    private func caption(_ text: String) -> some View {
        Text(text).font(RefinedText.caption).foregroundStyle(theme.muted)
            .padding(.horizontal, 4)
            .accessibilityAddTraits(.isHeader)
    }
}
