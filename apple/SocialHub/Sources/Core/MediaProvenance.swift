// Web counterpart: frontend/src/lib/backend/media-provenance.ts.
import Foundation
import SocialHubKit
#if canImport(SocialHubCore)
import SocialHubCore
#endif

enum MediaProvenance {
    nonisolated static func image(_ original: Data) -> AiProvenance? {
        #if canImport(SocialHubCore) && !os(watchOS)
        original.withUnsafeBytes { bytes in
            source(sh_core_image_provenance(bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count))
        }
        #else
        nil
        #endif
    }

    nonisolated static func video(_ original: URL) -> AiProvenance? {
        #if canImport(SocialHubCore) && !os(watchOS)
        original.path.withCString { source(sh_core_video_provenance($0)) }
        #else
        nil
        #endif
    }

    private nonisolated static func source(_ code: UInt8) -> AiProvenance? {
        switch code {
        case 1: .c2pa
        case 2: .iptc
        default: nil
        }
    }
}
