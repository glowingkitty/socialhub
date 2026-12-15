// The post viewer for attachments that are not posted yet (owner request, 29 Nov 2026): the same
// full-screen viewer as posts (zoom, pan, up/down through the attachments) in draft mode, without
// likes, comments or the author; photos have Edit, which opens the photo editor on the ORIGINAL
// photo with its saved settings. Done prepares the edited copy like a newly attached photo
// (PostComposerModel.editMedia); while posting nothing can be edited.
//
// Web counterparts: frontend/src/lib/components/ComposerMediaPreview.tsx, PostMediaViewer.tsx (draft)
import SwiftUI
import SocialHubKit

struct ComposerMediaPreview: View {
    @Environment(AppModel.self) private var model
    @Environment(\.reducedMotion) private var reduced
    let composer: PostComposerModel
    let files: PostDraftFiles
    let close: () -> Void

    private var draftPost: Post {
        let first = composer.media[min(composer.viewing ?? 0, max(0, composer.media.count - 1))]
        return Post.composed(id: "composer-draft", authorId: model.state.me.id, text: "", time: "", audience: "met",
                             mediaLayout: first.height > first.width ? "portrait" : "landscape")
    }

    var body: some View {
        ZStack {
            if !composer.media.isEmpty {
                PostMediaViewer(posts: [draftPost], initialIndex: 0, close: close,
                                draft: DraftViewerMedia(items: composer.media, files: files, index: composer.viewing ?? 0,
                                                        busy: Set(composer.applying),
                                                        onEdit: composer.locked ? nil : { id in
                                                            if composer.origin(for: id) != nil { composer.editing = id }
                                                        }))
                    .accessibilityHidden(composer.editing != nil)
            }
            if let id = composer.editing, let origin = composer.origin(for: id) {
                PhotoEditorView(source: origin.source, initial: origin.edit,
                                onCancel: { composer.editing = nil },
                                onDone: { edit in
                                    composer.editing = nil
                                    composer.editMedia(id, edit: edit)
                                })
                    .id(id)
                    .transition(.opacity)
                    .zIndex(1)
            }
        }
        .animation(reduced ? nil : .easeInOut(duration: 0.2), value: composer.editing)
    }
}
