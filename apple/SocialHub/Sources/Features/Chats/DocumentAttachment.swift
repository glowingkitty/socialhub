// Web counterparts: frontend/src/lib/document-preview.ts and components/ChatPdfViewer.tsx.
import CoreText
import ImageIO
import PDFKit
import QuickLookThumbnailing
import SocialHubKit
import SwiftUI
import UniformTypeIdentifiers

enum DocumentAttachment {
    static func prepare(_ item: ChatFileUpload) async -> ChatFileUpload {
        let suffix = (item.filename as NSString).pathExtension.lowercased()
        guard ["pdf", "docx", "xlsx", "csv", "tsv", "txt", "md", "markdown", "pptx"].contains(suffix),
              item.data.count <= ChatFilesLogic.maxDocumentBytes else { return item }
        var result = item
        let pdf = suffix == "pdf" ? PDFDocument(data: item.data) : nil
        if let pdf, !pdf.isLocked, pdf.pageCount > 0 { result.pages = pdf.pageCount }
        let quickThumbnail = try? await quickLook(item.data, filename: item.filename, size: 480)
        let firstPage = pdf?.page(at: 0)?.thumbnail(of: CGSize(width: 360, height: 480), for: .cropBox)
        #if os(iOS)
        let pdfThumbnail = firstPage?.cgImage
        #else
        let pdfThumbnail = firstPage?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        #endif
        if let image = quickThumbnail ?? pdfThumbnail { result.thumbnail = encode(image, type: .jpeg) }
        return result
    }

    static func readPostDocument(at url: URL) async throws -> Data {
        try await Task.detached {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= ChatFilesLogic.maxDocumentBytes else { throw ChatFilesLogic.FileError.documentTooLarge }
            guard size > 0 else { throw ChatFilesLogic.FileError.empty(name: url.lastPathComponent) }
            return try Data(contentsOf: url)
        }.value
    }

    static func preparePost(_ data: Data, filename: String, id: String, files: PostDraftFiles) async throws -> PreparedPostMedia {
        guard data.count <= ChatFilesLogic.maxDocumentBytes else { throw ChatFilesLogic.FileError.documentTooLarge }
        let name = ChatFilesLogic.cleanName(filename)
        guard !data.isEmpty else { throw ChatFilesLogic.FileError.empty(name: name) }
        let type = UTType(filenameExtension: (name as NSString).pathExtension)?.preferredMIMEType ?? ChatFilesLogic.mime(name)
        let attachment = await prepare(ChatFileUpload(kind: .file, data: data, filename: name, mime: type))
        guard let preview = attachment.thumbnail ?? fallbackJPEG(name) else { throw PostMediaError.unreadableImage }
        var media = try PostMediaProcessing.photo(preview, id: id, files: files)
        media.document = PostDocument(filename: name, size: data.count, mime: type, pages: attachment.pages)
        try files.write(data, media, .document)
        return media
    }

    private static func fallbackJPEG(_ name: String) -> Data? {
        guard let context = CGContext(data: nil, width: 480, height: 360, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.setFillColor(red: 0.96, green: 0.95, blue: 0.93, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 480, height: 360))
        context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        context.fill(CGRect(x: 40, y: 35, width: 400, height: 290))
        let font = CTFontCreateWithName("Helvetica" as CFString, 21, nil)
        let label = NSAttributedString(string: String(name.prefix(27)), attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font])
        context.textPosition = CGPoint(x: 64, y: 170)
        CTLineDraw(CTLineCreateWithAttributedString(label), context)
        return context.makeImage().flatMap { encode($0, type: .jpeg) }
    }

    static func rasterSVG(_ data: Data) async throws -> Data {
        let safe = try SVGAttachment.sanitize(data)
        if let source = CGImageSourceCreateWithData(safe as CFData, nil),
           let image = CGImageSourceCreateImageAtIndex(source, 0, nil), let png = encode(image, type: .png) {
            return png
        }
        let image = try await quickLook(safe, filename: "image.svg", size: 2560)
        guard let png = encode(image, type: .png) else { throw SVGAttachment.Failure.unreadable }
        return png
    }

    static func rasterSVG(at url: URL) async throws -> Data {
        let bytes = try await Task.detached {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard (1...SVGAttachment.maxBytes).contains(size) else { throw SVGAttachment.Failure.unreadable }
            return try Data(contentsOf: url)
        }.value
        return try await rasterSVG(bytes)
    }

    static func quickLook(_ bytes: Data, filename: String, size: CGFloat) async throws -> CGImage {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent(ChatFilesLogic.cleanName(filename))
        #if os(iOS)
        try bytes.write(to: url, options: [.atomic, .completeFileProtection])
        #else
        try bytes.write(to: url, options: .atomic)
        #endif
        let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: size, height: size),
                                                   scale: 1, representationTypes: .thumbnail)
        return try await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).cgImage
    }

    /// The new image contains the raster only. ImageIO receives no source properties.
    static func encode(_ image: CGImage, type: UTType) -> Data? {
        let bytes = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(bytes, type.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? (bytes as Data) : nil
    }
}

struct ChatDocumentViewer: View {
    let name: String
    let pdf: PDFDocument?
    let thumbnail: Data?
    let loading: Bool
    let onClose: () -> Void
    let export: () async -> URL?
    @State private var page = 0
    @State private var rendering: Image?
    @State private var exportURL: URL?
    @State private var saving = false
    @State private var failed = false

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark").padding(12)
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(L10n.Chats.a11yCloseViewer)
            }
            Group {
                if let rendering {
                    rendering.resizable().scaledToFit()
                        .accessibilityLabel(L10n.Chats.documentPage(file: name, position: page + 1))
                        .accessibilityIdentifier("chat-document-page")
                } else if let thumbnail, let image = PlatformImage.image(thumbnail) {
                    image.resizable().scaledToFit().accessibilityLabel(L10n.Chats.previewOf(file: name))
                } else {
                    Text(loading ? L10n.Chats.openingPreview : L10n.Chats.previewUnavailableDownload)
                        .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if let pdf, pdf.pageCount > 1 {
                HStack {
                    Button(L10n.Chats.previousPage) { page -= 1 }.disabled(page == 0)
                    Text("\(page + 1) / \(pdf.pageCount)").accessibilityLabel(L10n.Chats.documentPageOf(position: page + 1, total: pdf.pageCount))
                    Button(L10n.Chats.nextPage) { page += 1 }.disabled(page + 1 == pdf.pageCount)
                }
                .buttonStyle(.pressable)
            }
            HStack {
                Text(name).lineLimit(1).truncationMode(.middle)
                Spacer()
                if let exportURL {
                    ShareLink(item: exportURL) { Text(L10n.Chats.mediaSaveShare) }
                        .buttonStyle(.pressable)
                } else {
                    Button(saving ? L10n.Chats.preparing : L10n.Chats.downloadButton) {
                        saving = true
                        Task { @MainActor in
                            exportURL = await export()
                            saving = false
                            failed = exportURL == nil
                        }
                    }
                    .buttonStyle(.pressable)
                    .disabled(saving)
                }
            }
            if failed { Text(L10n.Chats.fileDownloadError(file: name)) }
        }
        .font(.lexend(14))
        .foregroundStyle(.white)
        .padding()
        .background(.black)
        .accessibilityIdentifier("chat-document-viewer")
        .task(id: "\(page)-\(pdf?.pageCount ?? 0)") {
            guard let page = pdf?.page(at: page) else { return }
            let image = page.thumbnail(of: CGSize(width: 1350, height: 1800), for: .cropBox)
            #if os(iOS)
            rendering = Image(uiImage: image)
            #else
            rendering = Image(nsImage: image)
            #endif
        }
        .task(id: pdf?.pageCount) {
            // PDFs already have their named file available. Office files keep the original lazy.
            if pdf != nil { exportURL = await export() }
        }
    }
}
