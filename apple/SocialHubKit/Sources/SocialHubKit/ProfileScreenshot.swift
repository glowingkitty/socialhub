// Web counterpart: frontend/src/lib/signal-import/profile-screenshot.ts.
import Foundation

public enum ScreenshotProfilePlatform: String, CaseIterable, Identifiable, Sendable {
    case instagram = "Instagram"
    case tiktok = "TikTok"

    public var id: String { rawValue }

    public func profileURL(_ text: String) -> String? {
        guard let handle = Self.handle(text) else { return nil }
        return self == .instagram ? "https://www.instagram.com/\(handle)/" : "https://www.tiktok.com/@\(handle)"
    }

    public static func handle(_ text: String) -> String? {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let handle = cleaned.hasPrefix("@") ? String(cleaned.dropFirst()) : cleaned
        guard handle.range(of: #"^[a-z0-9._]{1,30}$"#, options: .regularExpression) != nil,
              handle.range(of: #"[a-z0-9]"#, options: .regularExpression) != nil else { return nil }
        return handle
    }

    public static func suggestions(_ lines: [String]) -> (name: String, handle: String) {
        let tagged = lines.compactMap { line -> String? in
            guard let match = line.range(of: #"@[a-zA-Z0-9._]+"#, options: .regularExpression) else { return nil }
            return handle(String(line[match]))
        }.first
        let untagged = lines.first { ($0.contains(".") || $0.contains("_")) && handle($0) != nil }
        let interfaceText: Set<String> = ["edit profile", "share profile", "follow back", "suggested for you"] // i18n-ignore: literal terms matched by screenshot recognition
        let name = lines.first {
            !interfaceText.contains($0.lowercased()) &&
                $0.range(of: #"^[\p{L}][\p{L}\p{M}’'-]+(?: [\p{L}\p{M}’'-]+){1,3}$"#, options: .regularExpression) != nil
        } ?? ""
        return (name, tagged ?? untagged.flatMap(handle) ?? "")
    }
}
