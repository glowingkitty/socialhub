// In-app notifications stack at the top inside the safe area. Only the front banner is
// interactive and announced. It leaves after 5 s, with the timer paused during touch or hover.
// Web counterparts: frontend/src/lib/components/NotificationBanner.tsx, NotificationBanner.css,
// frontend/src/lib/notifications.ts, frontend/src/lib/moderation-notices.ts
import SwiftUI
import SocialHubKit

struct InAppBannerStack: View {
    @Environment(AppModel.self) private var model
    @Environment(\.reducedMotion) private var reduced
    @Environment(\.theme) private var theme
    @State private var claimedID: String?

    var body: some View {
        let list = model.guest.banners.list
        let queued = list.first
        let front = queued.flatMap { banner in
            banner.acceptanceReceipt == nil || claimedID == banner.id ? banner : nil
        }
        ZStack {
            if let front {
                InAppBannerItem(banner: front, count: list.count, open: { open(front) }, dismiss: { dismiss(front.id) })
                    .id(front.id)
                    .transition(reduced ? .opacity : .move(edge: .top).combined(with: .opacity))
            }
        }
        .background {
            ForEach([2, 1], id: \.self) { depth in
                if front != nil, list.count > depth {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(theme.surfaceSoft)
                        .overlay {
                            RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(theme.line, lineWidth: 1)
                        }
                        .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
                        .padding(.horizontal, CGFloat(depth) * 8)
                        .padding(.bottom, CGFloat(depth) * -6)
                }
            }
        }
        .frame(maxWidth: 420)
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .frame(maxWidth: .infinity, alignment: .top)
        .animation(reduced ? Motion.fade : .timingCurve(0.215, 0.61, 0.355, 1, duration: 0.28), value: list.map(\.id))
        .task(id: queued?.id) {
            guard let queued, let receipt = queued.acceptanceReceipt, let live = model.guest.live else { return }
            while !Task.isCancelled {
                do {
                    let claimed = try await live.claimAcceptanceNotice(receipt)
                    guard !Task.isCancelled else { return }
                    if claimed { claimedID = queued.id }
                    else { dismiss(queued.id) }
                    return
                } catch {
                    try? await Task.sleep(for: .seconds(3))
                }
            }
        }
        .onChange(of: front?.id, initial: true) { _, _ in
            if let front { GuestSession.announce(front) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Notifications.a11yRegion)
        .accessibilityIdentifier("in-app-banners")
    }

    private func dismiss(_ id: String) {
        if claimedID == id { claimedID = nil }
        model.guest.dismissBanner(id)
    }

    private func open(_ banner: InAppBanner) {
        guard model.guest.banners.list.first?.id == banner.id else { return }
        dismiss(banner.id)
        model.openBannerTarget(banner.target, reduced: reduced)
    }
}

struct InAppBannerItem: View {
    @Environment(\.theme) private var theme
    let banner: InAppBanner
    let count: Int
    let open: () -> Void
    let dismiss: () -> Void

    @GestureState private var touching = false
    @GestureState private var dragY: CGFloat = 0
    @State private var hovering = false
    @State private var remaining = Duration.seconds(BannerQueue.visibleSeconds)

    private var paused: Bool { touching || hovering }

    var body: some View {
        HStack(spacing: 4) {
            Button(action: open) {
                HStack(spacing: 10) {
                    if let personId = banner.personId {
                        // Their photo, else their generated avatar (web NotificationBanner img).
                        PersonPhotoFill(id: personId, name: "", avatar: banner.avatar)
                            .frame(width: 40, height: 40)
                            .clipShape(Circle())
                            .accessibilityHidden(true)
                    } else if let image = PlatformImage.image(banner.groupPhoto) {
                        image.resizable().scaledToFill().frame(width: 40, height: 40).clipShape(Circle())
                            .accessibilityHidden(true)
                    } else {
                        PersonPhotoOrGlyph(person: nil, size: 40)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(banner.kind.label).font(.lexend(11.5, .semibold)).foregroundStyle(theme.muted)
                        Text(banner.title).font(.lexend(13.6, .bold)).foregroundStyle(theme.ink)
                        if let body = banner.body {
                            Text(body).font(.lexend(13.6)).foregroundStyle(theme.ink)
                        }
                    }
                    .lineLimit(1)
                    .truncationMode(.tail)
                    Spacer(minLength: 0)
                }
                .padding(4)
                .contentShape(RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(.pressableFlat)
            .accessibilityLabel(banner.body.map { L10n.Notifications.a11yBannerOpenBody(kind: banner.kind.label, title: banner.title, body: $0) }
                ?? L10n.Notifications.a11yBannerOpen(kind: banner.kind.label, title: banner.title))
            .accessibilityIdentifier("banner-open-\(banner.id)")
            if count > 1 {
                Text(L10nFormat.number(count))
                    .font(.lexend(11.5, .semibold))
                    .monospacedDigit()
                    .foregroundStyle(theme.muted)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 3)
                    .frame(minWidth: 22)
                    .background(Capsule().fill(theme.surfaceSoft))
                    .accessibilityLabel(L10n.Notifications.a11yStackCount(count: count))
                    .accessibilityIdentifier("in-app-banner-count")
            }
            Button(action: dismiss) {
                Text("×").font(.lexendFixed(18)).foregroundStyle(theme.muted)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(theme.surfaceSoft))
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
            }
            .buttonStyle(.pressable)
            .accessibilityLabel(L10n.Notifications.a11yDismiss)
            .accessibilityIdentifier("banner-dismiss-\(banner.id)")
        }
        .padding(.vertical, 6).padding(.leading, 8).padding(.trailing, 0)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
        .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
        .offset(y: dragY)
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .updating($touching) { _, touching, _ in touching = true }
                .updating($dragY) { value, offset, _ in offset = min(0, value.translation.height) }
                .onEnded { value in
                    if value.translation.height < -32 { dismiss() }
                }
        )
        .onHover { hovering = $0 }
        // Auto-dismiss; a pause keeps what is left (at least 1.2 s), like the web.
        .task(id: paused) {
            guard !paused else { return }
            let clock = ContinuousClock()
            let started = clock.now
            do {
                try await Task.sleep(for: remaining)
                try Task.checkCancellation()
                dismiss()
            } catch {
                remaining = max(.seconds(BannerQueue.minimumRemaining), remaining - started.duration(to: clock.now))
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("in-app-banner")
    }
}

extension AppModel {
    /// Where a tapped banner leads: the request cards on People, a person, or a chat.
    func openBannerTarget(_ target: BannerTarget?, reduced: Bool) {
        guard let target else { return }
        overlay = .none
        switch target {
        case .requests:
            // People opens at its top, where "These people say you've met" shows the requests.
            openRequests(reduced: reduced)
        case .person(let id):
            if section != .people { prepareSwitch(to: .people) }
            animate(reduced, Motion.section(reduced:)) { select(.people) }
            if person(id) != nil { animate(reduced, Motion.page(reduced:)) { push(.person(id)) } }
        case .chat(let id):
            if section != .chats { prepareSwitch(to: .chats) }
            animate(reduced, Motion.section(reduced:)) { select(.chats) }
            if state.conversations.contains(where: { $0.id == id }) {
                animate(reduced, Motion.page(reduced:)) { push(.chat(id)) }
            }
        case .moderation(let link, let notice):
            animate(reduced, Motion.page(reduced:)) { openModerationLink(link, notice: notice) }
        }
    }
}
