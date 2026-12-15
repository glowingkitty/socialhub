// Account protection (docs/specs/login.md): the card policy (web protect-account.ts), the
// recovery-key PDF and last-4 check (web recovery-key-pdf.ts), the copy shared with the web
// (AccountProtection.tsx, AccountGate.tsx) and the login/recovery/protection ops against the
// fake core bridge.
import XCTest
@testable import SocialHubKit

@MainActor
final class AccountProtectionTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_796_601_600) // 2026-12-07T00:00:00Z

    private func session(_ bridge: FakeBridge) -> LiveSession {
        let store = LocalProfileStore(defaults: UserDefaults(suiteName: "protection-\(UUID().uuidString)")!)
        store.accept(name: "ari")
        return LiveSession(client: CoreClient(apiURL: bridge.apiURL, bridge: bridge, journal: MemoryJournalStore(),
                                              masterStore: MemoryMasterKeyStore()),
                           profileStore: store, autoPoll: false, sleep: { _ in })
    }

    func testRecoveryRecommendationWaitsOneDayAfterAnotherPrompt() {
        XCTAssertFalse(ProtectAccountPolicy.recoveryPromptDeferred(lastPromptAt: nil, now: now))
        XCTAssertTrue(ProtectAccountPolicy.recoveryPromptDeferred(lastPromptAt: now.addingTimeInterval(-86_399), now: now))
        XCTAssertFalse(ProtectAccountPolicy.recoveryPromptDeferred(lastPromptAt: now.addingTimeInterval(-86_400), now: now))
    }

    // MARK: Recovery key PDF and last 4

    func testLastFourIgnoresDashesAndCase() {
        let key = "7K3M-Q9XA-2PRT-W8CD-5HNE-V4JB-6YFG-ZT2K-M8QS-3DXW-P7RA-9CVE-4HJN"
        XCTAssertEqual(RecoveryKeyPDF.lastFour(key), "4HJN")
        XCTAssertEqual(RecoveryKeyPDF.lastFour("ab-c"), "ABC")
        XCTAssertTrue(RecoveryKeyPDF.confirms(" 4hjn ", key: key))
        XCTAssertFalse(RecoveryKeyPDF.confirms("9CVE", key: key))
        XCTAssertFalse(RecoveryKeyPDF.confirms("", key: ""))
    }

    func testPDFHasTheWebLinesAndAValidXref() throws {
        let lines = RecoveryKeyPDF.lines(key: "ABCD-EFGH", email: "ari@example.org", date: "7 December 2026")
        XCTAssertEqual(lines.map(\.text), [
            "SocialHub recovery key", "Account: ari@example.org", "Created: 7 December 2026", "ABCD-EFGH",
            "With this key and your email address you can get back into your account if you",
            "forget your password or lose your devices. Keep it somewhere safe and offline.",
            "Anyone who has it and can read your email can unlock your account.",
        ])
        XCTAssertEqual(lines.map(\.size), [20, 11, 11, 16, 11, 11, 11])
        let utc = try XCTUnwrap(TimeZone(identifier: "UTC"))
        XCTAssertEqual(RecoveryKeyPDF.date(now, timeZone: utc), "7 December 2026")
        let pdf = String(decoding: RecoveryKeyPDF.data(key: "ABCD-EFGH", email: "a(b)@example.org", now: now, timeZone: utc), as: UTF8.self)
        XCTAssertTrue(pdf.hasPrefix("%PDF-1.4\n"))
        XCTAssertTrue(pdf.hasSuffix("%%EOF\n"))
        XCTAssertTrue(pdf.contains("BT /F1 20 Tf 56 780 Td (SocialHub recovery key) Tj ET"))
        XCTAssertTrue(pdf.contains("BT /F1 11 Tf 56 758 Td (Account: a\\(b\\)@example.org) Tj ET"))
        XCTAssertTrue(pdf.contains("BT /F1 16 Tf 56 692 Td (ABCD-EFGH) Tj ET"))
        // startxref points at "xref".
        let marker = try XCTUnwrap(pdf.range(of: "startxref\n"))
        let offset = try XCTUnwrap(Int(pdf[marker.upperBound...].prefix { $0.isNumber }))
        XCTAssertTrue(pdf.utf8.dropFirst(offset).starts(with: "xref\n".utf8))
    }

    // MARK: Copy

    func testCopyMatchesTheWeb() {
        XCTAssertEqual(ProtectionCopy.offWarning, "Anyone with your password can log in to your account and read your messages. Not recommended.")
        XCTAssertEqual(ProtectionCopy.passkeys(0), "No passkey")
        XCTAssertEqual(ProtectionCopy.passkeys(1), "1 passkey")
        XCTAssertEqual(ProtectionCopy.passkeys(3), "3 passkeys")
        XCTAssertEqual(ProtectionCopy.factorLine(.authenticator), "New devices: authenticator app")
        XCTAssertEqual(ProtectionCopy.groupedKey("JBSWY3DPEHPK3PXPJB"), "JBSW Y3DP EHPK 3PXP JB")
        XCTAssertEqual(ProtectionCopy.passwordsAccount("ari@example.org"), "ari@example.org (recovery key)")
        XCTAssertEqual(ProtectionCopy.errorText(CoreError("403: wrong_password")), "That password isn’t right.")
        XCTAssertEqual(ProtectionCopy.errorText(CoreError("x")), "Something went wrong. Please try again.")
        XCTAssertEqual(ProtectAccountPolicy.signOutAnyway, "Sign out anyway")
        XCTAssertEqual(CoreErrors.accountMessage(CoreError("401: invalid_credentials")), "Wrong email or password.")
        XCTAssertEqual(CoreErrors.accountMessage(CoreError("400: invalid_recovery_key")), "That recovery key isn’t right. Check it and try again.")
        XCTAssertEqual(CoreErrors.accountMessage(CoreError("410: login_expired")), "This login has expired. Start over.")
        XCTAssertEqual(LoginCopy.emailCodeNote("ari@example.org"), "We sent a 6-digit code to ari@example.org. It expires in 10 minutes.")
        XCTAssertTrue(LoginCopy.emailLooksValid(" ari@example.org "))
        XCTAssertFalse(LoginCopy.emailLooksValid("ari@example"))
        XCTAssertTrue(LoginCopy.isCode("123456"))
        XCTAssertFalse(LoginCopy.isCode("12345a"))
    }

    func testProtectionDecodesAndLevels() {
        let p = AccountProtection(["second_factor": "off", "authenticator_enrolled": true, "passkeys": 2, "recovery_key": false,
                                   "created_at": "2026-12-01T10:00:00Z", "has_connections": true, "email": "ari@example.org"])
        XCTAssertEqual(p.secondFactor, .off)
        XCTAssertTrue(p.authenticatorEnrolled)
        XCTAssertEqual(p.passkeys, 2)
        XCTAssertNotNil(p.createdAt)
        XCTAssertEqual(p.email, "ari@example.org")
        XCTAssertEqual(p.level, .risk)
        XCTAssertEqual(AccountProtection(passkeys: 1).level, .good)
        XCTAssertEqual(AccountProtection().level, .partly)
    }

    // MARK: Ops

    func testPasswordLoginWithoutASecondStepSignsIn() async throws {
        let bridge = FakeBridge()
        let live = session(bridge)
        let step = try await live.passwordLogin(email: " ari@example.org ", password: "correct horse battery")
        XCTAssertNil(step)
        XCTAssertEqual(live.phase, .signedIn)
        XCTAssertEqual(bridge.args(of: "password_login")?["email"], "ari@example.org")
    }

    func testPasswordLoginAsksForTheSecondStepThenTheCodeSignsIn() async throws {
        let bridge = FakeBridge()
        bridge.loginStep = "authenticator"
        let live = session(bridge)
        let step = try await live.passwordLogin(email: "ari@example.org", password: "correct horse battery")
        XCTAssertEqual(step, .authenticator)
        XCTAssertNotEqual(live.phase, .signedIn)
        try await live.passwordLoginResend()
        try await live.passwordLoginCode(" 123456 ")
        XCTAssertEqual(bridge.args(of: "password_login_code")?["code"], "123456")
        XCTAssertEqual(live.phase, .signedIn)
    }

    func testPasswordLoginWithEmailCodeSignsInWhenChatRefreshFails() async throws {
        let bridge = FakeBridge()
        bridge.loginStep = "email_code"
        bridge.failing["chats"] = "network_unreachable"
        let live = session(bridge)
        let step = try await live.passwordLogin(email: "ari@example.org", password: "correct horse battery")
        XCTAssertEqual(step, .emailCode)
        try await live.passwordLoginCode("012345")
        XCTAssertEqual(bridge.args(of: "password_login_code")?["code"], "012345")
        XCTAssertEqual(live.phase, .signedIn)
    }

    func testOlderAccountSignInUsesTheSelectedFactor() async throws {
        let bridge = FakeBridge()
        let live = session(bridge)
        let methods: [(PasswordLoginStep, String)] = [(.emailCode, "email"), (.authenticator, "authenticator")]
        for (method, argument) in methods {
            try await live.migratePasswordLogin(email: " ari@example.org ", password: "correct horse battery", method: method)
            XCTAssertEqual(bridge.args(of: "password_login_migrate"),
                           ["email": .string("ari@example.org"), "password": .string("correct horse battery"), "method": .string(argument)])
            XCTAssertNotEqual(live.phase, .signedIn)
        }
    }

    func testRecoveryReturnsTheNewKeyAndSignsInAfterItIsSaved() async throws {
        let bridge = FakeBridge()
        let live = session(bridge)
        let verification = try await live.recoverEmailCode("ari@example.org")
        XCTAssertEqual(verification, "rv1")
        let recovered = try await live.recover(email: "ari@example.org", verificationId: verification, code: "123456",
                                               recoveryKey: "OLD1-KEY2", password: "a new long password")
        XCTAssertEqual(recovered.recoveryKey, "NEW1-KEY2-ABCD")
        let args = try XCTUnwrap(bridge.args(of: "recover"))
        XCTAssertEqual(args["recovery_key"], "OLD1-KEY2")
        XCTAssertEqual(args["verification_id"], "rv1")
        await live.finishRecovery(recovered)
        XCTAssertEqual(live.phase, .signedIn)
    }

    func testBackupCodesAndAuthenticatorResetUseTheSharedCore() async throws {
        let bridge = FakeBridge()
        let live = session(bridge)
        try await live.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        let remaining = try await live.backupCodeCount()
        XCTAssertEqual(remaining, 2)
        let codes = try await live.replaceBackupCodes()
        XCTAssertEqual(codes, ["B-TEST-0001", "B-TEST-0002"])
        try await live.recoverWithAuthenticator(verificationId: "rv1", code: "123456",
                                                authenticatorCode: "654321", password: "a different password")
        XCTAssertEqual(bridge.args(of: "recover_authenticator"),
                       ["verification_id": "rv1", "code": "123456", "authenticator_code": "654321",
                        "password": "a different password"])
    }

    func testProtectionOpsShapeTheArguments() async throws {
        let bridge = FakeBridge()
        let live = session(bridge)
        try await live.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        let protection = try await live.accountProtection()
        XCTAssertEqual(protection.secondFactor, .email)
        XCTAssertTrue(protection.hasConnections)
        try await live.setSecondFactor(.off, password: "pw")
        XCTAssertEqual(bridge.args(of: "second_factor_set"), ["method": "off", "password": "pw"])
        try await live.setSecondFactor(.email)
        XCTAssertEqual(bridge.args(of: "second_factor_set"), ["method": "email"])
        let setup = try await live.startAuthenticator()
        XCTAssertEqual(setup.secret, "JBSWY3DPEHPK3PXP")
        XCTAssertTrue(setup.uri.hasPrefix("otpauth://totp/"))
        try await live.confirmAuthenticator("654321")
        XCTAssertEqual(bridge.args(of: "authenticator_confirm"), ["code": "654321"])
    }
}
