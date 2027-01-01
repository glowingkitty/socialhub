// Guest against Plus. A wide window shows both plans side by side; a narrow one has a Guest | Plus
// switch, Plus first, and the plan's button at the bottom. Settings shows it over the whole window
// while `GuestPlus` is on and the account pays for nothing. Prices are the App Store's; until they
// load, the page shows none.
//
// Web counterparts: frontend/src/lib/components/PlansOverview.tsx, PlansOverview.css
import SwiftUI
import SocialHubKit

struct PlansOverviewView: View {
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    /// The App Store's prices for Plus, both or none.
    let price: (month: String, year: String)?
    let busy: Bool
    let onBack: () -> Void
    let onGuest: () -> Void
    let onPlus: () -> Void

    private enum Plan: CaseIterable { case guest, plus }
    private enum Width { case phone, tablet, wide }
    @State private var shown = Plan.plus
    @State private var all = false

    private var quiet: Color { theme.ink.mix(with: theme.muted, by: 0.5) }

    var body: some View {
        GeometryReader { proxy in
            let width: Width = proxy.size.width >= 1000 ? .wide : proxy.size.width >= 600 ? .tablet : .phone
            let content = min(proxy.size.width - (width == .wide ? 80 : 32), width == .wide ? 1160 : 688)
            ScrollView {
                VStack(spacing: width == .wide ? 26 : 22) {
                    header(width, content: content, top: proxy.safeAreaInsets.top)
                    Group {
                        if width == .wide {
                            plans(content)
                        } else {
                            switcher
                            narrowPlan(width)
                        }
                        numbers(width, content: content)
                        compareButton
                    }
                    .frame(width: content)
                }
                .frame(maxWidth: .infinity)
                .padding(.bottom, width == .wide ? 60 : 24)
            }
            .ignoresSafeArea(edges: .top)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if width != .wide { dock.frame(maxWidth: content).frame(maxWidth: .infinity).background(dockFade) }
            }
        }
        .background(theme.page.ignoresSafeArea())
        .foregroundStyle(theme.ink)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("plans-overview")
        .accessibilityAddTraits(.isModal)
        #if os(macOS)
        .onExitCommand(perform: onBack)
        #endif
    }

    // MARK: Top

    private func header(_ width: Width, content: CGFloat, top: CGFloat) -> some View {
        let wide = width == .wide
        return VStack(alignment: .leading, spacing: 6) {
            Button(action: onBack) {
                RefinedIcon(.chevronLeft, size: 24).frame(width: 46, height: 46).background(theme.surface, in: Circle())
            }
            .buttonStyle(.pressableFlat)
            .accessibilityLabel(L10n.Common.back)
            .accessibilityIdentifier("plans-overview-back")
            .padding(.bottom, 8)
            Text(L10n.Billing.overviewTitle)
                .font(.lexend(wide ? 42 : 28, .bold, relativeTo: .title))
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("plans-overview-title")
            Text(lead(wide)).font(.lexend(wide ? 19 : 16)).foregroundStyle(quiet)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: content, alignment: .leading)
        .padding(.top, (wide ? 30 : 14) + top)
        .padding(.bottom, wide ? 0 : 22)
        .frame(maxWidth: .infinity)
        .background { if !wide { LinearGradient(stops: headerStops, startPoint: .top, endPoint: .bottom) } }
    }

    private func lead(_ wide: Bool) -> String {
        guard !wide, shown == .plus, let price else { return L10n.Billing.overviewLead }
        return L10n.Billing.overviewPrice(month: price.month, year: price.year)
    }

    private var headerStops: [Gradient.Stop] {
        theme.isDark ? [.init(color: .hex(0x6b3a28), location: 0), .init(color: .hex(0x3a2219), location: 0.55), .init(color: theme.page, location: 1)]
            : [.init(color: theme.accentSoft, location: 0), .init(color: theme.page, location: 1)]
    }

    private var switcher: some View {
        HStack(spacing: 4) {
            ForEach(Plan.allCases, id: \.self) { plan in
                let on = shown == plan
                Button { animate(reduced, Motion.section) { shown = plan } } label: {
                    Text(plan == .guest ? L10n.Billing.planGuest : L10n.Settings.planPlus)
                        .font(.lexend(15, .semibold))
                        .foregroundStyle(on ? theme.inverse : theme.ink)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(on ? theme.accent : .clear, in: Capsule())
                }
                .buttonStyle(.pressableFlat)
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier(plan == .guest ? "plans-overview-show-guest" : "plans-overview-show-plus")
            }
        }
        .padding(5)
        .background(theme.surface, in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Billing.overviewPlans)
    }

    // MARK: The plans

    /// The colours a card's text stands on.
    private struct Tone {
        let card: Color
        let ink: Color
        let quiet: Color
    }
    private var plain: Tone { Tone(card: theme.surface, ink: theme.ink, quiet: quiet) }

    private func card(_ art: PlansOverviewArt, _ title: String, _ text: String, height: CGFloat, tone: Tone, roomy: Bool, large: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            PlansOverviewArtView(art: art, roomy: roomy).frame(height: height)
            VStack(alignment: .leading, spacing: large ? 6 : 4) {
                Text(title).font(.lexend(large ? 23 : 16, .bold)).foregroundStyle(tone.ink).accessibilityAddTraits(.isHeader)
                Text(text).font(.lexend(large ? 16 : 14)).foregroundStyle(tone.quiet)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, large ? 18 : 14).padding(.top, large ? 16 : 12).padding(.bottom, large ? 20 : 16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(tone.card)
        .clipShape(RoundedRectangle(cornerRadius: large ? 30 : 24, style: .continuous))
    }

    private func scanCard(_ height: CGFloat, _ tone: Tone) -> some View {
        card(.scan, L10n.Billing.cardScanTitle, L10n.Billing.cardScanBody, height: height, tone: tone, roomy: false)
    }
    private func chatCard(_ height: CGFloat, _ tone: Tone) -> some View {
        card(.chat, L10n.Billing.cardChatTitle, L10n.Billing.cardChatBody, height: height, tone: tone, roomy: false)
    }
    private func deviceCard(_ height: CGFloat, _ tone: Tone) -> some View {
        card(.device, L10n.Billing.cardDeviceTitle, L10n.Billing.cardDeviceBody, height: height, tone: tone, roomy: false)
    }

    private func plusCards(_ tone: Tone, roomy: Bool, gap: CGFloat) -> some View {
        let height: CGFloat = roomy ? 196 : 150
        return VStack(spacing: gap) {
            card(.sync, L10n.Billing.cardSyncTitle, L10n.Billing.cardSyncBody, height: roomy ? 282 : 230, tone: tone, roomy: roomy, large: true)
            HStack(spacing: gap) {
                card(.together, L10n.Billing.cardTogetherTitle, L10n.Billing.cardTogetherBody, height: height, tone: tone, roomy: roomy)
                card(.request, L10n.Billing.cardRequestTitle, L10n.Billing.cardRequestBody, height: height, tone: tone, roomy: roomy)
            }
            .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: gap) {
                card(.backup, L10n.Billing.cardBackupTitle, L10n.Billing.cardBackupBody, height: height, tone: tone, roomy: roomy)
                card(.everywhere, L10n.Billing.cardEverywhereTitle, L10n.Billing.cardEverywhereBody, height: height, tone: tone, roomy: roomy)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private func narrowPlan(_ width: Width) -> some View {
        if shown == .plus {
            VStack(alignment: .leading, spacing: 14) {
                plusCards(plain, roomy: width == .tablet, gap: 12)
                Text(L10n.Billing.overviewNoAds).font(.lexend(15)).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true)
            }
        } else if width == .tablet {
            VStack(spacing: 12) {
                HStack(spacing: 12) { scanCard(190, plain); chatCard(190, plain) }.fixedSize(horizontal: false, vertical: true)
                deviceCard(190, plain)
            }
        } else {
            VStack(spacing: 12) { scanCard(190, plain); chatCard(190, plain); deviceCard(190, plain) }
        }
    }

    private func plans(_ content: CGFloat) -> some View {
        let guest = (content - 18) / 2.72
        let guestTone = Tone(card: theme.page.opacity(0.42), ink: theme.ink, quiet: quiet)
        let plusTone = Tone(card: Color.hex(0x15100d).opacity(0.42), ink: .hex(0xfff1e7), quiet: .hex(0xe2cfc2))
        return HStack(spacing: 18) {
            VStack(spacing: 14) {
                planHead(L10n.Billing.planGuest, L10n.Billing.overviewFree, L10n.Billing.overviewGuestLead, nil, ink: theme.ink, quiet: quiet, accent: theme.accent)
                scanCard(238, guestTone)
                chatCard(238, guestTone)
                deviceCard(238, guestTone)
                guestButton
            }
            .padding(.horizontal, 20).padding(.top, 24).padding(.bottom, 20)
            .frame(width: guest)
            .frame(maxHeight: .infinity)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 38, style: .continuous))
            VStack(spacing: 14) {
                planHead(L10n.Settings.planPlus, price.map { L10n.Billing.priceMonth(price: $0.month) }, L10n.Billing.overviewPlusLead,
                         price.map { L10n.Billing.overviewOrYear(price: $0.year) }, ink: plusTone.ink, quiet: plusTone.quiet, accent: .hex(0xf6b18e))
                plusCards(plusTone, roomy: true, gap: 14)
                plusButton(ground: .hex(0xf6b18e), ink: .hex(0x2a1710))
            }
            .padding(.horizontal, 20).padding(.top, 24).padding(.bottom, 20)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(LinearGradient(colors: [.hex(0x8a4a32), .hex(0x4d2d1c)], startPoint: .top, endPoint: .bottom),
                        in: RoundedRectangle(cornerRadius: 38, style: .continuous))
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func planHead(_ name: String, _ amount: String?, _ lead: String, _ yearly: String?, ink: Color, quiet: Color, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text(name).font(.lexend(28, .bold, relativeTo: .title)).foregroundStyle(ink).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 12)
                if let amount { Text(amount).font(.lexend(20, .bold)).foregroundStyle(accent) }
            }
            HStack(alignment: .firstTextBaseline) {
                Text(lead)
                Spacer(minLength: 12)
                if let yearly { Text(yearly) }
            }
            .font(.lexend(15)).foregroundStyle(quiet)
        }
        .padding(.horizontal, 4)
    }

    // MARK: Numbers

    private func numbers(_ width: Width, content: CGFloat) -> some View {
        let wide = width == .wide
        let inset: CGFloat = wide ? 30 : 18, gap: CGFloat = wide ? 30 : 12
        let inner = content - inset * 2
        let column = wide ? (inner - gap * 2) / 3.2 : (inner - gap) / 2
        return VStack(alignment: .leading, spacing: 0) {
            Text(L10n.Billing.numbersTitle).font(.lexend(wide ? 25 : 21, .bold, relativeTo: .title2)).accessibilityAddTraits(.isHeader)
            HStack(spacing: gap) {
                if wide { Spacer(minLength: 0) }
                Text(L10n.Billing.planGuest).frame(width: column, alignment: .leading)
                Text(L10n.Settings.planPlus).foregroundStyle(theme.accent).frame(width: column, alignment: .leading)
            }
            .font(.lexend(wide ? 17 : 14, .bold))
            .padding(.vertical, 13)
            .accessibilityHidden(true)
            ForEach(GuestPlus.numbers + (all ? GuestPlus.moreNumbers : [])) { row($0, wide: wide, gap: gap, column: column) }
            Group {
                Text(L10n.Billing.numbersNotePhotos).padding(.top, 13)
                Text(GuestPlus.fileNote()).padding(.top, 13).padding(.bottom, 14).accessibilityIdentifier("plans-overview-file-note")
            }
            .font(.lexend(wide ? 15 : 14)).foregroundStyle(theme.muted)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, inset).padding(.top, wide ? 26 : 18).padding(.bottom, wide ? 12 : 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 32, style: .continuous))
    }

    private func row(_ number: GuestPlus.Number, wide: Bool, gap: CGFloat, column: CGFloat) -> some View {
        let label = HStack(spacing: 10) {
            RefinedIcon(number.icon, size: 20).foregroundStyle(theme.accent)
            Text(number.label).font(.lexend(wide ? 17 : 15, .medium)).fixedSize(horizontal: false, vertical: true)
        }
        let values = HStack(alignment: .bottom, spacing: gap) {
            value(number.guest, share: number.share, colour: .hex(0xa98a78), wordy: number.wordy.guest, wide: wide).frame(width: column)
            value(number.plus, share: number.share.map { _ in 1 }, colour: theme.accent, wordy: number.wordy.plus, wide: wide).frame(width: column)
        }
        return Group {
            if wide {
                HStack(spacing: gap) { label.frame(maxWidth: .infinity, alignment: .leading); values }
            } else {
                VStack(alignment: .leading, spacing: 8) { label; values }
            }
        }
        .padding(.top, 13).padding(.bottom, wide ? 16 : 13)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(number.label)
        .accessibilityValue("\(L10n.Billing.planGuest): \(number.guest). \(L10n.Settings.planPlus): \(number.plus)")
        .accessibilityIdentifier("plans-number-\(number.id)")
    }

    private func value(_ text: String, share: Double?, colour: Color, wordy: Bool, wide: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(text).font(.lexend(wordy ? (wide ? 17 : 14) : (wide ? 21 : 18), .bold)).fixedSize(horizontal: false, vertical: true)
            if let share {
                Capsule().fill(theme.ink.opacity(0.13)).frame(height: 7)
                    .overlay(alignment: .leading) {
                        GeometryReader { bar in Capsule().fill(colour).frame(width: bar.size.width * share) }
                    }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Buttons

    private func mainButton(_ title: String, icon: LucideIcon? = nil, trailing: LucideIcon? = nil, height: CGFloat = 56,
                            ground: Color, ink: Color, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let icon { RefinedIcon(icon, size: 20) }
                Text(title).font(.lexend(17, .semibold)).multilineTextAlignment(.center)
                if let trailing { RefinedIcon(trailing, size: 20) }
            }
            .foregroundStyle(ink)
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity, minHeight: height)
            .background(ground, in: RoundedRectangle(cornerRadius: height / 2, style: .continuous))
        }
        .buttonStyle(.pressableFlat)
        .accessibilityIdentifier(identifier)
    }

    private var guestButton: some View {
        mainButton(L10n.Billing.guestContinue, ground: theme.accentSoft, ink: theme.ink, identifier: "plans-overview-guest", action: onGuest)
    }

    private func plusButton(ground: Color, ink: Color) -> some View {
        mainButton(L10n.Billing.plusSignUp, icon: .sparkles, ground: ground, ink: ink, identifier: "plans-overview-plus", action: onPlus)
            .disabled(busy).opacity(busy ? 0.6 : 1)
    }

    private var compareButton: some View {
        mainButton(all ? L10n.Billing.compareLess : L10n.Billing.compareAll, trailing: all ? .chevronUp : .chevronDown, height: 60,
                   ground: theme.surfaceStrong, ink: theme.ink, identifier: "plans-overview-compare") {
            animate(reduced, Motion.section) { all.toggle() }
        }
    }

    @ViewBuilder private var dock: some View {
        Group {
            if shown == .plus { plusButton(ground: theme.accent, ink: theme.inverse) } else { guestButton }
        }
        .padding(.top, 26).padding(.bottom, 12)
    }

    private var dockFade: some View {
        LinearGradient(stops: [.init(color: theme.page.opacity(0), location: 0), .init(color: theme.page, location: 0.3)], startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea(edges: .bottom)
    }
}
