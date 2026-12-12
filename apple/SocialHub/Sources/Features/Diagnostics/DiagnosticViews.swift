// Web counterparts: frontend/src/lib/components/Diagnostics.tsx and Diagnostics.css.
import ImageIO
import PhotosUI
import SocialHubKit
import SwiftUI
import UniformTypeIdentifiers

struct ProblemReportView: View {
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
                    Text(L10n.Settings.diagnosticsReview).font(.lexend(16, .bold))
                        .accessibilityAddTraits(.isHeader)
                    Text(L10n.Settings.diagnosticsReviewDisclosure)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(description).fixedSize(horizontal: false, vertical: true)
                    screenshotPreview
                    if hasCrashes {
                        diagnosticButton(L10n.Settings.diagnosticsIncludeCrashes, primary: false) {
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
                        diagnosticButton(L10n.Settings.diagnosticsEdit, primary: false) {
                            id = UUID()
                            failed = false
                            entries = nil
                        }
                        diagnosticButton(L10n.Settings.diagnosticsSend, primary: true, action: send)
                    }
                    .disabled(busy)
                } else {
                    Text(L10n.Settings.diagnosticsDisclosure)
                        .fixedSize(horizontal: false, vertical: true)
                    editor
                }
            }
        }
        .font(.lexend(15))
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
                .font(.lexend(15))
                .frame(height: 108)
                .padding(6)
                .scrollContentBackground(.hidden)
                .background(theme.surfaceSoft, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme.line))
                .onChange(of: description) { _, text in
                    if text.unicodeScalars.count > 2000 {
                        description = String(text.unicodeScalars.prefix(2000))
                    }
                }
                .accessibilityLabel(L10n.Settings.diagnosticsDescription)
                .accessibilityIdentifier("diagnostics-description")
            Text(L10n.Settings.diagnosticsScreenshot)
            PhotosPicker(selection: $picked, matching: .images) {
                Text(L10n.Settings.diagnosticsChooseScreenshot)
                    .padding(.horizontal, 12).frame(minHeight: 40)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(theme.surfaceSoft, in: RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.pressable)
            .disabled(busy)
            if invalidImage { Text(L10n.Settings.diagnosticsInvalidImage) }
            screenshotPreview
            if screenshot != nil {
                diagnosticButton(L10n.Settings.diagnosticsRemove, primary: false, expands: true) { screenshot = nil }
            }
            diagnosticButton(L10n.Settings.diagnosticsReview, primary: true, expands: true) {
                busy = true
                Task {
                    let snapshot = await model.diagnosticsSnapshot()
                    hasCrashes = snapshot.contains { $0[1] == UInt64(DiagnosticEvent.crash.rawValue) }
                    entries = snapshot
                    busy = false
                }
            }
            .accessibilityIdentifier("diagnostics-review")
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

    private func diagnosticButton(_ text: String, primary: Bool, expands: Bool = false,
                                  action: @escaping () -> Void) -> some View {
        DiagnosticButton(text: text, primary: primary, expands: expands, action: action)
    }
}

struct DiagnosticSettingsView: View {
    @Environment(\.theme) private var theme
    @State private var retention = DiagnosticRetention.thirty
    @State private var openSelect: String?
    @State private var entries: [[UInt64]]?
    @State private var error = false
    @State private var deleted = false
    @State private var busy = false
    private var log: DiagnosticLog { Diagnostics.shared.log }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            PostSelect(title: L10n.Settings.diagnosticsRetention, id: "diagnostics-retention",
                       open: $openSelect, value: String(retention.rawValue), options: retentionOptions,
                       choose: chooseRetention)
                .disabled(busy)
            HStack {
                DiagnosticButton(text: L10n.Settings.diagnosticsView, primary: false) {
                    Task { entries = await log.snapshot() }
                }
                DiagnosticButton(text: L10n.Settings.diagnosticsDelete, primary: false) {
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
        .font(.lexend(15))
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

private struct DiagnosticEntries: View {
    @Environment(\.theme) private var theme
    let entries: [[UInt64]]

    var body: some View {
        if entries.isEmpty {
            Text(L10n.Settings.diagnosticsEmpty)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(entries.indices, id: \.self) { index in
                        Text(line(entries[index]))
                            .font(.system(size: 12, design: .monospaced))
                            .textSelection(.enabled)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 172)
            .accessibilityIdentifier("diagnostic-entries")
        }
    }

    private func line(_ entry: [UInt64]) -> String {
        let labels = ["", "Browser / OS", "Network", "Console", "Request", "Sync error", "Call", // i18n-ignore: support log labels
                      "WebRTC", "Storage estimate", "Web storage", "IndexedDB", "Cache", "Local model", // i18n-ignore: support log labels
                      "Content", "Crash", "Disk", "Apple device / OS", "Build"] // i18n-ignore: diagnostic event labels
        let date = Date(timeIntervalSince1970: Double(entry[0]) / 1000)
        return "\(date.ISO8601Format())  \(labels[Int(entry[1])])  \(entry.dropFirst(2).map(String.init).joined(separator: " · "))"
    }
}

private struct DiagnosticButton: View {
    @Environment(\.isEnabled) private var enabled
    @Environment(\.theme) private var theme
    let text: String
    let primary: Bool
    var expands = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(text)
                .font(.lexend(13, .semibold))
                .multilineTextAlignment(.center)
                .foregroundStyle(theme.ink)
                .padding(.horizontal, 11)
                .frame(minHeight: 44)
                .frame(maxWidth: expands ? .infinity : nil)
                .background(primary ? theme.surfaceStrong : theme.page, in: Capsule())
                .overlay {
                    if !primary { Capsule().strokeBorder(theme.line) }
                }
                .opacity(enabled ? 1 : 0.45)
        }
        .buttonStyle(.pressable)
    }
}
