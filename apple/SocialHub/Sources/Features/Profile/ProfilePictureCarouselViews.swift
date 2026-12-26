// Profile picture likes, replies and history (docs/specs/profile-picture-history.md): the
// full-screen viewer's swipeable pictures (current first, "2 of 5", "From <month year>" on past
// ones) with the heart and count and, on someone else's picture, the reply button; the owner's
// Past pictures (visibility Only me · People I’ve met · Everyone, likes, Delete); "Liked by"; and
// the picture quote above the composer and in chat bubbles. Past pictures keep only their large
// size: small places scale it down on the device (`ProfileImageFill` decodes at the drawn size).
//
// Web counterparts: frontend/src/lib/components/ProfilePictureCarousel.tsx,
// ProfilePictureCarousel.css, PictureLikes.tsx, the composer's picture quote
// (frontend/src/lib/components/MessageComposer.tsx) and MessageBubble.tsx (`picture_reply`).
import SwiftUI
import SocialHubKit

// MARK: Someone else's pictures (the read-only viewer)

/// The picture the profile shows (the viewer's first page before and while the list loads).
struct ShownProfilePicture: View {
    @Environment(AppModel.self) private var model
    let path: String
    var personId: String?
    var contentMode: ContentMode = .fill

    var body: some View {
        if ProfileImageStore.isPath(path), let personId {
            SizedProfileImageFill(live: model.guest.live, person: personId, shown: path, size: .large, contentMode: contentMode)
        } else if let url = URL(string: path), url.scheme == "https" || url.scheme == "http" {
            AsyncImage(url: url) { phase in
                if let image = phase.image { image.resizable().aspectRatio(contentMode: contentMode) }
                else { ProgressView() }
            }
        } else {
            WebPhoto(path: path, contentMode: contentMode)
        }
    }
}

/// A picture by its image path: a stored or fixture picture, or a demo past picture generated in
/// code ("generated-avatar:<seed>", the same pattern as the web's generated SVG).
struct PictureImageFill: View {
    let path: String
    var contentMode: ContentMode = .fill

    var body: some View {
        if let seed = DemoProfilePictures.generatedSeed(path) {
            GeneratedAvatarFill(personId: seed).aspectRatio(1, contentMode: contentMode)
        } else if ProfileImageStore.isPath(path) {
            ProfileImageFill(path: path, contentMode: contentMode)
        } else {
            WebPhoto(path: path, contentMode: contentMode)
        }
    }
}

/// A person's pictures in the full-screen viewer: the ones this viewer may see, swiped sideways
/// (also ‹ ›), the heart with the count and the reply button (what Message does, with the
/// picture quoted above the composer). Your own (the demo's read-only viewer, like the web): the
/// count opens "Liked by", and past pictures get who sees them and Delete.
struct ProfilePictureCarouselView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.reducedMotion) private var reduced
    let person: Person
    /// The picture the profile shows (the first page).
    let shown: String

    @State private var carousel = ProfilePictureCarousel(pictures: [])
    @State private var images: [String: String] = [:]
    @State private var busy: Set<String> = []
    @State private var likedBy: [ProfilePictureLike]?
    @State private var likedByOpen = false

    private var own: Bool { person.id == model.state.me.id }

    /// The core's person: "me" for yourself, else the account id.
    private var account: String? { own ? "me" : model.profileAccountId(person.id) }

    private var canLike: Bool {
        if let live = model.guest.live { return ProfilePictureCarousel.canLike(own: own, signedIn: live.isSignedIn) }
        return ProfilePictureCarousel.canLike(own: own, signedIn: !model.guest.active)
    }

    /// The first page while it is the current picture the profile shows: drawn from `shown`.
    private var showsShown: Bool { carousel.current == nil || (carousel.index == 0 && carousel.current?.current == true) }

    var body: some View {
        FullscreenProfilePicture { expanded in
            let mode: ContentMode = expanded ? .fit : .fill
            Group {
                if showsShown {
                    ShownProfilePicture(path: shown, personId: person.id, contentMode: mode)
                } else if let id = carousel.current?.id, let path = images[id] {
                    PictureImageFill(path: path, contentMode: mode)
                } else {
                    ProgressView().tint(.white)
                }
            }
            .accessibilityLabel(ProfilePictureCopy.profilePicture)
            .accessibilityAddTraits(.isImage)
        }
        // A new page per picture (zoom starts over); the first stays while the list arrives.
        .id(carousel.index)
        .simultaneousGesture(PictureSwipe.gesture { step($0) })
        .overlay(alignment: .bottom) {
            if let picture = carousel.current {
                ProfilePictureControls {
                    PictureStepper(carousel: carousel, step: step)
                    HStack(spacing: 14) {
                        if own {
                            PictureLikesCount(likes: picture.likes) { openLikes(picture) }
                        } else {
                            PictureHeartButton(liked: picture.liked, likes: picture.likes, enabled: canLike) { toggleLike(picture) }
                        }
                        if model.canMessage(person) {
                            PictureReplyButton { model.replyToPicture(person, picture: picture.id, reduced: reduced) }
                        }
                    }
                    if own, picture.past {
                        VisibilityChoice(selected: picture.visibility ?? .owner, disabled: busy.contains(picture.id)) {
                            setVisibility(picture, $0)
                        }
                        PictureDeleteButton(disabled: busy.contains(picture.id)) { delete(picture) }
                    }
                }
            }
        }
        .overlay {
            if likedByOpen {
                PictureLikedByPanel(likes: likedBy) { likedByOpen = false }
                    .transition(.opacity)
            }
        }
        .onKeyPress(.leftArrow) { step(-1); return .handled }
        .onKeyPress(.rightArrow) { step(1); return .handled }
        .task(id: person.id) { await load() }
        .task(id: carousel.current?.id) { await loadImage() }
    }

    private func step(_ by: Int) {
        guard by < 0 ? carousel.hasPrevious : carousel.hasNext else { return }
        Haptics.tap()
        animate(reduced, Motion.small(reduced:)) {
            if by < 0 { carousel.previous() } else { carousel.next() }
        }
    }

    private func load() async {
        if let live = model.guest.live {
            guard let account, let list = try? await live.profilePictures(of: account) else { return }
            carousel.replace(list)
        } else if !model.isFiller(person: person) {
            carousel = ProfilePictureCarousel(pictures: model.demoPictures(person))
        }
    }

    /// A page other than the shown one: its image (a past picture: its large size; the demo's
    /// are generated in code).
    private func loadImage() async {
        guard !showsShown, let id = carousel.current?.id, images[id] == nil else { return }
        guard let live = model.guest.live else {
            images[id] = model.demoPictureImage(person, id: id)
            return
        }
        guard let account, let path = await live.profilePictureImage(person: account, id: id) else { return }
        images[id] = path
    }

    private func toggleLike(_ picture: ProfilePicture) {
        let liked = !picture.liked
        if liked, model.refusedInLockdown(.picture, again: { toggleLike(picture) }) { return }
        if liked { Haptics.like() } else { Haptics.tap() }
        carousel.setLiked(picture.id, liked)
        guard let live = model.guest.live else {
            model.demoProfilePictures.like(picture.id, liked)
            return
        }
        Task { @MainActor in
            do {
                let count = try await live.likeProfilePicture(picture.id, liked: liked)
                if let count { carousel.setLiked(picture.id, liked, likes: count) }
            } catch {
                carousel.setLiked(picture.id, !liked)
                model.notify(CoreErrors.message(error))
            }
        }
    }

    /// Your count opens "Liked by".
    private func openLikes(_ picture: ProfilePicture) {
        Haptics.tap()
        likedBy = nil
        withAnimation(Motion.fade) { likedByOpen = true }
        guard let live = model.guest.live else {
            likedBy = model.demoPictureLikers(picture.id)
            return
        }
        Task { @MainActor in likedBy = (try? await live.profilePictureLikes(picture.id)) ?? [] }
    }

    private func setVisibility(_ picture: ProfilePicture, _ visibility: ProfilePictureVisibility) {
        let before = picture.visibility ?? .owner
        guard before != visibility, !busy.contains(picture.id) else { return }
        Haptics.tap()
        carousel.setVisibility(picture.id, visibility)
        guard let live = model.guest.live else {
            model.demoProfilePictures.setVisibility(picture.id, visibility)
            return
        }
        busy.insert(picture.id)
        Task { @MainActor in
            do {
                try await live.setProfilePictureVisibility(picture.id, visibility)
            } catch {
                carousel.setVisibility(picture.id, before)
                model.notify(CoreErrors.message(error, fallback: ProfilePictureCopy.changeFailed))
            }
            busy.remove(picture.id)
        }
    }

    private func delete(_ picture: ProfilePicture) {
        guard !busy.contains(picture.id) else { return }
        Haptics.tap()
        guard let live = model.guest.live else {
            model.demoProfilePictures.remove(picture.id)
            deleted(picture)
            return
        }
        busy.insert(picture.id)
        Task { @MainActor in
            do {
                try await live.deleteProfilePicture(picture.id)
                deleted(picture)
            } catch {
                model.notify(CoreErrors.message(error, fallback: ProfilePictureCopy.changeFailed))
            }
            busy.remove(picture.id)
        }
    }

    private func deleted(_ picture: ProfilePicture) {
        animate(reduced, Motion.small(reduced:)) { carousel.remove(picture.id) }
        images[picture.id] = nil
        model.notify(ProfilePictureCopy.deleted)
        AccessibilityNotification.Announcement(ProfilePictureCopy.deleted).post()
    }
}

// MARK: Own past pictures (the own picture sheet's Past tab)

/// The owner's past pictures, swiped sideways: each with its visibility (Only me · People I’ve
/// met · Everyone), its likes ("Liked by") and Delete (one tap, a short "Deleted" note).
struct OwnPastPicturesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.reducedMotion) private var reduced
    let live: LiveSession
    @Binding var carousel: ProfilePictureCarousel
    /// The tabs above (Private · Public · Past (n)).
    let tabs: AnyView
    let openLikes: (ProfilePicture) -> Void

    @State private var images: [String: String] = [:]
    @State private var revealing: Set<String> = []
    @State private var busy: Set<String> = []

    var body: some View {
        FullscreenProfilePicture(hasPicture: carousel.current != nil) { expanded in
            Group {
                if let id = carousel.current?.id, let path = images[id] {
                    ProfileImageFill(path: path, contentMode: expanded ? .fit : .fill)
                        .opacity(revealing.contains(id) ? 0.55 : 1)
                } else if carousel.current != nil {
                    ProgressView().tint(.white)
                } else {
                    Text(ProfilePictureCopy.noPast).font(.lexend(15, .medium)).foregroundStyle(.white)
                }
            }
            .accessibilityLabel(carousel.current == nil ? ProfilePictureCopy.noPast : ProfilePictureCopy.pastPicture)
            .accessibilityAddTraits(.isImage)
        }
        .id(carousel.current?.id ?? "none")
        .simultaneousGesture(PictureSwipe.gesture { step($0) })
        .overlay(alignment: .top) { ProfilePictureControls(top: true) { tabs } }
        .overlay(alignment: .bottom) {
            if let picture = carousel.current {
                ProfilePictureControls {
                    PictureStepper(carousel: carousel, step: step)
                    VisibilityChoice(selected: picture.visibility ?? .owner, disabled: busy.contains(picture.id)) {
                        setVisibility(picture, $0)
                    }
                    if revealing.contains(picture.id) {
                        Text(ProfilePictureCopy.revealing).font(.lexend(13.1, .medium))
                            .accessibilityIdentifier("picture-revealing")
                            .onAppear { AccessibilityNotification.Announcement(ProfilePictureCopy.revealing).post() }
                    }
                    HStack(spacing: 14) {
                        PictureLikesCount(likes: picture.likes) { openLikes(picture) }
                        PictureDeleteButton(disabled: busy.contains(picture.id)) { delete(picture) }
                    }
                }
            }
        }
        .onKeyPress(.leftArrow) { step(-1); return .handled }
        .onKeyPress(.rightArrow) { step(1); return .handled }
        .task(id: carousel.current?.id) { await loadImage() }
    }

    private func step(_ by: Int) {
        guard by < 0 ? carousel.hasPrevious : carousel.hasNext else { return }
        Haptics.tap()
        animate(reduced, Motion.small(reduced:)) {
            if by < 0 { carousel.previous() } else { carousel.next() }
        }
    }

    private func loadImage() async {
        guard let id = carousel.current?.id, images[id] == nil,
              let path = await live.profilePictureImage(person: "me", id: id) else { return }
        images[id] = path
    }

    private func setVisibility(_ picture: ProfilePicture, _ visibility: ProfilePictureVisibility) {
        let before = picture.visibility ?? .owner
        guard before != visibility, !busy.contains(picture.id) else { return }
        Haptics.tap()
        let reveal = visibility == .everyone && picture.encrypted
        carousel.setVisibility(picture.id, visibility)
        busy.insert(picture.id)
        if reveal { revealing.insert(picture.id) }
        Task { @MainActor in
            do {
                try await live.setProfilePictureVisibility(picture.id, visibility)
            } catch {
                carousel.setVisibility(picture.id, before)
                if reveal, let index = carousel.pictures.firstIndex(where: { $0.id == picture.id }) {
                    var restored = carousel.pictures
                    restored[index].encrypted = true
                    carousel.replace(restored)
                }
                model.notify(CoreErrors.message(error, fallback: ProfilePictureCopy.changeFailed))
            }
            busy.remove(picture.id)
            revealing.remove(picture.id)
        }
    }

    private func delete(_ picture: ProfilePicture) {
        guard !busy.contains(picture.id) else { return }
        Haptics.tap()
        busy.insert(picture.id)
        Task { @MainActor in
            do {
                try await live.deleteProfilePicture(picture.id)
                animate(reduced, Motion.small(reduced:)) { carousel.remove(picture.id) }
                images[picture.id] = nil
                model.notify(ProfilePictureCopy.deleted)
                AccessibilityNotification.Announcement(ProfilePictureCopy.deleted).post()
            } catch {
                model.notify(CoreErrors.message(error, fallback: ProfilePictureCopy.changeFailed))
            }
            busy.remove(picture.id)
        }
    }
}

// MARK: Parts

/// Sideways swipes (40pt, clearly horizontal): -1 previous, 1 next.
enum PictureSwipe {
    static func gesture(_ step: @escaping (Int) -> Void) -> some Gesture {
        DragGesture(minimumDistance: 40).onEnded { drag in
            guard abs(drag.translation.width) > abs(drag.translation.height) * 1.5 else { return }
            step(drag.translation.width < 0 ? 1 : -1)
        }
    }
}

/// ‹ "2 of 5" / "From March 2026" › (nothing for a single picture without a date).
struct PictureStepper: View {
    let carousel: ProfilePictureCarousel
    let step: (Int) -> Void

    var body: some View {
        let from = carousel.fromLabel()
        if carousel.count > 1 || from != nil {
            HStack(spacing: 12) {
                arrow(previous: true).opacity(carousel.hasPrevious ? 1 : 0.3).disabled(!carousel.hasPrevious)
                VStack(spacing: 2) {
                    if !carousel.position.isEmpty {
                        Text(carousel.position).font(.lexend(14, .semibold)).accessibilityIdentifier("picture-position")
                    }
                    if let from {
                        Text(from).font(.lexend(13.1)).opacity(0.85).accessibilityIdentifier("picture-from")
                    }
                }
                .frame(minWidth: 120)
                .accessibilityElement(children: .combine)
                arrow(previous: false).opacity(carousel.hasNext ? 1 : 0.3).disabled(!carousel.hasNext)
            }
        }
    }

    private func arrow(previous: Bool) -> some View {
        Button { step(previous ? -1 : 1) } label: {
            IconView(.back, width: 10, height: 18)
                .rotationEffect(.degrees(previous ? 0 : 180))
                .frame(width: 44, height: 44)
                .background(Circle().fill(Color.white.opacity(0.14)))
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(previous ? ProfilePictureCopy.previous : ProfilePictureCopy.next)
        .accessibilityIdentifier(previous ? "picture-previous" : "picture-next")
    }
}

/// The heart and the count under a picture (white on the dark viewer; filled red when liked).
struct PictureHeartButton: View {
    @Environment(\.reducedMotion) private var reduced
    let liked: Bool
    let likes: Int
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                ZStack {
                    PostHeartShape().fill(liked ? PostLikeButton.red : Color.clear)
                    PostHeartShape().stroke(liked ? PostLikeButton.red : Color.white, lineWidth: 2)
                }
                .frame(width: 24, height: 22)
                .scaleEffect(liked && !reduced ? 1.06 : 1)
                .animation(reduced ? nil : .easeInOut(duration: 0.16), value: liked)
                Text("\(likes)").font(.lexend(14.4, .medium)).monospacedDigit()
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(Capsule().fill(Color.white.opacity(liked ? 0.2 : 0.12)))
        }
        .buttonStyle(.pressableFlat)
        .disabled(!enabled)
        .accessibilityLabel(liked ? ProfilePictureCopy.unlike : ProfilePictureCopy.like)
        .accessibilityValue(ProfilePictureCopy.likes(likes))
        .accessibilityAddTraits(liked ? .isSelected : [])
        .accessibilityIdentifier("picture-like")
    }
}

/// The owner's count (no heart to press: you can't like your own picture); opens "Liked by".
struct PictureLikesCount: View {
    let likes: Int
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 6) {
                PostHeartShape().stroke(Color.white, lineWidth: 2).frame(width: 22, height: 20)
                Text(ProfilePictureCopy.likes(likes)).font(.lexend(14.4, .medium))
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(Capsule().fill(Color.white.opacity(0.12)))
        }
        .buttonStyle(.pressableFlat)
        // Nothing to list without likes (web: disabled).
        .disabled(likes == 0)
        .accessibilityLabel(ProfilePictureCopy.showLikers(likes))
        .accessibilityIdentifier("picture-likes")
    }
}

/// Delete on your own past picture (one tap, no confirm; a short "Deleted." note).
struct PictureDeleteButton: View {
    var disabled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(ProfilePictureCopy.deleteTitle)
                .font(.lexend(14.4, .medium))
                .foregroundStyle(.white)
                .padding(.horizontal, 19)
                .frame(minHeight: 44)
                .background(Capsule().fill(Color.hex(0xb3261e)))
        }
        .buttonStyle(.pressable)
        .disabled(disabled)
        .accessibilityLabel(ProfilePictureCopy.delete)
        .accessibilityIdentifier("picture-delete")
    }
}

/// The reply (speech bubble) button under someone else's picture.
struct PictureReplyButton: View {
    let action: () -> Void

    var body: some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            // Icon and word, like the web's Reply button.
            HStack(spacing: 6) {
                IconView(.comment, size: 22)
                Text(ProfilePictureCopy.replyTitle).font(.lexend(14.4, .medium))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(ProfilePictureCopy.reply)
        .accessibilityIdentifier("picture-reply")
    }
}

/// Only me · People I’ve met · Everyone (one choice; custom segmented pills).
struct VisibilityChoice: View {
    let selected: ProfilePictureVisibility
    var disabled = false
    let choose: (ProfilePictureVisibility) -> Void

    var body: some View {
        HStack(spacing: 4) {
            ForEach(ProfilePictureVisibility.allCases, id: \.self) { visibility in
                let on = visibility == selected
                Button { choose(visibility) } label: {
                    Text(visibility.label)
                        .font(.lexend(13.1, on ? .semibold : .medium))
                        .foregroundStyle(on ? Color.black : Color.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 36)
                        .background(Capsule().fill(on ? Color.white : Color.clear))
                }
                .buttonStyle(.pressableFlat)
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier("picture-visibility-\(visibility.rawValue)")
            }
        }
        .padding(4)
        .background(Capsule().fill(Color.white.opacity(0.14)))
        .disabled(disabled)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(ProfilePictureCopy.visibilityLabel)
        .accessibilityIdentifier("picture-visibility")
    }
}

/// "Liked by" (owner only): who liked the picture, newest first.
struct PictureLikedByPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    /// nil while loading.
    let likes: [ProfilePictureLike]?
    let close: () -> Void

    var body: some View {
        ZStack {
            OverlayBackdrop(tint: Color.black.opacity(0.45), close: close)
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(ProfilePictureCopy.likedBy).font(.lexend(18.4, .bold)).accessibilityAddTraits(.isHeader)
                    Spacer()
                    ProfileButton(title: ProfilePictureCopy.close, kind: .outline, identifier: "picture-liked-by-close", action: close)
                }
                if let likes {
                    if likes.isEmpty {
                        Text(ProfilePictureCopy.noLikes).font(.lexend(14)).foregroundStyle(theme.muted)
                    } else {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 10) {
                                ForEach(likes) { like in
                                    let person = model.person(LiveMirror.personPrefix + like.accountId) ?? model.person(like.accountId)
                                    HStack(spacing: 10) {
                                        Avatar(path: person?.avatar, size: 32, id: person?.id, name: person?.name)
                                        Text(person?.name ?? "@\(like.username)").font(.lexend(14.4, .medium))
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(maxHeight: 320)
                    }
                } else {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
            .foregroundStyle(theme.ink)
            .padding(18)
            .frame(maxWidth: 360)
            .background(RoundedRectangle(cornerRadius: 23, style: .continuous).fill(theme.page))
            .padding(24)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
            .accessibilityIdentifier("picture-liked-by")
        }
        .onKeyPress(.escape) { close(); return .handled }
    }
}

// MARK: Replies in chats

/// A reply's picture quote: above the composer ("Replying to Ana’s profile picture", `draftName`)
/// and in the bubble ("Replied to your profile picture" for the owner). The picture is the one
/// the viewer may see now, scaled down; else "Profile picture no longer available".
struct PictureReplyQuote: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let reply: PictureReply
    var draftName: String? = nil

    @State private var path: String?
    @State private var loaded = false

    private var title: String {
        if let draftName { return ProfilePictureCopy.replying(to: draftName) }
        if model.ownsPicture(reply) { return ProfilePictureCopy.repliedToYours }
        let name = model.pictureOwner(reply).map { ProfileInfo.firstName($0.name) } ?? ProfilePictureCopy.someone
        return ProfilePictureCopy.replied(to: name)
    }

    var body: some View {
        HStack(spacing: 8) {
            Group {
                if let path {
                    PictureImageFill(path: path)
                } else {
                    theme.surface
                }
            }
            .frame(width: 34, height: 34)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .opacity(loaded && path == nil ? 0 : 1)
            .frame(width: loaded && path == nil ? 0 : 34)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.lexend(12, .bold)).lineLimit(2)
                if loaded && path == nil {
                    Text(ProfilePictureCopy.unavailable).font(.lexend(12)).foregroundStyle(theme.muted).lineLimit(2)
                        .accessibilityIdentifier("picture-reply-unavailable")
                }
            }
        }
        .foregroundStyle(theme.ink)
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 8).fill(theme.surfaceStrong))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(draftName == nil ? "picture-reply-quote" : "picture-reply-preview")
        .task(id: reply) {
            path = await model.pictureReplyImage(reply)
            loaded = true
        }
    }
}
