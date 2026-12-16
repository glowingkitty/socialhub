// Shared by the app and the widget extension. Names only: never message content, transcripts or keys.
#if os(iOS)
import ActivityKit
import AppIntents
import Foundation
import SocialHubKit

struct ModelDownloadAttributes: ActivityAttributes {
    typealias ContentState = ModelDownloadStatus
    var modelName: String
}

struct VoiceRecordingAttributes: ActivityAttributes {
    typealias ContentState = VoiceActivityState
    var chatId: String
    /// The chat's or person's name; nil while app lock is on.
    var title: String?
}

struct SendVoiceRecordingIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = LocalizedStringResource("common.send", defaultValue: "Send") // i18n-ignore: catalog key
    static let isDiscoverable: Bool = false
    /// Sending from a locked screen needs the person.
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: LocalizedStringResource("voice.liveMessage", defaultValue: "Voice message")) // i18n-ignore: catalog key
    var chatId: String

    init() {}
    init(chatId: String) { self.chatId = chatId }

    @MainActor
    func perform() async throws -> some IntentResult {
        #if !SOCIALHUB_WIDGET
        await VoiceRecordingActivity.shared.send(chatId)
        #endif
        return .result()
    }
}

struct CancelVoiceRecordingIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = LocalizedStringResource("voice.cancelRecording", defaultValue: "Cancel recording") // i18n-ignore: catalog key
    static let isDiscoverable: Bool = false
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: LocalizedStringResource("voice.liveMessage", defaultValue: "Voice message")) // i18n-ignore: catalog key
    var chatId: String

    init() {}
    init(chatId: String) { self.chatId = chatId }

    @MainActor
    func perform() async throws -> some IntentResult {
        #if !SOCIALHUB_WIDGET
        VoiceRecordingActivity.shared.cancel(chatId)
        #endif
        return .result()
    }
}
#endif
