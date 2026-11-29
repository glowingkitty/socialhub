// The call layer (docs/specs/calls.md): full-screen call view, incoming sheet, the floating
// picture-in-picture tile when minimised, the call button in a chat's header, the history line
// and the "Always relay calls" setting. Same states, wording and controls as the web.
//
// Web counterparts: frontend/src/lib/components/CallScreen.tsx, CallScreen.css, CallLayer.tsx,
// CallLine.tsx, CallRelaySetting.tsx, CallIcons.tsx, frontend/src/lib/pages/ChatsPage.tsx (.chat-call)
import SwiftUI
import SocialHubKit

private let declineRed = Color(red: 0.851, green: 0.212, blue: 0.212)
private let acceptGreen = Color(red: 0.122, green: 0.616, blue: 0.333)

/// Above every section (AppShell): the current call, if any.
struct CallLayer: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        if let calls = model.calls, let call = calls.current {
            CallScreenView(call: call, minimized: calls.minimized, partner: model.person(call.personId),
                           accept: { Task { await calls.accept() } }, decline: { Task { await calls.decline() } },
                           hangUp: { Task { await calls.hangUp() } }, toggleMute: { calls.toggleMute() },
                           minimize: { calls.minimize() }, restore: { calls.restore() }, dismiss: { calls.dismiss() })
        }
    }
}

struct CallScreenView: View {
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    let call: CallView
    let minimized: Bool
    let partner: Person?
    let accept: () -> Void
    let decline: () -> Void
    let hangUp: () -> Void
    let toggleMute: () -> Void
    let minimize: () -> Void
    let restore: () -> Void
    let dismiss: () -> Void
    @AccessibilityFocusState private var focusPrimary: Bool

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let status = CallText.status(call, now: context.date)
            Group {
                if call.phase == .incoming { incoming }
                else if minimized { pip(status) }
                else { full(status) }
            }
        }
        .transition(reduced ? .opacity : .move(edge: .bottom).combined(with: .opacity))
    }

    private func avatar(_ size: CGFloat) -> some View {
        Group {
            if let partner { PersonPhoto(person: partner, size: size) } else { Avatar(path: nil, size: size) }
        }
        .clipShape(Circle())
        .modifier(CallPulse(active: !reduced && (call.phase == .calling || call.phase == .ringing || call.phase == .incoming)))
    }

    // MARK: incoming

    private var incoming: some View {
        ZStack(alignment: .bottom) {
            theme.page.opacity(0.55).ignoresSafeArea()
            VStack(spacing: 8) {
                avatar(96)
                Text(call.title).font(.lexend(28, .bold)).foregroundStyle(theme.ink).multilineTextAlignment(.center)
                Label { Text("End-to-end encrypted voice call") } icon: { Image(systemName: "lock") }
                    .font(.lexend(14)).foregroundStyle(theme.muted)
                HStack(spacing: 40) {
                    RoundCallButton(label: "Decline", systemImage: "phone.down.fill", fill: declineRed, ink: .white,
                                    accessibility: "Decline call from \(call.title)", action: decline)
                        .accessibilityIdentifier("call-decline")
                    RoundCallButton(label: "Accept", systemImage: "phone.fill", fill: acceptGreen, ink: .white,
                                    accessibility: "Accept call from \(call.title)", action: accept)
                        .accessibilityIdentifier("call-accept")
                        .accessibilityFocused($focusPrimary)
                }
                .padding(.top, 16)
            }
            .padding(.horizontal, 20).padding(.top, 28).padding(.bottom, 24)
            .frame(maxWidth: 420)
            .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(theme.surface))
            .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(theme.line))
            .shadow(color: .black.opacity(0.18), radius: 24, y: 8)
            .padding(16)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
            .accessibilityIdentifier("call-incoming")
        }
        .onAppear { focusPrimary = true }
    }

    // MARK: full screen

    private func full(_ status: String) -> some View {
        let ended = call.phase == .ended
        return VStack(spacing: 16) {
            HStack {
                if !ended {
                    Button(action: minimize) {
                        Image(systemName: "chevron.down").font(.system(size: 18, weight: .semibold))
                            .frame(width: 44, height: 44)
                            .background(Circle().fill(theme.surface))
                            .overlay(Circle().strokeBorder(theme.line))
                    }
                    .buttonStyle(.pressable)
                    .foregroundStyle(theme.ink)
                    .accessibilityLabel("Minimise call")
                    .accessibilityIdentifier("call-minimize")
                } else { Color.clear.frame(width: 44, height: 44) }
                Spacer()
                Label { Text(CallText.encrypted) } icon: { Image(systemName: "lock") }
                    .font(.lexend(14)).foregroundStyle(theme.muted)
                Spacer()
                Color.clear.frame(width: 44, height: 44)
            }
            Spacer(minLength: 0)
            VStack(spacing: 8) {
                avatar(128)
                Text(call.title).font(.lexend(28, .bold)).foregroundStyle(theme.ink).multilineTextAlignment(.center)
                    .padding(.top, 8)
                Text(status).font(.lexend(18)).monospacedDigit().foregroundStyle(theme.muted)
                    .accessibilityIdentifier("call-status")
                    .accessibilityAddTraits(.updatesFrequently)
                if call.phase == .active, call.relayed == true {
                    Label { Text(CallText.relayed) } icon: { Image(systemName: "point.3.connected.trianglepath.dotted") }
                        .font(.lexend(13)).foregroundStyle(theme.muted)
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(Capsule().fill(theme.surfaceSoft))
                        .accessibilityIdentifier("call-relayed")
                }
            }
            Spacer(minLength: 0)
            if let code = call.code, !ended {
                VStack(spacing: 6) {
                    HStack(spacing: 14) { ForEach(Array(code.emoji.enumerated()), id: \.offset) { Text($0.element).font(.system(size: 32)) } }
                        .accessibilityHidden(true)
                    Text(CallText.compare(call.title)).font(.lexend(14)).foregroundStyle(theme.muted).multilineTextAlignment(.center)
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
                .frame(maxWidth: 360)
                .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(theme.surface))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(theme.line))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(CallText.codeLabel(code))
                .accessibilityIdentifier("call-code")
            }
            HStack(spacing: 40) {
                if ended {
                    RoundCallButton(label: "Close", systemImage: "xmark", fill: theme.surface, ink: theme.ink,
                                    accessibility: "Close", action: dismiss)
                } else {
                    RoundCallButton(label: call.muted ? "Unmute" : "Mute", systemImage: call.muted ? "mic.slash.fill" : "mic",
                                    fill: call.muted ? theme.ink : theme.surface, ink: call.muted ? theme.page : theme.ink,
                                    accessibility: call.muted ? "Unmute" : "Mute", action: toggleMute)
                        .accessibilityAddTraits(call.muted ? [.isToggle, .isSelected] : [.isToggle])
                        .accessibilityIdentifier("call-mute")
                    RoundCallButton(label: "End", systemImage: "phone.down.fill", fill: declineRed, ink: .white,
                                    accessibility: "End call", action: hangUp)
                        .accessibilityIdentifier("call-end")
                        .accessibilityFocused($focusPrimary)
                }
            }
        }
        .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            ZStack {
                theme.page
                RadialGradient(colors: [theme.accentSoft, .clear], center: .top, startRadius: 0, endRadius: 520)
            }
            .ignoresSafeArea()
        )
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityLabel("Call with \(call.title)")
        .accessibilityIdentifier("call-screen")
        .onAppear { focusPrimary = true }
    }

    // MARK: picture in picture

    private func pip(_ status: String) -> some View {
        HStack(spacing: 6) {
            Button(action: restore) {
                HStack(spacing: 8) {
                    avatar(40)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(call.title).font(.lexend(14, .bold)).foregroundStyle(theme.ink).lineLimit(1)
                        Text(call.muted ? "Muted · \(status)" : status).font(.lexend(12)).monospacedDigit()
                            .foregroundStyle(theme.muted).lineLimit(1)
                    }
                }
                .padding(.trailing, 8)
            }
            .buttonStyle(.pressableFlat)
            .accessibilityLabel("Return to call with \(call.title), \(status)")
            .accessibilityIdentifier("call-pip-open")
            if call.phase != .ended {
                SmallCallButton(systemImage: call.muted ? "mic.slash.fill" : "mic", fill: call.muted ? theme.ink : theme.surfaceSoft,
                                ink: call.muted ? theme.page : theme.ink, accessibility: call.muted ? "Unmute" : "Mute", action: toggleMute)
                SmallCallButton(systemImage: "phone.down.fill", fill: declineRed, ink: .white, accessibility: "End call", action: hangUp)
            }
        }
        .padding(6)
        .background(Capsule().fill(theme.surface))
        .overlay(Capsule().strokeBorder(theme.line))
        .shadow(color: .black.opacity(0.15), radius: 14, y: 4)
        .padding(.trailing, 12)
        .padding(.bottom, BottomNav.height + 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Call with \(call.title)")
        .accessibilityIdentifier("call-pip")
    }
}

private struct CallPulse: ViewModifier {
    let active: Bool
    @State private var on = false
    func body(content: Content) -> some View {
        content
            .background(Circle().stroke(Color.accentColor.opacity(on ? 0 : 0.45), lineWidth: on ? 16 : 0).scaleEffect(on ? 1.25 : 1))
            .onAppear {
                guard active else { return }
                withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: false)) { on = true }
            }
    }
}

struct RoundCallButton: View {
    @Environment(\.theme) private var theme
    let label: String
    let systemImage: String
    let fill: Color
    let ink: Color
    let accessibility: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: systemImage).font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(ink)
                    .frame(width: 68, height: 68)
                    .background(Circle().fill(fill))
                    .overlay(Circle().strokeBorder(theme.line))
                    .shadow(color: .black.opacity(0.14), radius: 6, y: 3)
                Text(label).font(.lexend(14)).foregroundStyle(theme.ink)
            }
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(accessibility)
    }
}

private struct SmallCallButton: View {
    @Environment(\.theme) private var theme
    let systemImage: String
    let fill: Color
    let ink: Color
    let accessibility: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage).font(.system(size: 16, weight: .semibold)).foregroundStyle(ink)
                .frame(width: 40, height: 40)
                .background(Circle().fill(fill))
                .overlay(Circle().strokeBorder(theme.line))
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(accessibility)
    }
}

/// The voice call button at the end of a one-to-one chat's header (web `.chat-call`).
struct ChatCallButton: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let conversation: Conversation
    var body: some View {
        let busy = model.calls?.current.map { $0.phase != .ended } ?? false
        Button { model.startCall(conversation.id) } label: {
            Image(systemName: "phone.fill").font(.system(size: 18))
                .foregroundStyle(theme.accent)
                .frame(width: 44, height: 44)
                .background(Circle().fill(theme.surface))
                .overlay(Circle().strokeBorder(theme.line))
                .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
        }
        .buttonStyle(.pressable)
        .disabled(busy)
        .opacity(busy ? 0.45 : 1)
        .accessibilityLabel("Voice call with \(conversation.title)")
        .accessibilityIdentifier("chat-call")
    }
}

/// A call in the chat history ("Voice call · 4:12"); tapping it calls back (web `CallLine`).
struct CallLineView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let message: Message
    let conversation: Conversation
    var body: some View {
        let missed = message.call?.missed ?? false
        Button { model.startCall(conversation.id) } label: {
            HStack(spacing: 8) {
                Image(systemName: "phone.fill").font(.system(size: 12))
                    .foregroundStyle(missed ? declineRed : theme.ink)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(theme.surfaceSoft))
                Text(message.text).font(.lexend(14)).foregroundStyle(theme.ink)
                Text(message.time).font(.lexend(12)).foregroundStyle(theme.muted)
            }
            .padding(.leading, 8).padding(.trailing, 12).padding(.vertical, 6)
            .background(Capsule().fill(theme.surface))
            .overlay(Capsule().strokeBorder(theme.line))
        }
        .buttonStyle(.pressable)
        .disabled(GroupChats.isGroup(conversation))
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .accessibilityLabel("\(message.text), \(message.time). Call back")
        .accessibilityIdentifier("call-line")
    }
}

/// Settings → Privacy and security (web `CallRelaySetting`).
struct CallRelaySettingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    var body: some View {
        let on = model.calls?.alwaysRelay ?? model.alwaysRelayCalls
        VStack(alignment: .leading, spacing: 6) {
            Button { model.setAlwaysRelayCalls(!on) } label: {
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(on ? theme.accent : theme.page)
                        .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(on ? theme.accent : theme.muted, lineWidth: 1.5))
                        .overlay { if on { Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(theme.inverse) } }
                        .frame(width: 20, height: 20)
                    Text(CallText.relaySetting).font(.lexend(13.6)).foregroundStyle(theme.ink).multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressableFlat)
            .accessibilityLabel(CallText.relaySetting)
            .accessibilityAddTraits(on ? [.isToggle, .isSelected] : [.isToggle])
            .accessibilityIdentifier("call-always-relay")
            Text(CallText.relayNote).font(.lexend(10.4)).foregroundStyle(theme.muted)
        }
        .padding(.top, 10)
    }
}
