// Where you are shown to people you've met (docs/specs/people-location.md): names only, in your
// end-to-end encrypted private profile (core `profile_location_set`, the same op as the web).
// A connection's shared location arrives with their private profile (LiveInterests.swift).
//
// Web counterpart: frontend/src/lib/backend/real.ts (`location.set`)
import Foundation

extension LiveSession {
    /// Share (or clear, nil) where you are shown. Signed-out sessions share nothing.
    public func shareLocation(_ shown: OwnLocation.Shown?) async throws {
        try await call("profile_location_set", ["location": shown?.wire ?? .null])
    }
}
