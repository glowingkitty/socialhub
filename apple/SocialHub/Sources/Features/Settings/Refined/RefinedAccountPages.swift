// Settings → Account and its pages (docs/specs/account-page.md): name, username, email, the person's
// data and leaving. Guests get the same page without username and email. What someone has allowed is
// in RefinedAllowedPage.swift.
//
// Web counterpart: frontend/src/lib/components/refined-settings/AccountPages.tsx, AccountPages.css
import SwiftUI
import SocialHubKit

struct RefinedAccountPage: View {
    @Environment(AppModel.self) private var model
    let close: () -> Void
    let openProfile: () -> Void
    let open: (AccountPage) -> Void
    let openModeration: () -> Void

    var body: some View {
        let signedIn = model.guest.live?.isSignedIn == true
        let account = model.hasAccountNames
        RefinedSettingsSection(title: L10n.Settings.refinedYou) {
            RefinedCard {
                RefinedLinkRow(icon: .userRound, title: L10n.Account.name, detail: name, identifier: "menu-edit-profile", action: openProfile)
                if account {
                    RefinedLinkRow(icon: .atSign, title: L10n.Account.username, detail: "@\(model.accountUsername)",
                                   identifier: "account-username") { open(.username) }
                    RefinedLinkRow(icon: .mail, title: L10n.Account.email, detail: model.accountEmail.isEmpty ? nil : model.accountEmail,
                                   identifier: "account-email") { open(.email) }
                }
                if model.guest.isLive && !signedIn {
                    RefinedLinkRow(icon: .logIn, title: L10n.Settings.logIn, identifier: "menu-log-in") {
                        close()
                        model.guest.signupTab = "Log in" // i18n-ignore: tab id
                        model.guest.signupOpen = true
                    }
                }
                if signedIn {
                    RefinedLinkRow(icon: .smartphone, title: L10n.Settings.linkDevice, identifier: "menu-link-device") {
                        close()
                        model.deviceApprovalCode = ""
                    }
                    RefinedCommandRow(icon: .logOut, title: L10n.Settings.logOut, identifier: "menu-sign-out") {
                        close()
                        model.requestSignOut()
                    }
                }
            }
        }
        .refinedHue(.you)
        RefinedSettingsSection(title: L10n.Settings.psYourData) {
            RefinedCard {
                RefinedLinkRow(icon: .download, title: L10n.Account.download, detail: L10n.Account.downloadDetail,
                               identifier: "menu-export-data") { open(.download) }
                RefinedLinkRow(icon: .eye, title: L10n.Account.keep, detail: L10n.Account.keepDetail, identifier: "account-keep") { open(.keep) }
                RefinedLinkRow(icon: .circleCheck, title: L10n.Account.allowed, detail: L10n.Account.allowedDetailApple,
                               identifier: "account-allowed") { open(.allowed) }
                RefinedLinkRow(icon: .hand, title: L10n.Account.ask, detail: L10n.Account.askDetail, identifier: "account-ask") { open(.ask) }
                if signedIn || !model.guest.isLive {
                    RefinedLinkRow(icon: .flag, title: L10n.Settings.moderationStatus, identifier: "menu-moderation-status", action: openModeration)
                }
            }
        }
        .refinedHue(.safety)
        RefinedSettingsSection(title: L10n.Account.leave) {
            RefinedCard {
                RefinedLinkRow(icon: .trash2, title: L10n.Settings.groupDelete, detail: L10n.Account.deleteDetail, hue: .danger,
                               identifier: "menu-delete-account") { open(.delete) }
            }
        }
    }

    private var name: String {
        let own = model.ownPerson
        return own.privateName?.isEmpty == false ? own.privateName! : own.name
    }
}

struct RefinedAccountSubpage: View {
    @Environment(AppModel.self) private var model
    let page: AccountPage
    let close: () -> Void
    let open: (AccountPage) -> Void

    var body: some View {
        switch page {
        case .username: RefinedUsernamePage()
        case .email: RefinedEmailPage()
        case .download: RefinedDownloadPage()
        case .keep:
            RefinedKeepPage(account: model.hasAccountNames) {
                close()
                model.guest.legalDoc = .privacy
            }
        case .allowed: RefinedAllowedPage()
        case .ask: RefinedAskPage(account: model.hasAccountNames)
        case .delete: RefinedDeletePage(account: model.hasAccountNames) { open(.download) }
        }
    }
}

// MARK: Parts

/// An icon and one sentence each, under a field.
struct RefinedFacts: View {
    @Environment(\.theme) private var theme
    let items: [(LucideIcon, String)]
    var color: Color?
    var spacing: CGFloat = 14

    init(_ items: [(LucideIcon, String)], color: Color? = nil, spacing: CGFloat = 14) {
        self.items = items
        self.color = color
        self.spacing = spacing
    }

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            ForEach(items, id: \.1) { icon, line in
                HStack(alignment: .top, spacing: 14) {
                    RefinedIcon(icon, size: 21).foregroundStyle(color ?? theme.accent)
                    Text(line).font(RefinedText.body)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .foregroundStyle(color ?? theme.ink)
    }
}

/// The page's one thing to do, over the whole width.
struct RefinedWideButton: View {
    enum Kind { case main, quiet, danger }

    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var enabled
    let title: String
    var icon: LucideIcon? = nil
    var kind = Kind.main
    var identifier = ""
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let icon { RefinedIcon(icon, size: 20) }
                Text(title).font(kind == .quiet ? RefinedText.bodyStrong : RefinedText.button).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 20).padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: kind == .quiet ? 50 : 56)
            .foregroundStyle(ink)
            .background(fill, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        }
        .buttonStyle(.pressableFlat)
        .opacity(enabled ? 1 : 0.5)
        .accessibilityIdentifier(identifier)
    }

    private var ink: Color {
        switch kind {
        case .main: theme.inverse
        case .quiet: theme.ink
        case .danger: .white
        }
    }

    private var fill: Color {
        switch kind {
        case .main: theme.accent
        case .quiet: theme.surfaceStrong
        case .danger: .rgba(0xc4473dff)
        }
    }
}

private struct RefinedAccountField: View {
    enum Kind { case name, email, code, word }

    @Environment(\.theme) private var theme
    @FocusState private var focused: Bool
    let label: String
    var prompt = ""
    var prefix = ""
    @Binding var text: String
    var kind = Kind.name
    var invalid = false
    var free = false
    var identifier = ""
    var submit: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).font(RefinedText.value).foregroundStyle(theme.muted).padding(.horizontal, 6)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityHidden(true)
            HStack(spacing: 0) {
                if !prefix.isEmpty { Text(prefix).accessibilityHidden(true) }
                TextField("", text: $text, prompt: Text(prompt).foregroundStyle(theme.muted))
                    .textFieldStyle(.plain).autocorrectionDisabled()
                    #if os(iOS)
                    .keyboardType(kind == .email ? .emailAddress : kind == .code ? .numberPad : .default)
                    .textContentType(kind == .email ? .emailAddress : kind == .code ? .oneTimeCode : nil)
                    .textInputAutocapitalization(kind == .word ? .characters : .never)
                    #endif
                    .focused($focused)
                    .onSubmit(submit)
                    .accessibilityLabel(label)
                    .accessibilityIdentifier(identifier)
                if free {
                    HStack(spacing: 6) {
                        RefinedIcon(.check, size: 18)
                        Text(L10n.Account.free).font(RefinedText.value)
                    }
                    .foregroundStyle(theme.accent)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("\(identifier)-free")
                }
            }
            .font(.lexend(18, .medium)).foregroundStyle(theme.ink)
            .padding(.horizontal, 20)
            .frame(minHeight: 58)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 29, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 29, style: .continuous)
                .strokeBorder(invalid ? theme.error : focused ? theme.accent : .clear, lineWidth: 2))
            .contentShape(Rectangle())
            .simultaneousGesture(TapGesture().onEnded { focused = true })
        }
    }
}

private struct RefinedProblem: View {
    @Environment(\.theme) private var theme
    let text: String
    var identifier = "account-error"

    var body: some View {
        if !text.isEmpty {
            Text(text).font(RefinedText.value).foregroundStyle(theme.error)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 6)
                .accessibilityIdentifier(identifier)
        }
    }
}

// MARK: Username and email

private struct RefinedUsernamePage: View {
    @Environment(AppModel.self) private var model
    @State private var name = ""
    @State private var check: UsernameCheck?
    @State private var busy = false
    @State private var error = ""
    /// The name before the change, so the page doesn't rewrite itself while it closes.
    @State private var current = ""

    private var problem: String { name.isEmpty || name == current ? "" : LocalUsername.problem(name) }
    private var usable: Bool { !name.isEmpty && name != current && problem.isEmpty && check?.available != false }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            RefinedAccountField(label: L10n.Account.newUsername, prompt: current, prefix: "@",
                                text: Binding(get: { name }, set: { name = LocalUsername.normalize($0); error = "" }),
                                invalid: !problem.isEmpty || check?.available == false, free: check?.available == true,
                                identifier: "new-username", submit: save)
            RefinedProblem(text: problem.isEmpty ? check?.available == false ? L10n.Account.taken : "" : problem, identifier: "new-username-status")
            if let check, !check.available, !check.suggestions.isEmpty {
                HStack(spacing: 8) {
                    ForEach(check.suggestions, id: \.self) { suggestion in
                        RefinedSmallButton(title: "@\(suggestion)", identifier: "username-suggestion-\(suggestion)") { name = suggestion }
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel(L10n.People.guestUsernames)
            }
            RefinedFacts([(.users, L10n.Account.usernamePeople), (.link, L10n.Account.usernameLinks),
                          (.shieldCheck, L10n.Account.usernameHeld(username: current)), (.clock, L10n.Account.usernameAgain)])
                .padding(.horizontal, 6)
            RefinedProblem(text: error)
            RefinedWideButton(title: L10n.Common.save, identifier: "username-save", action: save).disabled(!usable || busy)
        }
        .onAppear { if current.isEmpty { current = model.accountUsername } }
        .task(id: name) {
            check = nil
            guard !name.isEmpty, name != current, problem.isEmpty else { return }
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            if let live = model.guest.live {
                let result = try? await live.checkUsername(name)
                if !Task.isCancelled { check = result }
            } else {
                check = UsernameCheck.fixture(name, taken: model.guest.takenUsernames(model.fixtures.people))
            }
        }
    }

    private func save() {
        guard usable, !busy else { return }
        busy = true
        error = ""
        Task {
            do { try await model.changeUsername(name) } catch { self.error = AccountCopy.errorText(error) }
            busy = false
        }
    }
}

/// A fresh login check, a code to the new address, then the change. The code's step lives in the model:
/// "Confirm it’s you" finishes what it was asked for.
private struct RefinedEmailPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var email = ""
    @State private var code = ""
    @State private var busy = false
    @State private var error = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if !model.accountEmail.isEmpty { RefinedSettingsNote(L10n.Account.emailNow(email: model.accountEmail), identifier: "email-now") }
            if let change = model.emailChange {
                RefinedSettingsNote(L10n.Account.codeSent(email: change.email), identifier: "email-code-sent")
                RefinedAccountField(label: L10n.Settings.codeFromEmail,
                                    text: Binding(get: { code }, set: { code = String($0.filter(\.isNumber).prefix(6)); error = "" }),
                                    kind: .code, identifier: "email-change-code")
                RefinedProblem(text: error)
                RefinedWideButton(title: L10n.Account.useEmail, identifier: "email-use") {
                    run(.changeEmail(change.email, verificationId: change.verificationId, code: code))
                }
                .disabled(busy || code.count != 6)
                RefinedWideButton(title: L10n.Settings.sendNewCode, kind: .quiet, identifier: "email-new-code") { run(.sendEmailCode(change.email)) }
                    .disabled(busy)
                RefinedWideButton(title: L10n.Account.otherEmail, kind: .quiet, identifier: "email-other") {
                    model.emailChange = nil
                    error = ""
                }
                .disabled(busy)
            } else {
                RefinedAccountField(label: L10n.Account.newEmail, text: Binding(get: { email }, set: { email = $0; error = "" }), kind: .email,
                                    identifier: "new-email", submit: sendCode)
                RefinedFacts([(.keyRound, L10n.Account.emailCheck), (.mail, L10n.Account.emailCode), (.shieldCheck, L10n.Account.emailNote)])
                    .padding(.horizontal, 6)
                RefinedProblem(text: error)
                RefinedWideButton(title: L10n.Account.goOn, identifier: "email-go-on", action: sendCode).disabled(busy || address.isEmpty)
            }
        }
        .onDisappear { if model.settingsAccountPage != .email { model.emailChange = nil } }
    }

    private var address: String { email.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func sendCode() {
        guard !address.isEmpty else { return }
        guard AccountCopy.looksLikeEmail(address) else { error = L10n.Account.errorEmail; return }
        run(.sendEmailCode(address))
    }

    private func run(_ action: SecurityAction) {
        guard !busy else { return }
        busy = true
        error = ""
        Task {
            error = await model.runSecurity(action) ?? ""
            busy = false
        }
    }
}

// MARK: The person's data

private struct RefinedDownloadPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var fraction: Double?
    @State private var label = ""
    @State private var error = ""
    @State private var saved: URL?

    private var busy: Bool { fraction != nil && saved == nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 15) {
                Text(L10n.Account.downloadDetail).font(.lexend(22, .bold, relativeTo: .title2))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                RefinedFacts([(.users, L10n.Account.inPeople), (.messageCircle, L10n.Account.inChats), (.image, L10n.Account.inPosts),
                              (.creditCard, L10n.Account.inRest)], color: .rgba(0xfff1e7ff), spacing: 11)
            }
            .foregroundStyle(Color.rgba(0xfff1e7ff))
            .padding(.horizontal, 18).padding(.top, 20).padding(.bottom, 18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(LinearGradient(colors: [.rgba(0x8a4a32ff), .rgba(0x4d2d1cff)], startPoint: .top, endPoint: .bottom),
                        in: RoundedRectangle(cornerRadius: 30, style: .continuous))
            RefinedWideButton(title: busy ? L10n.Account.downloading : L10n.Account.downloadNow, icon: .download, identifier: "export-start", action: run)
                .disabled(busy)
            if let fraction {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: fraction).tint(theme.accent)
                        .accessibilityLabel(L10n.Privacy.a11yExportProgress)
                        .accessibilityIdentifier("export-progress")
                    Text(saved.map { L10n.Privacy.exportSavedName(name: $0.lastPathComponent) } ?? label)
                        .font(RefinedText.value).foregroundStyle(theme.ink)
                        .accessibilityIdentifier("export-status")
                }
                .padding(.horizontal, 6)
            }
            RefinedProblem(text: error, identifier: "export-error")
            RefinedFacts([(.globe, L10n.Account.downloadBrowser), (.lock, L10n.Account.downloadDevice), (.fileText, L10n.Account.downloadLeftOut)])
                .padding(.horizontal, 6)
        }
    }

    private func run() {
        guard !busy else { return }
        error = ""
        saved = nil
        fraction = 0
        label = L10n.Privacy.progressDevice
        Task {
            do {
                let url = try await model.exportData { value, text in
                    fraction = value
                    label = text
                }
                saved = url
                fraction = 1
                PrivacyShare.present(url, removing: url.deletingLastPathComponent())
            } catch {
                self.error = PrivacyText.friendly(error)
                fraction = nil
            }
        }
    }
}

private struct RefinedKeepPage: View {
    @Environment(\.theme) private var theme
    let account: Bool
    let openPolicy: () -> Void

    var body: some View {
        let items = KeptData.items(account: account)
        VStack(alignment: .leading, spacing: 18) {
            group(L10n.Account.sealedTitle, L10n.Account.sealedNote, items.filter { $0.group == .sealed })
            group(L10n.Account.openTitle, L10n.Account.openNote, items.filter { $0.group == .open })
            RefinedWideButton(title: L10n.Account.keepPolicy, kind: .quiet, identifier: "keep-policy", action: openPolicy)
        }
        .refinedHue(.safety)
    }

    private func group(_ title: String, _ note: String, _ items: [KeptData]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.lexend(18, .bold, relativeTo: .headline)).foregroundStyle(theme.ink)
                .padding(.horizontal, 4).accessibilityAddTraits(.isHeader)
            Text(note).font(RefinedText.small).foregroundStyle(theme.muted).padding(.horizontal, 4).padding(.bottom, 6)
            VStack(alignment: .leading, spacing: 16) {
                ForEach(items) { item in
                    HStack(alignment: .top, spacing: 14) {
                        RefinedIcon(item.icon, size: 21)
                            .foregroundStyle(RefinedHue.safety.ink(theme))
                            .frame(width: 40, height: 40)
                            .background(RefinedHue.safety.fill(theme), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.what).font(RefinedText.bodyStrong).foregroundStyle(theme.ink)
                            Text(item.why)
                            HStack(alignment: .top, spacing: 6) {
                                RefinedIcon(.clock, size: 15).padding(.top, 1)
                                Text(item.until)
                            }
                        }
                        .font(RefinedText.small).foregroundStyle(theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("kept-\(item.id)")
                }
            }
            .padding(.leading, 12).padding(.trailing, 14).padding(.top, 14).padding(.bottom, 16)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
    }
}

private struct RefinedAskPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.openURL) private var openURL
    let account: Bool
    @State private var kind: DataRequestKind?
    @State private var message = ""
    @State private var email = ""
    @State private var busy = false
    @State private var error = ""
    @State private var reference = ""

    private static let contact = "contact@openmates.org"
    private var ready: Bool {
        kind != nil && !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (account || AccountCopy.looksLikeEmail(email.trimmingCharacters(in: .whitespacesAndNewlines)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if let live = model.guest.live, !account, !live.hasServerIdentity {
                // A guest who never went online has nothing with us to ask about; an email still reaches a person.
                RefinedSettingsNote(L10n.Account.askGuest, identifier: "ask-guest")
                RefinedWideButton(title: Self.contact, icon: .mail, identifier: "ask-email-us") {
                    if let url = URL(string: "mailto:\(Self.contact)") { openURL(url) }
                }
            } else if !reference.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L10n.Account.askSent).font(.lexend(18, .bold, relativeTo: .headline)).foregroundStyle(theme.ink)
                        .accessibilityAddTraits(.isHeader).accessibilityIdentifier("ask-sent")
                    Text(L10n.Account.askAnswer).font(RefinedText.body).foregroundStyle(theme.muted)
                    Text("\(L10n.Requests.removalReferenceLabel) \(reference)").font(RefinedText.small).foregroundStyle(theme.muted)
                        .textSelection(.enabled)
                }
                .fixedSize(horizontal: false, vertical: true)
                .refinedAccountCard()
            } else {
                form
            }
        }
    }

    @ViewBuilder private var form: some View {
        RefinedSettingsChoices<DataRequestKind?>(label: L10n.Account.ask, options: DataRequestKind.allCases.map { option in
            RefinedChoice<DataRequestKind?>(value: option, title: option.title, detail: option.detail, icon: option.icon)
        }, selection: kind, identify: { "ask-\($0?.rawValue ?? "")" }) { kind = $0 }
            .refinedHue(.safety)
        RefinedFormField(label: L10n.Account.askWhat, text: $message, limit: 4000, kind: .text, identifier: "ask-message")
        if !account {
            RefinedAccountField(label: L10n.Account.askEmail, text: $email, kind: .email, identifier: "ask-email")
        }
        RefinedFacts([(.userRound, L10n.Account.askAnswer)]).padding(.horizontal, 6)
        RefinedProblem(text: error)
        RefinedWideButton(title: L10n.Common.send, icon: .send, identifier: "ask-send", action: send).disabled(!ready || busy)
    }

    private func send() {
        guard ready, !busy, let kind else { return }
        busy = true
        error = ""
        Task {
            do {
                reference = try await model.askAboutData(kind, message: message.trimmingCharacters(in: .whitespacesAndNewlines),
                                                         email: account ? nil : email.trimmingCharacters(in: .whitespacesAndNewlines))
            } catch {
                self.error = AccountCopy.errorText(error)
            }
            busy = false
        }
    }
}

// MARK: Leaving

/// Typing DELETE here; the login check and the deletion itself are in `DeleteAccountSheet`.
private struct RefinedDeletePage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.openURL) private var openURL
    let account: Bool
    let download: () -> Void
    @State private var typed = ""
    @State private var error = ""

    private var paid: String? {
        guard account, let status = PlanStore.shared.status, let subscription = status.subscription, subscription.entitled else { return nil }
        return subscription.source ?? status.source
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            card(L10n.Account.goneTitle, gone, identifier: "delete-gone")
            card(L10n.Account.staysTitle, stays, identifier: "delete-stays")
            if let paid { subscription(apple: paid == "apple") }
            RefinedAccountField(label: L10n.Account.typeDelete, prompt: AccountCopy.confirmWord,
                                text: Binding(get: { typed }, set: { typed = $0; error = "" }), kind: .word,
                                identifier: "delete-confirm-field", submit: confirm)
            RefinedProblem(text: error, identifier: "delete-error")
            RefinedWideButton(title: account ? L10n.Account.deleteNow : L10n.Account.deleteNowGuest, icon: .trash2, kind: .danger,
                              identifier: "delete-continue", action: confirm)
                .opacity(AccountCopy.confirms(typed) ? 1 : 0.6)
            RefinedWideButton(title: L10n.Account.downloadFirst, icon: .download, kind: .quiet, identifier: "delete-export-first", action: download)
        }
        .task { if account { await PlanStore.shared.refreshQuietly() } }
    }

    private var gone: [(LucideIcon, String)] {
        [(.check, L10n.Account.gonePeople), (.check, L10n.Account.goneContent)] + (account ? [(.check, L10n.Account.goneBackup)] : [])
    }

    private var stays: [(LucideIcon, String)] {
        [(.messageCircle, L10n.Account.staysMessages)]
            + (account ? [(.target, L10n.Account.staysNetworks), (.receipt, L10n.Account.staysInvoices)] : [])
            + [(.flag, L10n.Account.staysReports), (.hardDrive, L10n.Account.staysCopies)]
    }

    private func card(_ title: String, _ items: [(LucideIcon, String)], identifier: String) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            Text(title).font(.lexend(18, .bold, relativeTo: .headline)).foregroundStyle(theme.ink).accessibilityAddTraits(.isHeader)
            RefinedFacts(items, spacing: 11)
        }
        .refinedAccountCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(identifier)
    }

    private func subscription(apple: Bool) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            Text(apple ? L10n.Account.appleTitle : L10n.Account.subscriptionTitle).font(.lexend(18, .bold, relativeTo: .headline))
                .foregroundStyle(theme.ink).accessibilityAddTraits(.isHeader)
            Text(apple ? L10n.Account.appleText : L10n.Account.subscriptionText).font(RefinedText.body).foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            if apple {
                RefinedWideButton(title: L10n.Account.openApple, kind: .quiet, identifier: "delete-apple-subscription") {
                    if let url = URL(string: "https://apps.apple.com/account/subscriptions") { openURL(url) }
                }
            }
        }
        .refinedAccountCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("delete-subscription")
    }

    private func confirm() {
        guard AccountCopy.confirms(typed) else { error = L10n.Privacy.typeDeleteError; return }
        model.guest.privacySheet = .delete(confirmed: true)
    }
}

private extension View {
    func refinedAccountCard() -> some View { modifier(RefinedAccountCard()) }
}

private struct RefinedAccountCard: ViewModifier {
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 18).padding(.top, 17).padding(.bottom, 18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
    }
}
