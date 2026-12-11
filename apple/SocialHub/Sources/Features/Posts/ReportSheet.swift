// Report a post or comment (owner request, 30 Nov 2026): a short sheet with six categories.
// Picking one is the confirmation ("Checking…"); the answer comes back within seconds
// ("Removed — it breaks the community guidelines", "doesn't break the community guidelines", or
// "We'll have a person look at it"), with the stored-answer note when this version was checked
// before. Then Hide this post / Block <author> (with a confirmation; applied when the sheet
// closes) / Request human review, and Done. Phones get a bottom sheet (grabber, Close, swipe
// down), wide windows a centred card, like PostSheet. Wording: Kit `ReportSheetCopy`.
//
// Web counterparts: frontend/src/lib/components/ReportSheet.tsx, ReportSheet.css,
// frontend/src/lib/components/PostSheet.tsx, PostSheet.css (the sheet itself)
import SwiftUI
import SocialHubKit

struct ReportSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    let noun: ReportNoun
    /// End-to-end encrypted: reporting sends this one item's content.
    let encrypted: Bool
    let authorName: String
    /// Blocking is offered (not yourself, not a sample post).
    var canBlock = true
    let report: (ReportCategory) async throws -> ReportAnswer
    let humanReview: (String) async throws -> Void
    let hide: () async throws -> Void
    /// Closed: `gone` when it is no longer shown to you (hidden, removed or blocked), `block`
    /// when the author is to be blocked.
    let onClose: (_ gone: Bool, _ block: Bool) -> Void
    /// Previews: start with this answer.
    var initial: ReportAnswer? = nil
    var lookup: (() async throws -> ReportAnswer?)? = nil

    private enum Step: Equatable {
        case choose
        case lookupError
        case checking(ReportCategory)
        case answer(ReportAnswer)
        case error(ReportCategory, String)
    }

    @State private var step: Step = .choose
    @State private var lookupAttempt = 0
    @State private var lookedUp = false
    @State private var hidden = false
    @State private var blocked = false
    @State private var confirmBlock = false
    @State private var review: Review = .none
    @State private var busy = false
    @State private var shown = false
    @State private var drag: CGFloat = 0
    @AccessibilityFocusState private var headingFocused: Bool

    private enum Review { case none, sending, sent, failed }

    private var answer: ReportAnswer? {
        if case .answer(let answer) = step { return answer }
        return nil
    }
    private var gone: Bool { ReportSheetCopy.gone(answer: answer, hidden: hidden, blocked: blocked) }

    var body: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width >= 900
            ZStack(alignment: wide ? .center : .bottom) {
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .overlay(Color.hex(0x17231f, alpha: 0x66))
                    .ignoresSafeArea()
                    .opacity(shown ? 1 : 0)
                    .onTapGesture(perform: dismiss)
                    .accessibilityHidden(true)
                sheet(wide: wide, maxHeight: proxy.size.height - (wide ? 48 : max(16, proxy.safeAreaInsets.top)))
                    .frame(maxWidth: wide ? min(560, proxy.size.width - 48) : .infinity)
                    .offset(y: shown ? drag : (wide ? 0 : proxy.size.height))
                    .opacity(wide && !shown ? 0 : 1)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .ignoresSafeArea(edges: wide ? [] : .bottom)
        }
        .tint(theme.accent)
        .environment(\.openURL, LegalLinkRun.action(model))
        .onKeyPress(.escape) {
            dismiss()
            return .handled
        }
        .onAppear {
            if let initial { step = .answer(initial) }
            withAnimation(reduced ? nil : .timingCurve(0.215, 0.61, 0.355, 1, duration: 0.2)) { shown = true }
            model.sectionModalOpen = true
        }
        .onDisappear { model.sectionModalOpen = false }
        .task(id: lookupAttempt) {
            guard initial == nil, let lookup else { return }
            do {
                let found = try await lookup()
                guard !Task.isCancelled else { return }
                if let found { step = .answer(found) }
                lookedUp = true
            } catch {
                if !Task.isCancelled { step = .lookupError }
            }
        }
    }

    private func sheet(wide: Bool, maxHeight: CGFloat) -> some View {
        let shape = wide
            ? AnyShape(RoundedRectangle(cornerRadius: DesignTokens.sheetRadius, style: .continuous))
            : AnyShape(UnevenRoundedRectangle(topLeadingRadius: DesignTokens.sheetRadius, topTrailingRadius: DesignTokens.sheetRadius, style: .continuous))
        return ViewThatFits(in: .vertical) {
            content(wide: wide)
            ScrollView { content(wide: wide) }.scrollIndicators(.hidden)
        }
        .frame(maxWidth: .infinity, maxHeight: maxHeight, alignment: .top)
        .fixedSize(horizontal: false, vertical: true)
        .background(theme.page)
        .clipShape(shape)
        .overlay(shape.stroke(theme.line, lineWidth: 1))
        .overlay(alignment: .top) {
            ZStack(alignment: .topTrailing) {
                if !wide {
                    Capsule().fill(theme.line).frame(width: 40, height: 5).padding(.top, 8)
                        .frame(maxWidth: .infinity)
                        .accessibilityHidden(true)
                }
                Button(action: dismiss) {
                    Text("×").font(.lexend(22)).foregroundStyle(theme.ink)
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(theme.surfaceSoft))
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                }
                .buttonStyle(.pressable)
                .padding(.trailing, 6).padding(.top, 4)
                .accessibilityLabel(ReportSheetCopy.close)
                .accessibilityIdentifier("report-sheet-close")
            }
        }
        .shadow(color: Color.black.opacity(0.2), radius: 30, x: 0, y: wide ? 12 : -12)
        .gesture(swipeDown, including: wide ? .subviews : .all)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(ReportSheetCopy.label(noun))
        .accessibilityIdentifier("report-sheet")
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, dismiss)
    }

    private func content(wide: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(ReportSheetCopy.title(answer, noun: noun))
                .font(.lexend(18.4, .bold))
                .foregroundStyle(theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.trailing, 40)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($headingFocused)
                .accessibilityIdentifier("report-sheet-title")
            if let answer {
                answerPart(answer)
            } else if step == .lookupError {
                Text(L10n.Moderation.reportLookupFailed).foregroundStyle(theme.error)
                ChatDialogButton(title: L10n.Common.retry, identifier: "report-retry-lookup") {
                    step = .choose
                    lookupAttempt += 1
                }
            } else if lookup != nil && !lookedUp {
                Text(L10n.Moderation.reportLookup).foregroundStyle(theme.muted)
            } else {
                choosePart
            }
        }
        .font(.lexend(14.4))
        .padding(.horizontal, 16)
        .padding(.top, wide ? 20 : 30)
        .padding(.bottom, 18)
        .frame(maxWidth: 520, alignment: .leading)
        .frame(maxWidth: .infinity)
        .safeAreaPadding(wide ? [] : .bottom)
    }

    // MARK: Choose

    @ViewBuilder private var choosePart: some View {
        Text(ReportSheetCopy.hint(noun))
            .foregroundStyle(theme.muted)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("report-sheet-hint")
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
            ForEach(ReportCategory.allCases, id: \.self) { category in
                categoryButton(category)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(ReportSheetCopy.hint(noun))
        if case .checking = step {
            Text(ReportSheetCopy.checking).foregroundStyle(theme.ink)
                .accessibilityIdentifier("report-sheet-checking")
        }
        if case .error(_, let message) = step {
            Text(message).foregroundStyle(theme.error)
                .accessibilityIdentifier("report-sheet-error")
        }
        Text(noteText)
            .font(.lexend(13))
            .foregroundStyle(theme.muted)
            .lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("report-sheet-note")
    }

    private var noteText: AttributedString {
        var text = AttributedString(ReportSheetCopy.note(encrypted: encrypted, noun: noun, author: authorName))
        var link = AttributedString(ReportSheetCopy.guidelines)
        link.link = LegalLink.url(.guidelines)
        link.underlineStyle = Text.LineStyle.single
        link.foregroundColor = theme.accent
        text.append(link)
        return text
    }

    private func categoryButton(_ category: ReportCategory) -> some View {
        let checking: Bool = { if case .checking = step { return true }; return false }()
        let picked: Bool = {
            switch step {
            case .checking(let value), .error(let value, _): return value == category
            default: return false
            }
        }()
        return Button { choose(category) } label: {
            Text(category.label)
                .font(.lexend(14.4, .semibold))
                .foregroundStyle(theme.ink)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                .padding(.horizontal, 14)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(picked ? theme.surfaceSoft : theme.surface))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(picked ? theme.accent : theme.line, lineWidth: 1))
                .shadow(color: theme.shadow, radius: 4, x: 0, y: 3)
                .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.pressableFlat)
        .disabled(checking)
        .opacity(checking && !picked ? 0.6 : 1)
        .accessibilityLabel(category.label)
        .accessibilityAddTraits(picked ? .isSelected : [])
        .accessibilityIdentifier("report-category-\(category.rawValue)")
    }

    private func choose(_ category: ReportCategory) {
        if case .checking = step { return }
        Haptics.tap()
        step = .checking(category)
        Task { @MainActor in
            do {
                let answer = try await report(category)
                withAnimation(reduced ? nil : .easeOut(duration: 0.2)) { step = .answer(answer) }
            } catch {
                step = .error(category, ReportSheetCopy.failure(error))
            }
            headingFocused = true
        }
    }

    // MARK: Answer

    @ViewBuilder private func answerPart(_ answer: ReportAnswer) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(ReportSheetCopy.answer(answer)).foregroundStyle(theme.ink)
                .accessibilityIdentifier("report-sheet-answer")
            if let date = answer.reportedAt {
                Text(L10n.Moderation.reportedAt(when: L10nFormat.date(date, template: "yMMMdjjmm")))
                    .foregroundStyle(theme.ink)
                    .accessibilityIdentifier("report-sheet-reported-at")
            } else if answer.stored {
                Text(ReportSheetCopy.stored(noun)).foregroundStyle(theme.muted)
                    .accessibilityIdentifier("report-sheet-stored")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        ReportActionsFlow(spacing: 8) {
            if ReportSheetCopy.offersHide(answer) {
                ChatDialogButton(title: ReportSheetCopy.hide(noun, hidden: hidden), identifier: "report-sheet-hide") {
                    guard !hidden, !busy else { return }
                    busy = true
                    Task { @MainActor in
                        do {
                            try await hide()
                            hidden = true
                        } catch {}
                        busy = false
                    }
                }
                .disabled(hidden || busy)
                .opacity(hidden || busy ? 0.6 : 1)
            }
            if canBlock && !confirmBlock {
                ChatDialogButton(title: ReportSheetCopy.blockButton(authorName, blocked: blocked), identifier: "report-sheet-block") {
                    confirmBlock = true
                }
                .disabled(blocked || busy)
                .opacity(blocked || busy ? 0.6 : 1)
            }
            if ReportSheetCopy.offersReview(answer) {
                ChatDialogButton(title: reviewTitle, identifier: "report-sheet-review") { sendReview(answer) }
                    .disabled(review == .sending || review == .sent)
                    .opacity(review == .sending || review == .sent ? 0.6 : 1)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(ReportSheetCopy.actionsLabel)
        if canBlock && confirmBlock { blockConfirmation }
        if review == .sent {
            Text(ReportSheetCopy.reviewSent).foregroundStyle(theme.ink).accessibilityIdentifier("report-sheet-review-sent")
        }
        if review == .failed {
            Text(ReportSheetCopy.reviewFailed).foregroundStyle(theme.error).accessibilityIdentifier("report-sheet-review-failed")
        }
        if blocked {
            Text(ReportSheetCopy.blockedStatus(authorName)).foregroundStyle(theme.ink).accessibilityIdentifier("report-sheet-blocked")
        }
        HStack {
            Spacer(minLength: 0)
            ChatDialogButton(title: ReportSheetCopy.done, kind: .primary, identifier: "report-sheet-done", action: dismiss)
        }
    }

    private var reviewTitle: String {
        switch review {
        case .sent: ReportSheetCopy.reviewRequested
        case .sending: ReportSheetCopy.sending
        default: ReportSheetCopy.requestReview
        }
    }

    private var blockConfirmation: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(ReportSheetCopy.blockConfirm(authorName))
                .foregroundStyle(theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                ChatDialogButton(title: ReportSheetCopy.cancel, identifier: "report-sheet-block-cancel") { confirmBlock = false }
                ChatDialogButton(title: ReportSheetCopy.block, kind: .primary, identifier: "report-sheet-block-confirm") {
                    // Applied when the sheet closes: blocking hides the card (and the sheet with it).
                    blocked = true
                    confirmBlock = false
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(theme.surfaceSoft))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(ReportSheetCopy.blockQuestion(authorName))
        .accessibilityIdentifier("report-sheet-block-question")
    }

    private func sendReview(_ answer: ReportAnswer) {
        guard review != .sending, review != .sent else { return }
        review = .sending
        Task { @MainActor in
            do {
                try await humanReview(answer.id)
                review = .sent
            } catch {
                review = .failed
            }
        }
    }

    // MARK: Closing

    private var swipeDown: some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in drag = max(0, value.translation.height) }
            .onEnded { value in
                let speed = value.predictedEndTranslation.height - value.translation.height
                if value.translation.height > 90 || (value.translation.height > 24 && speed * 4 > 600) {
                    dismiss()
                } else {
                    withAnimation(reduced ? nil : Motion.chrome) { drag = 0 }
                }
            }
    }

    private func dismiss() {
        let gone = self.gone, block = blocked
        withAnimation(reduced ? nil : .easeIn(duration: 0.16)) { shown = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + (reduced ? 0.05 : 0.18)) { onClose(gone, block) }
    }
}

/// Buttons that wrap onto the next line when they don't fit (web `flex-wrap: wrap`).
struct ReportActionsFlow: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width {
                y += row + spacing
                x = 0
                row = 0
            }
            x += size.width + spacing
            row = max(row, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: proposal.width ?? widest, height: y + row)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, row: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                y += row + spacing
                x = bounds.minX
                row = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            row = max(row, size.height)
        }
    }
}
