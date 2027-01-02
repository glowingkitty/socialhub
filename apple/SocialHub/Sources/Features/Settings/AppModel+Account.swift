// Settings → Account: the username, the email and questions about one's data, live through the shared
// core and in the fixture demo on this device only.
//
// Web counterpart: frontend/src/lib/backend/real.ts and fixtures.ts (account)
import Foundation
import SocialHubKit

struct EmailChange: Equatable {
    var email: String
    var verificationId: String
}

extension AppModel {
    /// Username and email exist: an account, or the demo, which stands for one.
    var hasAccountNames: Bool { guest.isLive ? securityAccount != nil : !GuestPreviewLabel.fixtureGuest }

    /// Without the @.
    var accountUsername: String {
        if guest.isLive { return guest.username }
        return demoUsername ?? state.me.handle.replacingOccurrences(of: "@", with: "")
    }

    var accountEmail: String { guest.isLive ? guest.live?.status?.email ?? "" : demoEmail }

    func changeUsername(_ name: String) async throws {
        if let live = securityAccount { try await live.changeUsername(name) } else { demoUsername = name }
        settingsAccountPage = nil
        notify(L10n.Account.usernameSaved(username: name))
    }

    func emailChanged(to email: String) {
        securitySheet = nil
        emailChange = nil
        settingsAccountPage = nil
        notify(L10n.Account.emailSaved(email: email))
    }

    /// Returns the reference.
    func askAboutData(_ kind: DataRequestKind, message: String, email: String?) async throws -> String {
        guard let live = guest.live else { return "demo" }
        return try await live.askAboutData(kind, message: message, email: email)
    }
}
