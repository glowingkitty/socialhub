// Terms of Use, Privacy Policy and Community Guidelines over the current screen (from the consent
// sheet links, the ••• menu, a post's moderation note, the composer and the report dialog). The text is the canonical markdown in docs/legal, bundled as
// Resources/Legal/<name>.md by scripts/sync-legal.sh; `LegalMarkdown` splits it into blocks and
// AttributedString renders the inline **bold** and [links](url). A statement of reasons opens the
// Community Guidelines at its category's section (`section`), scrolled to and highlighted.
//
// The documents are English only (docs/i18n.md "Legal texts"): in another UI language a note says
// so (`legal.englishOnlyNote`), and a reviewed `<name>.<lang>.md` in the bundle is used instead.
//
// Web counterparts: frontend/src/lib/legal/LegalDocument.tsx (LegalDialog `section`,
// GUIDELINE_SECTIONS, slug), LegalDocument.css, StatementOfReasons.css (`[data-highlight]`)
import SwiftUI
import SocialHubKit

enum LegalText {
    static func source(_ doc: LegalDoc) -> String {
        if let translated = translation(doc) { return translated }
        return file(doc.resourceName) ?? "# \(doc.title)\n\n\(L10n.Legal.unavailable)"
    }

    /// A reviewed translation in the UI language (`terms-of-use.de.md`), nil for English or when none exists.
    static func translation(_ doc: LegalDoc) -> String? {
        let language = L10n.language
        guard language != "en" else { return nil }
        return file("\(doc.resourceName).\(language)") // i18n-ignore: resource name
    }

    private static func file(_ name: String) -> String? {
        let url = Bundle.main.url(forResource: name, withExtension: "md", subdirectory: "Legal")
            ?? Bundle.main.url(forResource: name, withExtension: "md")
        return url.flatMap { try? String(contentsOf: $0, encoding: .utf8) }
    }

    static func inline(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(text)
    }
}

struct LegalDocumentView: View {
    @Environment(\.theme) private var theme
    let doc: LegalDoc
    /// A category or section to open at (Community Guidelines).
    var section: String? = nil
    let open: (LegalDoc) -> Void
    let close: () -> Void

    var body: some View {
        let blocks = LegalMarkdown.blocks(LegalText.source(doc))
        let englishOnly = L10n.language != "en" && LegalText.translation(doc) == nil
        GeometryReader { proxy in
            ZStack {
                Color.black.opacity(0.4)
                    .ignoresSafeArea()
                    .onTapGesture(perform: close)
                    .accessibilityHidden(true)
                VStack(spacing: 0) {
                    HStack {
                        Text(doc.title).font(.lexend(13.6, .semibold)).foregroundStyle(theme.accent)
                        Spacer()
                        Button(action: close) {
                            Text("×").font(.lexendFixed(20.8)).foregroundStyle(theme.ink)
                                .frame(width: 36, height: 36)
                                .background(Circle().fill(theme.surface))
                        }
                        .buttonStyle(.pressable)
                        .accessibilityLabel(L10n.Legal.a11yCloseDoc(title: doc.title))
                        .accessibilityIdentifier("legal-close")
                    }
                    .padding(.top, 12).padding(.bottom, 8)
                    ScrollViewReader { reader in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 0) {
                                if englishOnly {
                                    Text(L10n.Legal.englishOnlyNote)
                                        .font(.lexend(13.6))
                                        .foregroundStyle(theme.muted)
                                        .padding(.top, 6)
                                        .accessibilityIdentifier("legal-language-note")
                                }
                                ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
                                    view(block, first: index == 0)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.bottom, 18)
                        }
                        .scrollIndicators(.visible)
                        .accessibilityIdentifier("legal-\(doc.rawValue)")
                        .task(id: target) {
                            guard let target else { return }
                            await Task.yield()
                            reader.scrollTo(target, anchor: .top)
                        }
                    }
                }
                .padding(.horizontal, 18)
                .frame(maxWidth: min(720, proxy.size.width - 24))
                .frame(maxHeight: proxy.size.height - 40)
                .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(theme.page))
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(doc.title)
                .accessibilityAddTraits(.isModal)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .tint(theme.accent)
        .environment(\.openURL, OpenURLAction { url in
            // The drafts link each other by file name or web path (`/legal/guidelines`); anything
            // else opens outside the app.
            if url.scheme == LegalLink.scheme, let doc = LegalDoc(rawValue: url.host ?? "") { open(doc); return .handled }
            if url.scheme == nil || url.isFileURL {
                if let doc = LegalDoc.linked(url.path) { open(doc); return .handled }
                return .discarded
            }
            return .systemAction
        })
        .transition(.opacity)
        .accessibilityIdentifier("legal-document")
    }

    /// The section id to scroll to and highlight (web `guidelineSection`), nil without one.
    private var target: String? {
        guard let section, !section.isEmpty else { return nil }
        // Other documents: a heading's id ("private-profile-photo-checks").
        return doc == .guidelines ? GuidelineSections.section(section) : section
    }

    /// Highlighted like the web's `[data-highlight]` (accent at 12 %, 8 pt corners).
    @ViewBuilder
    private func highlight<V: View>(_ content: V, id: String?) -> some View {
        if let id {
            content
                .background(RoundedRectangle(cornerRadius: 8).fill(id == target ? theme.accent.opacity(0.12) : .clear))
                .id(id)
                .accessibilityIdentifier("legal-section-\(id)")
                .accessibilityValue(id == target ? L10n.Legal.a11yHighlighted : "")
        } else {
            content
        }
    }

    @ViewBuilder private func view(_ block: LegalBlock, first: Bool) -> some View {
        switch block {
        case .heading(let level, let text):
            highlight(Text(LegalText.inline(text))
                .font(.lexend(level == 1 ? 25.6 : level == 2 ? 19.2 : 16, .bold))
                .foregroundStyle(theme.ink)
                .padding(.top, level == 1 ? 18 : level == 2 ? 26 : 18)
                .padding(.bottom, level == 1 ? 10 : level == 2 ? 8 : 6)
                .accessibilityAddTraits(.isHeader), id: GuidelineSections.slug(text))
        case .paragraph(let text):
            if first && text.hasPrefix("**") && text.hasSuffix("**") {
                // The draft notice: a highlighted box (web `.legal-document > p:first-child strong`).
                Text(LegalText.inline(text))
                    .font(.lexend(16))
                    .foregroundStyle(theme.ink)
                    .padding(.vertical, 10).padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 12).fill(theme.accentSoft))
                    .padding(.bottom, 12)
            } else {
                Text(LegalText.inline(text))
                    .font(.lexend(16))
                    .foregroundStyle(theme.ink)
                    .lineSpacing(8)
                    .padding(.bottom, 12)
            }
        case .list(let items):
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    // Rules that start with a bold name ("**Hate.**") get an anchor of that name.
                    highlight(HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("•").font(.lexend(16)).foregroundStyle(theme.ink).accessibilityHidden(true)
                        Text(LegalText.inline(item)).font(.lexend(16)).foregroundStyle(theme.ink).lineSpacing(8)
                    }, id: GuidelineSections.itemAnchor(item))
                }
            }
            .padding(.leading, 6)
            .padding(.bottom, 12)
        }
    }
}
