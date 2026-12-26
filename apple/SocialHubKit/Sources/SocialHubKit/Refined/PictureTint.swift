// The colour of a picture, for the page behind an opened event or space. Worked out on this device
// from the pixels already shown: nothing is sent anywhere.
// Web counterpart: frontend/src/lib/picture-tint.ts (`tintOf`)
import Foundation

public enum PictureTint {
    /// One colour (0xRRGGBBff) for RGBA pixels: colourful pixels count more than grey ones, and the
    /// result is dark enough for white text (WCAG AA). Nil when there is nothing to see.
    public static func of(_ pixels: [UInt8]) -> UInt32? {
        var sum = (red: 0.0, green: 0.0, blue: 0.0), total = 0.0
        for index in stride(from: 0, to: pixels.count - 3, by: 4) {
            let red = Double(pixels[index]), green = Double(pixels[index + 1]), blue = Double(pixels[index + 2])
            let spread = max(red, green, blue) - min(red, green, blue)
            let weight = Double(pixels[index + 3]) / 255 * (0.1 + spread / 255)
            sum.red += red * weight
            sum.green += green * weight
            sum.blue += blue * weight
            total += weight
        }
        if total < 0.01 { return nil }
        let colour = [sum.red / total, sum.green / total, sum.blue / total]
        let light = colour.map(linear)
        let luminance = 0.2126 * light[0] + 0.7152 * light[1] + 0.0722 * light[2]
        // White on luminance .13 is 5.8:1. Scaling in sRGB by the 2.2nd root lands close to the target.
        let scale = luminance > 0.13 ? pow(0.13 / luminance, 1 / 2.2) : 1
        let parts = colour.map { UInt32(($0 * scale).rounded()) }
        return parts[0] << 24 | parts[1] << 16 | parts[2] << 8 | 0xff
    }

    private static func linear(_ value: Double) -> Double {
        let part = value / 255
        return part <= 0.04045 ? part / 12.92 : pow((part + 0.055) / 1.055, 2.4)
    }
}
