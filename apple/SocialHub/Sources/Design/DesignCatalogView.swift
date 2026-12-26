// Web counterparts: frontend/src/design-system/Catalog.tsx, lib/components/DesignSystem.tsx.
import SwiftUI
import SocialHubKit

struct DesignCatalogView: View {
    @Environment(AppModel.self) private var model
    @State private var palette = DesignTokens.defaultPalette
    @State private var dark: Bool
    @State private var tab: AppSection = .people
    @State private var nearby = false
    @State private var name = ""
    @State private var city = "Berlin"
    @State private var email = "hello@"
    @State private var report: SampleReport?
    let close: () -> Void

    private enum SampleReport { case answer, error }
    private enum Section: String, CaseIterable {
        case foundations = "Foundations", atoms = "Atoms", molecules = "Molecules"
        case organisms = "Organisms", layout = "Layout & behaviour"
        case refined = "Refined design"
    }

    init(dark: Bool, close: @escaping () -> Void) {
        _dark = State(initialValue: dark)
        self.close = close
    }

    private var theme: Theme { .resolve(palette: palette, dark: dark) }

    var body: some View {
        GeometryReader { geometry in
            let paired = geometry.size.width > 720
            ScrollViewReader { reader in
                ScrollView {
                    VStack(alignment: .leading, spacing: DesignTokens.space32) {
                        header
                        FlowLayout(spacing: DesignTokens.space12) {
                            ForEach(Section.allCases, id: \.self) { section in
                                Button(section.rawValue) { reader.scrollTo(section, anchor: .top) }
                                    .buttonStyle(.pressableFlat)
                                    .font(.lexend(DesignTokens.fontBody))
                            }
                        }
                        section(.foundations) {
                            pair(paired) { typography } second: { colours }
                            foundationScales
                        }
                        section(.atoms) {
                            pair(paired) { buttons } second: { inputs }
                            chips
                        }
                        section(.molecules) {
                            pair(paired) { card } second: { messages }
                        }
                        section(.organisms) {
                            postCards(paired: paired)
                            profileHeaders(paired: paired)
                            pair(paired) { sheets } second: { navigation }
                        }
                        section(.layout) {
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .top), count: paired ? 2 : 1),
                                      alignment: .leading, spacing: DesignTokens.space16) {
                                ForEach(DesignTokens.catalogRules) { rule in
                                    specimen(rule.title) { Text(rule.body) }
                                }
                            }
                        }
                        section(.refined) { RefinedCatalogPreview(palette: palette, dark: dark, paired: paired) }
                    }
                    .padding(.horizontal, DesignTokens.space16)
                    .padding(.vertical, geometry.size.width >= 900 ? 64 : DesignTokens.space24)
                    .frame(maxWidth: 1152)
                    .frame(maxWidth: .infinity)
                }
                .accessibilityIdentifier("design-catalog")
                .accessibilityHidden(report != nil)
            }
        }
        .background(theme.page.ignoresSafeArea())
        .overlay {
            if let report {
                ReportSheet(noun: .post, encrypted: false, authorName: "Rowan",
                            report: { category in
                                try await Task.sleep(for: .milliseconds(750))
                                if report == .error { throw CocoaError(.fileWriteUnknown) }
                                return ReportAnswer(id: "design-sample", result: .allowed, category: category.rawValue)
                            }, humanReview: { _ in }, hide: {}, onClose: { _, _ in self.report = nil })
            }
        }
        .foregroundStyle(theme.ink)
        .tint(theme.accent)
        .font(TextRole.body)
        .environment(\.theme, theme)
        .environment(\.colorScheme, dark ? .dark : .light)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: DesignTokens.space12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: DesignTokens.space4) {
                    Text("SocialHub").font(.lexend(DesignTokens.space32, .bold)).accessibilityAddTraits(.isHeader)
                    Text("Design system").foregroundStyle(theme.muted)
                }
                Spacer()
                ChatDialogButton(title: "Close", identifier: "design-close", action: close)
            }
            FlowLayout(spacing: DesignTokens.space8) {
                ForEach(DesignTokens.palettes, id: \.id) { choice in
                    ChatDialogButton(title: choice.name, kind: choice.id == palette ? .primary : .outline) { palette = choice.id }
                        .accessibilityAddTraits(choice.id == palette ? [.isSelected] : [])
                }
                ChatDialogButton(title: dark ? "Dark" : "Light", kind: .outline, identifier: "design-appearance") { dark.toggle() }
                    .accessibilityHint("Switch appearance")
            }
        }
    }

    private func section<Content: View>(_ section: Section, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.space16) {
            Text(section.rawValue).font(.lexend(DesignTokens.fontHeading, .bold)).accessibilityAddTraits(.isHeader)
            content()
        }
        .id(section)
    }

    private func specimen<Content: View>(_ title: String, states: String? = nil, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.space16) {
            VStack(alignment: .leading, spacing: DesignTokens.space4) {
                Text(title).font(.lexend(DesignTokens.fontBody, .bold)).accessibilityAddTraits(.isHeader)
                if let states { Text(states).foregroundStyle(theme.muted) }
            }
            content()
        }
        .padding(DesignTokens.panelPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: DesignTokens.radius))
        .overlay(RoundedRectangle(cornerRadius: DesignTokens.radius).strokeBorder(theme.line))
        .shadow(color: theme.shadow, radius: DesignTokens.shadow.blur / 2, x: DesignTokens.shadow.x, y: DesignTokens.shadow.y)
    }

    @ViewBuilder
    private func pair<First: View, Second: View>(_ paired: Bool, @ViewBuilder first: () -> First, @ViewBuilder second: () -> Second) -> some View {
        let layout = paired ? AnyLayout(HStackLayout(alignment: .top, spacing: DesignTokens.space16))
                            : AnyLayout(VStackLayout(alignment: .leading, spacing: DesignTokens.space16))
        layout {
            first().frame(maxWidth: .infinity, alignment: .leading)
            second().frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var typography: some View {
        specimen("Typography") {
            if let typography = DesignTokens.catalogGroups.first(where: { $0.name == "typography" }) {
                Text(DesignTokens.fontFamily).foregroundStyle(theme.muted)
                ForEach(typography.tokens.filter { $0.type == "fontSize" || $0.type == "weight" }) { token in
                    let size = Double(token.css.replacingOccurrences(of: "rem", with: "")) ?? 1
                    VStack(alignment: .leading, spacing: DesignTokens.space4) {
                        Text(token.type == "fontSize" ? "Make time for good company." : "SocialHub typography")
                            .font(token.type == "fontSize" ? .lexend(size * 16) : .lexend(DesignTokens.fontBody, LexendWeight(cssWeight: size)))
                        caption("--\(token.id) · \(token.css)")
                    }
                }
            }
        }
    }

    private var colours: some View {
        specimen("Colours") {
            let samples = DesignTokens.colorSamples(palette: palette, dark: dark)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: 3), spacing: DesignTokens.space8) {
                ForEach(samples.map(\.0), id: \.self) { name in
                    if let rgba = samples.first(where: { $0.0 == name })?.1 {
                        VStack(alignment: .leading, spacing: DesignTokens.space4) {
                            RoundedRectangle(cornerRadius: DesignTokens.space8)
                                .fill(Color.rgba(rgba))
                                .overlay(RoundedRectangle(cornerRadius: DesignTokens.space8).strokeBorder(theme.line))
                                .frame(height: 28)
                                .accessibilityHidden(true)
                            Text("--" + name).font(.system(.caption, design: .monospaced))
                            caption(rgba & 0xff == 0xff ? String(format: "#%06x", rgba >> 8) : String(format: "#%08x", rgba))
                        }
                    }
                }
            }
        }
    }

    private var foundationScales: some View {
        specimen("Spacing, radii, elevation and motion") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), alignment: .top)], alignment: .leading, spacing: DesignTokens.space16) {
                ForEach(DesignTokens.catalogGroups.filter { $0.name != "typography" && $0.name != "components" }) { group in
                    VStack(alignment: .leading, spacing: DesignTokens.space8) {
                        Text(group.name.capitalized).font(.lexend(DesignTokens.fontBody, .semibold))
                        ForEach(group.tokens) { token in
                            VStack(alignment: .leading, spacing: DesignTokens.space2) {
                                caption("--\(token.id)")
                                caption(token.css)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private var buttons: some View {
        specimen("Buttons", states: "Default, hover, pressed, disabled, loading and error") {
            FlowLayout(spacing: DesignTokens.space12) {
                Button {} label: { PrimaryPill(title: "Primary") }.buttonStyle(.pressable)
                ChatDialogButton(title: "Hover") {}.scaleEffect(DesignTokens.scaleHover)
                ChatDialogButton(title: "Pressed") {}.scaleEffect(DesignTokens.scalePressed)
                ChatDialogButton(title: "Disabled") {}.disabled(true)
                ChatDialogButton(title: "Saving…") {}.disabled(true)
                ChatDialogButton(title: "Retry") {}
            }
            caption("Couldn’t save changes.", color: theme.error)
        }
    }

    private var inputs: some View {
        specimen("Inputs", states: "Empty, filled, disabled and invalid") {
            field("Name", value: $name, prompt: "Your name")
            field("City", value: $city)
            field("Disabled", value: .constant("On hold")).disabled(true)
            field("Email", value: $email, invalid: true)
            caption("Enter a complete email address.", color: theme.error)
        }
    }

    private func field(_ label: String, value: Binding<String>, prompt: String = "", invalid: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.space8) {
            Text(label)
            TextField(label, text: value, prompt: Text(prompt))
                .textFieldStyle(.plain)
                .padding(DesignTokens.space12)
                .background(theme.page, in: RoundedRectangle(cornerRadius: DesignTokens.radiusInput))
                .overlay(RoundedRectangle(cornerRadius: DesignTokens.radiusInput).strokeBorder(invalid ? theme.error : theme.line))
        }
    }

    private var chips: some View {
        specimen("Chips", states: "Informational, shared interests and selected filter") {
            InterestChipsView(items: ["design", "art", "coffee", "climbing", "custom:Sourdough baking"].map {
                VisibleInterest(key: $0, isPrivate: false)
            }, mine: ["climbing", "design", "custom:sourdough baking"])
            ChatDialogButton(title: "Nearby", kind: nearby ? .primary : .outline) { nearby.toggle() }
                .accessibilityAddTraits(nearby ? [.isSelected] : [])
        }
    }

    private var card: some View {
        specimen("Card", states: "Surface, contextual text and action") {
            VStack(alignment: .leading, spacing: DesignTokens.space16) {
                Text("Sunday drawing circle").font(.lexend(DesignTokens.fontBody, .bold))
                Text("Bring a sketchbook and meet at the open studio.")
                ChatDialogButton(title: "View details") {}
            }
            .padding(DesignTokens.panelPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.surfaceSoft, in: RoundedRectangle(cornerRadius: DesignTokens.radius))
            .overlay(RoundedRectangle(cornerRadius: DesignTokens.radius).strokeBorder(theme.line))
        }
    }

    private var messages: some View {
        specimen("Chat bubbles", states: "Incoming, outgoing and deleted") {
            VStack(spacing: DesignTokens.space8) {
                MessageBubble(message: Message(id: "design-in", authorId: "christopher",
                                               text: "How was your weekend? Did you end up going to the meetup?", time: "21:42"),
                              own: false, maxWidth: 330)
                MessageBubble(message: Message(id: "design-out", authorId: "me", text: "Hey there, how are you?", time: "21:42"),
                              own: true, maxWidth: 330)
                MessageBubble(message: deletedMessage, own: true, maxWidth: 330)
            }
            .padding(DesignTokens.space12)
            .background(theme.page, in: RoundedRectangle(cornerRadius: DesignTokens.radius))
        }
    }

    private var deletedMessage: Message {
        var message = Message(id: "design-deleted", authorId: "me", text: "", time: "21:42")
        var details = ChatMessageDetails()
        details.deleted = true
        message.details = details
        return message
    }

    private func postCards(paired: Bool) -> some View {
        specimen("Post cards", states: "Text post and photo post") {
            pair(paired) {
                if let post = model.fixtures.posts.first(where: { $0.image == nil && $0.video == nil }) { postSample(post) }
            } second: {
                if let post = model.fixtures.posts.first { postSample(post) }
            }
        }
    }

    private func postSample(_ post: Post) -> some View {
        let person = model.fixtures.people.first(where: { $0.id == post.authorId })
        return PostCard(post: post, sharedAuthor: SharedPostAuthor(name: person?.name ?? "Rowan",
                         avatar: person?.avatar, avatarId: post.authorId))
            .allowsHitTesting(false)
    }

    private func profileHeaders(paired: Bool) -> some View {
        specimen("Profile headers", states: "Default and connection pending") {
            if let person = model.fixtures.people.dropFirst(3).first {
                pair(paired) { profile(person, pending: false) } second: { profile(person, pending: true) }
            }
        }
    }

    private func profile(_ person: Person, pending: Bool) -> some View {
        ProfileHeaderView(name: person.name, photo: person.avatar, mediaEditable: false) {
            FlowLayout(spacing: DesignTokens.space8) {
                ChatDialogButton(title: "Follow") {}
                ChatDialogButton(title: "Message") {}
                ChatDialogButton(title: pending ? "Request sent" : "We’ve met") {}
            }
        }
    }

    private var sheets: some View {
        specimen("Sheet", states: "Open, checking, answer and error") {
            FlowLayout(spacing: DesignTokens.space12) {
                ChatDialogButton(title: "Open report sheet", kind: .primary, identifier: "design-report") { report = .answer }
                ChatDialogButton(title: "Try report error", identifier: "design-report-error") { report = .error }
            }
        }
    }

    private var navigation: some View {
        specimen("Navigation bar", states: "Default and active tab") {
            BottomNav(active: tab, select: { tab = $0 })
        }
    }

    private func caption(_ text: String, color: Color? = nil) -> some View {
        Text(text).font(.lexend(DesignTokens.fontSmall)).foregroundStyle(color ?? theme.muted)
    }
}
