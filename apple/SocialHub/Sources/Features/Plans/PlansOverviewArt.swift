// The pictures on the cards of the Guest and Plus overview: drawn from the app's own icons, generated
// faces and pictures by type, no photo and no foreign media. Decoration only; fixed colours, the same
// in light and dark.
//
// Web counterparts: frontend/src/lib/components/PlansOverviewArt.tsx, PlansOverview.css (`.po-art`)
import SwiftUI
import SocialHubKit

enum PlansOverviewArt {
    case scan, chat, device, sync, together, request, backup, everywhere

    fileprivate static let people = ["lena", "ravi", "elif", "noa", "jonas", "mira"]
    fileprivate static let dark = Color.hex(0x1b1310)
    fileprivate static let cream = Color.hex(0xfff1e7)
    fileprivate static let accent = Color.hex(0xf6b18e)
    fileprivate static let onAccent = Color.hex(0x2a1710)

    fileprivate var ground: Color {
        switch self {
        case .scan, .backup: .hex(0x2f6a5c)
        case .chat: .hex(0x40619a)
        case .device: .hex(0x5b4a42)
        case .sync: .hex(0x8a3f2c)
        case .together: .hex(0x8a5a1f)
        case .request: .hex(0x7a4f8f)
        case .everywhere: .hex(0x3b5a8c)
        }
    }
}

struct PlansOverviewArtView: View {
    let art: PlansOverviewArt
    /// From 600 points the devices get a tablet and the post its full size.
    var roomy = false

    var body: some View {
        art.ground
            .overlay {
                GeometryReader { proxy in
                    picture
                        .scaleEffect(min(1, (proxy.size.width - 16) / natural))
                        .frame(width: proxy.size.width, height: proxy.size.height)
                }
            }
            .clipped()
            .foregroundStyle(PlansOverviewArt.cream)
            .font(.lexendFixed(12, .semibold))
            .accessibilityHidden(true)
    }

    /// The width the drawing needs; a narrower card shrinks it.
    private var natural: CGFloat {
        switch art {
        case .sync: roomy ? 502 : 364
        case .everywhere: roomy ? 230 : 156
        case .together: 176
        case .request: 180
        case .chat: 190
        case .scan: 212
        case .device: 160
        case .backup: 130
        }
    }

    @ViewBuilder private var picture: some View {
        switch art {
        case .scan: scan
        case .chat: chat
        case .device: device
        case .sync: sync
        case .together: together
        case .request: request
        case .backup: backup
        case .everywhere: everywhere
        }
    }

    // MARK: Parts

    private func face(_ id: String, _ size: CGFloat) -> some View {
        GeneratedAvatarFill(personId: "plans-overview-\(id)").frame(width: size, height: size).clipShape(Circle())
    }

    private func faces(_ size: CGFloat, columns: Int, gap: CGFloat) -> some View {
        VStack(spacing: gap) {
            ForEach(Array(stride(from: 0, to: PlansOverviewArt.people.count, by: columns)), id: \.self) { start in
                HStack(spacing: gap) {
                    ForEach(PlansOverviewArt.people[start..<(start + columns)], id: \.self) { face($0, size) }
                }
            }
        }
    }

    private func screen<Content: View>(_ width: CGFloat, _ height: CGFloat, radius: CGFloat, @ViewBuilder _ content: () -> Content) -> some View {
        content()
            .frame(width: width, height: height)
            .background(PlansOverviewArt.dark, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }

    private func round(_ icon: LucideIcon, _ ground: Color, _ ink: Color) -> some View {
        RefinedIcon(icon, size: 18).foregroundStyle(ink).frame(width: 36, height: 36).background(ground, in: Circle())
    }

    private func bubble(_ text: String, mine: Bool, size: CGFloat = 13) -> some View {
        Text(text).font(.lexendFixed(size, .medium)).foregroundStyle(PlansOverviewArt.onAccent)
            .padding(.horizontal, 11).padding(.vertical, 6)
            .background(mine ? PlansOverviewArt.accent : PlansOverviewArt.cream, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
    }

    private func drawn(_ type: PictureType, _ width: CGFloat, _ height: CGFloat) -> some View {
        Image(type.asset).resizable().scaledToFill().frame(width: width, height: height).clipped()
    }

    // MARK: Guest

    private var scan: some View {
        HStack(spacing: 16) {
            screen(76, 120, radius: 14) { RefinedIcon(.qrCode, size: 44) }
            RefinedIcon(.arrowLeftRight, size: 28)
            screen(76, 120, radius: 14) {
                VStack(spacing: 6) { face("lena", 40); Text(L10n.Billing.artName) }
            }
        }
    }

    private var chat: some View {
        VStack(spacing: 10) {
            bubble(L10n.Billing.artHello, mine: false).offset(x: -16)
            bubble(L10n.Billing.artSoup, mine: true).offset(x: 16)
            HStack(spacing: 10) {
                round(.phone, .hex(0x3f9a62), .white)
                round(.video, .hex(0x3f9a62), .white)
                round(.mic, PlansOverviewArt.accent, PlansOverviewArt.onAccent)
            }
        }
    }

    private var device: some View {
        HStack(spacing: 20) {
            RefinedIcon(.x, size: 22)
            screen(76, 120, radius: 14) { faces(26, columns: 2, gap: 6) }
            RefinedIcon(.x, size: 22)
        }
    }

    // MARK: Plus

    private var sync: some View {
        let gap: CGFloat = roomy ? 12 : 8, circle: CGFloat = roomy ? 58 : 52
        return VStack(spacing: 18) {
            HStack(alignment: .bottom, spacing: gap) {
                VStack(spacing: 0) {
                    screen(150, 98, radius: 10) { faces(32, columns: 3, gap: 7) }
                    UnevenRoundedRectangle(bottomLeadingRadius: 8, bottomTrailingRadius: 8).fill(PlansOverviewArt.cream).frame(width: 168, height: 8)
                }
                if roomy { screen(104, 138, radius: 13) { faces(36, columns: 2, gap: 7) } }
                RefinedIcon(.refreshCw, size: 26).foregroundStyle(PlansOverviewArt.onAccent)
                    .frame(width: circle, height: circle).background(PlansOverviewArt.accent, in: Circle())
                    .padding(.horizontal, -10).padding(.bottom, roomy ? 40 : 35).zIndex(1)
                screen(78, 122, radius: 15) { faces(28, columns: 2, gap: 6) }
                screen(50, 57, radius: 15) { face("lena", 30) }
            }
            HStack(spacing: 7) {
                RefinedIcon(.lock, size: 14)
                Text(L10n.Billing.artEncrypted).font(.lexendFixed(13, .semibold))
            }
            .padding(.vertical, 5).padding(.leading, 10).padding(.trailing, 13)
            .background(Color.hex(0x15100d).opacity(0.5), in: Capsule())
        }
        .fixedSize()
    }

    private var together: some View {
        VStack(alignment: .leading, spacing: 4) {
            drawn(.food, 176, 62)
            Text(L10n.Billing.artEvent).font(.lexendFixed(14, .bold)).padding(.horizontal, 10)
            HStack(spacing: -6) {
                ForEach(PlansOverviewArt.people.prefix(4), id: \.self) { face($0, 22) }
                Text(L10n.Billing.artComing(count: 12)).lineLimit(1).padding(.leading, 12)
            }
            .padding(.horizontal, 10)
        }
        .padding(.bottom, 8)
        .frame(width: 176, alignment: .leading)
        .foregroundStyle(PlansOverviewArt.onAccent)
        .background(PlansOverviewArt.cream)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var request: some View {
        VStack(spacing: 10) {
            face("noa", 46)
            bubble(L10n.Billing.artRequest, mine: true, size: 12)
            Text(L10n.Billing.artRequestSent)
        }
        .padding(.horizontal, 10)
    }

    private var backup: some View {
        VStack(spacing: 10) {
            RefinedIcon(.cloud, size: 84, lineWidth: 1.6)
                .overlay { RefinedIcon(.lock, size: 24).offset(y: 6) }
            HStack(spacing: 10) {
                Capsule().fill(PlansOverviewArt.accent).frame(width: 36, height: 21)
                    .overlay(alignment: .trailing) { Circle().fill(PlansOverviewArt.onAccent).frame(width: 15, height: 15).padding(3) }
                Text(L10n.Billing.artYouDecide)
            }
        }
    }

    private var everywhere: some View {
        let width: CGFloat = roomy ? 78 : 50, tile: CGFloat = roomy ? 42 : 32, gap: CGFloat = roomy ? 7 : 5
        func place(_ icon: LucideIcon, _ ground: UInt32) -> some View {
            RefinedIcon(icon, size: 20).foregroundStyle(.white).frame(width: tile, height: tile)
                .background(Color.hex(ground), in: RoundedRectangle(cornerRadius: roomy ? 14 : 11, style: .continuous))
        }
        return HStack(spacing: roomy ? 18 : 6) {
            VStack(alignment: .leading, spacing: 6) {
                drawn(.crafts, width, 52)
                Capsule().fill(Color.hex(0xc9a892)).frame(width: width - 16, height: 6).padding(.leading, 8)
                Capsule().fill(Color.hex(0xc9a892)).frame(width: width - 30, height: 6).padding(.leading, 8)
            }
            .padding(.bottom, 9)
            .background(PlansOverviewArt.cream)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            RefinedIcon(.arrowRight, size: 24)
            VStack(spacing: gap) {
                HStack(spacing: gap) { place(.globe, 0x7a4f8f); place(.messageSquare, 0x2f6a5c) }
                HStack(spacing: gap) { place(.image, 0xa3495f); place(.clock, 0x8a5a1f) }
            }
        }
        .fixedSize()
    }
}
