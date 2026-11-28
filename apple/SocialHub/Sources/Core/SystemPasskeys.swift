// The OS passkey sheet (AuthenticationServices) for the kit's `PasskeyAuthorizer`: platform
// passkeys for the server's relying party (`rp_id`, the web app's domain), with the PRF
// extension (iOS 18 / macOS 15) that unlocks the account key on this device. The app's
// associated domain (`webcredentials:` in the entitlements) and the web app's
// apple-app-site-association file let the app use the same passkeys as the web app.
//
// Web counterpart: frontend/src/lib/backend/real.ts (navigator.credentials.get / create)
import AuthenticationServices
import CryptoKit
import SocialHubKit
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

struct SystemPasskeys: PasskeyAuthorizer {
    func assert(_ request: PasskeyRequest) async throws -> PasskeyAssertion {
        let credential = try await PasskeyCeremony.run { () -> ASAuthorizationRequest in
            let provider = ASAuthorizationPlatformPublicKeyCredentialProvider(relyingPartyIdentifier: request.rpId)
            let assertion = provider.createCredentialAssertionRequest(challenge: request.challenge)
            assertion.allowedCredentials = request.allowCredentialIds.map {
                ASAuthorizationPlatformPublicKeyCredentialDescriptor(credentialID: $0)
            }
            assertion.userVerificationPreference = request.userVerificationRequired ? .required : .preferred
            if let salt = request.prfSalt {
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
        let credential = try await PasskeyCeremony.run { () -> ASAuthorizationRequest in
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
    /// Keeps the running ceremony alive until the OS answers.
    private static var running: PasskeyCeremony?

    static func run(_ makeRequest: @MainActor @escaping () -> ASAuthorizationRequest) async throws -> ASAuthorizationCredential {
        try await withCheckedThrowingContinuation { continuation in
            let ceremony = PasskeyCeremony()
            ceremony.continuation = continuation
            let controller = ASAuthorizationController(authorizationRequests: [makeRequest()])
            controller.delegate = ceremony
            controller.presentationContextProvider = ceremony
            ceremony.controller = controller
            running = ceremony
            controller.performRequests()
        }
    }

    nonisolated func authorizationController(controller: ASAuthorizationController,
                                             didCompleteWithAuthorization authorization: ASAuthorization) {
        let credential = authorization.credential
        MainActor.assumeIsolated { finish(.success(credential)) }
    }

    nonisolated func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        let cancelled = (error as? ASAuthorizationError)?.code == .canceled
        let message = cancelled ? "passkey_cancelled" : "passkey_failed"
        MainActor.assumeIsolated { finish(.failure(CoreError(message))) }
    }

    nonisolated func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            #if canImport(UIKit)
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            return scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? scenes.first.map { UIWindow(windowScene: $0) } ?? UIWindow()
            #else
            return NSApplication.shared.keyWindow ?? NSApplication.shared.windows.first ?? NSWindow()
            #endif
        }
    }

    private func finish(_ result: Result<ASAuthorizationCredential, Error>) {
        continuation?.resume(with: result)
        continuation = nil
        controller = nil
        Self.running = nil
    }
}
