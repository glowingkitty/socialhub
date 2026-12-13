// Web counterpart: frontend/src/lib/crop-viewport.ts.
import Foundation

public enum CropViewportMath {
    /// Locations are expressed in fractions of the stationary crop frame, with y down.
    public static func transform(
        _ crop: PhotoCrop, from previous: CGPoint, to next: CGPoint, scale: Double
    ) -> (crop: PhotoCrop, stretch: PhotoCrop?) {
        guard scale.isFinite, scale > 0 else { return (crop, nil) }
        func clamp(_ value: Double, _ upper: Double) -> Double { min(max(0, upper), max(0, value)) }

        let largest = max(crop.width, crop.height)
        let extent = min(1, max(min(largest, 1 / CropPoint.maxZoom), largest / scale))
        let width = crop.width * extent / largest
        let height = crop.height * extent / largest
        let x = crop.x + Double(previous.x) * crop.width - Double(next.x) * width
        let y = crop.y + Double(previous.y) * crop.height - Double(next.y) * height
        let bounded = PhotoCrop(x: clamp(x, 1 - width), y: clamp(y, 1 - height), width: width, height: height)

        // The extra inward stretch keeps the frame covered and never changes the saved crop.
        let overflow = max(abs(x - bounded.x) / width, abs(y - bounded.y) / height, abs(largest / scale - extent) / extent)
        let stretch = 0.055 * overflow / (0.12 + overflow)
        guard stretch > 1e-6 else { return (bounded, nil) }
        return (bounded, PhotoCrop(x: bounded.x + clamp(Double(next.x), 1) * width * stretch,
                                   y: bounded.y + clamp(Double(next.y), 1) * height * stretch,
                                   width: width * (1 - stretch), height: height * (1 - stretch)))
    }
}
