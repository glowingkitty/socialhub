// Call transcription on the call screen and in the chat (docs/specs/voice-transcription.md "D.
// Calls"): the Transcribe toggle with its glow while the call is transcribed (for everyone in
// the call), the inline consent prompt, the status line, and the transcript item in the chat.
//
// Web counterparts: frontend/src/lib/components/CallScreen.tsx (`.call-transcribe`,
// `.call-transcribe-prompt`, `.call-transcribe-status`), CallTranscribe.css, CallTranscript.tsx.
import SwiftUI
import SocialHubKit

/// The Transcribe toggle in the call controls: on with a subtle glow while transcription runs or is
/// paused (a constant reminder for everyone), dashed while someone is being asked.
struct CallTranscribeToggle: View {
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    let call: CallView
    let calls: any CallSurface
    var size: CGFloat = 68
    var labelInk: Color? = nil
    @State private var breathe = false
    /// The greyed-out toggle was tapped: why it can't start here (web: the note under the controls).
    @State private var explain = false

    var body: some View {
        let t = call.transcribe ?? CallTranscribe(participants: [])
        let on = t.on
        let pending = t.status == .asking || t.status == .asked
        let action = t.toggleAction(canTranscribe: call.canTranscribe)
        Button {
            calls.refreshTranscribeReady()
            if (calls.current?.transcribe ?? t).toggleAction(canTranscribe: calls.current?.canTranscribe ?? false) == nil {
                explain.toggle()
            } else {
                Task { await calls.toggleTranscribe() }
            }
        } label: {
            VStack(spacing: 8) {
                Image(systemName: "text.bubble").font(.system(size: size * 0.36, weight: .semibold))
                    .foregroundStyle(on ? Color.white : theme.ink)
                    .frame(width: size, height: size)
                    .background(Circle().fill(on ? theme.accent : theme.surface))
                    .overlay {
                        Circle().strokeBorder(pending ? theme.accent : theme.line,
                                              style: StrokeStyle(lineWidth: pending ? 1.5 : 1, dash: pending ? [4, 3] : []))
                    }
                    // The glow: everyone in the call sees it while the call is transcribed.
                    .background {
                        if on {
                            Circle().fill(theme.accent.opacity(0.32))
                                .blur(radius: breathe ? 14 : 9)
                                .scaleEffect(breathe ? 1.32 : 1.18)
                        }
                    }
                    .shadow(color: .black.opacity(0.14), radius: 6, y: 3)
                    .opacity(action == nil ? 0.45 : 1)
                // The label may be wider than the circle; the button keeps the circle's width so the
                // controls stay on one row on phones (web CallTranscribe.css, max-width 480px).
                Text(on ? CallTranscribeText.labelOn : CallTranscribeText.label).font(.lexend(size < 60 ? 12 : 14))
                    .lineLimit(1).fixedSize()
                    .foregroundStyle(action == nil ? theme.muted : labelInk ?? theme.ink)
                    .frame(width: size)
            }
        }
        .buttonStyle(.pressable)
        // Greyed out, not disabled: a tap explains why (the person can still allow when asked).
        .popover(isPresented: $explain, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 8) {
                Text(CallTranscribeText.modelMissing).font(.lexend(15)).foregroundStyle(theme.ink)
                Text(CallTranscribeText.canStillAllow).font(.lexend(13)).foregroundStyle(theme.muted)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 300, alignment: .leading)
            .padding(16)
            .presentationCompactAdaptation(.popover)
            .accessibilityIdentifier("call-transcribe-unavailable")
        }
        .onChange(of: action == nil) { _, unavailable in if !unavailable { explain = false } }
        .onAppear { animate(on) }
        .onChange(of: on) { _, value in animate(value) }
        .accessibilityLabel(CallTranscribeText.toggleLabel(t, canTranscribe: call.canTranscribe))
        .accessibilityAddTraits(on || t.status == .asking ? [.isToggle, .isSelected] : [.isToggle])
        .accessibilityIdentifier("call-transcribe")
        .accessibilityValue(on ? L10n.Common.on : action == nil ? L10n.Calls.a11yUnavailable : L10n.Common.off)
        .accessibilityHint(action == nil ? L10n.Calls.a11yTranscribeExplainHint : "")
    }
    private func animate(_ on: Bool) {
        guard on, !reduced else { breathe = false; return }
        withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) { breathe = true }
    }
}

/// Above the controls: the consent prompt when this device is asked, else the status line.
struct CallTranscribeArea: View {
    @Environment(\.theme) private var theme
    let call: CallView
    let calls: any CallSurface
    let video: Bool

    var body: some View {
        if call.phase == .active, let t = call.transcribe {
            let text = CallTranscribeText.status(t, me: call.me) { id in id == call.me ? L10n.Calls.you : call.group?.participants.first { $0.id == id }?.name ?? call.title }
            if t.status == .asked {
                VStack(spacing: 6) {
                    Text(CallTranscribeText.prompt).font(.lexend(15, .semibold)).foregroundStyle(theme.ink)
                        .multilineTextAlignment(.center)
                    if let text {
                        Text(text).font(.lexend(13)).foregroundStyle(theme.muted).multilineTextAlignment(.center)
                    }
                    HStack(spacing: 10) {
                        Button { Task { await calls.transcribe(.decline) } } label: {
                            Text(CallTranscribeText.decline).font(.lexend(15, .semibold)).foregroundStyle(theme.ink)
                                .frame(minWidth: 112, minHeight: 44)
                                .background(Capsule().fill(theme.surface))
                                .overlay(Capsule().strokeBorder(theme.line))
                        }
                        .buttonStyle(.pressable)
                        .accessibilityIdentifier("call-transcribe-decline")
                        Button { Task { await calls.transcribe(.allow) } } label: {
                            Text(CallTranscribeText.allow).font(.lexend(15, .semibold)).foregroundStyle(theme.page)
                                .frame(minWidth: 112, minHeight: 44)
                                .background(Capsule().fill(theme.ink))
                        }
                        .buttonStyle(.pressable)
                        .accessibilityIdentifier("call-transcribe-allow")
                    }
                    .padding(.top, 6)
                }
                .padding(.horizontal, 16).padding(.vertical, 14)
                .frame(maxWidth: 420)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(theme.surface))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(theme.accent.opacity(0.55)))
                .shadow(color: .black.opacity(0.14), radius: 12, y: 4)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(CallTranscribeText.prompt)
                .accessibilityIdentifier("call-transcribe-prompt")
            } else if let text {
                HStack(spacing: 8) {
                    if t.on {
                        Circle().fill(theme.accent).frame(width: 9, height: 9)
                            .shadow(color: theme.accent.opacity(0.6), radius: 4)
                            .accessibilityHidden(true)
                    }
                    Text(text).font(.lexend(14, t.on ? .semibold : .regular))
                        .foregroundStyle(video ? Color.white : t.on ? theme.ink : theme.muted)
                        .multilineTextAlignment(.center)
                }
                .shadow(color: video ? .black.opacity(0.5) : .clear, radius: 3)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.updatesFrequently)
                .accessibilityIdentifier("call-transcribe-status")
            }
        }
    }
}

/// The AI sparkle (web `Sparkle` in CallSummary.tsx): the same original four-point shapes.
struct CallSummarySparkle: View {
    var size: CGFloat = 15
    var body: some View {
        Canvas { context, canvas in
            let s = canvas.width / 16
            var path = Path()
            func star(_ points: [(CGFloat, CGFloat)]) {
                path.move(to: CGPoint(x: points[0].0 * s, y: points[0].1 * s))
                for point in points.dropFirst() { path.addLine(to: CGPoint(x: point.0 * s, y: point.1 * s)) }
                path.closeSubpath()
            }
            star([(6, 3.5), (7.5, 8), (12, 9.5), (7.5, 11), (6, 15.5), (4.5, 11), (0, 9.5), (4.5, 8)])
            star([(13, 0.5), (14, 3.5), (16, 4.5), (14, 5.5), (13, 8.5), (12, 5.5), (10, 4.5), (12, 3.5)])
            context.fill(path, with: .foreground)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// A call's AI summary in its message bubble (web `CallSummary`): the sparkle, "AI summary of the
/// call", the bullets made on a participant's device, and which on-device model made them.
struct CallSummaryView: View {
    @Environment(\.theme) private var theme
    let summary: CallSummaryRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                CallSummarySparkle()
                Text(L10n.Calls.summaryTitle).font(.lexend(15, .bold))
            }
            .foregroundStyle(theme.ink)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            ForEach(Array(summary.bullets.enumerated()), id: \.offset) { _, bullet in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("•").font(.lexend(14.5)) // i18n-ignore: bullet glyph
                    Text(bullet).font(.lexend(14.5)).fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(theme.ink)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("call-summary-bullet")
            }
            Text(summary.note).font(.lexend(12)).foregroundStyle(theme.muted)
        }
        .frame(minWidth: 220, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("call-summary")
    }
}

/// A call's transcript in its message bubble (web `CallTranscript`): one item per call with the
/// sections, each expandable, and who said what ("You" or the person's name). A rough one (made in
/// a browser) says so; its AI summary is its own message, and until there is one a note says it
/// comes once a device that can make one opens the chat (`summaryPending`).
struct CallTranscriptView: View {
    @Environment(\.theme) private var theme
    let transcript: CallTranscriptRecord
    /// In a one-to-one chat: the other person's name for their lines.
    let otherName: String?
    let name: (String) -> String
    var summaryPending = false
    @State private var open: Set<Int> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label { Text(transcript.title).font(.lexend(15, .bold)) } icon: { Image(systemName: "text.bubble") }
                .foregroundStyle(theme.ink)
            Text(transcript.note).font(.lexend(12)).foregroundStyle(theme.muted)
            if transcript.rough {
                Text(L10n.Calls.transcriptRough).font(.lexend(12)).foregroundStyle(theme.muted)
                    .accessibilityIdentifier("call-transcript-rough")
            }
            ForEach(Array(transcript.sections.enumerated()), id: \.offset) { index, section in
                Divider().overlay(theme.line)
                Button {
                    if open.contains(index) { open.remove(index) } else { open.insert(index) }
                } label: {
                    HStack(alignment: .firstTextBaseline) {
                        Image(systemName: open.contains(index) ? "chevron.down" : "chevron.right").font(.system(size: 11, weight: .semibold))
                        Text(L10n.Calls.transcriptSection(number: index + 1)).font(.lexend(14, .semibold))
                        Spacer(minLength: 12)
                        Text(sectionDetail(section))
                            .font(.lexend(12)).foregroundStyle(theme.muted)
                    }
                    .foregroundStyle(theme.ink)
                    .frame(minHeight: 36)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.pressableFlat)
                .accessibilityAddTraits(open.contains(index) ? [.isSelected] : [])
                .accessibilityHint(open.contains(index) ? L10n.Calls.a11yCollapseSection : L10n.Calls.a11yExpandSection)
                .accessibilityIdentifier("call-transcript-section")
                if open.contains(index) {
                    if section.lines.isEmpty {
                        Text(L10n.Calls.transcriptSectionEmpty).font(.lexend(13)).foregroundStyle(theme.muted)
                    } else {
                        ForEach(Array(section.lines.enumerated()), id: \.offset) { _, line in
                            (Text(speaker(line.speaker)).font(.lexend(14.5, .bold)) + Text("  " + line.text).font(.lexend(14.5)))
                                .foregroundStyle(theme.ink)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("call-transcript-line")
                        }
                    }
                }
            }
            if transcript.truncated {
                Text(L10n.Calls.transcriptTruncated).font(.lexend(12)).foregroundStyle(theme.muted)
            }
            if summaryPending {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    CallSummarySparkle(size: 12)
                    Text(L10n.Calls.summaryPending).font(.lexend(12)).fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(theme.muted)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("call-transcript-summary-pending")
            }
        }
        .frame(minWidth: 220, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("call-transcript")
    }
    private func sectionDetail(_ section: CallTranscriptSection) -> String {
        let time = ChatMessages.clock(Date(timeIntervalSince1970: section.startedAt / 1000), timeZone: .current)
        return L10n.Calls.transcriptSectionDetail(time: time, duration: CallText.historyDuration(section.seconds))
    }
    private func speaker(_ id: String) -> String {
        if id == "me" { return L10n.Calls.you }
        return otherName ?? name(id)
    }
}
