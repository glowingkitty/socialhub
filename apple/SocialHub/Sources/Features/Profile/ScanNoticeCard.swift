// Someone connected with your QR code (Marco's decision B, 23 Dec 2026; privacy PA-30): shown at
// once, with their private name and photo from the introduction they sealed to you, and one tap
// to remove and block them. Removing rotates your profile key, so they open nothing newer; the
// note says honestly that what they already saw can't be taken back.
//
// Web counterparts: frontend/src/lib/components/ShareProfile.tsx (scan notice),
// frontend/src/lib/components/ShareProfile.css, frontend/src/lib/backend/real.ts (watchScans)
import SwiftUI
import SocialHubKit

struct ScanNoticeLayer: View {
    @Environment(AppModel.self) private var model
    @Environment(\.reducedMotion) private var reduced

    var body: some View {
        ZStack {
            if let live = model.guest.live, let notice = live.scanNotice {
                ScanNoticeCard(notice: notice, remove: {
                    try await live.removeAndBlockScanner(notice)
                    await model.loadLiveContacts()
                    if !notice.name.isEmpty { model.notify(L10n.Profile.scanRemoved(name: notice.name)) }
                }, dismiss: {
                    animate(reduced, Motion.small(reduced:)) { live.dismissScanNotice() }
                })
                .id(notice.id)
                .transition(reduced ? .opacity : .move(edge: .top).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(reduced ? Motion.fade : Motion.small(reduced: false), value: model.guest.live?.scanNotice?.id)
    }
}

struct ScanNoticeCard: View {
    @Environment(\.theme) private var theme
    let notice: ScanNotice
    let remove: () async throws -> Void
    let dismiss: () -> Void
    @State private var busy = false
    @State private var error = ""

    private var title: String {
        notice.name.isEmpty ? L10n.Profile.scanConnectedSomeone : L10n.Profile.scanConnected(name: notice.name)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Group {
                    if let image = PlatformImage.image(notice.photo) {
                        image.resizable().scaledToFill()
                    } else {
                        PersonPhotoOrGlyph(person: nil, size: 40)
                    }
                }
                .frame(width: 40, height: 40)
                .clipShape(Circle())
                .accessibilityHidden(true)
                Text(title).font(.lexend(13.6, .bold)).foregroundStyle(theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("scan-notice-title")
                Spacer(minLength: 0)
                Button(action: dismiss) {
                    // The same dismiss glyph as the in-app banners (InAppBanner.swift).
                    Text("×").font(.lexendFixed(18)).foregroundStyle(theme.muted) // i18n-ignore: glyph
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(theme.surfaceSoft))
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(L10n.Notifications.a11yDismiss)
                .accessibilityIdentifier("scan-notice-dismiss")
            }
            Text(L10n.Profile.scanRemoveNote).font(.lexend(12.5)).foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            if !error.isEmpty {
                Text(error).font(.lexend(12.5, .semibold)).foregroundStyle(theme.accent)
                    .accessibilityIdentifier("scan-notice-error")
            }
            // As the web's notice: Keep (closes it) and Remove and block.
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                ProfileButton(title: L10n.Profile.scanKeep, kind: .outline, identifier: "scan-notice-keep", action: dismiss)
                    .disabled(busy)
                ProfileButton(title: busy ? L10n.Profile.scanRemoving : L10n.Profile.scanRemoveBlock, kind: .danger,
                              identifier: "scan-notice-remove") {
                    guard !busy else { return }
                    busy = true
                    error = ""
                    Task {
                        defer { busy = false }
                        do { try await remove() } catch { self.error = L10n.Profile.scanRemoveFailed }
                    }
                }
                .disabled(busy)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
        .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
        .frame(maxWidth: 420)
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("scan-notice")
    }
}
