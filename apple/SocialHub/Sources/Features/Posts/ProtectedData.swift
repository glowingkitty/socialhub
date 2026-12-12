// Whether files with complete data protection can be read and written now. Decrypted post media
// is written with `.completeFileProtection` (LocalPostMediaStore), which the system refuses while
// the device is locked: a call or a push can start the app in the background on a locked iPhone
// (Marco, 12 Dec 2026). Mac: always available.
#if canImport(UIKit)
import UIKit
#endif
import Foundation

@MainActor
enum ProtectedData {
    static var available: Bool {
        #if canImport(UIKit) && !os(watchOS)
        UIApplication.shared.isProtectedDataAvailable
        #else
        true
        #endif
    }
}
