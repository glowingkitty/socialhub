// The private name (docs/specs/private-profile.md "Private name"): how someone introduces
// themselves (e.g. Christopher), separate from the public username. It is `shared.name` in the
// end-to-end encrypted private profile; scanners get it as the new contact's name and
// connections see it instead of the username (peer card `private_name`). This file holds the
// copy, the field rule and the Edit profile change; storage and encryption are the shared Rust
// core's (`profile_private_name_set`).
//
// Web counterparts: frontend/src/lib/components/PrivateNameField.tsx (PRIVATE_NAME_MAX,
// privateNameProblem, copy), frontend/src/lib/components/ProfileNamesForm.tsx (submit),
// frontend/src/lib/components/ProfilePhotosStep.tsx (step 1 copy), frontend/src/lib/backend/real.ts (peerName)
import Foundation

public enum PrivateName {
    /// The longest private name the field accepts (the core allows 200; names are short).
    public static let maxLength = 80

    public static let label = "Private name"
    public static let placeholder = "e.g. Christopher"
    public static let help = "How you introduce yourself. People you meet see it instead of your username. End-to-end encrypted."
    public static let missing = "Add the name you introduce yourself with."
    public static var tooLong: String { "Use at most \(maxLength) characters." }

    /// Signup step 1 ("Introduce yourself"): the name with the optional private photo.
    public static let stepTitle = "Introduce yourself"
    public static let stepLead = "Your private name and photo are for people you meet, so they know it’s really you."
    public static let stepProgress = "Step 1 of 2 · photo optional"
    public static let stepLater = "You can change both any time in Edit profile."
    public static let stepContinue = "Continue"
    public static let saving = "Saving…"

    /// Edit profile: the username next to the private name.
    public static let formLabel = "Your names"
    public static let usernameLabel = "Username"
    public static let usernameHelpGuest = "Public. Your connections receive a new username end-to-end encrypted."
    public static let usernameHelpAccount = "Public: everyone can find you by it."
    public static let saved = "Saved."
    public static let savedNotice = "Saved. Your connections see it end-to-end encrypted."

    /// Empty when the private name can be saved, else why not (web `privateNameProblem`).
    public static func problem(_ value: String, required: Bool) -> String {
        let name = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { return required ? missing : "" }
        if name.count > maxLength { return tooLong }
        return ""
    }

    /// What Edit profile saves: only the values that changed (web ProfileNamesForm `submit`).
    public struct Change: Equatable, Sendable {
        public var username: String?
        public var privateName: String?
        public var isEmpty: Bool { username == nil && privateName == nil }
        public init(username: String? = nil, privateName: String? = nil) {
            self.username = username; self.privateName = privateName
        }
    }

    /// Validates both fields; `.failure` carries the username and private-name errors.
    public static func change(username: String, savedUsername: String, usernameEditable: Bool,
                              privateName: String, savedPrivateName: String) -> Result<Change, ChangeError> {
        let usernameError = usernameEditable ? LocalUsername.problem(username) : ""
        let nameError = problem(privateName, required: false)
        if !usernameError.isEmpty || !nameError.isEmpty { return .failure(ChangeError(username: usernameError, privateName: nameError)) }
        let trimmed = privateName.trimmingCharacters(in: .whitespacesAndNewlines)
        var change = Change()
        if usernameEditable && username != savedUsername { change.username = username }
        if trimmed != savedPrivateName.trimmingCharacters(in: .whitespacesAndNewlines) { change.privateName = trimmed }
        return .success(change)
    }

    public struct ChangeError: Error, Equatable, Sendable {
        public var username: String
        public var privateName: String
    }

    /// The name a person is shown by (web real.ts `peerName`): a connection's private name, else
    /// the username they sent end-to-end encrypted, else the account username.
    public static func display(privateName: String?, cardName: String?, username: String?) -> String? {
        for candidate in [privateName, cardName, username] {
            if let candidate, !candidate.isEmpty { return candidate }
        }
        return nil
    }
}
