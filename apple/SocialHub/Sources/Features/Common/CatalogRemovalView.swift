// Web counterparts: frontend/src/lib/components/CatalogRemoval.tsx and RemovalRequestForm.tsx.
import SwiftUI
import SocialHubKit

enum CatalogRemovalPresentation {
    case form(CatalogRemovalTarget)
}

struct CatalogRemovalView: View {
    @Binding var presentation: CatalogRemovalPresentation?

    var body: some View {
        switch presentation {
        case .form(let target):
            BottomSheet(title: target.label, close: { presentation = nil }) {
                RemovalRequestFormView(target: target)
            }
            .accessibilityIdentifier("catalog-removal-sheet")
        case nil:
            EmptyView()
        }
    }
}

struct CatalogRemovalButton: View {
    let target: CatalogRemovalTarget
    let identifier: String
    /// A small muted text link (the end of a space's About) instead of the flagged button.
    var subtle = false
    let open: () -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        Button(action: open) {
            if subtle {
                Text(target.label)
                    .font(.lexend(12.8))
                    .foregroundStyle(theme.muted)
                    .underline()
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
            } else {
                Label(target.label, systemImage: "flag")
                    .font(.lexend(14, .semibold))
                    .padding(10)
                    .contentShape(Rectangle())
            }
        }
        .buttonStyle(.pressable)
        .accessibilityIdentifier(identifier)
    }
}
