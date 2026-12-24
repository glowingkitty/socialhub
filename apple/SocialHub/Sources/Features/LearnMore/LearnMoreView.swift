// "Learn more" (owner, 23 Dec 2026; docs/specs/learn-more.md): a layer over the app, opened from
// the top bar's info button, the guest intro and Settings → About, never a start page. One section
// per use case, in the order people meet them, each with the real app UI (invented sample people,
// SocialHubKit `LearnMoreSamples`), a large icon heading, one sentence and one quiet "Privacy"
// button. The button opens the shared BottomSheet for just that topic: what we process, who can see
// it, more privacy (with the setting), what we can't protect against, and technical details one
// level deeper. Sections and sheets come from frontend/src/lib/learn-more-topics.json (bundled).
// Closing returns to exactly where the person was: the app stays underneath (iOS full-screen
// cover, the window overlay on the Mac; `coverPresentation`).
//
// Web counterparts: frontend/src/lib/components/LearnMorePage.tsx, LearnMorePage.css,
// frontend/src/lib/learn-more.ts, frontend/src/lib/learn-more-topics.json,
// frontend/src/lib/learn-more-samples.ts, frontend/src/lib/components/SectionHeader.tsx (size="large")
import SwiftUI
import SocialHubKit

struct LearnMoreView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var topics = LearnMoreTopics.bundled()
    /// The topic whose privacy sheet is open.
    @State private var privacy: LearnMoreTopic?
    @State private var width: CGFloat = 0
    @AccessibilityFocusState private var closeFocused: Bool

    /// Two columns from 900 pt, like the web's `@media (min-width: 900px)`.
    private var wide: Bool { width >= 900 }
    private var inset: CGFloat { wide ? 32 : 16 }
    /// The page column (web `--lm-width: 68rem`).
    private static let columnWidth: CGFloat = 1088

    var body: some View {
        ZStack {
            theme.page.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 0) {
                    hero
                    ForEach(Array(topics.enumerated()), id: \.element.id) { index, topic in
                        section(topic, index: index)
                    }
                    final
                }
                .frame(maxWidth: Self.columnWidth)
                .padding(.horizontal, inset)
                .padding(.bottom, 48)
                .frame(maxWidth: .infinity)
            }
            .accessibilityIdentifier("learn-more-scroll")
            .overlay(alignment: .top) {
                closeButton
                    .frame(maxWidth: Self.columnWidth, alignment: .leading)
                    .padding(.horizontal, inset)
                    .padding(.top, 12)
            }
            if let privacy {
                LearnMorePrivacySheet(topic: privacy, close: { self.privacy = nil }, openSetting: openSetting)
                    .transition(.opacity)
                    .zIndex(1)
            }
        }
        .foregroundStyle(theme.ink)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .animation(Motion.fade, value: privacy)
        .onAppear { closeFocused = true }
        .onKeyPress(.escape) {
            guard privacy == nil else { return .ignored }
            close()
            return .handled
        }
        .accessibilityAction(.escape) { if privacy == nil { close() } }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityLabel(L10n.LearnMore.pageTitle)
        .accessibilityIdentifier("learn-more")
    }

    // MARK: Actions

    private func close() { model.guest.learnMoreOpen = false }

    /// Guests: "Try it" opens the account sheet; otherwise back to the app (web `primary`).
    private var guest: Bool { model.guest.active }
    private var primaryTitle: String {
        guest ? L10n.LearnMore.tryIt : model.guest.isLive ? L10n.LearnMore.backToApp : L10n.LearnMore.openApp
    }

    private func primary() {
        close()
        guard guest else { return }
        model.guest.signupTab = "Sign up" // i18n-ignore: tab id
        model.guest.signupOpen = true
    }

    /// "Open the setting": Settings → that group, and the explainer closes (web `/?settings=<group>`).
    private func openSetting(_ setting: String) {
        privacy = nil
        close()
        guard let group = SettingsGroup(rawValue: setting) else { return }
        model.overlay = .menu
        model.settingsGroup = group
    }

    // MARK: Parts

    private var closeButton: some View {
        Button(action: close) {
            HStack(spacing: 6) {
                Image(systemName: "xmark").font(.system(size: 16, weight: .semibold))
                    .accessibilityHidden(true)
                Text(L10n.LearnMore.back).font(.lexend(15, .semibold))
            }
            .foregroundStyle(theme.ink)
            .padding(.leading, 14)
            .padding(.trailing, 18)
            .frame(minHeight: 44)
            .background(Capsule().fill(theme.surfaceStrong.opacity(0.85)))
            .background(.ultraThinMaterial, in: Capsule())
            .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(L10n.LearnMore.a11yBack)
        .accessibilityIdentifier("learn-more-close")
        .accessibilityFocused($closeFocused)
    }

    private func primaryButton(_ identifier: String) -> some View {
        Button(action: primary) { PrimaryPill(title: primaryTitle) }
            .buttonStyle(.pressable)
            .accessibilityIdentifier(identifier)
    }

    /// Eyebrow, title, one sentence and the main action on the accent arc (web `.lm-hero`).
    private var hero: some View {
        VStack(spacing: 16) {
            Text(L10n.LearnMore.eyebrow)
                .font(.lexend(14, .bold))
                .foregroundStyle(theme.accent)
                .padding(.horizontal, 13)
                .padding(.vertical, 5)
                .background(Capsule().fill(theme.accentSoft))
            Text(L10n.LearnMore.heroTitle)
                .font(.lexend(wide ? 52 : 34, .bold))
                .foregroundStyle(theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("learn-more-title")
            Text(L10n.LearnMore.heroLead)
                .font(.lexend(wide ? 20 : 17))
                .foregroundStyle(theme.ink)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 608)
            primaryButton("learn-more-primary")
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 736)
        .padding(.top, 88)
        .padding(.bottom, wide ? 72 : 44)
        .frame(maxWidth: .infinity)
        .background(alignment: .bottom) {
            // The guest intro's arc, larger: a wide ellipse whose lower edge is the hero's bottom.
            GeometryReader { proxy in
                let reach = proxy.size.height + 320
                Ellipse()
                    .fill(theme.surfaceStrong)
                    .frame(width: max(proxy.size.width * 1.6, 1536), height: reach * 2)
                    .position(x: proxy.size.width / 2, y: proxy.size.height - reach)
            }
            .accessibilityHidden(true)
        }
    }

    /// One use case: the text and the picture, side by side from 900 pt (alternating sides).
    @ViewBuilder
    private func section(_ topic: LearnMoreTopic, index: Int) -> some View {
        Group {
            if wide {
                let gap: CGFloat = 40
                let content = max(0, min(width - 2 * inset, Self.columnWidth) - gap)
                HStack(alignment: .center, spacing: gap) {
                    if index % 2 == 1 {
                        LearnMoreScreen(topic: topic.id).frame(width: content * 0.6)
                        sectionText(topic).frame(width: content * 0.4)
                    } else {
                        sectionText(topic).frame(width: content * 0.4)
                        LearnMoreScreen(topic: topic.id).frame(width: content * 0.6)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 20) {
                    sectionText(topic)
                    LearnMoreScreen(topic: topic.id)
                }
            }
        }
        .padding(.top, wide ? 56 : 32)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("learn-more-section-\(topic.id.rawValue)")
    }

    private func sectionText(_ topic: LearnMoreTopic) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(glyph: LearnMoreGlyph.path(topic.glyph), title: LearnMoreText.title(topic.id), large: true)
            Text(LearnMoreText.body(topic.id))
                .font(.lexend(18))
                .foregroundStyle(theme.ink)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
            Button { privacy = topic } label: {
                HStack(spacing: 6) {
                    StrokeGlyph(path: LearnMoreGlyph.privacy, size: 16, lineWidth: 2)
                    Text(L10n.LearnMore.privacy).font(.lexend(15, .semibold)).underline()
                }
                .foregroundStyle(theme.muted)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressableFlat)
            .accessibilityLabel(LearnMoreText.sheetTitle(topic.id))
            .accessibilityIdentifier("learn-more-privacy-\(topic.id.rawValue)")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var final: some View {
        VStack(spacing: 12) {
            Text(L10n.LearnMore.finalTitle)
                .font(.lexend(wide ? 34 : 26, .bold))
                .foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
            Text(L10n.LearnMore.finalBody)
                .font(.lexend(16))
                .foregroundStyle(theme.ink)
            primaryButton("learn-more-final-primary")
        }
        .multilineTextAlignment(.center)
        .padding(.vertical, wide ? 48 : 32)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(theme.surfaceStrong))
        .padding(.top, wide ? 64 : 40)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("learn-more-final")
    }
}

// MARK: - The pictures

/// The real app UI for each use case with the invented sample people, labelled "Invented example",
/// inert and hidden from VoiceOver like the web's `inert aria-hidden` stage (web `Screen`).
private struct LearnMoreScreen: View {
    @Environment(\.theme) private var theme
    let topic: LearnMoreTopic.ID

    var body: some View {
        ZStack(alignment: .topLeading) {
            stage
                .frame(maxWidth: 416)
                .frame(maxWidth: .infinity)
                .padding(.top, 40)
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            Text(L10n.LearnMore.sampleBadge)
                .font(.lexendFixed(12, .bold))
                .foregroundStyle(theme.accent)
                .padding(.horizontal, 10)
                .padding(.vertical, 2)
                .background(Capsule().fill(theme.accentSoft))
                .padding(.top, 12)
                .padding(.leading, 16)
        }
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(theme.surfaceStrong))
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.LearnMore.sampleBadge)
        .accessibilityIdentifier("learn-more-screen-\(topic.rawValue)")
    }

    @ViewBuilder
    private var stage: some View {
        switch topic {
        case .connect:
            // The Share screen's QR code (an invented address) beside a People card.
            HStack(alignment: .center, spacing: 12) {
                LearnMoreSampleQR(name: LearnMoreSamples.mia.name)
                    .frame(maxWidth: 168)
                ProfileCardButton(person: LearnMoreSamples.ole, portraitReveal: true, firstNameOnly: true, compact: true) {}
                    .frame(maxWidth: 168)
            }
            .frame(maxWidth: .infinity)
        case .remember:
            ChatStartCard(conversation: LearnMoreSamples.chat, openProfile: {}, openSettings: {},
                          sample: ChatStartSample(person: LearnMoreSamples.mia, meeting: LearnMoreSamples.meeting))
        case .chats:
            VStack(spacing: 8) {
                ForEach(LearnMoreSamples.messages.indices, id: \.self) { index in
                    let item = LearnMoreSamples.messages[index]
                    MessageBubble(message: item.message, own: item.own,
                                  authorName: item.own ? nil : LearnMoreSamples.mia.name, maxWidth: 330)
                }
                CallLineView(message: LearnMoreSamples.call)
            }
        case .posts:
            // A shared post's card: the author from the sample, not from the app's people.
            PostCard(post: LearnMoreSamples.post,
                     sharedAuthor: SharedPostAuthor(name: LearnMoreSamples.ana.name, avatarId: LearnMoreSamples.ana.id))
        case .events:
            let event = LearnMoreSamples.event
            GatheringCard(card: GatheringCardModel(
                id: event.id, kind: .event, title: event.title, image: "", line1: event.line1, line2: event.line2,
                status: L10n.Events.statusGoing, faces: event.people,
                label: Gatherings.cardLabel(kind: .event, names: event.people.map(\.name), going: true)))
        case .spaces:
            HereNowView(kind: .space, place: LearnMoreSamples.space.title, until: nil, people: LearnMoreSamples.here,
                        count: nil, columns: CollectionLayout.tracks(3), leave: nil, open: { _ in })
        case .projects:
            ProfileProjectCard(project: LearnMoreSamples.project) {}
        }
    }
}

/// The Share screen's QR code for an invented sample address, with the name below (web `SampleQr`).
private struct LearnMoreSampleQR: View {
    @Environment(\.theme) private var theme
    let name: String
    @State private var image: CGImage?

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                Color.white
                if let image {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .interpolation(.none)
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: 144)
            Text(verbatim: name)
                .font(.lexend(14, .bold))
                .foregroundStyle(Color.hex(0x111111))
                .lineLimit(1)
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color.white))
        .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
        .task {
            if image == nil { image = ProfileQRCode.image(for: LearnMoreSamples.connectCode) }
        }
    }
}

// MARK: - The privacy sheet

/// One topic's privacy: four scannable rows, technical details one level deeper (web `PrivacySheet`).
private struct LearnMorePrivacySheet: View {
    @Environment(\.theme) private var theme
    @Environment(\.openURL) private var openURL
    @State private var technical = false
    let topic: LearnMoreTopic
    let close: () -> Void
    let openSetting: (String) -> Void

    var body: some View {
        BottomSheet(title: LearnMoreText.sheetTitle(topic.id), identifier: "learn-more-privacy-sheet",
                    titleIdentifier: "learn-more-privacy-title", close: close) {
            VStack(alignment: .leading, spacing: 16) {
                row(LearnMoreGlyph.process, L10n.FeaturePrivacy.processRow, LearnMoreText.process(topic.id)) { EmptyView() }
                row(LearnMoreGlyph.who, L10n.FeaturePrivacy.whoRow, LearnMoreText.who(topic.id)) { EmptyView() }
                row(LearnMoreGlyph.more, L10n.FeaturePrivacy.moreRow, LearnMoreText.more(topic.id)) {
                    if let setting = topic.setting {
                        ProfileButton(title: L10n.FeaturePrivacy.openSetting, kind: .outline, identifier: "learn-more-open-setting") {
                            openSetting(setting)
                        }
                        .padding(.top, 8)
                    }
                }
                row(LearnMoreGlyph.limit, L10n.FeaturePrivacy.limitRow, LearnMoreText.limit(topic.id)) { EmptyView() }
                Rectangle().fill(theme.line).frame(height: 1).padding(.top, 4)
                DisclosureGroup(isExpanded: $technical) {
                    details
                } label: {
                    HStack(spacing: 8) {
                        StrokeGlyph(path: LearnMoreGlyph.technical, size: 20, lineWidth: 2)
                        Text(L10n.FeaturePrivacy.technical).font(.lexend(15, .bold))
                    }
                    .foregroundStyle(theme.ink)
                }
                .disclosureGroupStyle(TechnicalDisclosureStyle(ink: theme.ink))
            }
        }
    }

    private func row<Extra: View>(_ glyph: String, _ label: String, _ text: String,
                                  @ViewBuilder extra: () -> Extra) -> some View {
        HStack(alignment: .top, spacing: 12) {
            StrokeGlyph(path: glyph, size: 22, lineWidth: 2)
                .foregroundStyle(theme.accent)
                .frame(width: 40, height: 40)
                .background(Circle().fill(theme.accentSoft))
            VStack(alignment: .leading, spacing: 3) {
                Text(label)
                    .font(.lexend(15, .bold))
                    .foregroundStyle(theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Text(text)
                    .font(.lexend(15))
                    .foregroundStyle(theme.ink)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                extra()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .contain)
    }

    /// Code links on the main branch (plain words, no line numbers) and the matching data cards.
    private var details: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(topic.sources.enumerated()), id: \.offset) { index, source in
                    Button { openURL(source.url) } label: {
                        Text(LearnMoreText.sourceLabel(source))
                            .font(.lexend(15, .semibold))
                            .foregroundStyle(theme.accent)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.pressableFlat)
                    .accessibilityAddTraits(.isLink)
                    .accessibilityIdentifier("learn-more-source-\(index)")
                }
            }
            Text(L10n.FeaturePrivacy.dataList)
                .font(.lexend(15, .bold))
                .foregroundStyle(theme.ink)
                .padding(.top, 8)
                .accessibilityAddTraits(.isHeader)
            ForEach(topic.dataTypes, id: \.self) { type in
                dataCard(type)
            }
        }
    }

    private func dataCard(_ type: String) -> some View {
        let card = LearnMoreText.dataCard(type)
        return VStack(alignment: .leading, spacing: 4) {
            Text(card.title).font(.lexend(14, .bold))
            labeled(L10n.FeaturePrivacy.dataWhoLabel, card.readers)
            labeled(L10n.FeaturePrivacy.dataWhereLabel, card.storage)
            labeled(L10n.FeaturePrivacy.dataServerLabel, card.server)
        }
        .font(.lexend(14))
        .foregroundStyle(theme.ink)
        .lineSpacing(2)
        .fixedSize(horizontal: false, vertical: true)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(theme.surfaceStrong))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("learn-more-data-\(type)")
    }

    /// "Who can read it: Only you." with the label in bold (web `<strong>label:</strong> text`).
    private func labeled(_ label: String, _ value: String) -> Text {
        var bold = AttributedString(label + ":")
        bold.inlinePresentationIntent = .stronglyEmphasized
        return Text(bold + AttributedString(" " + value))
    }
}

/// "Technical details" as a quiet full-width row with a turning chevron (web `<details>`).
private struct TechnicalDisclosureStyle: DisclosureGroupStyle {
    let ink: Color

    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                configuration.isExpanded.toggle()
            } label: {
                HStack(spacing: 8) {
                    configuration.label
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(ink)
                        .rotationEffect(.degrees(configuration.isExpanded ? 180 : 0))
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressableFlat)
            .accessibilityAddTraits(configuration.isExpanded ? [.isSelected] : [])
            .accessibilityIdentifier("learn-more-technical")
            if configuration.isExpanded {
                configuration.content
            }
        }
    }
}
