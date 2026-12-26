// Debug builds only: a scripted core for SignupFlowUITests (`-SHUITest -SHSignupTest`, without
// `-SHFixtures`). The app runs its real live session, signup form and profile steps; only the
// server's answers, the system photo picker and the device photo check are stood in for. Nothing
// leaves the device.
#if DEBUG
import CoreGraphics
import Foundation
import ImageIO
import SocialHubKit
import UniformTypeIdentifiers

final class SignupTestCore: CoreBridge, @unchecked Sendable {
    static let active: Bool = {
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.contains("-SHUITest") && arguments.contains("-SHSignupTest")
    }()

    @MainActor
    static func session(profileStore: LocalProfileStore, postFiles: PostDraftFiles) -> LiveSession {
        let url = "https://example.org/api"
        let client = CoreClient(apiURL: url, bridge: SignupTestCore(), journal: MemoryJournalStore(), masterStore: MemoryMasterKeyStore())
        return LiveSession(client: client, profileStore: profileStore, autoPoll: false, postFiles: postFiles)
    }

    /// The picture "chosen" in the photo step: a plain gradient drawn here.
    static func picture() throws -> Data {
        let edge = 1200
        guard let context = CGContext(data: nil, width: edge, height: edge, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            throw CoreError("test_picture")
        }
        for row in 0..<12 {
            context.setFillColor(CGColor(red: 0.2 + Double(row) * 0.05, green: 0.45, blue: 0.7, alpha: 1))
            context.fill(CGRect(x: 0, y: row * 100, width: edge, height: 100))
        }
        let data = NSMutableData()
        guard let image = context.makeImage(),
              let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw CoreError("test_picture")
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw CoreError("test_picture") }
        return data as Data
    }

    private let lock = NSLock()
    private var username: String?
    private var lockdown = false
    private var privateName: String?
    private var pictures: [String: Data] = [:]

    func call(_ op: String, _ args: JSONValue, bytes: Data?) async throws -> JSONValue {
        try lock.withLock { try answer(op, args) }
    }

    private var status: JSONValue {
        guard let username else {
            return ["signed_in": false, "anonymous": false, "guest_online": false, "account": .null, "email": .null, "device_id": "test"]
        }
        return ["signed_in": true, "anonymous": false, "guest_online": false,
                "account": ["id": "test-account", "username": .string(username)], "email": "new@example.org", "device_id": "test"]
    }

    private func answer(_ op: String, _ args: JSONValue) throws -> JSONValue {
        switch op {
        case "status": return status
        case "email_code": return ["verification_id": "test-verification"]
        case "username_check": return ["valid": true, "available": true, "suggestions": []]
        case "password_problem": return .null
        case "signup":
            guard args["code"].string == "123456", let name = args["username"].string, !name.isEmpty else { throw CoreError("400: invalid_code") }
            username = name
            return status
        case "profile":
            return ["username": username.map(JSONValue.string) ?? .null, "shared": shared, "shared_loaded": true]
        case "profile_private_name_set":
            privateName = args["name"].string
            return ["shared": shared]
        case "profile_image_set", "private_profile_image_set_checked":
            guard let kind = args["kind"].string, let small = args["small"].string.flatMap({ Data(base64Encoded: $0) }) else { throw CoreError("400: invalid_image") }
            pictures[kind] = small
            return ["kind": .string(kind), "version": 1, "ai": false]
        case "profile_image_status":
            guard args["person"].string == "me" else { return ["private": false] }
            var result: [String: JSONValue] = ["private": .bool(pictures["private"] != nil), "pending": false]
            if pictures["private"] != nil { result["private_key"] = "test-key" }
            if pictures["public"] != nil { result["public"] = ["version": 1, "ai": false] }
            return .object(result)
        case "lockdown": return ["on": .bool(lockdown)]
        case "lockdown_set":
            lockdown = args["on"].bool ?? false
            return ["on": .bool(lockdown), "places_changed": 0]
        case "lockdown_plan": return []
        case "feed_page": return ["posts": [], "next_cursor": .null]
        default: return [:]
        }
    }

    private var shared: JSONValue { privateName.map { ["name": .string($0)] } ?? [:] }

    func qrCodes(material: JSONValue, nowMs: Double, count: Int) throws -> JSONValue { throw CoreError("invalid_qr_key") }
    func restore(record: JSONValue, master: String) async throws -> JSONValue { lock.withLock { status } }
    func takeJournal() async -> JSONValue? { nil }
    func master() async -> String? { nil }
    func chatFile(chat: String, message: String) async throws -> Data { throw CoreError("404: not_found") }
    func postMedia(post: String, index: Int, part: String) async throws -> Data { throw CoreError("404: not_found") }
    func contactPhoto(id: String) async throws -> Data { throw CoreError("404: not_found") }
    func profileImage(person: String, kind: String, size: String) async throws -> Data {
        guard let data = lock.withLock({ pictures[kind] }) else { throw CoreError("404: not_found") }
        return data
    }
    func profileBackground(person: String, kind: String, size: String) async throws -> Data { throw CoreError("404: not_found") }
    func groupPhoto(chat: String, size: String) async throws -> Data { throw CoreError("404: not_found") }
    func chatMedia(chat: String, message: String, index: Int, part: String) async throws -> Data { throw CoreError("404: not_found") }
}
#endif
