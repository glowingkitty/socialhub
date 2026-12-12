// Web counterpart: frontend/src/lib/components/SpaceCommunities.tsx.
import SocialHubKit
import SwiftUI

struct SpaceCommunitiesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let space: String
    let create: () -> Void
    let open: (String) -> Void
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
        .padding(16)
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

// Web counterpart: frontend/src/lib/components/SpaceEditSheet.tsx.
struct SpaceEditView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let space: SpaceItem
    let close: () -> Void
    @State private var fields: [String: String] = [:]
    @State private var busy = false
    @State private var hasError = false

    var body: some View {
        CompactSheet(label: L10n.Spaces.editSpace, maxWidth: 544, bottomAnchored: true, onClose: dismiss) {
            HStack {
                Text(L10n.Spaces.editSpace).font(.lexend(20, .bold)).accessibilityAddTraits(.isHeader)
                Spacer()
                Button(action: dismiss) {
                    UtilityCircle(size: 36) { Image(systemName: "xmark").font(.system(size: 16, weight: .semibold)) }
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(L10n.Common.close)
            }
            field("title", label: L10n.Spaces.editName, limit: 200)
            field("category", label: L10n.Spaces.editCategory, limit: 80)
            field("description", label: L10n.Spaces.editDescription, limit: 4000, multiline: true)
            field("address", label: L10n.Spaces.editAddress, limit: 300)
            field("city", label: L10n.Spaces.editCity, limit: 120)
            field("hours", label: L10n.Spaces.editHours, limit: 200)
            if hasError { Text(L10n.Spaces.editSpaceFailed).foregroundStyle(theme.accent) }
            Button(action: save) { PrimaryPill(title: L10n.Common.save) }
                .buttonStyle(.pressable)
                .disabled(busy || fields["title", default: ""].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .onAppear {
            fields = ["title": space.title, "category": space.category, "description": space.description,
                      "address": space.address, "city": space.city ?? "", "hours": space.hours]
            model.sectionModalOpen = true
        }
        .onDisappear { model.sectionModalOpen = false }
        .accessibilityIdentifier("space-edit-sheet")
    }

    private func field(_ key: String, label: String, limit: Int, multiline: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.lexend(14))
            TextField("", text: Binding(get: { fields[key, default: ""] }, set: {
                fields[key] = String($0.prefix(limit))
            }), axis: multiline ? .vertical : .horizontal)
            .font(.lexend(16))
            .textFieldStyle(.roundedBorder)
            .lineLimit(multiline ? 2...4 : 1...1)
            .accessibilityLabel(label)
        }
    }

    private func dismiss() { if !busy { close() } }

    private func save() {
        guard !busy, let live = model.guest.live else { return }
        busy = true
        hasError = false
        Task {
            defer { busy = false }
            do {
                try await live.updateSpace(space.id, details: .object(fields.mapValues(JSONValue.string)))
                model.refreshSpaces()
                close()
            } catch {
                hasError = true
            }
        }
    }
}
