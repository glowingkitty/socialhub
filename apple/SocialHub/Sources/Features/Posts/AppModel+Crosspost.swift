// Cross-posting public posts through the account's own Buffer (docs/specs/crossposting.md): the
// connection as the core shows it (never the key), sending after a public post is published,
// sending what waited (held for review, the paid-partnership answer, the app closed) after
// sign-in and when the app comes back, and the per-post results the author sees. Rules and copy:
// SocialHubKit Crosspost.swift; ops: LiveCrosspost.swift; views: BufferSettingsView.swift,
// CrosspostViews.swift.
//
// Web counterparts: frontend/src/lib/crosspost.ts (bufferState, syncBuffer, resumeSoon,
// sendCrossposts, crosspostResults), frontend/src/lib/backend/real.ts (`crosspost`).
import Foundation
import SocialHubKit

extension AppModel {
    /// The signed-in live session that can use Buffer (guests and the demo can't).
    var bufferSession: LiveSession? {
        guard let live = guest.live, live.isSignedIn else { return nil }
        return live
    }

    /// After signing in: the synced connection; then send cross-posts that waited for publishing.
    func syncBuffer() async {
        guard let live = bufferSession else {
            buffer = nil
            return
        }
        buffer = try? await live.bufferConnection()
        lastCrosspostResume = .distantPast
        resumeCrosspostsSoon()
    }

    /// Sends cross-posts whose post was published meanwhile (at most every two minutes; web `resumeSoon`).
    func resumeCrosspostsSoon(now: Date = Date()) {
        guard let live = bufferSession, buffer?.connected == true,
              now.timeIntervalSince(lastCrosspostResume) >= Crosspost.resumeInterval else { return }
        lastCrosspostResume = now
        Task { await updateCrosspostResults(live) }
    }

    /// After the paid-partnership answer published a post: send what waited for it at once.
    func resumeCrosspostsNow() {
        guard let live = bufferSession, buffer?.connected == true else { return }
        lastCrosspostResume = Date()
        Task { await updateCrosspostResults(live) }
    }

    private func updateCrosspostResults(_ live: LiveSession) async {
        if let updated = try? await live.resumeCrosspostResults() {
            crosspostResults.merge(updated) { _, latest in latest }
        }
    }

    /// Remembers the composer's choice as the account's defaults (encrypted settings, every device).
    func chooseBuffer(defaults: [String]? = nil, mode: CrosspostMode? = nil, didSave: @escaping () -> Void = {}) {
        guard let live = bufferSession else { return }
        if var current = buffer {
            if let defaults { current.defaults = defaults }
            if let mode { current.mode = mode }
            buffer = current
        }
        Task {
            if let next = try? await live.chooseBuffer(defaults: defaults, mode: mode) {
                guard live === bufferSession else { return }
                buffer = next
                didSave()
            }
        }
    }

    /// Sends a just-published public post to Buffer in the background and says how it went.
    func sendCrossposts(postId: String, channels: [String], mode: CrosspostMode) {
        guard let live = bufferSession, !postId.isEmpty, !channels.isEmpty else { return }
        Task {
            do {
                let result = try await live.crosspost(postId: postId, channels: channels, mode: mode)
                crosspostResults[postId] = result.rows
                notify(Crosspost.sentMessage(result, mode: mode))
            } catch {
                notify(Crosspost.errorText(error, fallback: L10n.Crosspost.sendError))
            }
        }
    }

    /// Retry from the own post's results; the sentence to show when it fails.
    func retryCrossposts(postId: String, channels: [String]) async -> String? {
        guard let live = bufferSession else { return Crosspost.errorText("account_required") }
        do {
            crosspostResults[postId] = try await live.retryCrosspost(postId: postId, channels: channels).rows
            return nil
        } catch {
            return Crosspost.errorText(error, fallback: L10n.Crosspost.retryError)
        }
    }
}
