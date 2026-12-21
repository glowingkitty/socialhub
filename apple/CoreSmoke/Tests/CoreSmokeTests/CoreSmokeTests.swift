// The app's FFICore against the real Rust core (offline: an unreachable API URL).
import XCTest
import SocialHubKit

final class CoreSmokeTests: XCTestCase {
    static let offline = "http://127.0.0.1:9/api"

    func testEnvelopesErrorsJournalMasterAndRestore() async throws {
        let core = try FFICore(apiURL: Self.offline)
        let journal = MemoryJournalStore()
        let keys = MemoryMasterKeyStore()
        let client = CoreClient(apiURL: Self.offline, bridge: core, journal: journal, masterStore: keys)

        let status = try await client.call("status")
        XCTAssertEqual(status["signed_in"], false)
        do {
            _ = try await client.call("no_such_op")
            XCTFail("expected unknown_op")
        } catch {
            XCTAssertEqual(error as? CoreError, CoreError("unknown_op"))
        }

        let started = try await client.call("guest_start", ["username": "ari_apple"])
        XCTAssertEqual(started["anonymous"], true)
        XCTAssertEqual(journal.saves.count, 1, "the identity is journaled before the result returns")
        XCTAssertEqual(journal.saves.last?["api_url"].string, Self.offline)
        let master = try XCTUnwrap(keys.load())
        XCTAssertFalse(master.isEmpty)
        let profile = try await client.call("profile")
        XCTAssertEqual(profile["username"], "ari_apple")

        // Offline network ops fail with the transport error, mapped to the friendly sentence.
        do {
            _ = try await client.call("guest_connect")
            XCTFail("expected a transport error")
        } catch {
            XCTAssertFalse(CoreErrors.code(error).isEmpty)
        }

        // A second handle reopens the device from the journal and the key.
        let reopened = try FFICore(apiURL: Self.offline)
        let again = CoreClient(apiURL: Self.offline, bridge: reopened, journal: journal, masterStore: keys)
        let restored = try await again.restoreIfPossible()
        XCTAssertEqual(restored?["signed_in"], true)
        XCTAssertEqual(restored?["anonymous"], true)
        let name = try await again.call("profile")
        XCTAssertEqual(name["username"], "ari_apple")

        // Bytes in and out (no such chat: an error envelope, freed cleanly).
        do {
            _ = try await core.chatFile(chat: "nope", message: "nope")
            XCTFail("expected an error")
        } catch {
            XCTAssertNotNil(error as? CoreError)
        }
        _ = try? await client.call("contact_save", ["form": ["name": "Lena", "phone": "", "home_cities": [], "home_address": nil, "met": nil, "accounts": []]],
                                   bytes: Data([0x89, 0x50, 0x4e, 0x47]))
    }

    @MainActor
    func testLiveSessionCreatesTheGuestIdentityAfterConsent() async throws {
        let core = try FFICore(apiURL: Self.offline)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "CoreSmoke-\(UUID().uuidString)"))
        let store = LocalProfileStore(defaults: defaults)
        store.accept(name: "noa_smoke")
        let session = LiveSession(client: CoreClient(apiURL: Self.offline, bridge: core, journal: MemoryJournalStore(),
                                                     masterStore: MemoryMasterKeyStore()),
                                  profileStore: store, autoPoll: false)
        try await session.ensureGuestIdentity(.profile)
        XCTAssertEqual(session.phase, .guest)
        XCTAssertEqual(session.status?.guestOnline, false)
        try await session.rename("noa_renamed")
        let profile = try await session.client.call("profile")
        XCTAssertEqual(profile["shared"]["name"], "noa_renamed")
        XCTAssertEqual(profile["username"], .null)
    }
}
