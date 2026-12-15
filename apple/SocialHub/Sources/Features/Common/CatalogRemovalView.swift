// Web counterparts: frontend/src/lib/components/CatalogRemoval.tsx and RemovalRequestForm.tsx.
import SwiftUI
import SocialHubKit

enum CatalogRemovalPresentation {
    case options(CatalogRemovalTarget)
    case form(CatalogRemovalTarget)
}

struct CatalogRemovalView: View {
    @Binding var presentation: CatalogRemovalPresentation?

    var body: some View {
        switch presentation {
        case .options(let target):
            BottomSheet(title: L10n.Requests.catalogOptions, close: { presentation = nil }) {
                CatalogRemovalButton(target: target, identifier: "catalog-request-removal") {
                    presentation = .form(target)
                }
            }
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
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            Label(target.label, systemImage: "flag")
                .font(.lexend(14, .semibold))
                .padding(10)
                .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .accessibilityIdentifier(identifier)
    }
}
