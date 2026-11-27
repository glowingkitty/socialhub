// Block structure of the Terms of Use and Privacy Policy drafts (canonical markdown in
// docs/legal, copied into the app bundle by scripts/sync-legal.sh). Supports exactly what the
// drafts use: #/##/### headings, paragraphs and "-" lists; inline **bold** and [links](url)
// stay in the text for the app's AttributedString rendering.
//
// Web counterparts: frontend/src/lib/legal/LegalDocument.tsx (renderMarkdown)
import Foundation

public enum LegalDoc: String, Sendable, CaseIterable, Identifiable {
    case terms, privacy
    public var id: String { rawValue }
    public var title: String { self == .terms ? "Terms of Use" : "Privacy Policy" }
    /// Bundle resource name (Resources/Legal/<name>.md).
    public var resourceName: String { self == .terms ? "terms-of-use" : "privacy-policy" }
}

public enum LegalBlock: Equatable, Sendable {
    case heading(level: Int, text: String)
    case paragraph(String)
    case list([String])
}

public enum LegalMarkdown {
    public static func blocks(_ source: String) -> [LegalBlock] {
        var blocks: [LegalBlock] = []
        var paragraph: [String] = []
        var list: [String] = []
        func flush() {
            if !paragraph.isEmpty { blocks.append(.paragraph(paragraph.joined(separator: " "))) }
            else if !list.isEmpty { blocks.append(.list(list)) }
            paragraph = []
            list = []
        }
        for raw in source.components(separatedBy: "\n") {
            let raw = raw.hasSuffix("\r") ? String(raw.dropLast()) : raw
            let line = trimEnd(raw)
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                flush()
            } else if let (level, text) = heading(line) {
                flush()
                blocks.append(.heading(level: level, text: text))
            } else if let item = listItem(line) {
                if !paragraph.isEmpty { flush() }
                list.append(item)
            } else if !list.isEmpty, raw.first == " " || raw.first == "\t" {
                list[list.count - 1] += " " + trimmed
            } else {
                if !list.isEmpty { flush() }
                paragraph.append(trimmed)
            }
        }
        flush()
        return blocks
    }

    private static func trimEnd(_ value: String) -> String {
        var out = Substring(value)
        while let last = out.last, last.isWhitespace { out = out.dropLast() }
        return String(out)
    }

    private static func heading(_ line: String) -> (Int, String)? {
        let hashes = line.prefix { $0 == "#" }.count
        guard (1...3).contains(hashes) else { return nil }
        let rest = line.dropFirst(hashes)
        guard let first = rest.first, first == " " || first == "\t" else { return nil }
        return (hashes, rest.trimmingCharacters(in: .whitespaces))
    }

    private static func listItem(_ line: String) -> String? {
        let body = line.drop { $0 == " " || $0 == "\t" }
        guard body.hasPrefix("-"), let next = body.dropFirst().first, next == " " || next == "\t" else { return nil }
        return body.dropFirst().trimmingCharacters(in: .whitespaces)
    }
}
