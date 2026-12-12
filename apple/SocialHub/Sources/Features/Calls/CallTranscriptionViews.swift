// Call transcription on the call screen and in the chat (docs/specs/voice-transcription.md "D.
// Calls"): the Transcribe toggle with its glow while the call is transcribed (for everyone in
// the call), the inline consent prompt, the status line, and the transcript item in the chat.
//
// Web counterparts: frontend/src/lib/components/CallScreen.tsx (`.call-transcribe`,
// `.call-transcribe-prompt`, `.call-transcribe-status`), CallTranscribe.css, CallTranscript.tsx.
import SwiftUI
import UniformTypeIdentifiers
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

/// A call's transcript in its message bubble (web `CallTranscript`): one continuous transcript
/// (no sections), each line with its time, the speaker's small picture and name ("You" or the
/// person's name). Collapsed to the first lines by default; expanding shows everything and a
/// Download button that makes a text file with times and names on this device and hands it to the
/// share sheet (iPhone, iPad) or the save panel (Mac). A rough one (made in a browser) says so; its
/// AI summary is its own message, and until there is one a note says it comes once a device that
/// can make one opens the chat (`summaryPending`).
struct CallTranscriptView: View {
    static let collapsedLines = 3
    @Environment(\.theme) private var theme
    let transcript: CallTranscriptRecord
    /// In a one-to-one chat: the other person's name for their lines.
    let otherName: String?
    let name: (String) -> String
    /// The speaker's person (picture); nil shows the initials placeholder.
    var person: (String) -> Person? = { _ in nil }
    var summaryPending = false
    @State private var open = false
    #if os(macOS)
    @State private var saving = false
    #endif

    var body: some View {
        let entries = transcript.entries
        VStack(alignment: .leading, spacing: 4) {
            Label { Text(transcript.title).font(.lexend(15, .bold)) } icon: { Image(systemName: "text.bubble") }
                .foregroundStyle(theme.ink)
                .accessibilityIdentifier("call-transcript-title")
            Text(transcript.note).font(.lexend(12)).foregroundStyle(theme.muted)
            if transcript.rough {
                Text(L10n.Calls.transcriptRough).font(.lexend(12)).foregroundStyle(theme.muted)
                    .accessibilityIdentifier("call-transcript-rough")
            }
            if entries.isEmpty {
                Text(L10n.Calls.transcriptEmpty).font(.lexend(13)).foregroundStyle(theme.muted)
            } else {
                Divider().overlay(theme.line).padding(.top, 4)
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array((open ? entries : Array(entries.prefix(Self.collapsedLines))).enumerated()), id: \.offset) { _, entry in
                        line(entry)
                    }
                }
                .padding(.top, 4)
                HStack(spacing: 8) {
                    Button {
                        withAnimation(.easeOut(duration: 0.2)) { open.toggle() }
                    } label: {
                        Text(open ? L10n.Calls.transcriptCollapse : L10n.Calls.transcriptExpand(count: entries.count))
                            .font(.lexend(14, .semibold)).foregroundStyle(theme.accent)
                            .frame(minHeight: 36)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.pressableFlat)
                    .accessibilityIdentifier("call-transcript-toggle")
                    Spacer(minLength: 0)
                    if open { download(entries) }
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

    private func line(_ entry: CallTranscriptEntry) -> some View {
        let who = speaker(entry.speaker)
        let pictured = person(entry.speaker)
        return HStack(alignment: .top, spacing: 8) {
            Avatar(path: pictured?.avatar, size: 24, id: entry.speaker, name: pictured?.name ?? who)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(who).font(.lexend(13, .bold)).foregroundStyle(theme.ink)
                    Text(CallTranscriptFile.clock(entry.seconds)).font(.lexend(13).monospacedDigit()).foregroundStyle(theme.muted)
                }
                Text(entry.text).font(.lexend(14.5)).foregroundStyle(theme.ink)
                    .lineLimit(open ? nil : 2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("call-transcript-line")
    }

    private func fileText(_ entries: [CallTranscriptEntry]) -> String {
        let date = Date(timeIntervalSince1970: transcript.startedAt / 1000)
            .formatted(date: .abbreviated, time: .shortened)
        return CallTranscriptFile.text(header: L10n.Calls.transcriptFileHeader(date: date), entries: entries) { speaker($0) }
    }

    @ViewBuilder private func download(_ entries: [CallTranscriptEntry]) -> some View {
        let label = Label(L10n.Calls.transcriptDownload, systemImage: "arrow.down.to.line")
            .font(.lexend(14, .semibold)).foregroundStyle(theme.accent)
            .padding(.horizontal, 12).frame(minHeight: 36)
            .background(theme.accent.opacity(0.12), in: Capsule())
        #if os(macOS)
        Button { saving = true } label: { label }
            .buttonStyle(.pressableFlat)
            .accessibilityHint(L10n.Calls.a11yTranscriptDownloadHint)
            .accessibilityIdentifier("call-transcript-download")
            .fileExporter(isPresented: $saving, document: CallTranscriptTextDocument(text: fileText(entries)), contentType: .plainText,
                          defaultFilename: CallTranscriptFile.name(startedAt: transcript.startedAt)) { _ in }
        #else
        let file = CallTranscriptTextFile(name: CallTranscriptFile.name(startedAt: transcript.startedAt), text: fileText(entries))
        ShareLink(item: file, preview: SharePreview(file.name)) { label }
            .buttonStyle(.pressableFlat)
            .accessibilityHint(L10n.Calls.a11yTranscriptDownloadHint)
            .accessibilityIdentifier("call-transcript-download")
        #endif
    }

    private func speaker(_ id: String) -> String {
        if id == "me" { return L10n.Calls.you }
        return otherName ?? name(id)
    }
}

/// The transcript as a text file for the share sheet: written to this device's temporary folder
/// only when shared; nothing is uploaded.
struct CallTranscriptTextFile: Transferable {
    let name: String
    let text: String
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .plainText) { file in
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("call-transcripts", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appendingPathComponent(file.name)
            try Data(file.text.utf8).write(to: url, options: [.atomic, .completeFileProtection])
            return SentTransferredFile(url)
        }
    }
}

/// The transcript as a document for the Mac's save panel.
struct CallTranscriptTextDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.plainText] }
    var text: String
    init(text: String) { self.text = text }
    init(configuration: ReadConfiguration) throws {
        text = String(decoding: configuration.file.regularFileContents ?? Data(), as: UTF8.self)
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}
