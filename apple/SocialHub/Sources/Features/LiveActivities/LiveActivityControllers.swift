// Starts, updates and ends the app's Live Activities (docs/specs/live-activities.md). Native only.
#if os(iOS)
import ActivityKit
import Foundation
import SocialHubKit
import UIKit

/// The summary model download. Started while the app is open; updated by the background session's
/// delegate, which only runs while the app does.
@MainActor
final class ModelDownloadActivity {
    static let shared = ModelDownloadActivity()
    private var activity: Activity<ModelDownloadAttributes>?
    private var throttle = ActivityThrottle()
    /// Without a fresh update for this long the widget says the download goes on in the background.
    private static let staleAfter: TimeInterval = 30

    func update(model: String, _ status: ModelDownloadStatus) {
        if activity == nil {
            activity = Activity<ModelDownloadAttributes>.activities.first { $0.attributes.modelName == model }
        }
        guard throttle.shouldSend(status, at: Date()) else { return }
        let content = content(status)
        if let activity {
            Task { await activity.update(content) }
        } else if ActivityAuthorizationInfo().areActivitiesEnabled {
            // Fails in the background; the next update with the app open starts it.
            activity = try? Activity.request(attributes: ModelDownloadAttributes(modelName: model), content: content)
        }
    }

    /// `status` nil: cancelled, so the activity goes away at once.
    func end(_ status: ModelDownloadStatus?) {
        let ending = Activity<ModelDownloadAttributes>.activities
        activity = nil
        throttle = ActivityThrottle()
        let final = status.map(content)
        Task {
            for activity in ending {
                await activity.end(final, dismissalPolicy: final == nil ? .immediate : .after(Date().addingTimeInterval(8)))
            }
        }
    }

    private func content(_ status: ModelDownloadStatus) -> ActivityContent<ModelDownloadStatus> {
        ActivityContent(state: status, staleDate: status.phase == .downloading ? Date().addingTimeInterval(Self.staleAfter) : nil)
    }
}

/// The voice message being recorded (`VoiceSession.live`).
@MainActor
final class VoiceRecordingActivity {
    static let shared = VoiceRecordingActivity()
    private var activity: Activity<VoiceRecordingAttributes>?
    private var state: VoiceActivityState?
    private weak var model: AppModel?

    func attach(_ model: AppModel) {
        self.model = model
        // A recording doesn't survive the app being closed, so neither does its activity.
        end()
        for stale in Activity<VoiceRecordingAttributes>.activities { Task { await stale.end(nil, dismissalPolicy: .immediate) } }
        model.voice.onLiveChange = { [weak self] live in self?.changed(live) }
    }

    private func changed(_ live: VoiceSession.Live?) {
        guard let live else { return end() }
        // Nothing to show until the microphone runs; finishing keeps the last state.
        guard live.phase == .recording || live.phase == .paused,
              let next = VoiceActivityState.next(after: state, paused: live.phase == .paused,
                                                 elapsed: live.elapsed, now: Date()) else { return }
        state = next
        let content = ActivityContent(state: next, staleDate: nil)
        if let activity {
            Task { await activity.update(content) }
        } else if ActivityAuthorizationInfo().areActivitiesEnabled, model?.appLock.quiet != true {
            // Lockdown (LD-11): no Live Activity for a recording.
            let title = model?.appLock.hidesContent == false ? live.title : nil
            activity = try? Activity.request(attributes: VoiceRecordingAttributes(chatId: live.chatId, title: title),
                                             content: content)
        }
    }

    private func end() {
        state = nil
        guard let ending = activity else { return }
        activity = nil
        Task { await ending.end(nil, dismissalPolicy: .immediate) }
    }

    func send(_ chatId: String) async {
        guard let model, model.voice.live?.chatId == chatId,
              let preview = await model.voice.stop() else { return }
        // Like Release or Send in the composer; a failure shows in the chat like any other send.
        // The recording stopped, so the audio session no longer keeps the app running.
        let assertion = UIApplication.shared.beginBackgroundTask(withName: "Voice message send") // i18n-ignore: system label
        model.sendChatMedia("", sources: [], attachments: [preview.upload], in: chatId)
        model.voice.clearPreview(chatId)
        Task { @MainActor in
            // Until the upload is done, within the time the system grants.
            for _ in 0..<50 {
                try? await Task.sleep(for: .milliseconds(500))
                let uploading = model.conversation(chatId)?.messages.contains { $0.upload != nil } == true
                if !uploading { break }
            }
            UIApplication.shared.endBackgroundTask(assertion)
        }
    }

    func cancel(_ chatId: String) {
        guard model?.voice.live?.chatId == chatId else { return }
        model?.voice.cancel()
    }
}
#endif
