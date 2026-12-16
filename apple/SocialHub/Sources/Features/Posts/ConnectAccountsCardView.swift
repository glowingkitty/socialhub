// The "Post once, share everywhere" card at the top of Posts, and its state on the app model
// (rules: SocialHubKit ConnectAccountsCard.swift).
// Web counterparts: frontend/src/lib/components/ConnectAccountsCard.tsx, connect-accounts-card.ts.
import SocialHubKit
import SwiftUI

extension AppModel {
    /// UI tests and screenshots: the card in the fixture demo, which can't use Buffer.
    private static let connectCardPreview = ProcessInfo.processInfo.arguments.contains("-SHConnectCardPreview")

    var showsConnectCard: Bool {
        if Self.connectCardPreview { return connectCardDismissed != true }
        return ConnectAccountsCard.shows(account: bufferSession != nil, connection: buffer, dismissed: connectCardDismissed)
    }

    func syncConnectCard() async {
        guard !Self.connectCardPreview else { return }
        guard let live = bufferSession else {
            connectCardDismissed = nil
            return
        }
        connectCardDismissed = await ConnectAccountsCard.loadDismissed(session: live)
        noteBufferConnection()
    }

    /// Once Buffer is connected the card is gone for good.
    func noteBufferConnection() {
        guard let buffer, ConnectAccountsCard.hasBufferAccount(buffer), connectCardDismissed != true else { return }
        dismissConnectCard()
    }

    func dismissConnectCard() {
        connectCardDismissed = true
        guard !Self.connectCardPreview, let live = bufferSession else { return }
        Task { await ConnectAccountsCard.dismiss(session: live) }
    }

    /// Settings → Connected accounts, the Buffer connect flow.
    func openConnectedAccounts() {
        overlay = .menu
        settingsGroup = .connected
    }
}

struct ConnectAccountsCardView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.Crosspost.connectCardTitle)
                .font(.lexend(17, .bold)).foregroundStyle(theme.ink)
                .padding(.trailing, 40)
                .accessibilityAddTraits(.isHeader)
            Text(L10n.Crosspost.connectCardBody)
                .font(.lexend(14.4)).foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            PostsFlowLayout(spacing: 8) {
                ForEach(ConnectAccountsCard.services, id: \.self) { service in
                    CrosspostPlatformIcon(service: service)
                        .scaleEffect(0.65)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(theme.accentSoft))
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(ConnectAccountsCard.services.map(Crosspost.serviceName).joined(separator: ", "))
            Button { model.openConnectedAccounts() } label: {
                HStack(spacing: 8) {
                    CrosspostGlyph(size: 18)
                    Text(L10n.Crosspost.connectCardButton).font(.lexend(14.4, .semibold))
                }
                .foregroundStyle(theme.inverse)
                .padding(.horizontal, 18)
                .frame(minHeight: 44)
                .background(Capsule().fill(theme.accent))
            }
            .buttonStyle(.pressable)
            .accessibilityIdentifier("connect-card-connect")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(RoundedRectangle(cornerRadius: 23, style: .continuous).fill(theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 23, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
        .overlay(alignment: .topTrailing) {
            Button { model.dismissConnectCard() } label: {
                Image(systemName: "xmark").font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(theme.muted)
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
            }
            .buttonStyle(.pressable)
            .padding(4)
            .accessibilityLabel(L10n.Common.close)
            .accessibilityIdentifier("connect-card-close")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("connect-accounts-card")
    }
}
