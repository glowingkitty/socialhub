// Web counterparts: CommunityCreateSheet.tsx, CommunityDetailSheet.tsx and CommunityCreateSheet.css.
import SocialHubKit
import SwiftUI

struct CommunityCreateView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let initialSpace: String?
    let close: () -> Void
    let created: (String) -> Void
    var previewSpaces: [SpaceItem]? = nil
    @State private var id = UUID().uuidString.lowercased()
    @State private var title = ""
    @State private var description = ""
    @State private var approval = false
    @State private var linked: Set<String> = []
    @State private var search = ""
    @State private var choosingPhoto = false
    @State private var photo: PreparedProfilePhoto?
    @State private var busy = false
    @State private var error: String?

    private var spaces: [SpaceItem] {
        let options = previewSpaces ?? model.catalogSpaces
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let anchor = options.first { $0.id == initialSpace }.flatMap { location($0) } ?? model.hereCenter
        func distance(_ space: SpaceItem) -> Double {
            guard let anchor, let point = location(space) else { return .greatestFiniteMagnitude }
            return Geo.distanceMetres(anchor, point)
        }
        let matches = options.filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) }
            .sorted { a, b in
                let selectedA = linked.contains(a.id), selectedB = linked.contains(b.id)
                if selectedA != selectedB { return selectedA }
                let distanceA = distance(a), distanceB = distance(b)
                if distanceA != distanceB { return distanceA < distanceB }
                return a.title.localizedCompare(b.title) == .orderedAscending
            }
        return query.isEmpty ? Array(matches.prefix(max(5, linked.count))) : matches
    }

    private func location(_ space: SpaceItem) -> GeoPoint? {
        guard let latitude = space.latitude, let longitude = space.longitude else { return nil }
        return GeoPoint(latitude: latitude, longitude: longitude)
    }

    var body: some View {
        BottomSheet(title: L10n.Groups.newCommunity, dragToDismiss: true, closeDisabled: busy,
                    closeIdentifier: "community-create-close", close: dismiss) {
            form
        }
        .onAppear {
            if let initialSpace { linked.insert(initialSpace) }
            if previewSpaces == nil { model.refreshSpaces() }
        }
        .modifier(ImageCropUpload(choosing: $choosingPhoto, cropLabel: L10n.Groups.cropPhoto) { cropped in
            photo = try await ProfileImageProcessing.prepare(cropped)
            error = nil
        })
        .accessibilityIdentifier("community-create-sheet")
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 12) {
            communityField(L10n.Groups.communityName, text: $title, limit: 60, identifier: "community-name")
            HStack(spacing: 12) {
                Group {
                    if let image = PlatformImage.image(photo?.thumb) {
                        image.resizable().scaledToFill()
                    } else {
                        IconView(.people, width: 28, height: 28)
                    }
                }
                .frame(width: 48, height: 48)
                .clipShape(Circle())
                Button(photo == nil ? L10n.Groups.addAPhoto : L10n.Groups.changePhoto) { choosingPhoto = true }
                    .buttonStyle(.pressable)
                if photo != nil {
                    Button(L10n.Common.remove) { photo = nil }.buttonStyle(.pressable)
                }
            }
            communityField(L10n.Groups.communityDescription, text: $description, limit: 400,
                           identifier: "community-description", multiline: true)
            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.Groups.communityAdmission).font(.lexend(14, .semibold))
                choice(L10n.Groups.communityOpen, selected: !approval, identifier: "community-open") { approval = false }
                choice(L10n.Groups.communityApproval, selected: approval, identifier: "community-approval") { approval = true }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.Groups.communitySpaces).font(.lexend(14, .semibold))
                communityField(L10n.Groups.communityFindSpace, text: $search, limit: 200, identifier: "community-space-search")
                if !spaces.isEmpty {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(spaces) { space in spaceOption(space) }
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(height: min(192, CGFloat(spaces.count) * 44))
                }
                if spaces.isEmpty { Text(L10n.Groups.communityNoSpaces).font(.lexend(14)).foregroundStyle(theme.muted) }
            }
            if let error { Text(error).font(.lexend(14)).foregroundStyle(theme.accent) }
            Button(action: submit) { PrimaryPill(title: busy ? L10n.Groups.creating : L10n.Groups.communityCreate) }
                .buttonStyle(.pressable)
                .disabled(busy || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("community-create")
        }
    }

    private func choice(_ label: String, selected: Bool, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label {
                Text(label).font(.lexend(14)).foregroundStyle(theme.ink)
            } icon: {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(theme.accent)
            }
        }
        .buttonStyle(.pressableFlat)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }

    private func spaceOption(_ space: SpaceItem) -> some View {
        let selected = linked.contains(space.id)
        return Button {
            if linked.remove(space.id) == nil { linked.insert(space.id) }
        } label: {
            HStack {
                Text(space.title).lineLimit(1)
                Spacer(minLength: 8)
                if selected { Image(systemName: "checkmark.circle") }
            }
            .font(.lexend(14))
            .padding(.horizontal, 12)
            .frame(height: 44)
            .foregroundStyle(selected ? theme.accent : theme.ink)
            .background(theme.surfaceSoft)
            .overlay(alignment: .bottom) { Divider() }
        }
        .buttonStyle(.pressableFlat)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("community-link-" + space.id)
    }

    private func dismiss() { if !busy { close() } }

    private func submit() {
        guard !busy, let live = model.guest.live else { return }
        busy = true
        error = nil
        var details: [String: JSONValue] = ["id": .string(id), "title": .string(title),
                                            "description": .string(description),
                                            "join_mode": .string(approval ? "approval" : "open"),
                                            "space_ids": .array(linked.sorted().map(JSONValue.string))]
        if let initialSpace, linked.contains(initialSpace) { details["space_id"] = .string(initialSpace) }
        Task {
            defer { busy = false }
            do {
                let community = try await live.createCommunity(.object(details), photo: photo)
                model.mirrorLive()
                created(community)
            } catch {
                self.error = PlanStore.shared.handle(error, reason: .community)
                    ?? CoreErrors.message(error, fallback: L10n.Groups.communityCreateError)
            }
        }
    }

    private func communityField(_ label: String, text: Binding<String>, limit: Int,
                                identifier: String, multiline: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.lexend(14)).foregroundStyle(theme.ink)
            TextField("", text: text, axis: multiline ? .vertical : .horizontal)
                .font(.lexend(16)).foregroundStyle(theme.ink)
                .textFieldStyle(.plain)
                .lineLimit(multiline ? 2...4 : 1...1)
                .padding(10)
                .background(theme.surfaceSoft, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(theme.line))
                .onChange(of: text.wrappedValue) { _, value in
                    if value.count > limit { text.wrappedValue = String(value.prefix(limit)) }
                }
                .accessibilityLabel(label)
                .accessibilityIdentifier(identifier)
        }
    }
}

struct CommunitySheetFrame<Content: View>: View {
    let title: String
    let close: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        BottomSheet(close: close) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12, content: content)
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(title)
        }
    }
}

private struct CommunitySheetHeader: View {
    @Environment(\.theme) private var theme
    let title: String
    let close: () -> Void

    var body: some View {
        HStack {
            Text(title).font(.lexend(20, .bold)).foregroundStyle(theme.ink).accessibilityAddTraits(.isHeader)
            Spacer()
            Button(action: close) {
                UtilityCircle(size: 36) { Image(systemName: "xmark").font(.system(size: 16, weight: .semibold)) }
            }
            .buttonStyle(.pressable)
            .accessibilityLabel(L10n.Common.close)
        }
    }
}

struct CommunityDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let id: String
    let close: () -> Void
    var joined: () -> Void = {}
    @State private var detail: JSONValue = .null
    @State private var answers: [Int: String] = [:]
    @State private var name = ""
    @State private var requests: [JSONValue] = []
    @State private var admission = false
    @State private var questionDraft = ""
    @State private var didLoadAdmission = false
    @State private var error: String?
    @State private var busy = false
    @State private var acceptedCloudVersion: Int?
    private var moderation: CommunityReviewPolicy? { CommunityReviewPolicy(detail["moderation"]) }
    private var cloud: CommunityReviewPolicy? { moderation?.tier == .cloudReview ? moderation : nil }

    private var channels: [Conversation] { model.state.conversations.filter { $0.community?.id == id } }
    private var member: Bool { detail["membership"]["state"].text == "active" }
    private var canJoin: Bool {
        detail["id"].text != nil && !member && detail["full"].bool != true &&
            detail["request"]["state"].text != "pending" && model.guest.live?.canCreateGroups == true
    }

    var body: some View {
        CommunitySheetFrame(title: shortTitle, close: close) {
            CommunitySheetHeader(title: shortTitle, close: close)
            if let description = detail["description"].text, !description.isEmpty { Text(description).font(.lexend(16)) }
            if let moderation { CommunityReviewNotice(tier: moderation.tier, scope: moderation.scope) }
            if let error { Text(error).font(.lexend(14)).foregroundStyle(theme.accent) }
            if !member && detail["full"].bool == true { Text(L10n.Groups.communityFull) }
            if !member && detail["request"]["state"].text == "pending" { Text(L10n.Groups.communityJoinPending) }
            if canJoin { joinForm }
            if member { memberActions }
        }
        .onAppear { model.sectionModalOpen = true }
        .onDisappear { model.sectionModalOpen = false }
        .task(id: id) {
            do {
                try await refresh()
            } catch {
                if !Task.isCancelled { self.error = L10n.Groups.communityListError }
            }
        }
        .accessibilityIdentifier("community-detail-sheet")
    }

    private var shortTitle: String {
        detail["title"].text ?? channels.first?.community?.title ?? L10n.Groups.communityTab
    }

    private func refresh() async throws {
        if let live = model.guest.live, live.isSignedIn {
            detail = try await live.communityDetail(id)
            if detail["admin"].bool == true { requests = try await live.communityRequests(id) }
            if !didLoadAdmission {
                admission = detail["join_mode"].text == "approval"
                questionDraft = (detail["questions"].array?.compactMap(\.text) ?? []).joined(separator: "\n")
                didLoadAdmission = true
            }
        } else {
            guard let url = model.publicAPI?.appendingPathComponent("communities").appendingPathComponent(id) else { throw URLError(.badURL) }
            let (data, response) = try await URLSession.shared.data(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            detail = try JSONDecoder().decode(JSONValue.self, from: data)
        }
    }

    private var joinForm: some View {
        let questions = detail["questions"].array?.compactMap(\.text) ?? []
        let approval = detail["join_mode"].text == "approval"
        return VStack(alignment: .leading, spacing: 10) {
            ForEach(questions.indices, id: \.self) { index in
                TextField(questions[index], text: Binding(get: { answers[index, default: ""] }, set: {
                    answers[index] = String($0.prefix(500))
                }))
                .textFieldStyle(.roundedBorder)
            }
            if let cloud {
                Button { acceptedCloudVersion = acceptedCloudVersion == cloud.version ? nil : cloud.version } label: {
                    Label(L10n.Groups.communityReviewAccept, systemImage: acceptedCloudVersion == cloud.version ? "checkmark.square.fill" : "square")
                }
                .buttonStyle(.pressableFlat)
            }
            Button {
                update { live in
                    try await live.joinCommunity(id, answers: questions.indices.map { answers[$0, default: ""] },
                                                 cloudReviewVersion: cloud?.version)
                    joined()
                }
            } label: {
                PrimaryPill(title: approval ? L10n.Groups.communityRequestJoin : L10n.Groups.communityJoin)
            }
            .buttonStyle(.pressable)
            .disabled(busy || cloud.map { $0.version != acceptedCloudVersion } == true || questions.indices.contains { answers[$0, default: ""].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
        }
    }

    private var memberActions: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let cloud, !cloud.acknowledged {
                Button(L10n.Groups.communityReviewAccept) {
                    update { live in try await live.acknowledgeCommunityModeration(id, version: cloud.version) }
                }
                .buttonStyle(.pressable)
                .disabled(busy)
                .accessibilityIdentifier("community-review-acknowledge")
            }
            ForEach(channels) { channel in
                Button(channel.title) {
                    close()
                    model.openChat(channel.id)
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("community-channel-" + channel.id)
            }
            Button(L10n.Groups.communityInvite) {
                guard var link = URLComponents(string: ShareLinks.liveOrigin) else { return }
                link.queryItems = [URLQueryItem(name: "community", value: id)]
                link.fragment = "chats"
                if let url = link.url, Pasteboard.copy(url.absoluteString) {
                    model.notify(L10n.Groups.communityInviteCopied, action: nil)
                }
            }.buttonStyle(.pressable)
            Button {
                let hidden = detail["membership"]["hidden"].bool != true
                update { live in try await live.setCommunityHidden(id, hidden: hidden) }
            } label: {
                Label(L10n.Groups.communityMembershipVisible, systemImage: detail["membership"]["hidden"].bool == true ? "square" : "checkmark.square.fill")
            }
            .buttonStyle(.pressable)
            .disabled(busy)
            if detail["admin"].bool == true { adminActions }
        }
    }

    private var adminActions: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let moderation {
                CommunityReviewSettings(policy: moderation, busy: busy) { tier, scope, rules in
                    update { live in
                        try await live.setCommunityModeration(id, tier: tier, scope: scope, rules: rules, version: moderation.version)
                    }
                }
                .id(moderation.version)
            }
            TextField(L10n.Groups.communityChannelName, text: $name)
                .textFieldStyle(.roundedBorder)
                .onChange(of: name) { _, value in name = String(value.prefix(60)) }
            Button(L10n.Groups.communityAddChannel) {
                update { live in
                    try await live.createCommunityChannel(id, name: name)
                    name = ""
                }
            }
            .buttonStyle(.pressable)
            .disabled(busy || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Text(L10n.Groups.communityAdmission).font(.lexend(14, .semibold))
            Button { admission = false } label: {
                Label(L10n.Groups.communityOpen, systemImage: admission ? "circle" : "largecircle.fill.circle")
            }
            .buttonStyle(.pressableFlat)
            .accessibilityAddTraits(admission ? [] : .isSelected)
            Button { admission = true } label: {
                Label(L10n.Groups.communityApproval, systemImage: admission ? "largecircle.fill.circle" : "circle")
            }
            .buttonStyle(.pressableFlat)
            .accessibilityAddTraits(admission ? .isSelected : [])
            if admission {
                TextField(L10n.Groups.communityQuestions, text: $questionDraft, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(3...5)
                Text(L10n.Groups.communityQuestionsHint).font(.lexend(12)).foregroundStyle(theme.muted)
            }
            Button(L10n.Common.save) {
                let questions = admission ? questionDraft.components(separatedBy: .newlines)
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty } : []
                update { live in try await live.setCommunityAdmission(id, approval: admission, questions: questions, history: detail["history_policy"]) }
            }
            .buttonStyle(.pressable)
            .disabled(busy)
            Text(L10n.Groups.communityJoinRequests).font(.lexend(14, .semibold))
            if requests.isEmpty {
                Text(L10n.Groups.communityNoRequests).font(.lexend(14))
            }
            ForEach(requests.indices, id: \.self) { index in
                let request = requests[index]
                if let requestId = request["id"].text, let name = request["account"]["username"].text {
                    Text(name).font(.lexend(14, .semibold))
                    ForEach((request["answers"].array ?? []).indices, id: \.self) { answer in
                        Text(request["answers"][answer].text ?? "").font(.lexend(14))
                    }
                    HStack {
                        Button(L10n.Groups.accept) {
                            update { live in try await live.decideCommunityRequest(id, request: requestId, approve: true) }
                        }
                        Button(L10n.Groups.decline) {
                            update { live in try await live.decideCommunityRequest(id, request: requestId, approve: false) }
                        }
                    }
                    .buttonStyle(.pressable)
                    .disabled(busy)
                }
            }
            Text(L10n.Groups.communityHistory).font(.lexend(14, .semibold))
            historyChoice("full", label: L10n.Groups.communityHistoryFull)
            historyChoice("from_join", label: L10n.Groups.communityHistoryFromJoin)
            historyChoice("none", label: L10n.Groups.communityHistoryNone)
            Text(L10n.Groups.communityHistoryHelp).font(.lexend(14)).foregroundStyle(theme.muted)
        }
    }

    private func historyChoice(_ value: String, label: String) -> some View {
        let selected = detail["history_policy"].text == value
        return Button {
            update { live in try await live.setCommunityHistory(id, policy: value, current: detail) }
        } label: {
            Label(label, systemImage: selected ? "largecircle.fill.circle" : "circle")
        }
        .buttonStyle(.pressableFlat)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .disabled(busy || selected)
    }

    private func update(_ action: @escaping (LiveSession) async throws -> Void) {
        guard !busy, let live = model.guest.live else { return }
        error = nil
        busy = true
        Task {
            defer { busy = false }
            do {
                try await action(live)
                try await refresh()
                model.mirrorLive()
            } catch {
                self.error = String(describing: error).contains("community_full") ? L10n.Groups.communityFull
                    : CoreErrors.message(error, fallback: L10n.Groups.communityListError)
            }
        }
    }
}

struct CommunityCreatePreview: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let fromSpace: Bool
    var long = false
    @State private var open = true

    var body: some View {
        let options = zip(model.fixtures.spaces.prefix(2), [("workshop", "Neighbourhood Workshop"), ("studio", "Riverside Studio")]).map { entry in // i18n-ignore: synthetic preview names shared with web
            var space = entry.0
            space.id = entry.1.0
            space.title = entry.1.1
            return space
        }
        let additional: [SpaceItem] = long ? (1...30).compactMap { index in
            guard var space = options.first else { return nil }
            space.id = "space-\(index)"
            space.title = "Repair Studio \(index)" // i18n-ignore: synthetic UI test fixture
            return space
        } : []
        ZStack {
            theme.page.ignoresSafeArea()
            if open {
                CommunityCreateView(initialSpace: fromSpace ? "workshop" : nil, close: { open = false }, created: { _ in },
                                    previewSpaces: options + additional)
            }
        }
    }
}
