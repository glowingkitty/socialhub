// Lock Screen and Dynamic Island views of the app's Live Activities (docs/specs/live-activities.md).
#if os(iOS)
import ActivityKit
import AppIntents
import SocialHubKit
import SwiftUI
import WidgetKit

private let modelsLink = URL(string: "socialhub://models")
private let recordingRed = Color(red: 1, green: 0.271, blue: 0.227)

struct ModelDownloadLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ModelDownloadAttributes.self) { context in
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: symbol(context.state.phase))
                    Text(verbatim: context.attributes.modelName).font(.headline).lineLimit(1)
                    Spacer()
                    Text(percent(context.state)).font(.headline).monospacedDigit()
                }
                ProgressView(value: context.state.fraction)
                HStack {
                    Text(label(context.state.phase, stale: context.isStale))
                    Spacer()
                    Text(sizes(context.state)).monospacedDigit()
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            .padding(16)
            .widgetURL(modelsLink)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: symbol(context.state.phase)).font(.title2)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(verbatim: context.attributes.modelName).font(.headline).lineLimit(1)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(percent(context.state)).monospacedDigit()
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 6) {
                        ProgressView(value: context.state.fraction)
                        HStack {
                            Text(label(context.state.phase, stale: context.isStale))
                            Spacer()
                            Text(sizes(context.state)).monospacedDigit()
                        }
                        .font(.caption).foregroundStyle(.secondary)
                    }
                }
            } compactLeading: {
                Image(systemName: symbol(context.state.phase))
            } compactTrailing: {
                Text(percent(context.state)).monospacedDigit()
            } minimal: {
                ProgressView(value: context.state.fraction).progressViewStyle(.circular)
            }
            .widgetURL(modelsLink)
        }
    }

    private func symbol(_ phase: ModelDownloadPhase) -> String {
        switch phase {
        case .downloading: "arrow.down.circle"
        case .waiting: "wifi.exclamationmark"
        case .verifying: "checkmark.shield"
        case .done: "checkmark.circle.fill"
        case .failed: "exclamationmark.triangle.fill"
        }
    }

    private func label(_ phase: ModelDownloadPhase, stale: Bool) -> String {
        switch phase {
        case .downloading: stale ? L10n.Settings.downloadBackground : L10n.Settings.downloadRunning
        case .waiting: L10n.Settings.summaryWaiting
        case .verifying: L10n.Settings.downloadVerifying
        case .done: L10n.Settings.downloadDone
        case .failed: L10n.Settings.downloadFailed
        }
    }

    private func percent(_ status: ModelDownloadStatus) -> String {
        status.fraction.formatted(.percent.precision(.fractionLength(0)).locale(L10n.locale))
    }

    private func sizes(_ status: ModelDownloadStatus) -> String {
        let style = ByteCountFormatStyle(style: .file, locale: L10n.locale)
        return L10n.Settings.downloadSizes(done: status.received.formatted(style), total: status.total.formatted(style))
    }
}

struct VoiceRecordingLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: VoiceRecordingAttributes.self) { context in
            VStack(spacing: 12) {
                HStack(spacing: 8) {
                    indicator(context.state)
                    Text(verbatim: context.attributes.title ?? L10n.Voice.liveMessage).font(.headline).lineLimit(1)
                    Spacer()
                    clock(context.state).font(.title3)
                }
                buttons(context.attributes.chatId)
            }
            .padding(16)
            .widgetURL(chatLink(context.attributes.chatId))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { indicator(context.state) }
                DynamicIslandExpandedRegion(.center) {
                    Text(verbatim: context.attributes.title ?? L10n.Voice.liveMessage).font(.headline).lineLimit(1)
                }
                DynamicIslandExpandedRegion(.trailing) { clock(context.state) }
                DynamicIslandExpandedRegion(.bottom) { buttons(context.attributes.chatId) }
            } compactLeading: {
                indicator(context.state)
            } compactTrailing: {
                clock(context.state).frame(maxWidth: 48)
            } minimal: {
                indicator(context.state)
            }
            .widgetURL(chatLink(context.attributes.chatId))
        }
    }

    private func chatLink(_ id: String) -> URL { WidgetLink.chat(id).url }

    private func indicator(_ state: VoiceActivityState) -> some View {
        Image(systemName: state.paused ? "pause.circle.fill" : "mic.circle.fill")
            .foregroundStyle(recordingRed)
            .accessibilityLabel(state.paused ? L10n.Voice.livePaused : L10n.Voice.liveRecording)
    }

    @ViewBuilder
    private func clock(_ state: VoiceActivityState) -> some View {
        if state.paused {
            Text(verbatim: Duration.seconds(state.elapsed).formatted(.time(pattern: .minuteSecond))).monospacedDigit()
        } else {
            Text(timerInterval: state.startedAt...state.startedAt.addingTimeInterval(3600), countsDown: false)
                .monospacedDigit().multilineTextAlignment(.trailing)
        }
    }

    private func buttons(_ chatId: String) -> some View {
        HStack(spacing: 12) {
            Button(intent: CancelVoiceRecordingIntent(chatId: chatId)) {
                Label(L10n.Common.cancel, systemImage: "trash").frame(maxWidth: .infinity)
            }
            .tint(.gray)
            Button(intent: SendVoiceRecordingIntent(chatId: chatId)) {
                Label(L10n.Common.send, systemImage: "paperplane.fill").frame(maxWidth: .infinity)
            }
            .tint(recordingRed)
        }
        .buttonStyle(.borderedProminent)
    }
}
#endif

#if os(iOS)
/// "I'm here" on the Lock Screen and in the Dynamic Island (docs/specs/check-ins.md): before the
/// event ("Starts at 10:00"), on now (I'm here / Not now), at a saved space ("At xHain?") and
/// checked in (I left). The upcoming state turns into "on now" by itself: its stale date is the
/// window's opening. No title while app lock is on.
private let checkinGreen = Color(red: 0.204, green: 0.78, blue: 0.349)

struct CheckinLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: CheckinAttributes.self) { context in
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    pin(context.state.phase)
                    Text(verbatim: context.attributes.title ?? L10n.Checkins.checkIn).font(.headline).lineLimit(1)
                    Spacer()
                }
                Text(line(context)).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                buttons(context)
            }
            .padding(16)
            .widgetURL(WidgetLink.section(.people).url)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { pin(context.state.phase).font(.title2) }
                DynamicIslandExpandedRegion(.center) {
                    Text(verbatim: context.attributes.title ?? L10n.Checkins.checkIn).font(.headline).lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 8) {
                        Text(line(context)).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        buttons(context)
                    }
                }
            } compactLeading: {
                pin(context.state.phase)
            } compactTrailing: {
                if phase(context) == .checkedIn {
                    Image(systemName: "checkmark").foregroundStyle(checkinGreen)
                } else {
                    Text(verbatim: L10n.Checkins.imHere).font(.caption2).lineLimit(1)
                }
            } minimal: {
                pin(context.state.phase)
            }
            .widgetURL(WidgetLink.section(.people).url)
        }
    }

    /// The shown phase: an upcoming activity past its stale date is on now.
    private func phase(_ context: ActivityViewContext<CheckinAttributes>) -> Checkins.LivePhase {
        context.state.phase == .upcoming && context.isStale ? .onNow : context.state.phase
    }

    private func line(_ context: ActivityViewContext<CheckinAttributes>) -> String {
        switch phase(context) {
        case .checkedIn:
            return L10n.Checkins.youreHereUntil(time: context.state.endsAt.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(L10n.locale)))
        case .onNow:
            if context.attributes.kind == .space, let title = context.attributes.title { return L10n.Checkins.liveNear(space: title) }
            return L10n.Checkins.liveOnNow
        case .upcoming:
            return L10n.Checkins.liveUpcoming(time: (context.state.startsAt ?? context.state.endsAt).formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(L10n.locale)))
        }
    }

    private func pin(_ phase: Checkins.LivePhase) -> some View {
        Image(systemName: phase == .checkedIn ? "mappin.circle.fill" : "mappin.and.ellipse")
            .foregroundStyle(phase == .checkedIn ? checkinGreen : .primary)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private func buttons(_ context: ActivityViewContext<CheckinAttributes>) -> some View {
        HStack(spacing: 12) {
            if phase(context) == .checkedIn {
                Button(intent: LeftCheckinIntent(kind: context.attributes.kind)) {
                    Label(L10n.Checkins.iLeft, systemImage: "figure.walk.departure").frame(maxWidth: .infinity)
                }
                .tint(.gray)
            } else {
                Button(intent: NotNowCheckinIntent(id: context.attributes.id)) {
                    Label(L10n.Checkins.notNow, systemImage: "xmark").frame(maxWidth: .infinity)
                }
                .tint(.gray)
                Button(intent: CheckInIntent(id: context.attributes.id, kind: context.attributes.kind)) {
                    Label(L10n.Checkins.imHere, systemImage: "hand.wave.fill").frame(maxWidth: .infinity)
                }
                .tint(checkinGreen)
            }
        }
        .buttonStyle(.borderedProminent)
    }
}
#endif
