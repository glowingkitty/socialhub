// Settings → Account through the shared core (docs/specs/account-changes.md, data-requests-in-app.md):
// the same ops as the web worker.
//
// Web counterpart: frontend/src/lib/backend/real.ts (ownAccount), refined-settings/AccountPages.tsx
import Foundation

/// What someone asks about their data.
public enum DataRequestKind: String, CaseIterable, Sendable, Identifiable {
    case object, pause, correct, question

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .object: L10n.Account.askObject
        case .pause: L10n.Account.askPause
        case .correct: L10n.Account.askWrong
        case .question: L10n.Account.askOther
        }
    }
    public var icon: LucideIcon {
        switch self {
        case .object: .ban
        case .pause: .clock
        case .correct: .pencil
        case .question: .circleHelp
        }
    }
    public var detail: String {
        switch self {
        case .object: L10n.Account.askObjectDetail
        case .pause: L10n.Account.askPauseDetail
        case .correct: L10n.Account.askWrongDetail
        case .question: L10n.Account.askOtherDetail
        }
    }
}

extension LiveSession {
    public func changeUsername(_ name: String) async throws {
        try await call("username_change", ["username": .string(name)])
        try await refreshStatus()
    }

    /// Emails a code to the new address; returns the verification id for `changeEmail`.
    public func sendEmailChangeCode(_ email: String) async throws -> String {
        let result = try await call("email_change_code", ["email": .string(email)])
        guard let id = result["verification_id"].text else { throw CoreError("invalid_verification") }
        return id
    }

    public func changeEmail(_ email: String, verificationId: String, code: String) async throws {
        try await call("email_change", ["email": .string(email), "verification_id": .string(verificationId), "code": .string(code)])
        try await refreshStatus()
    }

    /// Returns the reference. `email`: where a guest wants the answer; an account's is known.
    public func askAboutData(_ kind: DataRequestKind, message: String, email: String?) async throws -> String {
        try await call("data_request", ["kind": .string(kind.rawValue), "message": .string(message),
                                        "email": email.map(JSONValue.string) ?? .null])["id"].string ?? ""
    }
}

public enum AccountCopy {
    /// The word to type before deleting, the same in every language.
    public static let confirmWord = "DELETE" // i18n-ignore: the word to type

    public static func confirms(_ typed: String) -> Bool {
        typed.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == confirmWord
    }

    public static func looksLikeEmail(_ value: String) -> Bool {
        value.range(of: #"^\S+@\S+\.\S+$"#, options: .regularExpression) != nil
    }

    /// What went wrong, in words (web `accountError`).
    public static func errorText(_ error: Error, now: Date = Date()) -> String {
        let text = String(describing: error)
        if let range = text.range(of: #"username_changed_recently_retry_in_\d+s"#, options: .regularExpression),
           let seconds = Double(text[range].filter(\.isNumber)) {
            return L10n.Account.errorUsernameWait(date: L10nFormat.date(now.addingTimeInterval(seconds), template: "dMMMM"))
        }
        if text.contains("username_taken") { return L10n.Account.errorUsernameTaken }
        if text.contains("account_suspended") { return L10n.Account.errorSuspended }
        if text.contains("same_email") { return L10n.Account.errorSameEmail }
        if text.contains("invalid_email") { return L10n.Account.errorEmail }
        if text.contains("account_conflict") { return L10n.Account.errorEmailUsed }
        if text.contains("invalid_verification") { return L10n.Settings.errorInvalidCode }
        if text.contains("rate_limited") || text.contains("too_many_attempts") || text.contains("429") { return L10n.Settings.errorTooManyAttempts }
        return L10n.Common.errorGeneric
    }
}
