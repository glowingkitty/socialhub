// Web counterpart: frontend/src/lib/svg-attachments.ts.
import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

/// Rebuilds the static drawing subset. This XML is only an input to a thumbnail renderer.
public enum SVGAttachment {
    public enum Failure: LocalizedError {
        case unreadable
        public var errorDescription: String? { L10n.Composer.svgError }
    }

    public static let maxBytes = 2 * 1024 * 1024

    public static func sanitize(_ data: Data) throws -> Data {
        guard data.count <= maxBytes, let source = String(data: data, encoding: .utf8),
              source.range(of: "<!DOCTYPE", options: .caseInsensitive) == nil else { throw Failure.unreadable }
        let parser = XMLParser(data: data)
        let drawing = Drawing()
        parser.shouldResolveExternalEntities = false
        parser.shouldProcessNamespaces = true
        parser.delegate = drawing
        guard parser.parse(), drawing.root, drawing.depth == 0 else { throw Failure.unreadable }
        return Data(drawing.output.utf8)
    }

    private final class Drawing: NSObject, XMLParserDelegate {
        static let namespace = "http://www.w3.org/2000/svg"
        // i18n-ignore: SVG element names
    static let tags = Set("svg g defs symbol rect circle ellipse line polyline polygon path text tspan linearGradient radialGradient stop clipPath mask pattern".split(separator: " ").map(String.init))
        static let attributes = Set(("""
            id x y x1 y1 x2 y2 width height viewBox preserveAspectRatio cx cy r rx ry fx fy fr d points transform
            fill fill-rule fill-opacity stroke stroke-width stroke-linecap stroke-linejoin stroke-dasharray stroke-dashoffset stroke-miterlimit stroke-opacity
            opacity color font-size font-weight font-style text-anchor dominant-baseline dx dy offset stop-color stop-opacity gradientUnits gradientTransform
            spreadMethod clip-path clip-rule clipPathUnits mask maskUnits maskContentUnits patternUnits patternContentUnits patternTransform
            """).split(whereSeparator: \.isWhitespace).map(String.init))

        var output = ""
        var root = false
        var depth = 0
        private var elements = 0
        private var dropped = 0
        private var writingText = 0

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                    attributes: [String: String]) {
            depth += 1
            elements += 1
            guard depth <= 64, elements <= 10_000 else { parser.abortParsing(); return }
            if depth == 1 {
                guard name == "svg", namespaceURI == Self.namespace else { parser.abortParsing(); return }
                root = true
            }
            if dropped != 0 || namespaceURI != Self.namespace || !Self.tags.contains(name) {
                dropped += 1
                return
            }
            if name == "text" || name == "tspan" { writingText += 1 }
            output += "<\(name)"
            if depth == 1 { output += " xmlns=\"\(Self.namespace)\"" } // i18n-ignore: XML
            var drawingAttributes = attributes
            if depth == 1 { Self.fitCanvas(&drawingAttributes) }
            for (key, value) in drawingAttributes where Self.attributes.contains(key) {
                if value.contains("("), !["transform", "gradientTransform", "patternTransform"].contains(key),
                   value.range(of: #"^url\(#[\w.-]+\)$"#, options: .regularExpression) == nil { continue }
                output += " \(key)=\"\(Self.escaped(value))\"" // i18n-ignore: XML
            }
            output += ">"
        }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            depth -= 1
            if dropped > 0 { dropped -= 1; return }
            if name == "text" || name == "tspan" { writingText -= 1 }
            output += "</\(name)>"
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if dropped == 0, writingText > 0 { output += Self.escaped(string) }
        }

        private static func fitCanvas(_ attributes: inout [String: String]) {
            let box = (attributes["viewBox"] ?? "").split(whereSeparator: { $0.isWhitespace || $0 == "," }).compactMap { Double($0) }
            let validBox = box.count == 4 && box.allSatisfy(\.isFinite) && box[2] > 0 && box[3] > 0
            let rawWidth = Double(attributes["width"] ?? "") ?? (validBox ? box[2] : 300)
            let rawHeight = Double(attributes["height"] ?? "") ?? (validBox ? box[3] : 150)
            let width = rawWidth.isFinite && rawWidth > 0 ? rawWidth : 300
            let height = rawHeight.isFinite && rawHeight > 0 ? rawHeight : 150
            if !validBox { attributes["viewBox"] = "0 0 \(width) \(height)" } // i18n-ignore: XML
            let scale = min(3, 2560 / max(width, height))
            attributes["width"] = String(max(1, Int((width * scale).rounded())))
            attributes["height"] = String(max(1, Int((height * scale).rounded())))
        }

        private static func escaped(_ text: String) -> String {
            text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
        }
    }
}
