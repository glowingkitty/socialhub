// Web counterpart: frontend/src/lib/backend/types.ts (PhotoConfirmation).
import Foundation

public struct ProfilePhotoConfirmation: Equatable, Sendable {
    public enum State: String, Sendable { case pending, verified, notConfirmed = "not_confirmed" }
    public let state: State
    public let prompt: String?
    public let attested: Bool

    public init?(_ value: JSONValue) {
        guard let raw = value["state"].string, let state = State(rawValue: raw) else { return nil }
        self.state = state
        prompt = value["prompt"].string
        attested = value["local_check"].string == "attested"
    }
}

extension LiveSession {
    public func profilePhotoConfirmation(person: String) async throws -> ProfilePhotoConfirmation? {
        let value = try await call("profile_image_status", ["person": .string(person)])
        return ProfilePhotoConfirmation(value["confirmation"])
    }

    public func confirmProfilePhoto(person: String, check: String, yes: Bool) async throws {
        _ = try await call("profile_photo_confirm", [
            "person": .string(person), "check_id": .string(check), "looks_like_them": .bool(yes),
        ])
    }
}
