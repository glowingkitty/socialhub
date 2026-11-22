// Temporary page for screens that are not ported yet. Each feature replaces its placeholder.
import SwiftUI
import SocialHubKit

struct PlaceholderPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    let title: String
    var showsBack = true
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if showsBack {
                Breadcrumb(title: model.breadcrumbTitle) {
                    animate(reduced, Motion.page(reduced:)) { model.pop() }
                }
            }
            Text(title).font(.lexend(22, .bold))
            Text("This screen is being ported from the web app.")
                .font(.lexend(14)).foregroundStyle(theme.muted)
            Spacer()
        }
        .padding(.horizontal, 15)
        .padding(.top, 70)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
