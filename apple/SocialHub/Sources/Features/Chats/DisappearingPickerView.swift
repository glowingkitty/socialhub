// Disappearing messages picker (owner, 6 Dec 2026; docs/specs/disappearing-messages.md): Off,
// 30 seconds … 4 weeks, the current one checked. Opened from chat info and from the line at the
// top of the chat. Read-only, with "Only admins can change this.", for members of a group who
// aren't admins. Shown as a sheet (iPhone, iPad, macOS). Also the timer glyph of chat info and
// of timed bubbles.
//
// Web counterparts: frontend/src/lib/components/DisappearingPicker.tsx, DisappearingPicker.css,
// frontend/src/lib/components/MessageBubble.tsx (`.bubble-timer`), ChatInfo.tsx (row icon)
import SwiftUI
import SocialHubKit

struct DisappearingPickerView: View {
    @Environment(\.theme) private var theme
    let seconds: Int
    let canChange: Bool
    let choose: (Int) async throws -> Void
    let close: () -> Void
    @State private var busy = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(DisappearingTimer.title)
                    .font(.lexend(19.2, .bold))
                    .foregroundStyle(theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Text(DisappearingTimer.note)
                    .font(.lexend(12.8))
                    .foregroundStyle(theme.muted)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("disappearing-note")
                if !canChange {
                    Text(DisappearingTimer.adminsOnly)
                        .font(.lexend(12.8, .semibold))
                        .foregroundStyle(theme.ink)
                        .accessibilityIdentifier("disappearing-admins-only")
                }
                options
                ProfileButton(title: L10n.Common.done, kind: .outline, identifier: "disappearing-done", fillsRow: true, action: close)
            }
            .padding(.horizontal, 20).padding(.top, 22.4).padding(.bottom, 20)
            .frame(maxWidth: 416)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(theme.page)
        .onKeyPress(.escape) { close(); return .handled }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(DisappearingTimer.title)
        .accessibilityIdentifier("disappearing-picker")
    }

    private var options: some View {
        VStack(spacing: 0) {
            ForEach(Array(DisappearingTimer.options.enumerated()), id: \.element.id) { index, option in
                let checked = option.seconds == seconds
                Button { pick(option.seconds) } label: {
                    HStack(spacing: 12) {
                        Text(option.label)
                            .font(.lexend(14.4, checked ? .semibold : .regular))
                            .foregroundStyle(checked ? theme.accent : canChange ? theme.ink : theme.muted)
                        Spacer(minLength: 0)
                        if checked {
                            Image(systemName: "checkmark")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(theme.accent)
                                .accessibilityHidden(true)
                        }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 9.6)
                    .frame(minHeight: 46.4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.pressableFlat)
                .disabled(!canChange || busy)
                .accessibilityLabel(option.label)
                .accessibilityAddTraits(checked ? [.isSelected, .isButton] : .isButton)
                .accessibilityIdentifier("disappearing-option-\(option.seconds)")
                if index < DisappearingTimer.options.count - 1 {
                    Rectangle().fill(theme.line).frame(height: 1)
                }
            }
        }
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.surfaceSoft))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Chats.a11yDisappearAfter)
        .accessibilityIdentifier("disappearing-options")
    }

    private func pick(_ value: Int) {
        guard canChange, !busy else { return }
        guard value != seconds else { close(); return }
        busy = true
        Task { @MainActor in
            defer { busy = false }
            do {
                try await choose(value)
                close()
            } catch {
                // The caller says why (a toast); the picker stays open.
            }
        }
    }
}

extension View {
    /// The disappearing-messages picker as a sheet (macOS: a window sheet), styled like the app.
    func disappearingPicker(isPresented: Binding<Bool>, chat: Conversation?, model: AppModel, theme: Theme) -> some View {
        sheet(isPresented: isPresented) {
            if let chat {
                DisappearingPickerView(seconds: chat.disappearing ?? 0, canChange: DisappearingTimer.canChange(chat),
                                       choose: { seconds in
                                           do {
                                               try await model.setDisappearing(seconds, in: chat.id)
                                           } catch {
                                               model.notify(CoreErrors.message(error, fallback: DisappearingTimer.changeFailed))
                                               throw error
                                           }
                                       },
                                       close: { isPresented.wrappedValue = false })
                    .environment(model)
                    .environment(\.theme, theme)
                    #if os(iOS)
                    .presentationDetents([.medium, .large])
                    #else
                    .frame(minWidth: 380, minHeight: 560)
                    #endif
                    .presentationBackground(theme.page)
                    .preferredColorScheme(theme.isDark ? .dark : .light)
            }
        }
    }
}

/// A timed message's glyph before its time, labelled "Disappears in 59 min" (web
/// `.bubble-timer`, `data-testid="message-timer"`).
struct MessageTimerGlyph: View {
    let expiresAt: Date

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            DisappearingGlyph(size: 11, decorative: false)
                .opacity(0.8)
                .accessibilityElement()
                .accessibilityLabel(DisappearingTimer.disappearsIn(expiresAt: expiresAt, now: context.date))
                .accessibilityAddTraits(.isImage)
                .accessibilityIdentifier("message-timer")
                .help(DisappearingTimer.disappearsIn(expiresAt: expiresAt, now: context.date))
        }
    }
}

/// The small timer glyph (a dashed clock face): chat info's row and timed bubbles.
struct DisappearingGlyph: View {
    var size: CGFloat = 11
    var lineWidth: CGFloat = 2.2
    /// Hidden from assistive tech unless the caller labels it.
    var decorative = true

    var body: some View {
        Canvas { context, canvas in
            let scale = canvas.width / 24
            let line = lineWidth * scale
            let face = Path(ellipseIn: CGRect(x: 4 * scale, y: 5 * scale, width: 16 * scale, height: 16 * scale))
            context.stroke(face, with: .foreground, style: StrokeStyle(lineWidth: line, dash: [3.4 * scale, 2.4 * scale]))
            var hand = Path()
            hand.move(to: CGPoint(x: 12 * scale, y: 9 * scale))
            hand.addLine(to: CGPoint(x: 12 * scale, y: 13.4 * scale))
            hand.addLine(to: CGPoint(x: 14.8 * scale, y: 15 * scale))
            context.stroke(hand, with: .foreground, style: StrokeStyle(lineWidth: line, lineCap: .round))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(decorative)
    }
}
