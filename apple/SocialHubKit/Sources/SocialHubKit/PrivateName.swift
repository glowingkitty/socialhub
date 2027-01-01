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

    public static var label: String { L10n.Profile.privateNameLabel }
    public static var placeholder: String { L10n.Profile.privateNamePlaceholder }
    public static var help: String { L10n.Profile.privateNameHelp }
    public static var missing: String { L10n.Profile.privateNameMissing }
    public static var tooLong: String { L10n.Profile.privateNameTooLong(max: maxLength) }

    /// Signup step 1 ("Introduce yourself"): the name with the required private photo.
    public static var stepTitle: String { L10n.Profile.stepTitlePrivate }
    public static var stepLead: String { L10n.Profile.stepLeadPrivate }
    public static var stepProgress: String { stepProgress(photoRequired: SignupSteps.facePhotoRequired) }

    public static func stepProgress(photoRequired: Bool) -> String {
        let step = SignupSteps.progress(.privateProfile)
        // The name is still needed, so the step itself isn't called optional.
        guard photoRequired else { return L10n.Profile.stepProgressPlain(index: step.index, total: step.total) }
        return L10n.Profile.stepProgressPrivate(index: step.index, total: step.total)
    }
    public static var stepLater: String { L10n.Profile.stepLaterPrivate }
    public static var stepContinue: String { L10n.Common.continue }
    public static var saving: String { L10n.Profile.saving }

    /// Edit profile: an account's username next to the private name; a guest has no username
    /// (30 Nov 2026) and edits only the name, which it cannot clear.
    public static var formLabel: String { L10n.Profile.namesFormLabel }
    public static var usernameLabel: String { L10n.Profile.usernameLabel }
    public static var usernameHelpAccount: String { L10n.Profile.usernameHelpAccount }
    public static var guestUsernameNote: String { L10n.Profile.guestUsernameNote }

    /// The guest sheet (web LocalProfileForm): the private name under a plainer label.
    public static var sheetLabel: String { L10n.Profile.linkSheetName }
    public static var sheetPlaceholder: String { L10n.Profile.localNamePlaceholder }
    public static var sheetHelp: String { L10n.Profile.localNameHelp }
    public static var saved: String { L10n.Profile.saved }
    public static var savedNotice: String { L10n.Profile.savedNotice }

    /// Empty when the private name can be saved, else why not (web `privateNameProblem`).
    public static func problem(_ value: String, required: Bool) -> String {
        let name = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { return required ? missing : "" }
        if name.count > maxLength { return tooLong }
        return ""
    }

    /// What Edit profile saves: the private name when it changed (web ProfileNamesForm `submit`).
    public struct Change: Equatable, Sendable {
        public var privateName: String?
        public var isEmpty: Bool { privateName == nil }
        public init(privateName: String? = nil) { self.privateName = privateName }
    }

    /// Validates the name (`required` for a guest, whose only name it is); `.failure` carries
    /// the error.
    public static func change(privateName: String, savedPrivateName: String, required: Bool = false) -> Result<Change, ChangeError> {
        let nameError = problem(privateName, required: required)
        if !nameError.isEmpty { return .failure(ChangeError(privateName: nameError)) }
        let trimmed = privateName.trimmingCharacters(in: .whitespacesAndNewlines)
        var change = Change()
        if trimmed != savedPrivateName.trimmingCharacters(in: .whitespacesAndNewlines) { change.privateName = trimmed }
        return .success(change)
    }

    public struct ChangeError: Error, Equatable, Sendable {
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
