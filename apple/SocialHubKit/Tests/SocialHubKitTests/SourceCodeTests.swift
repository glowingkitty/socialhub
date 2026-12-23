// The Source code link (SourceCode.swift). Web counterpart: frontend/tests/unit/source-code.spec.ts
import XCTest
@testable import SocialHubKit

final class SourceCodeTests: XCTestCase {
    func testLinksTheRevisionWhenKnownElseTheRepository() {
        XCTAssertEqual(SourceCode.url(revision: "1955b55ed91b").absoluteString,
                       "https://github.com/glowingkitty/socialhub/tree/1955b55ed91b")
        for bad in [nil, "", "main", "../x", "zz12345"] {
            XCTAssertEqual(SourceCode.url(revision: bad), SourceCode.repositoryURL)
        }
    }
}
