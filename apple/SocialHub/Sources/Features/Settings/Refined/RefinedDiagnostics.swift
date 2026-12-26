// Settings → Report a problem, and Privacy → Device logs, refined. Everything is reviewed before it is sent.
//
// Web counterparts: frontend/src/lib/components/refined-settings/ReportProblem.tsx, DiagnosticSettings.tsx
import ImageIO
import PhotosUI
import SwiftUI
import SocialHubKit
import UniformTypeIdentifiers

struct RefinedProblemReportView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var id = UUID()
    @State private var description = ""
    @State private var picked: PhotosPickerItem?
    @State private var screenshot: Data?
    @State private var entries: [[UInt64]]?
    @State private var includeCrashes = false
    @State private var hasCrashes = false
    @State private var busy = false
    @State private var failed = false
    @State private var invalidImage = false
    @State private var receipt: String?

    private var reviewedEntries: [[UInt64]] {
        (entries ?? []).filter { includeCrashes || $0[1] != UInt64(DiagnosticEvent.crash.rawValue) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let receipt {
                Text(L10n.Settings.diagnosticsReceived(receipt: receipt))
                    .accessibilityIdentifier("diagnostics-received")
            } else {
                if entries != nil {
                    Text(L10n.Settings.diagnosticsReview).font(RefinedText.bodyStrong)
                        .accessibilityAddTraits(.isHeader)
                    Text(L10n.Settings.diagnosticsReviewDisclosure)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(description).fixedSize(horizontal: false, vertical: true)
                    screenshotPreview
                    if hasCrashes {
                        RefinedSmallButton(title: L10n.Settings.diagnosticsIncludeCrashes) {
                            includeCrashes.toggle()
                            id = UUID()
                            failed = false
                        }
                        .disabled(busy)
                        .accessibilityAddTraits(includeCrashes ? [.isSelected] : [])
                    }
                    DiagnosticEntries(entries: reviewedEntries)
                    if failed {
                        Text(L10n.Settings.diagnosticsFailed).accessibilityIdentifier("diagnostics-send-error")
                    }
                    HStack {
                        RefinedSmallButton(title: L10n.Settings.diagnosticsEdit) {
                            id = UUID()
                            failed = false
                            entries = nil
                        }
                        RefinedSmallButton(title: L10n.Settings.diagnosticsSend, kind: .primary, action: send)
                    }
                    .disabled(busy)
                } else {
                    RefinedNotice(text: L10n.Settings.psDiagnosticsNotice)
                    editor
                }
            }
        }
        .font(RefinedText.value)
        .foregroundStyle(theme.ink)
        .onChange(of: picked) { _, item in
            guard let item else { return }
            busy = true
            invalidImage = false
            screenshot = nil
            Task {
                let image = try? await item.loadTransferable(type: Data.self)
                screenshot = image.flatMap(Self.sanitizedScreenshot)
                invalidImage = screenshot == nil
                picked = nil
                busy = false
            }
        }
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.Settings.diagnosticsDescription)
            TextEditor(text: $description)
                .font(RefinedText.value)
                .frame(height: 108)
                .padding(6)
                .scrollContentBackground(.hidden)
                .background(theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .onChange(of: description) { _, text in
                    if text.unicodeScalars.count > 2000 {
                        description = String(text.unicodeScalars.prefix(2000))
                    }
                }
                .accessibilityLabel(L10n.Settings.diagnosticsDescription)
                .accessibilityIdentifier("diagnostics-description")
            RefinedCard {
                PhotosPicker(selection: $picked, matching: .images) {
                    RefinedRowLabel(tile: .glyph(.photo), title: L10n.Settings.diagnosticsScreenshot, detail: L10n.Settings.psScreenshotDetail) {
                        RefinedIcon(.chevronRight, size: 20).foregroundStyle(theme.muted)
                    }
                }
                .buttonStyle(.pressableFlat)
                .disabled(busy)
                .accessibilityLabel(L10n.Settings.diagnosticsChooseScreenshot)
                .accessibilityIdentifier("diagnostics-screenshot")
            }
            if invalidImage { Text(L10n.Settings.diagnosticsInvalidImage) }
            screenshotPreview
            if screenshot != nil {
                RefinedSmallButton(title: L10n.Settings.diagnosticsRemove, wide: true) { screenshot = nil }
            }
            RefinedSmallButton(title: L10n.Settings.diagnosticsReview, kind: .primary, wide: true, identifier: "diagnostics-review") {
                busy = true
                Task {
                    let snapshot = await model.diagnosticsSnapshot()
                    hasCrashes = snapshot.contains { $0[1] == UInt64(DiagnosticEvent.crash.rawValue) }
                    entries = snapshot
                    busy = false
                }
            }
            .disabled(busy || description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    @ViewBuilder private var screenshotPreview: some View {
        if let screenshot, let image = PlatformImage.image(screenshot) {
            image
                .resizable().scaledToFit().frame(maxHeight: 136)
                .accessibilityLabel(L10n.Settings.diagnosticsScreenshot)
        }
    }

    private func send() {
        guard !busy else { return }
        let reference = id.uuidString.lowercased()
        let text = description
        let logs = reviewedEntries
        let image = screenshot
        busy = true
        failed = false
        Task {
            defer { busy = false }
            do {
                receipt = try await Diagnostics.shared.send(id: reference,
                    description: text, entries: logs, screenshot: image)
            } catch { failed = true }
        }
    }

    private static func sanitizedScreenshot(_ data: Data) -> Data? {
        guard data.count <= 16 * 1024 * 1024,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 1800
              ] as CFDictionary) else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(destination), output.length <= 2 * 1024 * 1024 else { return nil }
        return output as Data
    }
}

struct RefinedDiagnosticSettingsView: View {
    @Environment(\.theme) private var theme
    @State private var retention = DiagnosticRetention.thirty
    @State private var entries: [[UInt64]]?
    @State private var error = false
    @State private var deleted = false
    @State private var busy = false
    private var log: DiagnosticLog { Diagnostics.shared.log }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            RefinedSettingsBlock(title: L10n.Settings.psDeviceLogs, identifier: "diagnostics-logs") {
                RefinedSettingsPickRow(.clock, L10n.Settings.diagnosticsRetention,
                                 options: retentionOptions.map { RefinedChoice($0.0, $0.0 == "0" ? .eyeOff : .clock, $0.1) },
                                 selection: String(retention.rawValue), identifier: "diagnostics-retention", change: chooseRetention)
                RefinedSettingsRow(.eye, L10n.Settings.diagnosticsView, identifier: "diagnostics-view") {
                    Task { entries = await log.snapshot() }
                }
                RefinedSettingsRow(.trash, L10n.Settings.diagnosticsDelete, arrow: false, identifier: "diagnostics-delete") {
                    busy = true
                    Task {
                        defer { busy = false }
                        do { try await log.delete(); entries = []; deleted = true; error = false }
                        catch { self.error = true }
                    }
                }
            }
            .disabled(busy)
            if error { Text(L10n.Settings.diagnosticsStorageFailed) }
            else if deleted { Text(L10n.Settings.diagnosticsDeleted).accessibilityIdentifier("diagnostics-deleted") }
            if let entries { DiagnosticEntries(entries: entries) }
        }
        .font(RefinedText.value)
        .foregroundStyle(theme.ink)
        .task { retention = await log.retention() }
    }

    private var retentionOptions: [(String, String)] {
        DiagnosticRetention.allCases.map { option in
            let name = option == .off ? L10n.Common.off : L10n.Settings.diagnosticsMinutes(option: String(option.rawValue))
            return (String(option.rawValue), name)
        }
    }

    private func chooseRetention(_ value: String) {
        guard let minutes = Int(value), let option = DiagnosticRetention(rawValue: minutes) else { return }
        busy = true
        Task {
            defer { busy = false }
            do { try await log.setRetention(option); retention = option; entries = nil; deleted = false; error = false }
            catch { self.error = true }
        }
    }
}
