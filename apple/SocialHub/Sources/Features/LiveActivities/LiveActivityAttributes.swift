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

/// An event or saved space to check in at (docs/specs/check-ins.md): before the event (title,
/// space, times and a countdown, with Navigate), on now ("did you arrive?") or checked in ("I
/// left"). `title` and `place` are nil while app lock is on.
struct CheckinAttributes: ActivityAttributes, Hashable {
    struct ContentState: Codable, Hashable {
        var phase: Checkins.LivePhase
        var startsAt: Date?
        /// When this activity ends (the day's part of the event, at most 8 hours).
        var endsAt: Date
        /// The event's own end, for the "14:00–18:00" line.
        var eventEndsAt: Date? = nil
        /// Directions in the default maps app (Settings → Appearance), built in the app.
        var navigate: URL? = nil
    }
    enum Kind: String, Codable, Hashable { case event, space }
    var id: String
    var kind: Kind
    var title: String?
    /// The space or venue (public events with a visible address only).
    var place: String? = nil
}

struct CheckInIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = LocalizedStringResource("checkins.imHere", defaultValue: "I'm here") // i18n-ignore: catalog key
    static let isDiscoverable: Bool = false
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: LocalizedStringResource("checkins.checkIn", defaultValue: "Check in")) // i18n-ignore: catalog key
    var id: String
    @Parameter(title: LocalizedStringResource("checkins.checkIn", defaultValue: "Check in")) // i18n-ignore: catalog key
    var kind: String

    init() {}
    init(id: String, kind: CheckinAttributes.Kind) { self.id = id; self.kind = kind.rawValue }

    @MainActor
    func perform() async throws -> some IntentResult {
        #if !SOCIALHUB_WIDGET
        await CheckinActivity.shared.checkIn(id: id, kind: CheckinAttributes.Kind(rawValue: kind) ?? .event)
        #endif
        return .result()
    }
}

struct NotNowCheckinIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = LocalizedStringResource("checkins.notNow", defaultValue: "Not now") // i18n-ignore: catalog key
    static let isDiscoverable: Bool = false

    @Parameter(title: LocalizedStringResource("checkins.checkIn", defaultValue: "Check in")) // i18n-ignore: catalog key
    var id: String

    init() {}
    init(id: String) { self.id = id }

    @MainActor
    func perform() async throws -> some IntentResult {
        #if !SOCIALHUB_WIDGET
        CheckinActivity.shared.notNow(id)
        #endif
        return .result()
    }
}

struct LeftCheckinIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = LocalizedStringResource("checkins.iLeft", defaultValue: "I left") // i18n-ignore: catalog key
    static let isDiscoverable: Bool = false
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: LocalizedStringResource("checkins.checkIn", defaultValue: "Check in")) // i18n-ignore: catalog key
    var kind: String

    init() {}
    init(kind: CheckinAttributes.Kind) { self.kind = kind.rawValue }

    @MainActor
    func perform() async throws -> some IntentResult {
        #if !SOCIALHUB_WIDGET
        await CheckinActivity.shared.left(CheckinAttributes.Kind(rawValue: kind) ?? .event)
        #endif
        return .result()
    }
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
