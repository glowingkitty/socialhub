#if canImport(CryptoKit)
import CryptoKit
import Foundation

/// SHA-256 of a file of any size in constant memory (model downloads of several GB).
public enum FileDigest {
    public static func sha256(_ url: URL, chunk: Int = 1 << 20) throws -> String {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var hash = SHA256()
        var more = true
        while more {
            try Task.checkCancellation()
            // `read` hands back autoreleased buffers: without a pool per chunk every one of them
            // stays until the loop ends, so a 3.35 GB model held 3.35 GB and iOS closed the app.
            try autoreleasepool {
                guard let data = try file.read(upToCount: chunk), !data.isEmpty else { more = false; return }
                hash.update(data: data)
            }
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
#endif
