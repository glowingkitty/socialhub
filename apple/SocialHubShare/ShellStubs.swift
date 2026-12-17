// The extension has no top bar, tab bar or floating buttons for the shared BottomSheet to cover.
import SwiftUI

extension View {
    func holdsShellControls(when active: Bool = true) -> some View { self }
}
