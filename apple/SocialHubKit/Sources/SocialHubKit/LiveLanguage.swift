// The UI language for the server (docs/i18n.md): the core sends it with every request
// (`Accept-Language`, so a signup code email is in this language) and stores it on the account
// when signed in, so emails and push texts use it. Same core op as the web.
//
// Web counterpart: frontend/src/lib/backend/language-sync.ts
import Foundation

extension LiveSession {
    /// Sends the app's language (`L10n.language`, e.g. `de`) to the core.
    public func sendLanguage(_ code: String) async throws {
        try await call("language", ["language": .string(code)])
    }
}
