// "Share my profile" in the refined design: my code or the camera in the same place, where you are
// meeting, and the ways to share a link, read a photo or add someone without scanning. The code itself
// and its link come from ShareProfileScreen.
//
// Native only: "Read a contact via NFC" beside the photo button, where the phone can.
//
// Web counterparts: frontend/src/lib/components/ShareLook.tsx, ShareLook.css, frontend/src/lib/add-handoff.ts
import SwiftUI
import SocialHubKit
import PhotosUI
import CoreImage

struct ShareLook<Code: View>: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    @State private var scanning = false
    @State private var adding = false
    @State private var meetingOpen = false
    /// The credit of the small picture, shown beside it instead of cut off on it.
    @State private var credit: String?
    @State private var choosingPhoto = false
    @State private var photo: PhotosPickerItem?
    @State private var reading = false
    @State private var scanNote = ""

    let name: String
    let status: String
    /// The profile link once it is made; nil shows a button that makes it.
    let link: URL?
    /// Guests have no profile link.
    let sharesLink: Bool
    let busy: Bool
    let pending: Int
    let makeLink: () -> Void
    let openPending: () -> Void
    let close: () -> Void
    @ViewBuilder let code: (CGFloat) -> Code

    private var place: MeetingPlace? { model.ownMeetingPlace }
    private var note: String { scanning ? scanNote : status }

    var body: some View {
        GeometryReader { proxy in
            let safe = proxy.safeAreaInsets
            let width = proxy.size.width
            let here = place
            let layout = RefinedShareLayout(width: width, height: proxy.size.height + safe.top + safe.bottom, safeTop: safe.top,
                                            safeBottom: safe.bottom, meeting: !model.noMeetingPlace, pending: pending > 0)
            ZStack(alignment: .topLeading) {
                Circle().fill(theme.accentSoft)
                    .frame(width: layout.circle, height: layout.circle)
                    .position(x: width / 2, y: layout.circleEnd - layout.circle / 2 - safe.top)
                    .accessibilityHidden(true)
                ScrollView {
                    VStack(spacing: layout.lead) {
                        picker(width: width)
                            .offset(x: width < 700 && !layout.beside ? 22 : 0)
                        if layout.beside {
                            HStack(spacing: 36) {
                                square(layout.square)
                                VStack(spacing: layout.gap) { details(here) }.frame(maxWidth: 358)
                            }
                        } else {
                            VStack(spacing: layout.gap) {
                                square(layout.square)
                                details(here)
                            }
                        }
                    }
                    .padding(.top, layout.above - safe.top)
                    .padding(.horizontal, 16)
                    .padding(.bottom, layout.below - safe.bottom)
                    .frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.hidden)
                RefinedRoundButton(icon: .x, label: L10n.Profile.a11yCloseShare, size: 52, iconSize: 24, identifier: "share-back", action: close)
                    .environment(\.refinedField, theme.page)
                    .accessibilityHint(L10n.Profile.a11yBackTo(label: model.breadcrumbTitle))
                    .padding(.leading, width >= 700 && !layout.beside ? 24 : 16)
                    .padding(.top, layout.above - safe.top)
            }
        }
        .background(theme.page.ignoresSafeArea())
        .photosPicker(isPresented: $choosingPhoto, selection: $photo, matching: .images)
        .onChange(of: photo) { _, item in
            guard let item else { return }
            photo = nil
            Task { await read(item) }
        }
        .refinedSheet(isPresented: $adding) { AddSomeoneSheet(close: { adding = false }) }
        .refinedSheet(isPresented: $meetingOpen) {
            MetSheet(own: true, place: place, save: { model.pickOwnMeeting($0) },
                     remove: place == nil ? nil : { model.pickOwnMeeting(nil); meetingOpen = false }) { meetingOpen = false }
        }
    }

    // MARK: Parts

    private func picker(width: CGFloat) -> some View {
        let half = min(116, max(44, (width - 100) / 2))
        return HStack(spacing: 0) {
            choice(L10n.Profile.shareMyCode, icon: .qrCode, on: !scanning, width: half, identifier: "share-my-code") { show(scan: false) }
            choice(L10n.Profile.shareScan, icon: .scanLine, on: scanning, width: half, identifier: "share-scan") { show(scan: true) }
        }
        .padding(4)
        .background(Capsule().fill(theme.page))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Profile.a11yShareSwitch)
    }

    private func choice(_ title: String, icon: LucideIcon, on: Bool, width: CGFloat, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                RefinedIcon(icon, size: 19)
                Text(title).font(.lexend(16, .semibold)).lineLimit(1).minimumScaleFactor(0.6)
            }
            .foregroundStyle(on ? theme.inverse : theme.ink)
            .padding(.horizontal, 6)
            .frame(width: width, height: 44)
            .background(Capsule().fill(on ? theme.accent : .clear))
            .contentShape(Capsule())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }

    @ViewBuilder private func square(_ side: CGFloat) -> some View {
        if scanning {
            ShareCamera(active: !adding && !meetingOpen && model.connectionScan == nil) { _ = model.openScannedCode($0, via: "camera") }
                .frame(width: side, height: side)
        } else {
            code(side)
        }
    }

    @ViewBuilder private func details(_ here: MeetingPlace?) -> some View {
        Text(scanning ? L10n.Profile.scanTheirCode : name)
            .font(.lexend(28, .semibold)).foregroundStyle(theme.ink)
            .lineLimit(1).truncationMode(.tail)
            .frame(minHeight: 34)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("share-name")
        // Lockdown (docs/specs/lockdown.md LD-5): the code screen shows no meeting place.
        if !model.noMeetingPlace { meeting(here) }
        ProfileActionRow {
            RefinedRoundButton(icon: .userPlus, label: L10n.AddContact.addWithoutScanning, tone: .soft, size: RefinedTokens.actionButton,
                               iconSize: 28, identifier: "share-add-someone") { adding = true }
        } main: {
            mainButton
        } trailing: {
            if scanning, NFCContactReader.shared.isAvailable {
                RefinedRoundButton(icon: .smartphone, label: L10n.AddContact.a11yReadNfc, tone: .soft, size: RefinedTokens.actionButton,
                                   iconSize: 28, identifier: "nfc-read", action: readNFC)
            } else if scanning || sharesLink {
                // The eye ("what the other person sees") comes later; its place stays free.
                Color.clear.frame(width: RefinedTokens.actionButton, height: RefinedTokens.actionButton).accessibilityHidden(true)
            }
        }
        .frame(maxWidth: 358)
        if !note.isEmpty {
            Text(note).font(.lexend(14)).foregroundStyle(theme.muted).multilineTextAlignment(.center)
                .frame(maxWidth: 358)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("share-status")
        }
        if pending > 0 {
            Button(action: openPending) {
                Text(RequestCopy.pending(pending)).font(.lexend(14, .semibold)).foregroundStyle(theme.ink)
                    .padding(.horizontal, 18).frame(minHeight: 44)
                    .background(Capsule().fill(theme.surfaceStrong))
            }
            .buttonStyle(.pressableFlat)
            .accessibilityHint(L10n.Profile.a11yOpensPeople)
            .accessibilityIdentifier("share-pending-requests")
        }
    }

    @ViewBuilder private var mainButton: some View {
        if scanning {
            RefinedMainButton(title: L10n.Profile.scanFromPhoto, icon: .image, identifier: "share-scan-photo") { choosingPhoto = true }
                .disabled(reading)
        } else if sharesLink {
            if let link {
                // The system's own share sheet; it copies too.
                ShareLink(item: link, subject: Text(ProfileLinks.shareTitle), message: Text(ProfileLinks.shareText)) {
                    HStack(spacing: 9) {
                        RefinedIcon(.share2, size: 21)
                        Text(L10n.Profile.shareLink).font(RefinedText.button).lineLimit(1).minimumScaleFactor(0.75)
                    }
                    .padding(.horizontal, 14)
                    .frame(maxWidth: 200, minHeight: RefinedTokens.actionButton)
                    .foregroundStyle(theme.inverse)
                    .background(Capsule().fill(theme.accent))
                }
                .buttonStyle(.pressableFlat)
                .accessibilityHint(L10n.Profile.a11yAnyoneCanMessage)
                .accessibilityIdentifier("share-profile-link")
            } else {
                RefinedMainButton(title: L10n.Profile.shareLink, icon: .share2, identifier: "share-profile-link", action: makeLink)
                    .disabled(busy)
            }
        }
    }

    /// Where you are meeting: what you chose, else your check-in, else the joined event that is on now. The
    /// whole card changes it (the pencil says so, as on "You met here" in the chat).
    private func meeting(_ place: MeetingPlace?) -> some View {
        Button { meetingOpen = true } label: {
            HStack(spacing: 12) {
                Group {
                    if let place {
                        picture(place).id(place)
                    } else {
                        RefinedIcon(.mapPin, size: 22).foregroundStyle(theme.accent)
                            .frame(maxWidth: .infinity, maxHeight: .infinity).background(theme.surfaceStrong)
                    }
                }
                .frame(width: 52, height: 52)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .accessibilityHidden(true)
                if let place {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(L10n.Profile.meetingHere).font(.lexend(13)).foregroundStyle(theme.muted)
                        Text(place.name).font(.lexend(15, .semibold)).foregroundStyle(theme.ink).lineLimit(1)
                        if let credit { Text(verbatim: credit).font(.system(size: 10)).foregroundStyle(theme.muted).lineLimit(1) }
                    }
                    RefinedIcon(.pencil, size: 18).foregroundStyle(theme.accent).frame(width: 24).accessibilityHidden(true)
                } else {
                    Text(L10n.Profile.meetingAdd).font(.lexend(15, .semibold)).foregroundStyle(theme.ink).lineLimit(1)
                }
            }
            .padding(6).padding(.trailing, 14)
            .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(theme.surface))
            .contentShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        }
        .buttonStyle(.pressableFlat)
        .accessibilityElement(children: .combine)
        .accessibilityHint(place == nil ? "" : L10n.Profile.meetingChange)
        .accessibilityIdentifier("share-meeting")
        .onChange(of: place) { credit = nil }
    }

    @ViewBuilder private func picture(_ place: MeetingPlace) -> some View {
        if let event = place.eventId.flatMap({ id in model.catalogEvents.first { $0.id == id } }) {
            GatheringPicture(pictures: model.gatheringPictures(event), thumbnail: true, onCredit: { credit = $0 })
        } else if let space = place.spaceId.flatMap({ id in model.catalogSpaces.first { $0.id == id } }) {
            GatheringPicture(pictures: model.gatheringPictures(space), thumbnail: true, onCredit: { credit = $0 })
        } else {
            PlaceKindPicture(kind: place.category, disc: 32, seed: place.name)
        }
    }

    // MARK: Actions

    private func show(scan: Bool) {
        scanNote = ""
        animate(reduced, Motion.small(reduced:)) { scanning = scan }
    }

    /// Read on this device only.
    private func read(_ item: PhotosPickerItem) async {
        reading = true
        scanNote = ""
        defer { reading = false }
        let data = try? await item.loadTransferable(type: Data.self)
        let text = await Task.detached { data.flatMap(PhotoCode.text) }.value
        if let text, model.openScannedCode(text, via: "photo") { return }
        scanNote = L10n.Profile.scanPhotoNoCode
        AccessibilityNotification.Announcement(scanNote).post()
    }

    private func readNFC() {
        Haptics.tap()
        scanNote = ""
        NFCContactReader.shared.read(onText: { text in
            if !model.openScannedCode(text, via: "nfc") { scanNote = L10n.AddContact.nfcNoContact }
        }, onError: { scanNote = $0 })
    }
}

/// The first QR code in a picture.
enum PhotoCode {
    static func text(_ data: Data) -> String? {
        guard let image = CIImage(data: data, options: [.applyOrientationProperty: true]),
              let detector = CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]) else { return nil }
        return detector.features(in: image).lazy.compactMap { ($0 as? CIQRCodeFeature)?.messageString }.first { !$0.isEmpty }
    }
}

/// The camera in the place of the code, with the ways out when it can't open.
private struct ShareCamera: View {
    @Environment(\.theme) private var theme
    @State private var status = CameraStatus.starting
    @State private var attempt = 0
    let active: Bool
    let onCode: (String) -> Void

    var body: some View {
        ZStack {
            Color.hex(0x33424a)
            #if os(iOS)
            if active, status == .live {
                QRCameraView(onCode: onCode, onProblem: { status = .problem($0) })
                    .accessibilityLabel(L10n.AddContact.a11yCameraPreview)
                    .accessibilityIdentifier("camera-preview")
            }
            #endif
            if status != .live { state }
            // Half of the stroke lies outside and is cut off by the rounded square.
            ShareCorners(length: 62, radius: 30).stroke(theme.accent, lineWidth: 10)
                .allowsHitTesting(false).accessibilityHidden(true)
        }
        .clipShape(RoundedRectangle(cornerRadius: 30))
        .task(id: "\(active)-\(attempt)") { // i18n-ignore
            guard active else { return }
            status = .starting
            let problem = await CameraAccess.prepare()
            guard !Task.isCancelled else { return }
            status = problem.map { CameraStatus.problem($0) } ?? .live
        }
    }

    private var state: some View {
        VStack(spacing: 12) {
            RefinedIcon(.camera, size: 30)
            Text(message).font(.lexend(14)).multilineTextAlignment(.center).accessibilityIdentifier("camera-note")
            if case .problem(let problem) = status, problem.retryable {
                Button { attempt += 1 } label: {
                    Text(L10n.AddContact.cameraRetry).font(.lexend(14, .semibold))
                        .padding(.horizontal, 18).frame(minHeight: 44)
                        .background(Capsule().fill(Color.black.opacity(0.35)))
                }
                .buttonStyle(.pressableFlat)
                .accessibilityIdentifier("camera-retry")
            }
        }
        .foregroundStyle(Color.hex(0xfff1e7))
        .padding(.horizontal, 34)
    }

    private var message: String {
        if case .problem(let problem) = status { problem.message } else { L10n.AddContact.cameraOpening }
    }
}

/// The four corners of a rounded square.
private struct ShareCorners: Shape {
    let length: CGFloat
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        for (corner, x, y) in [(CGPoint(x: rect.minX, y: rect.minY), 1.0, 1.0), (CGPoint(x: rect.maxX, y: rect.minY), -1.0, 1.0),
                               (CGPoint(x: rect.minX, y: rect.maxY), 1.0, -1.0), (CGPoint(x: rect.maxX, y: rect.maxY), -1.0, -1.0)] {
            path.move(to: CGPoint(x: corner.x, y: corner.y + y * length))
            path.addArc(tangent1End: corner, tangent2End: CGPoint(x: corner.x + x * length, y: corner.y), radius: radius)
            path.addLine(to: CGPoint(x: corner.x + x * length, y: corner.y))
        }
        return path
    }
}

/// Add someone without scanning: by username (or a pasted link, or another app's name or number), by
/// importing contacts, or by hand. Each way goes on in the add-contact page.
///
/// Web counterpart: frontend/src/lib/components/AddSomeoneSheet.tsx
struct AddSomeoneSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var query = ""
    @State private var problem = ""
    @FocusState private var focused: Bool
    let close: () -> Void

    private var input: ContactInput { ContactInputClassifier.classify(query, people: model.searchablePeople) }
    private var tint: Color {
        if theme.isDark, model.settings.palette == "terracotta" { return .hex(0x6b3a26) }
        return theme.accentSoft.mix(with: theme.accent, by: theme.isDark ? 0.19 : 0.6)
    }

    var body: some View {
        RefinedSheet(title: L10n.AddContact.addSomeone, picture: AnyView(Color.clear), pictureHeight: 60, tint: tint,
                     identifier: "add-someone", close: close) {
            VStack(spacing: 18) {
                HStack(alignment: .top, spacing: 10) {
                    if !GuestPreviewLabel.enabled { way(L10n.Onboarding.username, icon: .atSign, on: true, identifier: "add-by-username") { focused = true } }
                    way(L10n.Onboarding.contacts, icon: .bookUser, identifier: "add-by-import") { go(.importing) }
                    way(L10n.AddContact.byHand, icon: .pencil, identifier: "add-by-hand") { go(.form) }
                }
                if !GuestPreviewLabel.enabled {
                    field
                    results
                    RefinedMainButton(title: L10n.Common.add, icon: .userPlus, height: 56, identifier: "add-someone-submit", action: submit)
                }
            }
        }
    }

    private func way(_ title: String, icon: LucideIcon, on: Bool = false, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 9) {
                RefinedIcon(icon, size: 28).foregroundStyle(on ? theme.inverse : theme.accent)
                Text(title).font(.lexend(15, .semibold)).foregroundStyle(on ? theme.inverse : theme.ink)
                    .multilineTextAlignment(.center).minimumScaleFactor(0.75)
            }
            .padding(.top, 18).padding(.bottom, 15).padding(.horizontal, 6)
            .frame(maxWidth: .infinity)
            .modifier(AddSomeoneField(radius: 26, fill: on ? theme.accent : nil))
        }
        .buttonStyle(.pressableFlat)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }

    private var field: some View {
        HStack(spacing: 11) {
            RefinedIcon(.atSign, size: 21).foregroundStyle(theme.accent)
            TextField("", text: Binding(get: { query }, set: { if $0 != query { query = $0; problem = "" } }),
                      prompt: Text(L10n.Onboarding.username).foregroundStyle(theme.ink.opacity(0.82)))
                .textFieldStyle(.plain)
                .font(RefinedText.body)
                .foregroundStyle(theme.ink)
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
                .autocorrectionDisabled()
                .submitLabel(.go)
                .focused($focused)
                .onSubmit(submit)
                .accessibilityLabel(L10n.AddContact.searchUsername)
                .accessibilityIdentifier("add-someone-username")
        }
        .padding(.horizontal, 18)
        .frame(minHeight: 56)
        .modifier(AddSomeoneField(radius: 28))
    }

    @ViewBuilder private var results: some View {
        let people = input.matches
        if !people.isEmpty || input.kind == "handle" || input.kind == "phone" || !problem.isEmpty {
            VStack(spacing: 10) {
                ForEach(people) { person in
                    Button { go(.person(person)) } label: {
                        HStack(spacing: 12) {
                            RefinedPersonPicture(person: person).frame(width: 44, height: 44).clipShape(Circle())
                            VStack(alignment: .leading, spacing: 1) {
                                Text(person.name).font(.lexend(16, .semibold))
                                Text(verbatim: "@" + plain(person.handle)).font(.lexend(13)).opacity(0.82)
                            }
                            Spacer(minLength: 0)
                        }
                        .foregroundStyle(theme.ink)
                        .padding(6)
                        .modifier(AddSomeoneField(radius: 26))
                    }
                    .buttonStyle(.pressableFlat)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("result-\(person.id)")
                }
                if input.kind == "handle" || input.kind == "phone" {
                    ChipFlow(spacing: 14, lineSpacing: 14, centered: true) {
                        ForEach(TypedPlatform.formOrder, id: \.self) { platform in
                            Button { choose(platform) } label: { PlatformIconView(platform.platform, size: 44) }
                                .buttonStyle(.pressableFlat)
                                .accessibilityLabel(platform.platform.displayName)
                                .accessibilityIdentifier("choose-\(platform.rawValue)")
                        }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(L10n.AddContact.a11yWhichApp)
                }
                if !problem.isEmpty {
                    Text(problem).font(.lexend(14)).foregroundStyle(theme.ink).multilineTextAlignment(.center)
                        .accessibilityIdentifier("entry-error")
                }
            }
        }
    }

    private func plain(_ text: String) -> String {
        let text = text.trimmingCharacters(in: .whitespaces).lowercased()
        return text.hasPrefix("@") ? String(text.dropFirst()) : text
    }

    private func submit() {
        // A pasted connection code (a Mac has no camera scanner).
        if model.guest.isLive, ConnectionQR.parse(query) != nil {
            close()
            _ = model.openScannedCode(query, via: "paste")
            return
        }
        switch input {
        case .link(let parsed): go(.account(parsed, via: "paste"))
        case .socialHubLink(let person): go(.person(person))
        default:
            guard !plain(query).isEmpty else { return }
            let people = input.matches
            if let exact = people.first(where: { plain($0.handle) == plain(query) }) { return go(.person(exact)) }
            guard people.isEmpty else { return }
            problem = input.kind == "text" ? L10n.AddContact.noOneWithUsername : L10n.AddContact.chooseAppError
            AccessibilityNotification.Announcement(problem).post()
        }
    }

    private func choose(_ platform: TypedPlatform) {
        switch ContactLinks.typedAccount(platform, query) {
        case .error(let text): problem = text
        case .account(let parsed): go(.account(parsed, via: "typed"))
        }
    }

    private func go(_ handoff: AddHandoff) {
        close()
        model.openAddContact(handoff)
    }
}

private struct AddSomeoneField: ViewModifier {
    @Environment(\.theme) private var theme
    @Environment(\.refinedField) private var field
    let radius: CGFloat
    var fill: Color? = nil

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content.background(fill ?? field ?? theme.surfaceStrong, in: shape).contentShape(shape)
    }
}

extension AppModel {
    /// Hands what was found over to the add-contact page, which goes on as if it had been scanned or typed there.
    func openAddContact(_ handoff: AddHandoff) {
        AddContactLaunch.shared.handoff = handoff
        // Back from there leads to People, not to the share page again.
        if topRoute == .shareProfile { pop() }
        prepareSwitch(to: .addContact)
        DispatchQueue.main.async { withAnimation(Motion.fade) { self.select(.addContact) } }
    }

    /// Acts on a decoded code; false when it is nothing SocialHub can open (keep scanning).
    func openScannedCode(_ text: String, via: String) -> Bool {
        if let url = URL(string: text), GroupInvites.parse(url) != nil {
            openPostURL(url)
            return true
        }
        if guest.isLive, let code = ConnectionQR.parse(text) {
            openConnectionScan(code)
            return true
        }
        let person = guest.isLive ? nil : ContactInputClassifier.socialHubPerson(text, people: searchablePeople)
        guard person != nil || ContactLinks.parse(text) != nil else { return false }
        // The camera reports the same code many times; the first one counts.
        if AddContactLaunch.shared.handoff == nil { openAddContact(.code(text, via: via)) }
        return true
    }
}
