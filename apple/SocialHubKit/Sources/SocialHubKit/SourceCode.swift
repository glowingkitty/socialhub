import Foundation

/// AGPL-3.0 section 13: the "Source code" link in Settings → About. Web counterpart:
/// frontend/src/lib/source-code.ts. A build that knows its commit passes it in.
public enum SourceCode {
    public static let repositoryURL = URL(string: "https://github.com/glowingkitty/socialhub")!

    public static func url(revision: String? = nil) -> URL {
        guard let revision, (7...40).contains(revision.count),
              revision.allSatisfy({ $0.isHexDigit }) else { return repositoryURL }
        return repositoryURL.appendingPathComponent("tree").appendingPathComponent(revision)
    }
}
