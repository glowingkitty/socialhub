// Web counterpart: frontend/src/lib/components/CommunityReviewSettings.tsx.
import SocialHubKit
import SwiftUI

struct CommunityReviewNotice: View {
    let tier: CommunityReviewTier
    let scope: CommunityReviewScope?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            switch tier {
            case .cloudReview:
                Text(L10n.Groups.communityReviewCloud).font(.lexend(14, .semibold))
                Text(L10n.Groups.communityReviewCloudWarning)
                if let scope { Text(scope.label) }
            case .off:
                Text(L10n.Groups.communityReviewOffWarning)
            case .onDeviceOnly:
                Text(L10n.Groups.communityReviewLocalHelp)
            }
        }
        .font(.lexend(14))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("community-review-notice")
    }
}

struct CommunityReviewSettings: View {
    let policy: CommunityReviewPolicy
    let busy: Bool
    let save: (CommunityReviewTier, CommunityReviewScope?, String) -> Void
    @State private var tier: CommunityReviewTier
    @State private var scope: CommunityReviewScope
    @State private var rules: String
    @State private var accepted = false

    init(policy: CommunityReviewPolicy, busy: Bool,
         save: @escaping (CommunityReviewTier, CommunityReviewScope?, String) -> Void) {
        self.policy = policy
        self.busy = busy
        self.save = save
        _tier = State(initialValue: policy.tier)
        _scope = State(initialValue: policy.scope ?? .images)
        _rules = State(initialValue: policy.rules)
    }

    private var cloud: Bool { tier == .cloudReview }
    private var chosenScope: CommunityReviewScope? { cloud ? scope : nil }
    private var activeRules: String { cloud ? rules.trimmingCharacters(in: .whitespacesAndNewlines) : "" }
    private var changed: Bool { tier != policy.tier || chosenScope != policy.scope || activeRules != policy.rules }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(L10n.Groups.communityReviewTitle).font(.lexend(14, .semibold))
            ForEach(CommunityReviewTier.allCases, id: \.self) { choice in
                Button {
                    tier = choice
                    accepted = false
                } label: {
                    Label(choice.label, systemImage: tier == choice ? "largecircle.fill.circle" : "circle")
                }
                .buttonStyle(.pressableFlat)
                .accessibilityAddTraits(tier == choice ? .isSelected : [])
                .accessibilityIdentifier("community-review-tier-" + choice.rawValue)
                .disabled(choice == .cloudReview && tier != choice && !policy.cloudAvailable)
            }
            CommunityReviewNotice(tier: tier, scope: chosenScope)
            if cloud {
                if !policy.cloudAvailable { Text(L10n.Groups.communityReviewUnavailable) }
                TextField(L10n.Groups.communityReviewRules, text: $rules, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(3...5)
                    .onChange(of: rules) { _, value in
                        accepted = false
                        if value.count > 2000 { rules = String(value.prefix(2000)) }
                    }
                    .accessibilityIdentifier("community-review-rules")
                ForEach(CommunityReviewScope.allCases, id: \.self) { choice in
                    Button {
                        scope = choice
                        accepted = false
                    } label: {
                        Label(choice.label, systemImage: scope == choice ? "largecircle.fill.circle" : "circle")
                    }
                    .buttonStyle(.pressableFlat)
                    .accessibilityAddTraits(scope == choice ? .isSelected : [])
                    .accessibilityIdentifier("community-review-scope-" + choice.rawValue)
                }
                Button { accepted.toggle() } label: {
                    Label(L10n.Groups.communityReviewAccept, systemImage: accepted ? "checkmark.square.fill" : "square")
                }
                .buttonStyle(.pressableFlat)
                .accessibilityAddTraits(accepted ? .isSelected : [])
                .accessibilityIdentifier("community-review-confirm")
            }
            Button(L10n.Common.save) { save(tier, chosenScope, activeRules) }
                .buttonStyle(.pressable)
                .disabled(!changed || (cloud && (!accepted || activeRules.isEmpty || !policy.cloudAvailable)))
                .accessibilityIdentifier("community-review-save")
        }
        .disabled(busy)
    }
}

struct CommunityReviewFixture: View {
    @State private var policy = CommunityReviewPolicy([
        "tier": "on_device_only", "version": 0, "cloud_available": true
    ])!

    var body: some View {
        ScrollView {
            CommunityReviewSettings(policy: policy, busy: false) { tier, scope, rules in
                if let result = CommunityReviewPolicy([
                    "tier": .string(tier.rawValue), "scope": scope.map { .string($0.rawValue) } ?? .null,
                    "rules": .string(rules), "version": .number(Double(policy.version + 1)), "cloud_available": true
                ]) { policy = result }
            }
            .id(policy.version)
            .padding(16)
        }
    }
}
