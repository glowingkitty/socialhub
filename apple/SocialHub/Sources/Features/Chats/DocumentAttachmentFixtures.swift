// Generated synthetic documents for the UI test file-picker seam.
// Web counterparts: frontend/tests/fixtures/document-attachments.ts.
import Foundation
import SocialHubKit

enum DocumentAttachmentFixtures {
    static var files: [ChatFileUpload] {
        samples.compactMap { name, base64 in
            guard let bytes = Data(base64Encoded: base64, options: .ignoreUnknownCharacters) else { return nil }
            return ChatFileUpload(kind: .file, data: bytes, filename: name, mime: ChatFilesLogic.mime(name))
        }
    }

    static let svg = Data("""
        <svg xmlns="http://www.w3.org/2000/svg" width="240" height="160" onload="unsupported">
          <script>synthetic marker</script><image href="https://invalid.example/svg-preview-marker.png"/>
          <rect width="240" height="160" fill="#227abb"/><circle cx="120" cy="80" r="48" fill="#fff"/>
        </svg>
        """.utf8)

    private static let samples: [(String, String)] = [
        // i18n-ignore: sample attachment filename
        ("Workshop plan.pdf", """
            JVBERi0xLjQKMSAwIG9iago8PCAvVHlwZSAvQ2F0YWxvZyAvUGFnZXMgMiAwIFIgPj4KZW5kb2JqCjIgMCBvYmoKPDwgL1R
            5cGUgL1BhZ2VzIC9Db3VudCAyIC9LaWRzIFszIDAgUiA0IDAgUl0gPj4KZW5kb2JqCjMgMCBvYmoKPDwgL1R5cGUgL1BhZ2
            UgL1BhcmVudCAyIDAgUiAvTWVkaWFCb3ggWzAgMCAzNjAgNDgwXQogICAgL1Jlc291cmNlcyA8PCAvRm9udCA8PCAvRjEgN
            yAwIFIgPj4gPj4gL0NvbnRlbnRzIDUgMCBSID4+CmVuZG9iago0IDAgb2JqCjw8IC9UeXBlIC9QYWdlIC9QYXJlbnQgMiAw
            IFIgL01lZGlhQm94IFswIDAgMzYwIDQ4MF0KICAgIC9SZXNvdXJjZXMgPDwgL0ZvbnQgPDwgL0YxIDcgMCBSID4+ID4+IC9
            Db250ZW50cyA2IDAgUiA+PgplbmRvYmoKNSAwIG9iago8PCAvTGVuZ3RoIDM1NCA+PgpzdHJlYW0KMC45MyAwLjk2IDEgcm
            cgMCAzMjAgMzYwIDE2MCByZSBmCjAuMDggMC4xOSAwLjM0IHJnIEJUIC9GMSAyNyBUZiAzMiA0MDMgVGQgKFdvcmtzaG9wI
            HBsYW4pIFRqIC9GMSAxMiBUZiAwIC0yOSBUZCAoU2F0dXJkYXkgIHwgIENvbW11bml0eSBjZW50cmUpIFRqIEVUCjAuMTUg
            MC4zOCAwLjcgcmcgMzIgMjgwIDI5NiA1IHJlIGYKMC4xNSAwLjI1IDAuNCByZyBCVCAvRjEgMTQgVGYgMzIgMjQzIFRkICg
            xMDowMCAgIFdlbGNvbWUgdG8gdGhlIHdvcmtzaG9wKSBUaiAwIC0zNCBUZCAoMTA6MzAgICBTbWFsbCBncm91cCBhY3Rpdm
            l0aWVzKSBUaiAwIC0zNCBUZCAoMTI6MDAgICBMdW5jaCBvbiB0aGUgdGVycmFjZSkgVGogRVQKZW5kc3RyZWFtCmVuZG9ia
            go2IDAgb2JqCjw8IC9MZW5ndGggMzUzID4+CnN0cmVhbQowLjkzIDAuOTYgMSByZyAwIDMyMCAzNjAgMTYwIHJlIGYKMC4w
            OCAwLjE5IDAuMzQgcmcgQlQgL0YxIDI3IFRmIDMyIDQwMyBUZCAoV29ya3Nob3Agbm90ZXMpIFRqIC9GMSAxMiBUZiAwIC0
            yOSBUZCAoU3VuZGF5ICB8ICBDb21tdW5pdHkgY2VudHJlKSBUaiBFVAowLjE1IDAuMzggMC43IHJnIDMyIDI4MCAyOTYgNS
            ByZSBmCjAuMTUgMC4yNSAwLjQgcmcgQlQgL0YxIDE0IFRmIDMyIDI0MyBUZCAoMTA6MDAgICBXZWxjb21lIHRvIHRoZSB3b
            3Jrc2hvcCkgVGogMCAtMzQgVGQgKDEwOjMwICAgU21hbGwgZ3JvdXAgYWN0aXZpdGllcykgVGogMCAtMzQgVGQgKDEyOjAw
            ICAgTHVuY2ggb24gdGhlIHRlcnJhY2UpIFRqIEVUCmVuZHN0cmVhbQplbmRvYmoKNyAwIG9iago8PCAvVHlwZSAvRm9udCA
            vU3VidHlwZSAvVHlwZTEgL0Jhc2VGb250IC9IZWx2ZXRpY2EgPj4KZW5kb2JqCnhyZWYKMCA4CjAwMDAwMDAwMDAgNjU1Mz
            UgZiAKMDAwMDAwMDAwOSAwMDAwMCBuIAowMDAwMDAwMDU4IDAwMDAwIG4gCjAwMDAwMDAxMjEgMDAwMDAgbiAKMDAwMDAwM
            DI1MSAwMDAwMCBuIAowMDAwMDAwMzgxIDAwMDAwIG4gCjAwMDAwMDA3ODUgMDAwMDAgbiAKMDAwMDAwMTE4OCAwMDAwMCBu
            IAp0cmFpbGVyCjw8IC9TaXplIDggL1Jvb3QgMSAwIFIgPj4Kc3RhcnR4cmVmCjEyNTgKJSVFT0YK
            """),
        // i18n-ignore: sample attachment filename
        ("Workshop agenda.docx", """
            UEsDBBQAAAAIAK5Zi133S4B1wgAAAHYBAAATAAAAW0NvbnRlbnRfVHlwZXNdLnhtbH2QuQ7CMAyGX6XKiqgRAwOiLMAKDLy
            AlbptRC7F5np7Uq4BFUb7Pz7Li8MtEhdXZz1XqhOJcwDWHTnkMkTyWWlCcih5TC1E1EdsCaaTyQx08EJextJ3qOViTQ2erB
            Sba16zCb5SiSyrYvU09qxKYYzWaJSsw9nXX5Txi1Dm5MPDnYk8ygYFg4Re+Q145XZnSsnUVOwxyRZddsElpBrqoE8uJ8v/N
            QN3hqYxmj75vi2moInZ+NbZ8qM4NP59PzzevbwDUEsDBBQAAAAIAK5Zi11hey9DiAAAAPIAAAALAAAAX3JlbHMvLnJlbHON
            zzkOwjAQBdCrRD5AJlBQoNgVTVrEBSx7vIh40XgQcHtcUBBEQTmL3tefz7hqjiW3EGsbHmnNTYrAXI8AzQRMuo2lYu4XVyh
            p7iN5qNpctUfYT9MB6NMQamMOi5WCFrsTw+VZ8R+7OBcNnoq5Jcz8I+Lro8uaPLIU90IW7Hs9dlaAmmFTUb0AUEsDBBQAAA
            AIAK5Zi11/84I/kwAAANwAAAARAAAAd29yZC9kb2N1bWVudC54bWxtjzEOwjAMRa8ScQAcGBii0jMgMTCbJLQVTRzZRoXbk
            xQhMbA82/9/2XK3uED+kWJW80xzFrccN6NqcQDix5hQtlRirt6NOKHWkQdYiENh8lFkykOaYW/tARJOedPXlVcKr1ZLAzdo
            fyG+y0jF4BBzwA6a2Fj9yjX6mz8rsopBNTvrrP2bl+j1xLAKn5u1+f7TvwFQSwECFAAUAAAACACuWYtd90uAdcIAAAB2AQA
            AEwAAAAAAAAAAAAAAAAAAAAAAW0NvbnRlbnRfVHlwZXNdLnhtbFBLAQIUABQAAAAIAK5Zi11hey9DiAAAAPIAAAALAAAAAA
            AAAAAAAAAAAPMAAABfcmVscy8ucmVsc1BLAQIUABQAAAAIAK5Zi11/84I/kwAAANwAAAARAAAAAAAAAAAAAAAAAKQBAAB3b
            3JkL2RvY3VtZW50LnhtbFBLBQYAAAAAAwADALkAAABmAgAAAAA=
            """),
        // i18n-ignore: sample attachment filename
        ("Workshop supplies.xlsx", """
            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
            DEueG1sUEsFBgAAAAAFAAUARQEAAAoEAAAAAA==
            """),
    ]
}
