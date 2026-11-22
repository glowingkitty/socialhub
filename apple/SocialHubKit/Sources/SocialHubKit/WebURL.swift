// A small URL parser that follows the WHATWG URL rules the web parser relies on (`new URL`):
// lower-cased hosts and default-port removal for special schemes, "/" for an empty special
// path, opaque paths for "mailto:"/"tel:", `searchParams.get`, `hash`, `href` and `origin`.
// Foundation's URL follows RFC 3986 and differs in exactly these details, so the contact-link
// parser uses this type to stay 1:1 with the web.
//
// Web counterparts: the browser `URL` class as used in frontend/src/lib/contact-links.ts and
// frontend/src/lib/contact-input.ts
import Foundation

public struct WebURL: Hashable, Sendable {
    /// Lower-cased scheme without the colon ("https").
    public var scheme: String
    public var username: String = ""
    public var password: String = ""
    /// nil for URLs without an authority ("mailto:x@y", "javascript:…").
    public var host: String?
    /// Empty when absent or the scheme's default port.
    public var port: String = ""
    /// `pathname`
    public var path: String
    /// Text after "?" (without it); nil when there is no "?".
    public var query: String?
    /// Text after "#" (without it); nil when there is no "#".
    public var fragment: String?

    static let specialSchemes: [String: String] = ["http": "80", "https": "443", "ws": "80", "wss": "443", "ftp": "21", "file": ""]

    public var isSpecial: Bool { Self.specialSchemes[scheme] != nil }
    /// `protocol`, e.g. "https:".
    public var protocolText: String { scheme + ":" }
    public var hostname: String { host ?? "" }
    /// `hash`: "" when the fragment is missing or empty, else "#…".
    public var hash: String {
        guard let fragment, !fragment.isEmpty else { return "" }
        return "#" + fragment
    }

    public var href: String {
        var text = scheme + ":"
        if let host {
            text += "//"
            if !username.isEmpty || !password.isEmpty {
                text += username
                if !password.isEmpty { text += ":" + password }
                text += "@"
            }
            text += host
            if !port.isEmpty { text += ":" + port }
        }
        text += path
        if let query { text += "?" + query }
        if let fragment { text += "#" + fragment }
        return text
    }

    /// `origin` for http(s)/ws(s)/ftp; "null" otherwise.
    public var origin: String {
        guard isSpecial, scheme != "file", let host else { return "null" }
        return scheme + "://" + host + (port.isEmpty ? "" : ":" + port)
    }

    /// `searchParams.get(name)`: first value, form-decoded ("+" is a space).
    public func queryValue(_ name: String) -> String? {
        guard let query else { return nil }
        for pair in query.split(separator: "&", omittingEmptySubsequences: true) {
            let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            let key = Self.formDecode(String(parts[0]))
            if key == name { return parts.count > 1 ? Self.formDecode(String(parts[1])) : "" }
        }
        return nil
    }

    static func formDecode(_ text: String) -> String {
        let spaced = text.replacingOccurrences(of: "+", with: " ")
        return spaced.removingPercentEncoding ?? spaced
    }

    // MARK: Parsing

    /// Parses an absolute URL like `new URL(text)`; nil where the browser throws.
    public static func parse(_ input: String) -> WebURL? {
        let edges = CharacterSet(charactersIn: Unicode.Scalar(0)...Unicode.Scalar(0x20))
        var text = input.trimmingCharacters(in: edges)
        text.removeAll { $0 == "\t" || $0 == "\n" || $0 == "\r" || $0 == "\r\n" }
        guard let colon = text.firstIndex(of: ":") else { return nil }
        let rawScheme = String(text[..<colon])
        guard isValidScheme(rawScheme) else { return nil }
        let scheme = rawScheme.lowercased()
        var rest = Substring(text[text.index(after: colon)...])
        let special = specialSchemes[scheme] != nil

        if special {
            while let first = rest.first, first == "/" || first == "\\" { rest = rest.dropFirst() }
            return parseAuthority(scheme: scheme, rest: rest, special: true)
        }
        if rest.hasPrefix("//") {
            return parseAuthority(scheme: scheme, rest: rest.dropFirst(2), special: false)
        }
        // Opaque path (or a host-less path for non-special schemes).
        let (pathPart, query, fragment) = splitTail(rest)
        let path = percentEncode(String(pathPart), extra: rest.hasPrefix("/") ? pathSet : [])
        return WebURL(scheme: scheme, host: nil, path: path,
                      query: query.map { percentEncode($0, extra: querySet) },
                      fragment: fragment.map { percentEncode($0, extra: fragmentSet) })
    }

    private static func parseAuthority(scheme: String, rest: Substring, special: Bool) -> WebURL? {
        let terminators: Set<Character> = special ? ["/", "?", "#", "\\"] : ["/", "?", "#"]
        let end = rest.firstIndex { terminators.contains($0) } ?? rest.endIndex
        let authority = rest[..<end]
        let tail = rest[end...]

        var username = "", password = ""
        var hostPort = Substring(authority)
        if let at = authority.lastIndex(of: "@") {
            let info = authority[..<at]
            hostPort = authority[authority.index(after: at)...]
            if let split = info.firstIndex(of: ":") {
                username = String(info[..<split])
                password = String(info[info.index(after: split)...])
            } else {
                username = String(info)
            }
            username = percentEncode(username, extra: userinfoSet)
            password = percentEncode(password, extra: userinfoSet)
        }

        var hostText = String(hostPort)
        var port = ""
        if !hostText.hasPrefix("["), let colon = hostText.lastIndex(of: ":") {
            let portText = String(hostText[hostText.index(after: colon)...])
            hostText = String(hostText[..<colon])
            if !portText.isEmpty {
                guard portText.allSatisfy({ $0.isASCII && $0.isNumber }), let number = Int(portText), number <= 65535 else { return nil }
                port = String(number)
            }
        }
        if special, let defaultPort = specialSchemes[scheme], port == defaultPort { port = "" }

        let host: String
        if special {
            guard let decoded = hostText.removingPercentEncoding else { return nil }
            let lower = decoded.lowercased()
            if lower.isEmpty && scheme != "file" { return nil }
            if lower.unicodeScalars.contains(where: { forbiddenDomain.contains($0) }) { return nil }
            host = lower
        } else {
            if hostText.unicodeScalars.contains(where: { forbiddenHost.contains($0) }) { return nil }
            host = percentEncode(hostText, extra: [])
        }

        let (pathPart, query, fragment) = splitTail(tail)
        var path = String(pathPart)
        if special {
            path = path.replacingOccurrences(of: "\\", with: "/")
            if !path.hasPrefix("/") { path = "/" + path }
            path = normalizeDots(path)
        }
        path = percentEncode(path, extra: pathSet)
        let querySetForScheme = special ? specialQuerySet : querySet
        return WebURL(scheme: scheme, username: username, password: password, host: host, port: port, path: path,
                      query: query.map { percentEncode($0, extra: querySetForScheme) },
                      fragment: fragment.map { percentEncode($0, extra: fragmentSet) })
    }

    /// Splits "path?query#fragment".
    private static func splitTail(_ tail: Substring) -> (Substring, String?, String?) {
        var rest = tail
        var fragment: String?
        if let hashIndex = rest.firstIndex(of: "#") {
            fragment = String(rest[rest.index(after: hashIndex)...])
            rest = rest[..<hashIndex]
        }
        var query: String?
        if let questionIndex = rest.firstIndex(of: "?") {
            query = String(rest[rest.index(after: questionIndex)...])
            rest = rest[..<questionIndex]
        }
        return (rest, query, fragment)
    }

    private static func normalizeDots(_ path: String) -> String {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false).dropFirst()
        var output: [Substring] = []
        let count = parts.count
        for (index, part) in parts.enumerated() {
            let lower = part.lowercased()
            let last = index == count - 1
            if lower == "." || lower == "%2e" {
                if last { output.append("") }
            } else if lower == ".." || lower == ".%2e" || lower == "%2e." || lower == "%2e%2e" {
                if !output.isEmpty { output.removeLast() }
                if last { output.append("") }
            } else {
                output.append(part)
            }
        }
        return "/" + output.joined(separator: "/")
    }

    private static func isValidScheme(_ scheme: String) -> Bool {
        guard let first = scheme.unicodeScalars.first, first.isASCIILetter else { return false }
        return scheme.unicodeScalars.allSatisfy { $0.isASCIILetter || ("0"..."9").contains($0) || $0 == "+" || $0 == "-" || $0 == "." }
    }

    // Percent-encode sets (beyond C0 controls and non-ASCII, which are always encoded).
    static let fragmentSet: Set<Unicode.Scalar> = [" ", "\"", "<", ">", "`"]
    static let querySet: Set<Unicode.Scalar> = [" ", "\"", "#", "<", ">"]
    static let specialQuerySet: Set<Unicode.Scalar> = querySet.union(["'"])
    static let pathSet: Set<Unicode.Scalar> = querySet.union(["?", "^", "`", "{", "}"])
    static let userinfoSet: Set<Unicode.Scalar> = pathSet.union(["/", ":", ";", "=", "@", "[", "\\", "]", "|"])
    static let forbiddenHost: Set<Unicode.Scalar> = [
        "\u{0}", "\t", "\n", "\r", " ", "#", "/", ":", "<", ">", "?", "@", "[", "\\", "]", "^", "|",
    ]
    static let forbiddenDomain: Set<Unicode.Scalar> = {
        var set = forbiddenHost.union(["%", "\u{7F}"])
        for value in 0...0x1F { if let scalar = Unicode.Scalar(value) { set.insert(scalar) } }
        return set
    }()

    static func percentEncode(_ text: String, extra: Set<Unicode.Scalar>) -> String {
        var output = ""
        for scalar in text.unicodeScalars {
            if scalar.value < 0x20 || scalar.value > 0x7E || extra.contains(scalar) {
                for byte in String(scalar).utf8 { output += String(format: "%%%02X", byte) }
            } else {
                output.unicodeScalars.append(scalar)
            }
        }
        return output
    }
}

extension Unicode.Scalar {
    var isASCIILetter: Bool { ("a"..."z").contains(self) || ("A"..."Z").contains(self) }
}
