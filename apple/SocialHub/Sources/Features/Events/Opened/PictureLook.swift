// What the page around a picture takes from it once it is on screen: its colour, and whether it is square.
// Worked out on this device from the picture already shown; nothing is sent or kept.
//
// Web counterparts: frontend/src/lib/picture-tint.ts, frontend/src/lib/components/EventOpen.tsx (`square`)
import CoreGraphics
import SwiftUI
import SocialHubKit

struct PictureLook: Equatable {
    var tint: UInt32?
    var square = false

    @MainActor static func of(_ image: Image) -> PictureLook? {
        let small = image.resizable().aspectRatio(contentMode: .fit)
        let renderer = ImageRenderer(content: small)
        renderer.proposedSize = ProposedViewSize(width: 48, height: 48)
        renderer.scale = 1
        guard let picture = renderer.cgImage, picture.height > 0 else { return nil }
        let ratio = Double(picture.width) / Double(picture.height)
        return PictureLook(tint: PictureTint.of(pixels(picture)), square: ratio < 1.25)
    }

    private static func pixels(_ picture: CGImage) -> [UInt8] {
        let width = picture.width
        let height = picture.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return [] }
        let info = CGImageAlphaInfo.premultipliedLast.rawValue
        bytes.withUnsafeMutableBytes { buffer in
            let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                    bytesPerRow: width * 4, space: space, bitmapInfo: info)
            context?.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        return bytes
    }
}
