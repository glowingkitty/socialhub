// The app's language for the server (docs/i18n.md): sent through the live core on start, after
// sign-in and whenever Settings → Language changes (`L10n.didChange`), so emails and push texts
// are written in it. Failures are logged; the server falls back to English.
//
// Web counterpart: frontend/src/lib/backend/language-sync.ts
import Foundation
import SocialHubKit

@MainActor
final class LanguageSync {
    static let shared = LanguageSync()

    private weak var model: AppModel?
    private var observer: NSObjectProtocol?

    /// Sends the language now and on every later change.
    func sync(_ model: AppModel) async {
        self.model = model
        if observer == nil {
            observer = NotificationCenter.default.addObserver(forName: L10n.didChange, object: nil, queue: .main) { _ in
                Task { @MainActor in await LanguageSync.shared.send() }
            }
        }
        await send()
    }

    private func send() async {
        guard let live = model?.guest.live else { return }
        do {
            try await live.sendLanguage(L10n.language)
        } catch {
            print("language: sync failed: \(error)")
        }
    }
}
