// Web counterpart: frontend/src/lib/components/SpaceCommunities.tsx.
import SocialHubKit
import SwiftUI

struct SpaceCommunitiesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let space: String
    let create: () -> Void
    let open: (String) -> Void
    /// None inside a section of the refined page, which has its own.
    var inset: CGFloat = 16
    @State private var rows: [JSONValue] = []
    @State private var managing = false
    @State private var busy = true
    @State private var hasError = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if model.guest.live?.canCreateGroups == true {
                Button(action: create) {
                    PrimaryPill(title: L10n.Groups.startCommunity, icon: .people)
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("space-start-community")
            }
            if hasError {
                Text(L10n.Groups.communityListError).foregroundStyle(theme.accent)
            } else if !busy && rows.isEmpty {
                Text(L10n.Groups.communityLinksEmpty).foregroundStyle(theme.muted)
            }
            ForEach(rows.compactMap { row -> Link? in
                guard let id = row["id"].text, let title = row["title"].text else { return nil }
                return Link(id: id, title: title, description: row["description"].text ?? "",
                            approved: row["approved"].bool ?? true, official: row["official"].bool ?? false)
            }) { row in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        if row.approved {
                            Button(row.title) { open(row.id) }.buttonStyle(.pressable)
                        } else {
                            Text(row.title).font(.lexend(16, .semibold))
                        }
                        if row.official { Text(L10n.Groups.communityOfficial).font(.lexend(12)) }
                    }
                    if !row.description.isEmpty { Text(row.description).font(.lexend(14)) }
                    if managing {
                        HStack {
                            if !row.approved {
                                Button(L10n.Groups.communityApproveLink) { change(row.id, approve: true) }
                                    .buttonStyle(.pressable)
                            }
                            Button(L10n.Groups.communityRemoveLink) { change(row.id, approve: false) }
                                .buttonStyle(.pressable)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(inset)
        .task(id: space) { await refresh() }
    }

    private struct Link: Identifiable {
        let id: String
        let title: String
        let description: String
        let approved: Bool
        let official: Bool
    }

    private func refresh() async {
        defer { busy = false }
        hasError = false
        if let live = model.guest.live, live.isSignedIn,
           let ownedRows = try? await live.spaceCommunities(space, manage: true) {
            rows = ownedRows
            managing = true
            return
        }
        managing = false
        guard model.guest.isLive else { return }
        do {
            rows = try await model.publicCatalog("spaces/" + space + "/communities")["communities"].array ?? []
        } catch {
            if !Task.isCancelled { hasError = true }
        }
    }

    private func change(_ community: String, approve: Bool) {
        guard let live = model.guest.live else { return }
        Task {
            do {
                try await live.changeCommunityLink(community, at: space, approve: approve)
                await refresh()
            } catch {
                hasError = true
            }
        }
    }
}
