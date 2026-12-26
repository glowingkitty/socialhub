// The lockdown picture (original shapes, drawn for SocialHub): a shield with a closed eye, on the
// sheet's petrol. Decorative: hidden from VoiceOver.
//
// Web counterpart: frontend/src/lib/components/SheetArt.tsx (ShieldArt)
import SwiftUI

struct LockdownGraphic: View {
    /// The height; the web draws it 104 × 112.
    var size: CGFloat = 112

    private static let box = CGSize(width: 96, height: 104)
    private static let shield = "M48 4C60 13 74 17 88 18v32c0 26-17 41-40 50C25 91 8 76 8 50V18C22 17 36 13 48 4Z" // i18n-ignore: SVG path
    private static let eye = "M26 46c12 15 32 15 44 0M32 54l-6 8M48 58v10M64 54l6 8" // i18n-ignore: SVG path

    var body: some View {
        let scale = size / Self.box.height
        ZStack {
            SVGShape(Self.shield, viewBox: Self.box).fill(Color.hex(0x16303a))
            SVGShape(Self.shield, viewBox: Self.box)
                .stroke(Color.hex(0xfff3e4), style: StrokeStyle(lineWidth: 5 * scale, lineJoin: .round))
            SVGShape(Self.eye, viewBox: Self.box)
                .stroke(Color.hex(0xf6b18e), style: StrokeStyle(lineWidth: 6 * scale, lineCap: .round))
        }
        .frame(width: Self.box.width * scale, height: size)
        .accessibilityHidden(true)
    }
}
