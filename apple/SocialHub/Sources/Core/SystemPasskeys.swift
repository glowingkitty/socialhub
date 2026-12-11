// The OS passkey sheet (AuthenticationServices) for the kit's `PasskeyAuthorizer`: platform
// passkeys for the server's relying party (`rp_id`, the web app's domain), with the PRF
// extension (iOS 18 / macOS 15) that unlocks the account key on this device. The app's
// associated domain (`webcredentials:` in the entitlements) and the web app's
// apple-app-site-association file let the app use the same passkeys as the web app.
//
// Web counterpart: frontend/src/lib/backend/real.ts (navigator.credentials.get / create)
import AuthenticationServices
import CryptoKit
import OSLog
import SocialHubKit
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

#if canImport(UIKit)
/// Keeps both passkey prompts in the scene where the user tapped Log in.
@MainActor
final class PasskeyWindowSource {
    weak var view: UIView?
    private weak var scene: UIWindowScene?

    func begin() -> SystemPasskeys {
        scene = view?.window?.windowScene
        return SystemPasskeys(windowSource: self)
    }

    var initiatingScene: UIWindowScene? {
        if let scene { return scene }
        let attached = view?.window?.windowScene
        scene = attached
        return attached
    }
}
#endif

struct PasskeySystemFailure: LocalizedError {
    let stage: String
    let domain: String
    let code: Int

    var errorDescription: String? {
        let message = CoreErrors.accountMessage(CoreError("passkey_\(stage)_failed")) // i18n-ignore
        return "\(message) (\(domain) \(code))" // i18n-ignore
    }
}

struct SystemPasskeys: PasskeyAuthorizer {
    #if canImport(UIKit)
    let windowSource: PasskeyWindowSource?

    init(windowSource: PasskeyWindowSource? = nil) { self.windowSource = windowSource }
    #endif

    private func run(stage: String, _ makeRequest: @MainActor @escaping () -> ASAuthorizationRequest) async throws -> ASAuthorizationCredential {
        try await PasskeyCeremony.run(stage: stage, authorizer: self, makeRequest)
    }

    func assert(_ request: PasskeyRequest) async throws -> PasskeyAssertion {
        let usesPRF = request.prfSalt != nil || !request.prfSaltsByCredential.isEmpty
        let credential = try await run(stage: usesPRF ? "unlock" : "assert") { () -> ASAuthorizationRequest in
            let provider = ASAuthorizationPlatformPublicKeyCredentialProvider(relyingPartyIdentifier: request.rpId)
            let assertion = provider.createCredentialAssertionRequest(challenge: request.challenge)
            if !request.allowCredentialIds.isEmpty {
                assertion.allowedCredentials = request.allowCredentialIds.map {
                    ASAuthorizationPlatformPublicKeyCredentialDescriptor(credentialID: $0)
                }
            }
            assertion.userVerificationPreference = request.userVerificationRequired ? .required : .preferred
            if !request.prfSaltsByCredential.isEmpty {
                let inputs = request.prfSaltsByCredential.mapValues {
                    ASAuthorizationPublicKeyCredentialPRFAssertionInput.InputValues(saltInput1: $0)
                }
                assertion.prf = .perCredentialInputValues(inputs)
            } else if let salt = request.prfSalt {
                assertion.prf = .inputValues(.init(saltInput1: salt))
            }
            return assertion
        }
        guard let result = credential as? ASAuthorizationPlatformPublicKeyCredentialAssertion else {
            throw CoreError("passkey_failed")
        }
        return PasskeyAssertion(credentialId: result.credentialID, clientDataJSON: result.rawClientDataJSON,
                                authenticatorData: result.rawAuthenticatorData ?? Data(), signature: result.signature ?? Data(),
                                userHandle: result.userID, prf: result.prf.map { Self.bytes($0.first) })
    }

    func register(_ creation: PasskeyCreation) async throws -> PasskeyRegistration {
        let credential = try await run(stage: "register") { () -> ASAuthorizationRequest in
            let provider = ASAuthorizationPlatformPublicKeyCredentialProvider(relyingPartyIdentifier: creation.rpId)
            let registration = provider.createCredentialRegistrationRequest(challenge: creation.challenge,
                                                                            name: creation.userName, userID: creation.userId)
            registration.userVerificationPreference = .required
            registration.excludedCredentials = creation.excludeCredentialIds.map {
                ASAuthorizationPlatformPublicKeyCredentialDescriptor(credentialID: $0)
            }
            if creation.wantsPRF { registration.prf = .checkForSupport }
            return registration
        }
        guard let result = credential as? ASAuthorizationPlatformPublicKeyCredentialRegistration,
              let attestation = result.rawAttestationObject else {
            throw CoreError("passkey_failed")
        }
        return PasskeyRegistration(credentialId: result.credentialID, clientDataJSON: result.rawClientDataJSON,
                                   attestationObject: attestation)
    }

    private static func bytes(_ key: SymmetricKey) -> Data { key.withUnsafeBytes { Data($0) } }
}

/// One ASAuthorizationController run on the main actor, bridged to async.
@MainActor
private final class PasskeyCeremony: NSObject, ASAuthorizationControllerDelegate,
    ASAuthorizationControllerPresentationContextProviding {
    private var continuation: CheckedContinuation<ASAuthorizationCredential, Error>?
    private var controller: ASAuthorizationController?
    private let anchor: ASPresentationAnchor
    private let stage: String
    private static let logger = Logger(subsystem: "dev.socialhub.app", category: "Passkey")
    /// Keeps the running ceremony alive until the OS answers.
    private static var running: PasskeyCeremony?

    init(anchor: ASPresentationAnchor, stage: String) {
        self.anchor = anchor
        self.stage = stage
    }

    static func run(stage: String, authorizer: SystemPasskeys,
                    _ makeRequest: @MainActor @escaping () -> ASAuthorizationRequest) async throws -> ASAuthorizationCredential {
        guard running == nil else { throw CoreError("passkey_failed") }
        #if canImport(UIKit)
        let window = try await keyWindow(for: authorizer.windowSource, stage: stage)
        #else
        let window = NSApplication.shared.keyWindow ?? NSApplication.shared.mainWindow
        #endif
        guard running == nil else { throw CoreError("passkey_failed") }
        guard let window else {
            logger.error("No presentation window for passkey \(stage, privacy: .public)") // i18n-ignore
            throw CoreError("passkey_window_unavailable")
        }
        return try await withCheckedThrowingContinuation { continuation in
            let ceremony = PasskeyCeremony(anchor: window, stage: stage)
            ceremony.continuation = continuation
            let controller = ASAuthorizationController(authorizationRequests: [makeRequest()])
            controller.delegate = ceremony
            controller.presentationContextProvider = ceremony
            ceremony.controller = controller
            running = ceremony
            controller.performRequests()
        }
    }

    #if canImport(UIKit)
    private static func keyWindow(for source: PasskeyWindowSource?, stage: String) async throws -> UIWindow? {
        // Stage Manager can activate the tapped scene after the action starts. The PRF
        // prompt can also follow before the system has returned focus after discovery.
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(2)
        repeat {
            try Task.checkCancellation()
            if let source {
                if let scene = source.initiatingScene, let window = readyWindow(in: scene) { return window }
            } else {
                let windows = UIApplication.shared.connectedScenes.compactMap { connected -> UIWindow? in
                    guard let scene = connected as? UIWindowScene else { return nil }
                    return readyWindow(in: scene)
                }
                if windows.count == 1 { return windows[0] }
            }
            try await Task.sleep(for: .milliseconds(50))
        } while clock.now < deadline

        let state = source?.initiatingScene?.activationState.rawValue ?? -1
        let hasKeyWindow = source?.initiatingScene?.keyWindow != nil
        logger.error("Passkey \(stage, privacy: .public) anchor timeout; bound=\(source != nil, privacy: .public) sceneState=\(state, privacy: .public) hasKeyWindow=\(hasKeyWindow, privacy: .public)") // i18n-ignore
        return nil
    }

    private static func readyWindow(in scene: UIWindowScene) -> UIWindow? {
        guard scene.activationState == .foregroundActive, let window = scene.keyWindow,
              window.isKeyWindow, !window.isHidden, window.windowLevel == .normal,
              let root = window.rootViewController else { return nil }
        var controller: UIViewController? = root
        while let current = controller {
            if current.isBeingPresented || current.isBeingDismissed { return nil }
            controller = current.presentedViewController
        }
        return window
    }
    #endif

    nonisolated func authorizationController(controller: ASAuthorizationController,
                                             didCompleteWithAuthorization authorization: ASAuthorization) {
        let credential = authorization.credential
        MainActor.assumeIsolated { finish(.success(credential)) }
    }

    nonisolated func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        let osError = error as NSError
        let domain = osError.domain
        let code = osError.code
        let cancelled = (error as? ASAuthorizationError)?.code == .canceled
        MainActor.assumeIsolated {
            if cancelled {
                finish(.failure(CoreError("passkey_cancelled")))
            } else {
                Diagnostics.record(.console, [2])
                Self.logger.error("Passkey \(self.stage, privacy: .public) failed with \(domain, privacy: .public) code \(code, privacy: .public)") // i18n-ignore
                finish(.failure(PasskeySystemFailure(stage: stage, domain: domain, code: code)))
            }
        }
    }

    nonisolated func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        MainActor.assumeIsolated { anchor }
    }

    private func finish(_ result: Result<ASAuthorizationCredential, Error>) {
        continuation?.resume(with: result)
        continuation = nil
        controller = nil
        Self.running = nil
    }
}
