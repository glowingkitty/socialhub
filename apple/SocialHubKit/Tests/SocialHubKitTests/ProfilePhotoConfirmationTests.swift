import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import SocialHubKit

final class ProfilePhotoConfirmationTests: XCTestCase {
    func testPeerStatusAndAppleAttestationAreIndependent() throws {
        let value = try XCTUnwrap(ProfilePhotoConfirmation([
            "state": "not_confirmed", "prompt": "new-photo", "local_check": "attested",
        ]))
        XCTAssertEqual(value.state, .notConfirmed)
        XCTAssertEqual(value.prompt, "new-photo")
        XCTAssertTrue(value.attested)
        XCTAssertNil(ProfilePhotoConfirmation(.null))
    }

    func testLicensingRejectsAddedContentAndUnknownEndpoints() throws {
        let install = "8dfe554b-7b6b-4b6b-96c8-87d7f0c235c9"
        let app = "dev.socialhub.app"
        var fields: [String: Any] = [
            "installId": install, "model": "face", "modelVersion": "v1.0.0", "platform": "ios",
            "app": ["id": app], "sdk": ["name": "desert-ant-core", "version": "6.0.1"],
        ]
        var request = URLRequest(url: URL(string: "https://events.desertant.com/api/v1/license")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer dal_test", forHTTPHeaderField: "Authorization")
        request.setValue("private-content-canary", forHTTPHeaderField: "X-Photo")
        request.httpBody = try JSONSerialization.data(withJSONObject: fields)
        func permitted(_ request: URLRequest) -> URLRequest? {
            DesertAntPhotoNetwork.licenseRequest(request, app: app, platform: "ios",
                                                 key: "dal_test", installID: install, token: nil)
        }
        let forwarded = try XCTUnwrap(permitted(request))
        XCTAssertNil(forwarded.value(forHTTPHeaderField: "X-Photo"))
        var offHost = request
        offHost.url = URL(string: "https://third-party.example/api/v1/license")
        XCTAssertTrue(DesertAntPhotoNetwork.handles(offHost))
        XCTAssertNil(permitted(offHost))
        fields["photo"] = "private-content-canary"
        request.httpBody = try JSONSerialization.data(withJSONObject: fields)
        XCTAssertNil(permitted(request))
        request.url = URL(string: "https://events.desertant.com/api/v1/upload")
        XCTAssertNil(permitted(request))
    }
}
