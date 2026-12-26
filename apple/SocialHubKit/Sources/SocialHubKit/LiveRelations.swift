// Changing a connection from its profile: close friend or not, and "Remove connection". Both are
// sent to the server; the app shows what the server has afterwards.
//
// Web counterpart: frontend/src/lib/backend/real.ts (setClose, disconnect)
import Foundation

extension LiveSession {
    public func setCloseFriend(_ id: String, _ close: Bool) async throws {
        try await call("connection_close", ["id": .string(PublicDirectory.accountId(id)), "close": .bool(close)])
        // Saved: a failed refresh afterwards is no error for the person.
        if let index = people.firstIndex(where: { $0.id == id }) { people[index].closeFriend = close }
        onChange?()
        try? await refreshConnections()
    }

    /// Ends the connection for both sides.
    public func removeConnection(_ id: String) async throws {
        try await call("disconnect", ["id": .string(PublicDirectory.accountId(id))])
        if let index = people.firstIndex(where: { $0.id == id }) {
            people[index].connected = false
            people[index].closeFriend = false
        }
        onChange?()
        try? await refreshConnections()
        try? await refreshFeed()
    }
}
