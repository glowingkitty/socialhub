// Profile picture likes and history through the shared core (docs/specs/profile-picture-history.md),
// the same ops the web worker uses: `profile_pictures`, `profile_picture_like`,
// `profile_picture_likes`, `profile_picture_visibility`, `profile_picture_delete`, and the bytes
// of any listed picture through `profile_image` with kind `picture:<id>`.
//
// Web counterpart: frontend/src/lib/backend/real.ts (profile pictures).
import Foundation

extension LiveSession {
    /// The core's person for an app person id: "me", or the account id without "acct:".
    public static func picturePerson(_ person: String) -> String {
        person.hasPrefix(LiveMirror.personPrefix) ? String(person.dropFirst(LiveMirror.personPrefix.count)) : person
    }

    /// The pictures this device may show of `person` ("me" or an account id), current first.
    public func profilePictures(of person: String) async throws -> [ProfilePicture] {
        let json = try await call("profile_pictures", ["person": .string(Self.picturePerson(person))])
        return ProfilePicture.list(json)
    }

    /// A listed picture's bytes as a `ProfileImageStore` path (cached for the session). Past
    /// pictures always come in their large size; views scale it down for small places.
    public func profilePictureImage(person: String, id: String, size: ProfileImageSize = .large) async -> String? {
        let owner = Self.picturePerson(person)
        let key = Self.sizedKey("picture:\(owner)", id, size)
        if let cached = sizedProfileImages[key] { return cached }
        guard let data = try? await client.profileImage(person: owner, kind: "picture:\(id)", size: size.rawValue) else {
            return nil
        }
        if let cached = sizedProfileImages[key] { return cached }
        let path = profileImageStore.add(data, name: "picture-\(id)-\(size.rawValue)")
        sizedProfileImages[key] = path
        return path
    }

    /// Like or unlike someone else's picture; returns the new count when the core reports it.
    @discardableResult
    public func likeProfilePicture(_ id: String, liked: Bool) async throws -> Int? {
        guard phase == .signedIn else { throw CoreError.accountRequired }
        let result = try await call("profile_picture_like", ["id": .string(id), "liked": .bool(liked)])
        return result["likes"].int
    }

    /// Who liked one of your pictures, newest first (owner only).
    public func profilePictureLikes(_ id: String) async throws -> [ProfilePictureLike] {
        ProfilePictureLike.list(try await call("profile_picture_likes", ["id": .string(id)]))
    }

    /// A past picture's visibility; `everyone` on an encrypted one reveals it (may take a moment).
    public func setProfilePictureVisibility(_ id: String, _ visibility: ProfilePictureVisibility) async throws {
        try await call("profile_picture_visibility", ["id": .string(id), "visibility": .string(visibility.rawValue)])
    }

    /// Deletes a past picture completely (its files, its likes); the current one uses Remove.
    public func deleteProfilePicture(_ id: String) async throws {
        try await call("profile_picture_delete", ["id": .string(id)])
        for (key, path) in sizedProfileImages where key.split(separator: "|").dropFirst().first.map(String.init) == id {
            sizedProfileImages[key] = nil
            profileImageStore.remove(path)
        }
    }
}
