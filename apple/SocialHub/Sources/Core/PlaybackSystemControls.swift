import Foundation
import MediaPlayer

/// One owner of the app's system transport at a time.
@MainActor
final class PlaybackSystemControls {
    private static var owner: PlaybackSystemControls?
    private var targets: [(MPRemoteCommand, Any)] = []
    private var session = UUID()
    private var onReplaced: (() -> Void)?

    var ownsTransport: Bool { Self.owner === self }

    func claim(play: @escaping @MainActor () -> Void,
               pause: @escaping @MainActor () -> Void,
               toggle: @escaping @MainActor () -> Void,
               next: (@MainActor () -> Void)? = nil,
               previous: (@MainActor () -> Void)? = nil,
               onReplaced: @escaping () -> Void) {
        if let previousOwner = Self.owner, previousOwner !== self {
            let replaced = previousOwner.onReplaced
            previousOwner.clear()
            replaced?()
        }
        guard !ownsTransport else { return }
        Self.owner = self
        session = UUID()
        let session = session
        self.onReplaced = onReplaced
        let commands = MPRemoteCommandCenter.shared()
        let handlers: [(MPRemoteCommand, (@MainActor () -> Void)?)] = [
            (commands.playCommand, play), (commands.pauseCommand, pause), (commands.stopCommand, pause),
            (commands.togglePlayPauseCommand, toggle), (commands.nextTrackCommand, next),
            (commands.previousTrackCommand, previous),
        ]
        for (command, handler) in handlers {
            command.isEnabled = handler != nil
            guard let handler else { continue }
            let target = command.addTarget { [weak self] _ in
                Task { @MainActor in
                    guard let self, self.ownsTransport, self.session == session else { return }
                    handler()
                }
                return .success
            }
            targets.append((command, target))
        }
    }

    func publish(title: String, rate: Double, elapsed: Double? = nil, duration: Double? = nil,
                 next: Bool = false, previous: Bool = false) {
        guard ownsTransport else { return }
        let commands = MPRemoteCommandCenter.shared()
        commands.nextTrackCommand.isEnabled = next
        commands.previousTrackCommand.isEnabled = previous
        var info: [String: Any] = [MPMediaItemPropertyTitle: title, MPNowPlayingInfoPropertyPlaybackRate: rate]
        if let elapsed, elapsed.isFinite { info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = elapsed }
        if let duration, duration.isFinite { info[MPMediaItemPropertyPlaybackDuration] = duration }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        #if os(macOS)
        MPNowPlayingInfoCenter.default().playbackState = rate > 0 ? .playing : .paused
        #endif
    }

    func clear() {
        guard ownsTransport else { return }
        Self.owner = nil
        for (command, target) in targets {
            command.removeTarget(target)
            command.isEnabled = false
        }
        targets.removeAll()
        onReplaced = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        #if os(macOS)
        MPNowPlayingInfoCenter.default().playbackState = .stopped
        #endif
    }
}
