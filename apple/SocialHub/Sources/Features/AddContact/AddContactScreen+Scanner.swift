// The scan screen: the camera fills the large curved top area (live QR scanning, or the
// no-camera state with "Try camera again"), scan corners, "Tap via NFC or scan QR code",
// Close, the instruction, the one search field ("Search SocialHub username": links, usernames,
// numbers, people), "Or", and the bottom sheet "Swipe up / to enter a contact" that follows the
// finger and raises the form. Native-only: NFC reading and "QR from a photo".
//
// Geometry (402×874 web phone, measured): lower block 323pt from the camera's bottom edge,
// instruction +18, search 46pt high at +18 (width − 62, max 400), "Or" 133pt and the sheet
// (587pt circle) 92pt above the bottom; the camera area is clipped by ellipse(95% 100% at 50% 0).
//
// Web counterparts: frontend/src/lib/pages/AddContactPage.tsx (scanner section),
// frontend/src/lib/pages/AddContactPage.css, frontend/src/lib/qr-scanner.ts
import SwiftUI
import PhotosUI
import SocialHubKit

extension AddContactScreen {
    static let lowerHeight: CGFloat = 323
    static let orOffset: CGFloat = 133
    static let sheetHeight: CGFloat = 92
    static let cameraMinimum: CGFloat = 200

    var scanner: some View {
        GeometryReader { proxy in
            let height = proxy.size.height
            let width = proxy.size.width
            let cameraHeight = max(Self.cameraMinimum, height - Self.lowerHeight)
            ZStack(alignment: .top) {
                theme.page
                CameraArea(status: cameraStatus, active: mode == .scan, message: $message,
                           width: width, height: cameraHeight, topInset: proxy.safeAreaInsets.top,
                           onCode: { text, via in scanned(text, via: via) },
                           onProblem: { problem in cameraStatus = .problem(problem) },
                           onRetry: { cameraAttempt += 1 })
                    .zIndex(1)
                header(width: width).zIndex(3)
                lowerBlock(width: width)
                    .padding(.top, cameraHeight + 18)
                    .zIndex(6)
                Text("Or")
                    .font(.lexend(14, .bold))
                    .foregroundStyle(theme.muted)
                    .frame(width: width)
                    .offset(y: height - Self.orOffset)
                    .accessibilityHidden(true)
                    .zIndex(5)
                bottomSheet(height: height, width: width)
                    .zIndex(5)
            }
            .frame(width: width, height: height, alignment: .top)
        }
        .task(id: cameraTaskKey) { await startCamera() }
    }

    private var cameraTaskKey: String { "\(mode == .scan)-\(cameraAttempt)" }

    private func startCamera() async {
        guard mode == .scan else { return }
        cameraStatus = .starting
        // Start once the screen is in place (no work during the slide-in).
        try? await Task.sleep(for: .milliseconds(reduced ? 50 : 380))
        guard !Task.isCancelled else { return }
        if let problem = await CameraAccess.prepare() {
            cameraStatus = .problem(problem)
        } else {
            cameraStatus = .live
        }
    }

    // MARK: Header

    private func header(width: CGFloat) -> some View {
        let live = cameraStatus == .live
        return ZStack(alignment: .top) {
            Text("Tap via NFC or scan QR code")
                .font(.lexend(14, .bold))
                .foregroundStyle(live ? Color.white : theme.muted)
                .shadow(color: live ? Color.black.opacity(0.6) : .clear, radius: 1.5, x: 0, y: 1)
                .frame(width: width)
                .padding(.top, 44)
                .accessibilityAddTraits(.isHeader)
                .allowsHitTesting(false)
            HStack {
                Spacer()
                Button { model.closeAddContact(reduced: reduced) } label: {
                    Text("Close")
                        .font(.lexend(14, .bold))
                        .foregroundStyle(live ? Color.white : theme.ink)
                        .shadow(color: live ? Color.black.opacity(0.6) : theme.page.opacity(0.85), radius: 3)
                        .padding(.horizontal, 12)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.pressableFlat)
                .padding(.trailing, 8)
                .accessibilityLabel("Close add contact")
                .accessibilityIdentifier("add-contact-close")
            }
            .padding(.top, 12)
        }
    }

    // MARK: Lower block

    private var platformName: String { scanPlatform?.platform.displayName ?? "" }

    private var input: ContactInput? {
        scanPlatform == nil ? ContactInputClassifier.classify(query, people: model.searchablePeople) : nil
    }

    private var platformLink: ParsedContactLink? {
        guard scanPlatform != nil, !query.trimmingCharacters(in: .whitespaces).isEmpty,
              let parsed = ContactLinks.parse(query), parsed.platform != .text else { return nil }
        return parsed
    }

    private func lowerBlock(width: CGFloat) -> some View {
        let fieldWidth = max(0, min(width - 62, 400))
        return VStack(spacing: 18) {
            Group {
                if scanPlatform != nil {
                    Text("Scan the \(platformName) QR code\nor enter the \(platformName) username")
                } else {
                    Text("Scan the QR code from SocialHub\nor from another social app or")
                }
            }
            .font(.lexend(14, .bold))
            .foregroundStyle(theme.muted)
            .multilineTextAlignment(.center)
            .lineSpacing(2.8)
            .frame(width: width)
            searchField
                .frame(width: fieldWidth)
                .overlay(alignment: .topLeading) {
                    entryResults
                        .frame(width: fieldWidth)
                        .offset(y: 46 + 8)
                }
        }
        .frame(width: width, alignment: .top)
    }

    private var searchPlaceholder: String {
        guard let scanPlatform else { return "Search SocialHub username" }
        return "\(platformName) username" + (scanPlatform == .whatsapp ? " or number" : "")
    }

    private var searchField: some View {
        TextField(scanPlatform == nil ? "Search SocialHub username" : "Enter the \(platformName) username",
                  text: Binding(get: { query }, set: { if $0 != query { query = $0; entryError = "" } }),
                  prompt: fieldPrompt(searchPlaceholder, theme))
            .fieldBox()
            #if os(iOS)
            .textInputAutocapitalization(.never)
            #endif
            .autocorrectionDisabled()
            #if os(iOS)
            .keyboardType(.default)
            #endif
            .submitLabel(.go)
            .onSubmit(submitEntry)
            .accessibilityIdentifier("contact-search")
    }

    private func submitEntry() {
        if let scanPlatform {
            if let platformLink { accept(platformLink, via: "paste") }
            else if !query.trimmingCharacters(in: .whitespaces).isEmpty { chooseTyped(scanPlatform) }
            return
        }
        guard let input else { return }
        switch input {
        case .link(let parsed): accept(parsed, via: "paste")
        case .socialHubLink(let person): select(person)
        case .handle, .phone: entryError = "Choose the app this username or number belongs to."
        default: break
        }
    }

    @ViewBuilder
    private var entryResults: some View {
        VStack(spacing: 8) {
            if let scanPlatform, !query.trimmingCharacters(in: .whitespaces).isEmpty {
                let shown = platformLink?.platform ?? scanPlatform.platform
                let trimmed = query.trimmingCharacters(in: .whitespaces)
                let value = platformLink?.label ?? (trimmed.hasPrefix("@") || scanPlatform == .whatsapp ? trimmed : "@" + trimmed)
                detectedButton(icon: shown, text: "Add \(shown.displayName) \(value)", action: submitEntry)
            }
            if case .link(let parsed)? = input {
                detectedButton(icon: parsed.platform, text: "Add \(parsed.platform.displayName) \(parsed.label)") {
                    accept(parsed, via: "paste")
                }
            }
            if case .socialHubLink(let person)? = input {
                Button { select(person) } label: {
                    HStack(spacing: 9.6) {
                        Avatar(path: person.avatar, size: 32)
                        Text("Open \(person.name) on SocialHub").font(.lexend(13.6, .semibold)).foregroundStyle(theme.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .detectedBox(theme)
                }
                .buttonStyle(.pressableFlat)
                .accessibilityIdentifier("detected-person")
            }
            if let input, input.kind == "handle" || input.kind == "phone" {
                HStack(spacing: 14.4) {
                    ForEach(TypedPlatform.formOrder, id: \.self) { platform in
                        Button { chooseTyped(platform) } label: { PlatformIconView(platform.platform) }
                            .buttonStyle(.pressableFlat)
                            .accessibilityLabel(platform.platform.displayName)
                            .accessibilityIdentifier("choose-\(platform.rawValue)")
                    }
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Which app is this username or number for?")
            }
            if !entryError.isEmpty {
                Text(entryError)
                    .font(.lexend(12))
                    .foregroundStyle(theme.isDark ? Color.hex(0xff9d8a) : Color.hex(0xa52a2a))
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                    .padding(.horizontal, 9.6).padding(.vertical, 7.2)
                    .frame(maxWidth: .infinity)
                    .background(RoundedRectangle(cornerRadius: 9.6, style: .continuous).fill(theme.page))
                    .accessibilityIdentifier("entry-error")
            }
            if let matches = input?.matches, !matches.isEmpty {
                peopleResults(matches)
            } else if let input, input.kind == "text", query.trimmingCharacters(in: .whitespaces).count >= 2 {
                Text("No SocialHub people match. Enter a contact below.")
                    .font(.lexend(11.2))
                    .foregroundStyle(theme.muted)
                    .multilineTextAlignment(.center)
                    .padding(12.8)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private func detectedButton(icon: ContactPlatform, text: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 9.6) {
                PlatformIconView(icon, size: 32)
                Text(text).font(.lexend(13.6, .semibold)).foregroundStyle(theme.ink)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .detectedBox(theme)
        }
        .buttonStyle(.pressableFlat)
        .accessibilityIdentifier("detected-account")
    }

    private func peopleResults(_ people: [Person]) -> some View {
        ScrollView {
            VStack(spacing: 6.4) {
                ForEach(people) { person in
                    Button { select(person) } label: {
                        HStack(spacing: 10.4) {
                            Avatar(path: person.avatar, size: 38.4)
                            VStack(alignment: .leading, spacing: 3.2) {
                                Text(person.name).font(.lexend(12, .bold)).foregroundStyle(theme.ink)
                                Text("@\(person.handle) · \(person.location)").font(.lexend(9.6)).foregroundStyle(theme.ink)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            Text("↗").font(.lexend(14)).foregroundStyle(theme.ink).accessibilityHidden(true)
                        }
                        .padding(9.6)
                        .background(RoundedRectangle(cornerRadius: 11.2, style: .continuous).fill(theme.surfaceSoft))
                    }
                    .buttonStyle(.pressableFlat)
                    .accessibilityIdentifier("result-\(person.id)")
                }
            }
            .padding(6.4)
        }
        .frame(maxHeight: 192)
        .fixedSize(horizontal: false, vertical: true)
        .background(RoundedRectangle(cornerRadius: 12.8, style: .continuous).fill(theme.page))
        .overlay(RoundedRectangle(cornerRadius: 12.8, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
        .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
        .accessibilityLabel("People search results")
    }

    // MARK: Sheet

    private func bottomSheet(height: CGFloat, width: CGFloat) -> some View {
        let top = height - Self.sheetHeight
        let backToForm = draft != nil
        return VStack(spacing: 2.4) {
            if backToForm {
                Text("Back to editing contact")
            } else {
                Text("Swipe up")
                Text("to enter a contact")
            }
        }
        .font(.lexend(16, .bold))
        .foregroundStyle(theme.muted)
        .shadow(color: theme.buttonShadow, radius: 1, x: 0, y: 2)
        .frame(width: width, height: Self.sheetHeight)
        .background(alignment: .top) {
            // The 587pt circle continues below the screen edge.
            Circle()
                .fill(theme.accentSoft)
                .frame(width: 587, height: 587)
                .frame(width: width, height: Self.sheetHeight, alignment: .top)
                .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
        .offset(y: top + sheetOffset)
        .onTapGesture { openForm(from: top, released: false) }
        .gesture(sheetDrag(top: top))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(backToForm ? "Back to editing contact" : "Add a contact manually")
        .accessibilityHint(backToForm ? "" : "Swipe up or tap to enter a contact")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { openForm(from: top, released: false) }
        .accessibilityIdentifier("manual-entry")
    }

    private func sheetDrag(top: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { value in
                // Follow the finger, up to the top of the screen.
                sheetOffset = max(min(0, value.translation.height), -top)
            }
            .onEnded { value in
                let dy = max(min(0, value.translation.height), -top)
                if dy < -72 || value.velocity.height < -450 {
                    openForm(from: top + dy, released: true)
                } else {
                    withAnimation(reduced ? Motion.fade : Motion.small) { sheetOffset = 0 }
                }
            }
    }
}

private extension View {
    func detectedBox(_ theme: Theme) -> some View {
        self
            .padding(.leading, 7.2).padding(.trailing, 12.8).padding(.vertical, 7.2)
            .background(RoundedRectangle(cornerRadius: 12.8, style: .continuous).fill(theme.page))
            .overlay(RoundedRectangle(cornerRadius: 12.8, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
    }
}

// MARK: Camera area

/// The coloured top area: live camera (or its state), shade, scan corners, messages, and the
/// native NFC / photo buttons, clipped by the curved bottom edge.
struct CameraArea: View {
    let status: CameraStatus
    let active: Bool
    @Binding var message: String
    let width: CGFloat
    /// Height below the safe-area top (the web's camera area).
    let height: CGFloat
    /// The area also fills the status bar region above.
    let topInset: CGFloat
    /// Raw scanned text and how it arrived ("camera", "nfc", "photo"); true when it was used.
    let onCode: (String, String) -> Bool
    let onProblem: (CameraProblem) -> Void
    let onRetry: () -> Void

    @Environment(\.theme) private var theme
    @State private var photoItem: PhotosPickerItem?

    private var live: Bool { status == .live && active }
    private var guideSide: CGFloat { max(80, min(250, height - 120, width * 0.7)) }

    var body: some View {
        let centerY = topInset + height / 2 + 12
        ZStack(alignment: .topLeading) {
            theme.accentSoft
            #if os(iOS)
            if live {
                QRCameraView(onCode: { text in _ = onCode(text, "camera") },
                             onProblem: onProblem)
                    .transition(.opacity)
                    .accessibilityLabel("Live camera QR preview")
                    .accessibilityIdentifier("camera-preview")
            }
            #endif
            LinearGradient(colors: [Color.black.opacity(0.5), Color.black.opacity(0)], startPoint: .top, endPoint: .bottom)
                .frame(height: topInset + 120)
                .opacity(live ? 1 : 0)
                .allowsHitTesting(false)
            guide
                .position(x: width / 2, y: centerY)
            if !live {
                cameraState
                    .frame(width: min(208, width * 0.7))
                    .position(x: width / 2, y: centerY)
            }
            extras
                .frame(width: width)
                .position(x: width / 2, y: centerY + guideSide / 2 + 34)
        }
        .frame(width: width, height: height + topInset)
        .clipShape(CurvedBottom(centerY: topInset, radiusY: height, widthRatio: 0.95))
        .offset(y: -topInset)
        .animation(Motion.fade, value: live)
    }

    // MARK: Guide

    private var guide: some View {
        let side = guideSide
        let color = live ? Color.white : theme.accent
        return ZStack {
            ScanCorners(corner: 25.6, radius: 12.8)
                .stroke(color, style: StrokeStyle(lineWidth: 3, lineCap: .butt))
        }
        .frame(width: side, height: side)
        .background {
            if live {
                // Dim everything outside the guide.
                Rectangle()
                    .fill(Color.black.opacity(0.28))
                    .frame(width: 4000, height: 4000)
                    .mask {
                        ZStack {
                            Rectangle()
                            RoundedRectangle(cornerRadius: 14.4, style: .continuous)
                                .frame(width: side, height: side)
                                .blendMode(.destinationOut)
                        }
                        .compositingGroup()
                    }
                    .allowsHitTesting(false)
            }
        }
        .accessibilityHidden(true)
    }

    // MARK: State

    private var cameraState: some View {
        VStack(spacing: 9.6) {
            IconView(.camera, width: 49, height: 36.75)
                .foregroundStyle(theme.ink)
                .opacity(0.5)
                .accessibilityHidden(true)
            Text(note)
                .font(.lexend(12))
                .foregroundStyle(theme.muted)
                .multilineTextAlignment(.center)
                .lineSpacing(4)
                .accessibilityIdentifier("camera-note")
            if case .problem(let problem) = status, problem.retryable {
                Button(action: onRetry) {
                    Text("Try camera again")
                        .font(.lexend(12))
                        .foregroundStyle(theme.inverse)
                        .padding(.horizontal, 14.4).padding(.vertical, 8.8)
                        .background(Capsule().fill(theme.accent))
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("camera-retry")
            }
        }
    }

    private var note: String {
        switch status {
        case .starting: "Opening camera…"
        case .live: ""
        case .problem(let problem): problem.message
        }
    }

    // MARK: Native extras

    private var extras: some View {
        VStack(spacing: 8) {
            if !message.isEmpty {
                Text(message)
                    .font(.lexend(12))
                    .foregroundStyle(theme.ink)
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)
                    .padding(.horizontal, 9.6).padding(.vertical, 7.2)
                    .background(RoundedRectangle(cornerRadius: 11.2, style: .continuous).fill(theme.page))
                    .frame(maxWidth: min(320, width * 0.8))
                    .accessibilityIdentifier("camera-message")
            }
            HStack(spacing: 8) {
                Button(action: readNFC) {
                    pill(symbol: "wave.3.right", title: "NFC")
                }
                .buttonStyle(.pressableFlat)
                .accessibilityLabel("Read a contact via NFC")
                .accessibilityIdentifier("nfc-read")
                PhotosPicker(selection: $photoItem, matching: .images) {
                    pill(symbol: "photo", title: "QR from photo")
                }
                .buttonStyle(.pressableFlat)
                .accessibilityLabel("Scan a QR code from a photo")
                .accessibilityIdentifier("qr-photo")
            }
        }
        .onChange(of: photoItem) { _, item in readPhoto(item) }
    }

    private func pill(symbol: String, title: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 12, weight: .semibold))
            Text(title).font(.lexend(12, .semibold))
        }
        .foregroundStyle(theme.ink)
        .padding(.horizontal, 12).frame(height: 32)
        .background(Capsule().fill(theme.page.opacity(0.85)))
    }

    private func readNFC() {
        Haptics.tap()
        message = ""
        NFCContactReader.shared.read(onText: { text in
            if !onCode(text, "nfc") && message.isEmpty {
                message = "That tag has no contact SocialHub can read."
            }
        }, onError: { text in
            message = text
        })
    }

    private func readPhoto(_ item: PhotosPickerItem?) {
        guard let item else { return }
        Task { @MainActor in
            let data = try? await item.loadTransferable(type: Data.self)
            photoItem = nil
            guard let data, let text = PhotoQR.decode(data) else {
                message = "No QR code was found in that photo."
                return
            }
            if !onCode(text, "photo") && message.isEmpty {
                message = "That QR code has no contact SocialHub can read."
            }
        }
    }
}

/// The camera area's curved bottom: ellipse centred on the top edge (web clip-path ellipse).
struct CurvedBottom: Shape {
    var centerY: CGFloat
    var radiusY: CGFloat
    var widthRatio: CGFloat

    func path(in rect: CGRect) -> Path {
        let radiusX = rect.width * widthRatio
        let oval = CGRect(x: rect.midX - radiusX, y: rect.minY + centerY - radiusY, width: radiusX * 2, height: radiusY * 2)
        return Path(ellipseIn: oval).intersection(Path(rect))
    }
}

/// Four rounded scan corners (3pt, 25.6pt long, 12.8pt radius), drawn inside the frame.
struct ScanCorners: Shape {
    var corner: CGFloat
    var radius: CGFloat

    func path(in rect: CGRect) -> Path {
        let inset = rect.insetBy(dx: 1.5, dy: 1.5)
        let length = corner - 1.5
        let r = radius - 1.5
        var path = Path()
        // Top left
        path.move(to: CGPoint(x: inset.minX, y: inset.minY + length))
        path.addLine(to: CGPoint(x: inset.minX, y: inset.minY + r))
        path.addQuadCurve(to: CGPoint(x: inset.minX + r, y: inset.minY), control: CGPoint(x: inset.minX, y: inset.minY))
        path.addLine(to: CGPoint(x: inset.minX + length, y: inset.minY))
        // Top right
        path.move(to: CGPoint(x: inset.maxX - length, y: inset.minY))
        path.addLine(to: CGPoint(x: inset.maxX - r, y: inset.minY))
        path.addQuadCurve(to: CGPoint(x: inset.maxX, y: inset.minY + r), control: CGPoint(x: inset.maxX, y: inset.minY))
        path.addLine(to: CGPoint(x: inset.maxX, y: inset.minY + length))
        // Bottom right
        path.move(to: CGPoint(x: inset.maxX, y: inset.maxY - length))
        path.addLine(to: CGPoint(x: inset.maxX, y: inset.maxY - r))
        path.addQuadCurve(to: CGPoint(x: inset.maxX - r, y: inset.maxY), control: CGPoint(x: inset.maxX, y: inset.maxY))
        path.addLine(to: CGPoint(x: inset.maxX - length, y: inset.maxY))
        // Bottom left
        path.move(to: CGPoint(x: inset.minX + length, y: inset.maxY))
        path.addLine(to: CGPoint(x: inset.minX + r, y: inset.maxY))
        path.addQuadCurve(to: CGPoint(x: inset.minX, y: inset.maxY - r), control: CGPoint(x: inset.minX, y: inset.maxY))
        path.addLine(to: CGPoint(x: inset.minX, y: inset.maxY - length))
        return path
    }
}
