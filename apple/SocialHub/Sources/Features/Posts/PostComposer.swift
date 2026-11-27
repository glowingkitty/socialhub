// Shared composer for Posts and the own-profile Posts tab. On the live core (signed in) the
// attachments and the post go through the core, "Everyone" posts are public and checked against
// the Community Guidelines first, and the toast tells whether the post was shared, blocked or
// is waiting for review.
// Web counterparts: frontend/src/lib/components/PostComposer.tsx and PostComposer.css.
import SwiftUI
import AVFoundation
import PhotosUI
import UniformTypeIdentifiers
import CoreLocation
import SocialHubKit

/// Dimmed + blurred backdrop with a centred 25pt card (web `.modal-backdrop` / `.modal`).
struct PostsDialog<Content: View>: View {
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    var label: String
    var closeLabel: String
    var identifier: String
    var padding: CGFloat = 30
    let close: () -> Void
    @ViewBuilder var content: () -> Content
    @State private var shown = false

    var body: some View {
        ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)
                .overlay(Color.hex(0x17231f, alpha: 0x66))
                .ignoresSafeArea()
                .onTapGesture(perform: dismiss)
                .accessibilityHidden(true)
            ViewThatFits(in: .vertical) {
                card
                ScrollViewReader { reader in
                    ScrollView { card }
                        .environment(\.centerPostPanel, { id in
                            withAnimation(reduced ? nil : .easeInOut(duration: 0.3)) { reader.scrollTo(id, anchor: .center) }
                        })
                        .scrollIndicators(.hidden)
                }
            }
            .frame(maxWidth: 520)
            .background(theme.page)
            .clipShape(RoundedRectangle(cornerRadius: 25, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 25, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
            .overlay(alignment: .topTrailing) {
                Button(action: dismiss) {
                    Text("×")
                        .font(.lexend(20.8))
                        .foregroundStyle(theme.ink)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(theme.surfaceSoft))
                }
                .buttonStyle(.pressable)
                .padding(.trailing, 13).padding(.top, 10)
                .accessibilityLabel(closeLabel)
                .accessibilityIdentifier("\(identifier)-close")
            }
            .shadow(color: Color.black.opacity(0.2), radius: 40, x: 0, y: 25)
            .padding(18)
            .scaleEffect(shown || reduced ? 1 : 0.96)
            .opacity(shown ? 1 : 0)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(label)
            .accessibilityIdentifier(identifier)
            .accessibilityAddTraits(.isModal)
        }
        .presentationBackground(.clear)
        .modifier(PostActionsHost())
        .onAppear { withAnimation(Motion.small(reduced: reduced)) { shown = true } }
    }

    private var card: some View {
        content()
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func dismiss() {
        withAnimation(Motion.small(reduced: reduced)) { shown = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + (reduced ? 0.05 : 0.2)) { close() }
    }
}

struct PostComposer: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    var focusRequest = 0
    var onPublished: (Bool) -> Void = { _ in }

    @State private var text = ""
    @State private var audience = "met"
    @State private var choice: PostLocationChoice = .none
    @State private var exactSpot: GeoPoint?
    @State private var locationTask: Task<Void, Never>?
    @State private var locating = false
    @State private var media: [DraftPostAttachment] = []
    @State private var picker: Picker?
    @State private var choosePhotos = false
    @State private var items: [PhotosPickerItem] = []
    @State private var progress = ""
    @State private var error = ""
    @State private var publishing = false
    @FocusState private var textFocused: Bool

    private enum Picker { case audience, location, camera }
    private var hasText: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var working: Bool { publishing || !progress.isEmpty }
    private var canPost: Bool { (hasText || !media.isEmpty) && !working && !locating }
    private var expanded: Bool { textFocused || !text.isEmpty || !media.isEmpty }
    private var audienceLabel: String { audience == "close" ? "Close friends" : audience == "public" ? "Everyone" : "Met" }
    private var location: PostLocation? { PostLocations.location(choice, me: model.state.me, exact: exactSpot, grouper: model.grouper) }
    private var city: PostLocationOption? { PostLocations.city(for: model.state.me, grouper: model.grouper) }
    private var country: PostLocationOption? { PostLocations.country(for: model.state.me) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            textArea
            if !media.isEmpty { previews.transition(.opacity) }
            toolRow
            if picker == .camera {
                PostCamera(onPhoto: { data in
                    picker = nil
                    prepareCameraPhoto(data)
                }, onClose: { picker = nil })
            }
            if picker == .audience {
                HStack(spacing: 6) {
                    pickAudience("met", label: "Met")
                    pickAudience("close", label: "Close friends")
                    // Public posts exist on the live core only (web `REAL_BACKEND`).
                    if DataMode.live { pickAudience("public", label: "Everyone") }
                }
                .accessibilityLabel("Choose audience")
            }
            if picker == .location {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) { locationOptions }
                    VStack(alignment: .leading, spacing: 6) { locationOptions }
                }
                .accessibilityLabel("Choose location")
            }
            if let location {
                Button { selectLocation(.none) } label: {
                    chip(icon: nil, title: location.label + "  ×", active: true)
                }
                .buttonStyle(.pressable)
                .accessibilityLabel("Remove location \(location.label)")
            }
            if audience == "public" && expanded {
                publicNote
            }
            if !progress.isEmpty || locating {
                Text(locating ? "Finding your location…" : progress)
                    .font(.lexend(14)).foregroundStyle(theme.muted)
                    .accessibilityIdentifier("post-preparing")
            }
            if !error.isEmpty {
                Text(error).font(.lexend(14)).foregroundStyle(theme.accent)
                    .accessibilityIdentifier("post-compose-error")
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 23).fill(theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 23).strokeBorder(theme.line, lineWidth: 1))
        .shadow(color: theme.shadow, radius: 6, x: 0, y: 3)
        .animation(reduced ? nil : .easeInOut(duration: 0.2), value: expanded)
        .animation(reduced ? nil : .easeInOut(duration: 0.2), value: media.count)
        .photosPicker(isPresented: $choosePhotos, selection: $items, maxSelectionCount: PostMediaPreparation.imageLimit,
                      selectionBehavior: .ordered, matching: .any(of: [.images, .videos]), preferredItemEncoding: .current)
        .onChange(of: items) { _, selection in
            guard !selection.isEmpty else { return }
            items = []
            attach(selection)
        }
        .onChange(of: focusRequest, initial: true) { _, request in
            if request > 0 { textFocused = true }
        }
        .onKeyPress(.escape) {
            guard picker != nil else { return .ignored }
            picker = nil
            return .handled
        }
        .onDisappear { locationTask?.cancel() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Create a post")
        .accessibilityIdentifier("post-composer")
        .holdsShellControls(when: textFocused || picker != nil || choosePhotos)
    }

    /// "Public posts are checked against the Community Guidelines before others can see them."
    private var publicNote: some View {
        var text = AttributedString(PublicPostNote.before + " ")
        text.append(LegalLinkRun.make(.guidelines))
        text.append(AttributedString(" " + PublicPostNote.after))
        return Text(text)
            .font(.lexend(14))
            .foregroundStyle(theme.ink)
            .tint(theme.ink)
            .fixedSize(horizontal: false, vertical: true)
            .environment(\.openURL, LegalLinkRun.action(model))
            .accessibilityIdentifier("post-public-note")
    }

    private var textArea: some View {
        TextField("", text: $text, prompt: Text("What’s on your mind?").foregroundStyle(theme.muted), axis: .vertical)
            .font(.lexend(16))
            .foregroundStyle(theme.ink)
            .lineLimit(1...6)
            .focused($textFocused)
            .padding(12)
            .frame(minHeight: expanded ? 88 : 44, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 12).fill(theme.page))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme.line, lineWidth: 1))
            .accessibilityLabel("Your post")
            .accessibilityIdentifier("post-text-input")
            .onChange(of: text) { _, value in
                if value.count > 5000 { text = String(value.prefix(5000)) }
            }
    }

    private var toolRow: some View {
        HStack(spacing: 6) {
            Button(action: pickMedia) {
                chip(icon: "paperclip", active: !media.isEmpty)
            }
            .buttonStyle(.pressable)
            .disabled(working)
            .accessibilityLabel("Add photos or a video")
            .accessibilityIdentifier("post-add-media")
            if AVCaptureDevice.default(for: .video) != nil {
                Button { toggle(.camera) } label: { chip(icon: "camera.fill", active: picker == .camera) }
                    .buttonStyle(.pressable)
                    .disabled(working)
                    .accessibilityLabel("Take a photo")
                    .accessibilityIdentifier("post-camera")
            }
            Button { toggle(.location) } label: { chip(icon: "mappin.circle.fill", active: picker == .location || location != nil) }
                .buttonStyle(.pressable)
                .accessibilityLabel("Add location")
                .accessibilityIdentifier("post-location")
            Button { toggle(.audience) } label: {
                chip(icon: audience == "close" ? "heart.fill" : "person.2.fill", title: audienceLabel,
                     active: picker == .audience || audience == "close")
            }
            .buttonStyle(.pressable)
            .accessibilityLabel("Audience: \(audienceLabel)")
            .accessibilityIdentifier("post-audience")
            Spacer(minLength: 0)
            Button(action: publish) {
                Text(publishing ? "Posting…" : "Post")
                    .font(.lexend(14, .medium))
                    .foregroundStyle(canPost ? theme.inverse : theme.disabledInk)
                    .padding(.horizontal, 9)
                    .frame(minWidth: 44, minHeight: 44)
                    .background(Capsule().fill(canPost ? theme.accent : theme.surfaceSoft))
                    .shadow(color: theme.shadow, radius: 4, x: 0, y: 3)
            }
            .buttonStyle(.pressable)
            .disabled(!canPost)
            .accessibilityIdentifier("share-post")
        }
    }

    private func chip(icon: String?, title: String? = nil, active: Bool = false) -> some View {
        HStack(spacing: 6) {
            if let icon { Image(systemName: icon).font(.system(size: 18, weight: .medium)) }
            if let title { Text(title).font(.lexend(13)).lineLimit(1) }
        }
        .foregroundStyle(active ? theme.accent : theme.ink)
        .padding(.horizontal, 9)
        .frame(minWidth: 44, minHeight: 44)
        .background(Capsule().fill(theme.surfaceSoft))
        .shadow(color: theme.shadow, radius: 4, x: 0, y: 3)
        .contentShape(Capsule())
    }

    private var previews: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 88, maximum: 88), spacing: 8, alignment: .leading)],
                  alignment: .leading, spacing: 8) {
            ForEach(media) { item in
                ZStack(alignment: .topTrailing) {
                    if let image = PlatformImage.image(item.thumbnail) {
                        image.resizable().scaledToFill().frame(width: 88, height: 88)
                            .clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .accessibilityLabel(item.media.isVideo ? "Video preview" : "Photo preview")
                            .accessibilityIdentifier("post-media-preview")
                    }
                    Button {
                        media.removeAll { $0.id == item.id }
                        error = ""
                    } label: {
                        Image(systemName: "xmark").font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .background(.black.opacity(0.72), in: Circle())
                    }
                    .buttonStyle(.pressable)
                    .disabled(working)
                    .accessibilityLabel(item.media.isVideo ? "Remove video" : "Remove photo")
                }
                .frame(width: 88, height: 88)
                .overlay(alignment: .bottomLeading) {
                    if let duration = item.media.duration {
                        PostMediaBadge(title: PostMediaPreparation.durationLabel(duration)).padding(4)
                    }
                }
            }
        }
    }

    private func toggle(_ next: Picker) {
        picker = picker == next ? nil : next
    }

    private func pickAudience(_ value: String, label: String) -> some View {
        Button {
            audience = value
            picker = nil
        } label: { chip(icon: nil, title: label, active: audience == value) }
        .buttonStyle(.pressable)
        .accessibilityAddTraits(audience == value ? .isSelected : [])
    }

    @ViewBuilder private var locationOptions: some View {
        locationOption(.city, label: city.map { "City · \($0.label)" } ?? "City", available: city != nil)
        locationOption(.country, label: country.map { "Country · \($0.label)" } ?? "Country", available: country != nil)
        locationOption(.exact, label: "Use my current location")
    }

    private func locationOption(_ value: PostLocationChoice, label: String, available: Bool = true) -> some View {
        Button { selectLocation(value) } label: { chip(icon: nil, title: label, active: choice == value) }
            .buttonStyle(.pressable)
            .disabled(!available)
            .accessibilityIdentifier("location-\(value.rawValue)")
    }

    private func selectLocation(_ value: PostLocationChoice) {
        locationTask?.cancel()
        picker = nil
        choice = value
        exactSpot = nil
        locating = value == .exact
        guard locating else { return }
        locationTask = Task { @MainActor in
            let result = await PostCurrentSpot.find()
            guard !Task.isCancelled else { return }
            locating = false
            if case .found(let point) = result { exactSpot = point }
            else {
                choice = .none
                error = "Your location is unavailable. You can choose a city or country instead."
            }
        }
    }

    private func pickMedia() {
        picker = nil
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-SHUITest"), args.contains("-SHTestPostPhoto") {
            do {
                try allowAttachment(isVideo: false)
                media.append(try PostMediaPreparation.testPhoto())
            } catch { self.error = error.localizedDescription }
        } else if args.contains("-SHUITest"), args.contains("-SHTestPostVideo") {
            progress = "Preparing video…"
            error = ""
            Task { @MainActor in
                defer { progress = "" }
                do {
                    try allowAttachment(isVideo: true)
                    media.append(try await PostMediaPreparation.testVideo())
                } catch { self.error = error.localizedDescription }
            }
        } else {
            choosePhotos = true
        }
    }

    private func allowAttachment(isVideo: Bool) throws {
        guard !media.contains(where: { $0.media.isVideo }),
              media.count < PostMediaPreparation.imageLimit, !isVideo || media.isEmpty else {
            throw PostMediaError.selection
        }
    }

    private func attach(_ selection: [PhotosPickerItem]) {
        guard !working, !selection.isEmpty else { return }
        error = ""
        progress = "Preparing media…"
        Task { @MainActor in
            defer { progress = "" }
            for (index, item) in selection.enumerated() {
                progress = "Preparing \(index + 1) of \(selection.count)…"
                let kind = item.supportedContentTypes
                let isVideo = !kind.contains { $0.conforms(to: .image) } && kind.contains { $0.conforms(to: .movie) }
                do {
                    try allowAttachment(isVideo: isVideo)
                    if isVideo {
                        guard let file = try await item.loadTransferable(type: PickerPostVideo.self) else {
                            throw PostMediaError.unreadableVideo
                        }
                        defer { try? FileManager.default.removeItem(at: file.url) }
                        media.append(try await PostMediaPreparation.video(file.url))
                    } else {
                        guard let photo = try await item.loadTransferable(type: PickerPostImage.self) else {
                            throw PostMediaError.unreadableImage
                        }
                        let asset = try await Task.detached { try PostMediaPreparation.image(photo.data) }.value
                        media.append(asset)
                    }
                } catch {
                    self.error = (error as? PostMediaError)?.localizedDescription
                        ?? (isVideo ? PostMediaError.unreadableVideo.localizedDescription : PostMediaError.unreadableImage.localizedDescription)
                }
            }
        }
    }

    private func prepareCameraPhoto(_ data: Data) {
        guard !working else { return }
        progress = "Preparing photo…"
        error = ""
        Task { @MainActor in
            defer { progress = "" }
            do {
                try allowAttachment(isVideo: false)
                let image = try await Task.detached { try PostMediaPreparation.image(data) }.value
                media.append(image)
            } catch { self.error = error.localizedDescription }
        }
    }

    private func publish() {
        guard canPost else { return }
        if model.guest.active {
            // Posts are shared from an account; the draft stays here meanwhile (web PostComposer).
            error = "Create an account to share posts. Your draft stays here."
            model.guest.signupOpen = true
            return
        }
        if model.livePostsActive {
            publishLive()
            return
        }
        publishing = true
        error = ""
        defer { publishing = false }
        do {
            let post = try model.publishPost(text: text, audience: audience, location: location, media: media)
            textFocused = false
            text = ""
            media = []
            picker = nil
            selectLocation(.none)
            onPublished(!(post.attachments?.isEmpty ?? true))
        } catch {
            let underlying = error as NSError
            self.error = underlying.domain == NSCocoaErrorDomain && underlying.code == CocoaError.fileWriteOutOfSpace.rawValue
                ? "This device is out of demo storage. Remove an attachment or reset demo data and try again."
                : "Couldn’t save this post on this device. Your draft is still here."
        }
    }

    /// Live core: the attachments go up encrypted through the core, then the post (web real.ts).
    private func publishLive() {
        publishing = true
        error = ""
        let draft = (text: text, audience: audience, location: location, media: media)
        Task { @MainActor in
            defer { publishing = false }
            do {
                try await model.publishLivePost(text: draft.text, audience: draft.audience, location: draft.location, media: draft.media)
                textFocused = false
                text = ""
                media = []
                picker = nil
                selectLocation(.none)
                onPublished(!draft.media.isEmpty)
            } catch {
                self.error = "Couldn’t share this post."
            }
        }
    }
}

/// A field-style select: shows the current option with a chevron; a tap lists the options
/// inline below it (one select open at a time).
struct PostSelect: View {
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    let title: String
    let id: String
    @Binding var open: String?
    let value: String
    let options: [(String, String)]
    let choose: (String) -> Void

    private var isOpen: Bool { open == id }
    private var currentLabel: String { options.first { $0.0 == value }?.1 ?? "" }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.lexend(14.4))
                .foregroundStyle(theme.ink)
            Button {
                withAnimation(Motion.small(reduced: reduced)) { open = isOpen ? nil : id }
            } label: {
                HStack {
                    Text(currentLabel)
                        .font(.lexend(16))
                        .foregroundStyle(theme.ink)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.ink)
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                }
                .padding(.horizontal, 16)
                .frame(height: 48)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.page))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(isOpen ? theme.accent : theme.line, lineWidth: 1))
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressableFlat)
            .accessibilityLabel(title)
            .accessibilityValue(currentLabel)
            .accessibilityHint("Shows the choices")
            .accessibilityIdentifier("select-\(id)")
            if isOpen {
                VStack(spacing: 0) {
                    ForEach(options.indices, id: \.self) { index in
                        let option = options[index]
                        Button {
                            choose(option.0)
                            withAnimation(Motion.small(reduced: reduced)) { open = nil }
                        } label: {
                            HStack {
                                Text(option.1)
                                    .font(.lexend(15))
                                    .foregroundStyle(option.0 == value ? theme.accent : theme.ink)
                                Spacer(minLength: 8)
                                if option.0 == value {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundStyle(theme.accent)
                                }
                            }
                            .padding(.horizontal, 16)
                            .frame(minHeight: 44)
                            .background(option.0 == value ? theme.accentSoft : Color.clear)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.pressableFlat)
                        .accessibilityLabel(option.1)
                        .accessibilityAddTraits(option.0 == value ? .isSelected : [])
                        .accessibilityIdentifier("option-\(id)-\(option.1)")
                    }
                }
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.surface))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
                .transition(.opacity)
            }
        }
    }
}

/// One-shot device position for "I'm currently here" (asks for permission when needed).
enum PostCurrentSpot {
    enum Result { case found(GeoPoint), denied, unavailable }

    @MainActor
    static func find() async -> Result {
        let manager = CLLocationManager()
        switch manager.authorizationStatus {
        case .denied, .restricted: return .denied
        case .notDetermined: manager.requestWhenInUseAuthorization()
        default: break
        }
        let search = Task { () -> Result in
            do {
                for try await update in CLLocationUpdate.liveUpdates() {
                    if let location = update.location {
                        return .found(GeoPoint(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude))
                    }
                    if update.authorizationDenied || update.authorizationDeniedGlobally { return .denied }
                }
            } catch {
                return .unavailable
            }
            return .unavailable
        }
        let timeout = Task {
            try? await Task.sleep(nanoseconds: 10_000_000_000)
            search.cancel()
        }
        let result = await search.value
        timeout.cancel()
        withExtendedLifetime(manager) {}
        return result
    }
}
