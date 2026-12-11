// Web counterpart: frontend/src/lib/components/ProfileScreenshotImport.tsx.
import SwiftUI
import UniformTypeIdentifiers
import SocialHubKit

struct ProfileScreenshotImportView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let onboarding: Bool
    let onBack: () -> Void
    let onClose: () -> Void

    @State private var platform: ScreenshotProfilePlatform = .instagram
    @State private var reading: ScreenshotReading?
    @State private var crop: ScreenshotCrop?
    @State private var keepPhoto = false
    @State private var name = ""
    @State private var handle = ""
    @State private var ownerId: String?
    @State private var choosing = false
    @State private var error = ""
    @State private var result: String?
    @State private var working: Task<Void, Never>?
    @State private var saving = false
    @State private var showText = false
    @State private var showCrop = false

    private var account: ParsedContactLink? { platform.profileURL(handle).flatMap(ContactLinks.parse) }

    private var exact: [SavedContact] {
        guard let account else { return [] }
        return model.state.contacts.filter { contact in
            contact.accounts?.contains { ContactLinks.sameAccount(account, $0) } == true
        }
    }

    private var matches: [SavedContact] {
        if !exact.isEmpty { return exact }
        let query = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return [] }
        return model.state.contacts.filter { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare(query) == .orderedSame }
    }

    private var owner: SavedContact? { matches.first { $0.id == ownerId } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .top) {
                    Text(result != nil ? L10n.AddContact.importComplete : reading != nil ? L10n.AddContact.screenshotReview : L10n.AddContact.screenshotImport)
                        .font(.lexend(28, .bold)).accessibilityAddTraits(.isHeader)
                    Spacer()
                    action(result != nil ? L10n.Common.done : onboarding ? L10n.Interests.skipForNow : L10n.Common.close, perform: onClose)
                        .disabled(saving)
                }
                if let result {
                    Text(result).font(.lexend(16, .bold)).padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(theme.surfaceSoft, in: RoundedRectangle(cornerRadius: 16))
                } else {
                    Text(L10n.AddContact.screenshotIntro)
                        .foregroundStyle(theme.muted)
                    HStack {
                        Text(L10n.AddContact.screenshotApp).font(.lexend(14))
                        ForEach(ScreenshotProfilePlatform.allCases) { option in
                            action(option.rawValue, primary: platform == option) {
                                platform = option
                                ownerId = nil
                            }
                            .accessibilityAddTraits(platform == option ? .isSelected : [])
                        }
                    }
                    action(reading == nil ? L10n.AddContact.screenshotChoose : L10n.AddContact.screenshotChooseAnother, primary: true) { choosing = true }
                        .disabled(saving || working != nil)
                    if working != nil {
                        ProgressView().accessibilityLabel(L10n.AddContact.screenshotReadingA11y)
                        Text(L10n.AddContact.screenshotReading)
                    }
                    if let reading { review(reading) }
                }
                if !error.isEmpty { Text(error).font(.lexend(14, .bold)) }
                action(L10n.AddContact.changeSource, perform: onBack).disabled(saving)
            }
            .font(.lexend(16))
            .foregroundStyle(theme.ink)
            .padding(22)
            .frame(maxWidth: 672, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(theme.page.ignoresSafeArea())
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.image]) { reply in
            if case .success(let url) = reply { start(url) }
        }
        .onDisappear { working?.cancel(); working = nil }
    }

    private func review(_ reading: ScreenshotReading) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            field(L10n.Profile.nameLabel, value: $name)
            field(L10n.AddContact.screenshotUsername, value: $handle)
            if !reading.lines.isEmpty {
                action(L10n.AddContact.screenshotRecognizedText) { showText.toggle() }
                    .accessibilityAddTraits(showText ? .isSelected : [])
                if showText {
                    Text(reading.lines.joined(separator: "\n")).foregroundStyle(theme.muted)
                }
            } else {
                Text(L10n.AddContact.screenshotUnreadableDevice).foregroundStyle(theme.muted)
            }
            if !matches.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L10n.AddContact.screenshotMatches).font(.lexend(15, .bold))
                    if exact.isEmpty { match(L10n.AddContact.screenshotNewContact, id: nil) }
                    ForEach(matches) { contact in match(contact.name, id: contact.id) }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(theme.surfaceSoft, in: RoundedRectangle(cornerRadius: 12))
            }
            action(L10n.AddContact.screenshotPhoto) { showCrop.toggle() }
                .accessibilityAddTraits(showCrop ? .isSelected : [])
            if showCrop {
                if owner?.photoId != nil {
                    Text(L10n.AddContact.screenshotKeepExisting).foregroundStyle(theme.muted)
                } else {
                    cropEditor(reading)
                }
            }
            HStack(spacing: 12) {
                Text(ContactBook.initials(name.isEmpty ? handle : name)).font(.lexend(13, .semibold))
                    .frame(width: 42, height: 42).background(theme.accent.opacity(0.18), in: Circle())
                    .accessibilityHidden(true)
                action(owner == nil ? L10n.Shell.sectionAddContact : L10n.AddContact.screenshotUpdateContact, primary: true) {
                    guard let account else { return }
                    save(account, reading: reading)
                }
                .disabled(saving || account == nil || (!exact.isEmpty && owner == nil))
            }
        }
        .onChange(of: name) { _, _ in ownerId = nil }
        .onChange(of: handle) { _, _ in ownerId = nil }
    }

    private func field(_ label: String, value: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label).font(.lexend(14))
            TextField(label, text: value)
                .textFieldStyle(.plain)
                .padding(10)
                .background(theme.surface, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(theme.line))
                .accessibilityLabel(label)
        }
    }

    private func match(_ title: String, id: String?) -> some View {
        Button {
            ownerId = id
        } label: {
            Label(title, systemImage: ownerId == id ? "largecircle.fill.circle" : "circle")
                .font(.lexend(14))
        }
        .buttonStyle(.pressableFlat)
        .accessibilityAddTraits(ownerId == id ? .isSelected : [])
    }

    private func cropEditor(_ reading: ScreenshotReading) -> some View {
        let width = CGFloat(reading.image.width)
        let height = CGFloat(reading.image.height)
        let side = crop?.size ?? min(width, height) * 0.23
        let displayWidth = min(300, 360 * width / height)
        let scale = displayWidth / width
        return VStack(alignment: .leading, spacing: 8) {
            Text(L10n.AddContact.screenshotCropHint).font(.lexend(14))
            if let image = PlatformImage.image(reading.preview) {
                image.resizable().scaledToFit().frame(width: displayWidth)
                    .overlay(alignment: .topLeading) {
                        if let crop, keepPhoto {
                            Rectangle().strokeBorder(.white, lineWidth: 2)
                                .frame(width: crop.size * scale, height: crop.size * scale)
                                .offset(x: crop.rect.minX * scale, y: crop.rect.minY * scale)
                                .allowsHitTesting(false)
                        }
                    }
                    .gesture(SpatialTapGesture().onEnded {
                        adjust(.init(x: $0.location.x / scale, y: $0.location.y / scale, size: side), in: reading)
                    })
                    .accessibilityLabel(L10n.AddContact.screenshotSelected)
            }
            if let crop {
                cropSlider(L10n.AddContact.screenshotHorizontal, value: crop.x, range: 0...width) {
                    adjust(.init(x: $0, y: crop.y, size: side), in: reading)
                }
                cropSlider(L10n.AddContact.screenshotVertical, value: crop.y, range: 0...height) {
                    adjust(.init(x: crop.x, y: $0, size: side), in: reading)
                }
                cropSlider(L10n.AddContact.screenshotCropSize, value: side, range: min(24, min(width, height))...min(width, height)) {
                    adjust(.init(x: crop.x, y: crop.y, size: $0), in: reading)
                }
                action(keepPhoto ? "✓ \(L10n.AddContact.screenshotKeepCrop)" : L10n.AddContact.screenshotKeepCrop) { keepPhoto.toggle() }
                    .accessibilityAddTraits(keepPhoto ? .isSelected : [])
            } else {
                action(L10n.AddContact.screenshotSelectCrop) {
                    adjust(.init(x: width / 2, y: height / 4, size: side), in: reading)
                }
            }
        }
    }

    private func cropSlider(_ title: String, value: CGFloat, range: ClosedRange<CGFloat>,
                            update: @escaping (CGFloat) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.lexend(13))
            Slider(value: Binding(get: { value }, set: update), in: range)
                .tint(theme.accent).accessibilityLabel(title)
        }
    }

    private func adjust(_ value: ScreenshotCrop, in reading: ScreenshotReading) {
        crop = value.clamped(width: CGFloat(reading.image.width), height: CGFloat(reading.image.height))
        keepPhoto = true
    }

    private func action(_ title: String, primary: Bool = false, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Text(title).font(.lexend(14)).foregroundStyle(primary ? theme.page : theme.ink)
                .padding(.vertical, 9).padding(.horizontal, 12)
                .background(primary ? theme.ink : theme.surface, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme.line))
        }
        .buttonStyle(.pressable)
    }

    private func start(_ url: URL) {
        reading = nil
        crop = nil
        keepPhoto = false
        ownerId = nil
        error = ""
        working = Task {
            let work = Task.detached(priority: .userInitiated) { try ProfileScreenshotReader.read(url) }
            defer { working = nil }
            do {
                let read = try await withTaskCancellationHandler(operation: { try await work.value },
                                                                 onCancel: { work.cancel() })
                try Task.checkCancellation()
                reading = read
                name = read.name
                handle = read.handle
                crop = read.crop
                keepPhoto = read.crop != nil
            } catch is CancellationError {
            } catch {
                self.error = (error as? ContactImportError)?.text ?? L10n.AddContact.screenshotReadFailedDevice
            }
        }
    }

    private func save(_ account: ParsedContactLink, reading: ScreenshotReading) {
        let owner = owner
        var draft = owner.map(ContactDraft.init(contact:)) ?? ContactDraft()
        if owner == nil {
            draft.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            if draft.name.isEmpty { draft.name = "@" + (ScreenshotProfilePlatform.handle(handle) ?? "") }
            draft.importSource = "screenshot"
        }
        if !draft.accounts.contains(where: { ContactLinks.sameAccount($0, account) }) {
            draft.accounts.append(account.linkedAccount(id: UUID().uuidString.lowercased(),
                                                        addedAt: ContactBook.isoNow(), via: "typed"))
        }
        saving = true
        Task {
            defer { saving = false }
            do {
                let photo = draft.photoId == nil && keepPhoto ? crop.flatMap {
                    ProfileScreenshotReader.croppedPhoto(reading, crop: $0)
                } : nil
                _ = try await model.saveImportedContact(draft, existing: owner, photo: photo)
                self.reading = nil
                crop = nil
                result = owner == nil ? L10n.AddContact.screenshotAdded : L10n.AddContact.screenshotUpdated
            } catch {
                self.error = L10n.AddContact.screenshotSaveFailed
            }
        }
    }
}
