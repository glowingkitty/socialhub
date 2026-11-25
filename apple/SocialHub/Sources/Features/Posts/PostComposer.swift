// Inline post composer shared by discovery and the own profile: text, audience, location
// precision (city, country, the exact spot from the device, or none), optional example
// media with photo layout, "Share post". Custom controls instead of stock Picker/Menu: the
// selects open an inline option list; the location choice is a radio list.
// Also hosts the shared dialog frame (dimmed, blurred backdrop + card) used for the posts
// opened from the map.
//
// Web counterparts: frontend/src/lib/components/PostComposer.tsx and PostComposer.css,
// PostsPage.css (.eyebrow, .post-location-choice, .selected-photo), frontend/src/lib/Modal.tsx,
// frontend/src/lib/styles.css (.modal, .close, label, input/select/textarea, .button)
import SwiftUI
import AVKit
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
                ScrollView { card }
                    .scrollIndicators(.hidden)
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
    var focusRequest = 0

    @State private var text = ""
    @State private var audience = "met"
    @State private var choice: PostLocationChoice = .city
    @State private var exactSpot: GeoPoint?
    @State private var locating = ""
    @State private var media = ""
    @State private var layout = "landscape"
    @State private var openSelect: String?
    @State private var optionsOpen = false
    @FocusState private var textFocused: Bool

    private var canShare: Bool {
        locating != "finding" && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    private var cityOption: PostLocationOption? { PostLocations.city(for: model.state.me, grouper: model.grouper) }
    private var countryOption: PostLocationOption? { PostLocations.country(for: model.state.me) }

    static let mediaOptions: [(String, String)] = [
        ("", "Text only"),
        ("/images/craft.jpg", "Crafting together"),
        ("/images/garden.jpg", "In the garden"),
        ("/images/art.jpg", "Creative afternoon"),
        ("video", "Studio moment · video"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            textArea
            if optionsOpen {
                optionsButton
                options
                HStack { Spacer(minLength: 0); shareButton }
            } else {
                HStack {
                    optionsButton
                    Spacer(minLength: 0)
                    shareButton
                }
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 23).fill(theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 23).strokeBorder(theme.line, lineWidth: 1))
        .shadow(color: theme.shadow, radius: 6, x: 0, y: 3)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Create a post")
        .accessibilityIdentifier("post-composer")
        .onAppear { if cityOption == nil { choice = .none } }
        .onChange(of: focusRequest, initial: true) { _, request in
            if request > 0 { textFocused = true }
        }
        .holdsShellControls(when: textFocused)
    }

    private var optionsButton: some View {
        Button {
            optionsOpen.toggle()
            if !optionsOpen { openSelect = nil }
        } label: {
            Label("Post options", systemImage: optionsOpen ? "chevron.down" : "chevron.right")
                .font(.lexend(13, .medium))
                .foregroundStyle(theme.ink)
                .frame(minHeight: 44)
        }
        .buttonStyle(.pressableFlat)
        .accessibilityAddTraits(optionsOpen ? .isSelected : [])
        .accessibilityIdentifier("post-options")
    }

    private var shareButton: some View {
        Button(action: share) {
            Text("Share post")
                .font(.lexend(14.4, .medium))
                .foregroundStyle(canShare ? theme.inverse : theme.disabledInk)
                .padding(.horizontal, 13)
                .frame(minHeight: 44)
                .background(Capsule().fill(canShare ? theme.accent : theme.surfaceSoft))
        }
        .buttonStyle(.pressable)
        .disabled(!canShare)
        .accessibilityIdentifier("share-post")
    }

    private var options: some View {
        VStack(alignment: .leading, spacing: 16) {
            PostSelect(title: "Share with", id: "audience", open: $openSelect, value: audience,
                          options: [("met", "People I have met"), ("public", "Everyone")]) { audience = $0 }
            locationChoice
            PostSelect(title: "Example media (optional)", id: "media", open: $openSelect, value: media,
                          options: Self.mediaOptions) { media = $0 }
            if !media.isEmpty && media != "video" {
                PostSelect(title: "Photo layout", id: "layout", open: $openSelect, value: layout,
                              options: [("landscape", "Landscape"), ("portrait", "Portrait")]) { layout = $0 }
            }
            if media == "video", !DemoMediaMode.off,
               let url = PostVideoPlayback.bundledURL("/media/studio-moment.mp4") {
                ComposerVideoPreview(url: url)
                    .frame(height: 140)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .accessibilityLabel("Selected studio video")
            } else if !media.isEmpty {
                WebPhoto(path: media == "video" ? "/images/art.jpg" : media,
                         placeholderKey: media == "video" ? "compose/studio-moment" : "compose/\((media as NSString).lastPathComponent.replacingOccurrences(of: ".jpg", with: ""))",
                         shape: media == "video" || layout == "portrait" ? .portrait : .landscape,
                         video: media == "video")
                    .frame(height: 140)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityLabel(media == "video" ? "Selected studio video" : "Selected example")
            }
        }
    }

    private var textArea: some View {
        TextField("", text: $text, prompt: Text("What’s on your mind?").foregroundStyle(theme.muted), axis: .vertical)
            .font(.lexend(16))
            .foregroundStyle(theme.ink)
            .lineLimit(1...8)
            .focused($textFocused)
            .padding(12)
            .frame(minHeight: 56, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.page))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
            .accessibilityLabel("Your post")
            .accessibilityIdentifier("post-text-input")
            .onChange(of: text) { _, value in
                if value.count > 5000 { text = String(value.prefix(5000)) }
            }
    }

    // MARK: Location

    private var locationChoice: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Location")
                .font(.lexend(14.4))
                .foregroundStyle(theme.ink)
                .padding(.bottom, 4)
                .accessibilityAddTraits(.isHeader)
            radio(.city, label: cityOption.map { "City · \($0.label)" } ?? "City", disabled: cityOption == nil)
            radio(.country, label: countryOption.map { "Country · \($0.label)" } ?? "Country", disabled: countryOption == nil)
            radio(.exact, label: "Specific location · I’m currently here", disabled: false)
            radio(.none, label: "None", disabled: false)
            Text(locationHint)
                .font(.lexend(12))
                .foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("location-hint")
        }
    }

    private var locationHint: String {
        switch locating {
        case "finding": return "Finding where you are…"
        case "denied": return "Location is off, so the city is used instead."
        case "unavailable": return "Your location isn’t available, so the city is used instead."
        default: break
        }
        switch choice {
        case .exact: return "Only people who can see this post see the exact spot."
        case .none: return "No location is saved with this post."
        default: return "Only the centre of the place is saved, never where you are."
        }
    }

    private func radio(_ value: PostLocationChoice, label: String, disabled: Bool) -> some View {
        let selected = choice == value
        return Button {
            choose(value)
        } label: {
            HStack(spacing: 8) {
                ZStack {
                    Circle().strokeBorder(selected ? theme.accent : theme.muted, lineWidth: 1.5)
                    if selected { Circle().fill(theme.accent).padding(3.5) }
                }
                .frame(width: 16, height: 16)
                .padding(2)
                Text(label)
                    .font(.lexend(14.4))
                    .foregroundStyle(theme.ink)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 24)
            .contentShape(Rectangle())
            .opacity(disabled ? 0.45 : 1)
        }
        .buttonStyle(.pressableFlat)
        .disabled(disabled)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("location-\(value.rawValue)")
    }

    /// "I'm currently here" is the only choice that asks for the device position.
    private func choose(_ value: PostLocationChoice) {
        choice = value
        guard value == .exact, exactSpot == nil else { return }
        locating = "finding"
        Task { @MainActor in
            let result = await PostCurrentSpot.find()
            switch result {
            case .found(let point):
                exactSpot = point
                locating = ""
            case .denied:
                locating = "denied"
                if choice == .exact { choice = cityOption == nil ? .none : .city }
            case .unavailable:
                locating = "unavailable"
                if choice == .exact { choice = cityOption == nil ? .none : .city }
            }
        }
    }

    private func share() {
        guard canShare else { return }
        let location = PostLocations.location(choice, me: model.state.me, exact: exactSpot, grouper: model.grouper)
        guard let id = model.publishPost(text: text, audience: audience, location: location, media: media, layout: layout) else { return }
        textFocused = false
        text = ""
        media = ""
        choice = cityOption == nil ? .none : .city
        exactSpot = nil
        locating = ""
        optionsOpen = false
        openSelect = nil
        model.openOwnPost(OwnPostDestination(id: id))
    }
}

private struct ComposerVideoPreview: View {
    let url: URL
    @State private var player: AVPlayer?

    var body: some View {
        VideoPlayer(player: player)
            .task(id: url) {
                guard player == nil else { return }
                let preview = AVPlayer(url: url)
                preview.isMuted = true
                player = preview
            }
            .onDisappear {
                player?.pause()
                player = nil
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
