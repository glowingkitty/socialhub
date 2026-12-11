// Web counterpart: frontend/src/lib/components/PostEditHistory.tsx.
import SwiftUI
import SocialHubKit

struct PostEditHistorySheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let post: Post
    let close: () -> Void
    @State private var versions: [PostEditVersion]?
    @State private var failed = false

    var body: some View {
        PostDialogCard(label: "Edit history", identifier: "post-edit-history", close: close) {
            PostDialogTitle(text: "Edit history")
            if failed {
                Text("Couldn’t load edit history.")
                    .font(.lexend(14.4))
                    .foregroundStyle(Color.hex(0xc62f2f))
            } else if let versions, !versions.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(versions) { version in
                        VStack(alignment: .leading, spacing: 5.6) {
                            Rectangle().fill(theme.line).frame(height: 1).padding(.bottom, 6)
                            Text(version.displayDate()).font(.lexend(13.6)).foregroundStyle(theme.muted)
                            if !version.text.isEmpty {
                                Text(version.text).font(.lexend(16)).foregroundStyle(theme.ink)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            if let place = version.place {
                                Text(place).font(.lexend(13.6)).foregroundStyle(theme.muted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("post-edit-version-\(version.revision)")
                    }
                }
            } else {
                Text(versions == nil ? "Loading versions…" : "No previous versions are available.")
                    .font(.lexend(16))
                    .foregroundStyle(theme.ink)
            }
        } actions: {
            ChatDialogButton(title: "Done", kind: .primary, identifier: "post-edit-history-done", action: close)
        }
        .task {
            do {
                versions = try await model.postEditHistory(post)
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
    }
}
