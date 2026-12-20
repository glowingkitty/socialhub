// Account security in the kit (docs/specs/account-security.md): device list parsing and
// wording, the core ops and their arguments, re-authentication, the wipe after a remote
// sign-out, the platform sent once at start, and the app-lock timing and storage.
//
// Web counterparts: frontend/src/lib/components/SecuritySettings.test.ts,
// frontend/src/lib/app-lock.test.ts
import XCTest
@testable import SocialHubKit

@MainActor
final class SecurityTests: XCTestCase {
    private let utc = TimeZone(identifier: "UTC")!
    private func date(_ text: String) -> Date { SharedFormatters.parseISO(text)! }

    private func session(_ bridge: FakeBridge, journal: MemoryJournalStore = MemoryJournalStore(),
                         keys: MemoryMasterKeyStore = MemoryMasterKeyStore()) -> LiveSession {
        let store = LocalProfileStore(defaults: UserDefaults(suiteName: "security-\(UUID().uuidString)")!)
        store.accept(name: "ari")
        return LiveSession(client: CoreClient(apiURL: bridge.apiURL, bridge: bridge, journal: journal, masterStore: keys),
                           profileStore: store, autoPoll: false, sleep: { _ in })
    }

    // MARK: Devices

    func testDevicesParseWithThisDeviceFirst() async throws {
        let bridge = FakeBridge()
        bridge.securityDevices.reverse()
        let live = session(bridge)
        let devices = try await live.securityDevices()
        XCTAssertEqual(devices.ordered.map(\.id), ["d1", "d2"])
        XCTAssertEqual(devices.others.map(\.label), ["Firefox on Linux"])
        let current = devices.ordered[0]
        XCTAssertTrue(current.current)
        XCTAssertEqual(current.platform, "iphone")
        XCTAssertEqual(current.createdAt, date("2026-12-01T09:00:00Z"))
    }

    func testDeviceLineWording() {
        let now = date("2026-12-07T12:00:00Z")
        var device = SecurityDevice(id: "x", label: "Mac", platform: "mac", createdAt: date("2026-12-06T09:00:00Z"),
                                    lastSeenAt: date("2026-12-07T08:00:00Z"), current: false)
        XCTAssertEqual(SecurityCopy.deviceLine(device, now: now, timeZone: utc), "Signed in yesterday · Active today")
        device.createdAt = date("2026-11-20T09:00:00Z")
        XCTAssertEqual(SecurityCopy.deviceLine(device, now: now, timeZone: utc), "Signed in 20 Nov · Active today")
        device.createdAt = date("2025-03-02T09:00:00Z")
        device.lastSeenAt = nil
        XCTAssertEqual(SecurityCopy.deviceLine(device, now: now, timeZone: utc), "Signed in 2 Mar 2025")
    }

    func testUnknownDeviceGetsALabel() {
        let device = SecurityDevice(["id": "z", "platform": "web", "current": false])
        XCTAssertEqual(device.label, "Unknown device")
        XCTAssertNil(device.createdAt)
    }

    func testSignOutOneAndOthers() async throws {
        let bridge = FakeBridge()
        bridge.securityDevices.append(["id": "d3", "platform": "ipad", "label": "iPad", "current": false])
        let live = session(bridge)
        try await live.signOutDevice("d2")
        XCTAssertEqual(bridge.args(of: "security_device_sign_out"), ["id": "d2"])
        let count = try await live.signOutOtherDevices()
        XCTAssertEqual(count, 1)
        let remaining = try await live.securityDevices().devices.map(\.id)
        XCTAssertEqual(remaining, ["d1"])
    }

    func testDemoHasThisDeviceAndAnIPhone() {
        let demo = SecurityCopy.demoDevices(now: date("2026-12-07T12:00:00Z"))
        XCTAssertEqual(demo.map(\.label), ["This device", "iPhone"])
        XCTAssertEqual(demo.map(\.current), [true, false])
    }

    // MARK: Re-authentication

    func testChangesNeedReauthenticationThenSucceed() async throws {
        let bridge = FakeBridge()
        let live = session(bridge)
        do {
            try await live.changePassword("correct horse battery")
            XCTFail("expected reauthentication_required")
        } catch {
            XCTAssertTrue(SecurityCopy.needsReauth(error))
        }
        let options = try await live.reauthOptions()
        XCTAssertEqual(options.methods, [.authenticator, .email])
        XCTAssertEqual(options.email, "ari@example.test")
        let id = try await live.sendReauthCode()
        XCTAssertEqual(id, "re1")
        try await live.reauthenticate(.email(verificationId: id, code: "123456"))
        XCTAssertEqual(bridge.args(of: "security_reauth"), ["method": "email", "verification_id": "re1", "code": "123456"])
        try await live.changePassword("correct horse battery")
        XCTAssertEqual(bridge.args(of: "change_password"), ["password": "correct horse battery"])
    }

    func testRecoveryKeyCreateAndRemove() async throws {
        let bridge = FakeBridge()
        bridge.reauthed = true
        let live = session(bridge)
        let before = try await live.recoveryStatus()
        XCTAssertFalse(before.recoveryKey)
        let key = try await live.createRecoveryKey()
        XCTAssertEqual(key, "ABCD-EFGH-JKMN-PQRS")
        let now = try await live.recoveryStatus()
        XCTAssertTrue(now.recoveryKey)
        let after = try await live.removeRecoveryKey()
        XCTAssertFalse(after.recoveryKey)
    }

    func testPasswordRulesAndMessages() {
        XCTAssertEqual(SecurityCopy.passwordProblem("short", repeated: "short"), SecurityCopy.passwordTooShort)
        XCTAssertEqual(SecurityCopy.passwordProblem("twelve chars!", repeated: "twelve chars?"), SecurityCopy.passwordsDiffer)
        XCTAssertNil(SecurityCopy.passwordProblem("twelve chars!", repeated: "twelve chars!"))
        XCTAssertEqual(SecurityCopy.friendly(CoreError("400: invalid_verification")), "That code is wrong or expired. Request a new one.")
        XCTAssertEqual(SecurityCopy.friendly(CoreError("409: current_device")), "Use Log out for this device.")
    }

    // MARK: Remote sign-out and platform

    func testSignedOutElsewhereWipesThroughItsOwnCallback() async throws {
        let bridge = FakeBridge(), keys = MemoryMasterKeyStore()
        let live = session(bridge, keys: keys)
        try await live.connectDevice(.connect)
        var signedOut = false, deleted = false
        live.onDeviceSignedOut = { signedOut = true }
        live.onAccountDeleted = { deleted = true }
        await live.finishBackgroundWork()   // sign-in reads must not write the key back after the wipe
        bridge.failing["connections"] = "401: device_signed_out"
        _ = try? await live.call("connections")
        XCTAssertTrue(signedOut)
        XCTAssertFalse(deleted)
        XCTAssertNil(keys.load())
        XCTAssertEqual(live.phase, .signedOut)
    }

    func testVerificationRequiredAlsoWipes() {
        XCTAssertTrue(CoreError.wipesDevice(CoreError("401: device_verification_required")))
        XCTAssertTrue(CoreError.deviceSignedOut(CoreError("401: device_verification_required")))
        XCTAssertTrue(CoreError.wipesDevice(CoreError("410: account_deleted")))
        XCTAssertFalse(CoreError.deviceSignedOut(CoreError("410: account_deleted")))
        XCTAssertFalse(CoreError.wipesDevice(CoreError("403: reauthentication_required")))
    }

    func testPlatformIsSent() async {
        let bridge = FakeBridge()
        let live = session(bridge)
        await live.setDevicePlatform(.ipad)
        XCTAssertEqual(bridge.args(of: "device_platform"), ["platform": "ipad"])
    }

    // MARK: App lock

    func testAppLockTiming() {
        let now = Date()
        XCTAssertTrue(AppLockPolicy.shouldLock(backgroundedAt: nil, now: now, after: .oneHour))
        XCTAssertTrue(AppLockPolicy.shouldLock(backgroundedAt: now, now: now, after: .immediately))
        XCTAssertFalse(AppLockPolicy.shouldLock(backgroundedAt: now.addingTimeInterval(-59), now: now, after: .oneMinute))
        XCTAssertTrue(AppLockPolicy.shouldLock(backgroundedAt: now.addingTimeInterval(-60), now: now, after: .oneMinute))
        var settings = AppLockSettings()
        XCTAssertFalse(settings.enabled, "off by default")
        XCTAssertEqual(settings.after, .fiveMinutes)
        XCTAssertFalse(AppLockPolicy.locksOnReturn(settings, backgroundedAt: now.addingTimeInterval(-3_600), now: now))
        settings.enabled = true
        XCTAssertTrue(AppLockPolicy.locksOnReturn(settings, backgroundedAt: now.addingTimeInterval(-301), now: now))
        XCTAssertFalse(AppLockPolicy.locksOnReturn(settings, backgroundedAt: now.addingTimeInterval(-10), now: now))
    }

    func testAppLockLabelsMatchTheWeb() {
        XCTAssertEqual(AppLockAfter.allCases.map(\.label),
                       ["Immediately", "After 1 minute", "After 5 minutes", "After 15 minutes", "After 1 hour"])
    }

    func testAppLockSettingsPersistAndAreWiped() {
        let defaults = UserDefaults(suiteName: "lock-\(UUID().uuidString)")!
        XCTAssertFalse(AppLockSettings.load(defaults).enabled)
        AppLockSettings(enabled: true, after: .oneMinute).save(defaults)
        let loaded = AppLockSettings.load(defaults)
        XCTAssertTrue(loaded.enabled)
        XCTAssertEqual(loaded.after, .oneMinute)
        DeviceWipe.wipe(applicationSupport: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), defaults: defaults)
        XCTAssertFalse(AppLockSettings.load(defaults).enabled)
    }
}
