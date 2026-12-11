// Web counterpart: frontend/src/lib/signal-import/read-profile-screenshot.ts.
import CoreGraphics
import Foundation
import Vision
import SocialHubKit

struct ScreenshotCrop: Sendable {
    var x: CGFloat
    var y: CGFloat
    var size: CGFloat

    func clamped(width: CGFloat, height: CGFloat) -> Self {
        let side = max(1, min(size, width, height))
        return Self(x: max(side / 2, min(x, width - side / 2)),
                    y: max(side / 2, min(y, height - side / 2)), size: side)
    }

    var rect: CGRect { CGRect(x: x - size / 2, y: y - size / 2, width: size, height: size) }
}

/// The decoded, immutable screenshot is kept in memory until the user finishes reviewing it.
struct ScreenshotReading: Sendable {
    let image: CGImage
    let preview: Data
    let lines: [String]
    let name: String
    let handle: String
    let crop: ScreenshotCrop?
}

enum ProfileScreenshotReader {
    static func read(_ url: URL) throws -> ScreenshotReading {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let attributes = try url.resourceValues(forKeys: [
            .isRegularFileKey, .fileSizeKey, .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey,
        ])
        guard attributes.isRegularFile == true, (attributes.fileSize ?? Int.max) <= 25 * 1024 * 1024 else {
            throw ContactImportError(text: "Choose an image under 25 MB.")
        }
        if attributes.isUbiquitousItem == true, attributes.ubiquitousItemDownloadingStatus == .notDownloaded {
            throw ContactImportError(text: "Choose a screenshot available on this device.")
        }
        let data = try Data(contentsOf: url)
        guard let image = ContactPhotoImaging.thumbnail(data, maxPixels: 2600),
              let preview = ContactPhotoImaging.jpeg(image),
              let header = image.cropping(to: CGRect(x: 0, y: 0, width: image.width, height: Int(Double(image.height) * 0.55))) else {
            throw ContactImportError(text: "Could not read the selected screenshot.")
        }
        try Task.checkCancellation()
        let text = VNRecognizeTextRequest()
        text.recognitionLevel = .accurate
        text.usesLanguageCorrection = false
        let detector = VNDetectFaceRectanglesRequest()
        let handler = VNImageRequestHandler(cgImage: header)
        try? handler.perform([text])
        try? handler.perform([detector])
        let observations = (text.results ?? []).sorted { $0.boundingBox.midY > $1.boundingBox.midY }
        var seen = Set<String>()
        let lines = Array(observations.compactMap { $0.topCandidates(1).first?.string }
            .filter { !$0.isEmpty && seen.insert($0).inserted }.prefix(24))
        let fields = ScreenshotProfilePlatform.suggestions(lines)
        let crop: ScreenshotCrop?
        if let faces = detector.results, faces.count == 1, let box = faces.first?.boundingBox {
            let width = CGFloat(header.width), height = CGFloat(header.height)
            crop = ScreenshotCrop(x: box.midX * width, y: (1 - box.midY) * height,
                                  size: max(box.width * width, box.height * height) * 1.65)
                .clamped(width: CGFloat(image.width), height: CGFloat(image.height))
        } else {
            crop = nil
        }
        return ScreenshotReading(image: image, preview: preview, lines: lines,
                                 name: fields.name, handle: fields.handle, crop: crop)
    }

    static func croppedPhoto(_ reading: ScreenshotReading, crop: ScreenshotCrop) -> Data? {
        guard let square = reading.image.cropping(to: crop.rect.integral),
              let jpeg = ContactPhotoImaging.jpeg(square),
              let small = ContactPhotoImaging.thumbnail(jpeg, maxPixels: 400) else { return nil }
        return ContactPhotoImaging.jpeg(small)
    }
}
