// The scan screen: the camera fills the large curved top area (live QR scanning, or the
// no-camera state with "Try camera again"), scan corners, "Tap via NFC or scan QR code", the
// instruction, the one search field ("Search SocialHub username": links, usernames, numbers,
// people), "Or", and the bottom sheet "Swipe up / to enter a contact" whose circle peeks in
// below. The drag on the sheet drives the scanner ↔ form progress (AddContactScreen): with a
// `layout` the content lifts and fades and the sheet's circle travels up into the form's
// header circle. No Close button: the back button at the top left ("‹ People") leaves.
// Native-only: NFC reading.
//
// Geometry (402×874 web phone, measured): lower block 323pt from the camera's bottom edge,
// instruction +18, search 46pt high at +18 (width − 62, max 400), "Or" 164pt (10.25rem, moved
// up apart from the sheet) and the sheet (587pt circle) 92pt above the bottom; the camera area
// is clipped by ellipse(95% 100% at 50% 0).
//
// Web counterparts: frontend/src/lib/pages/AddContactPage.tsx (scanner section),
// frontend/src/lib/pages/AddContactPage.css, frontend/src/lib/qr-scanner.ts,
// frontend/src/lib/reveal-flow.ts
import SwiftUI
import SocialHubKit

extension AddContactScreen {
    static let lowerHeight: CGFloat = 323
    static let orOffset: CGFloat = 164
    static let sheetHeight: CGFloat = 92
    static let cameraMinimum: CGFloat = 200
    /// Short landscape: the camera keeps room for its message; the screen scrolls to the search
    /// below it (web landscape.css `--scan-camera-min: 15rem`).
    static let shortCameraMinimum: CGFloat = 240

    /// The scanner; with `layout` (during the transition) its content lifts out and fades and
    /// the sheet's circle travels up.
    func scanner(_ layout: RevealFlow.Layout?, panelHeight: CGFloat) -> some View {
        GeometryReader { proxy in
            let short = screen.shortLandscape
            let height = short ? max(proxy.size.height, Self.lowerHeight + Self.shortCameraMinimum) : proxy.size.height
            let width = proxy.size.width
            let cameraHeight = max(short ? Self.shortCameraMinimum : Self.cameraMinimum, height - Self.lowerHeight)
            let lift = CGFloat(layout?.scannerOffset ?? 0)
            let fade = layout?.scannerOpacity ?? 1
            let stack = ZStack(alignment: .top) {
                theme.page.opacity(layout == nil ? 1 : 0)
                CameraArea(status: cameraStatus, active: mode == .scan && !transitioning, message: $message,
                           width: width, height: cameraHeight, topInset: proxy.safeAreaInsets.top,
                           onCode: { text, via in scanned(text, via: via) },
                           onProblem: { problem in cameraStatus = .problem(problem) },
                           onRetry: { cameraAttempt += 1 })
                    .offset(y: lift).opacity(fade)
                    .zIndex(1)
                    // While the camera looks for a code, a guest with a name registers its device
                    // (speed after a scan, Marco 23 Dec): nothing waits on it after the scan.
                    .task(id: mode == .scan) {
                        guard mode == .scan else { return }
                        await model.guest.live?.prepareForScan()
                    }
                header(width: width)
                    .offset(y: lift).opacity(fade)
                    .zIndex(3)
                lowerBlock(width: width)
                    .padding(.top, cameraHeight + 18)
                    .offset(y: lift).opacity(fade)
                    .zIndex(6)
                Text(L10n.AddContact.or)
                    .font(.lexend(14, .bold))
                    .foregroundStyle(theme.muted)
                    .frame(width: width)
                    .offset(y: height - Self.orOffset + lift)
                    .opacity(fade)
                    .accessibilityHidden(true)
                    .zIndex(5)
                bottomSheet(height: height, width: width, layout: layout, panelHeight: panelHeight)
                    .zIndex(5)
            }
            .frame(width: width, height: height, alignment: .top)
            if short {
                ScrollView { stack }.scrollIndicators(.hidden)
            } else {
                stack
            }
        }
        .task(id: cameraTaskKey) { await startCamera() }
    }

    private var cameraTaskKey: String { "\(mode == .scan && !transitioning)-\(cameraAttempt)" } // i18n-ignore

    private func startCamera() async {
        guard mode == .scan, !transitioning else { return }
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
        return Text(L10n.AddContact.scanTitleNfc)
            .font(.lexend(14, .bold))
            .foregroundStyle(live ? Color.white : theme.muted)
            .shadow(color: live ? Color.black.opacity(0.6) : .clear, radius: 1.5, x: 0, y: 1)
            .frame(width: width)
            .padding(.top, 44)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("add-contact-scanner-title")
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
                    Text(L10n.AddContact.scanPlatformInstruction(platform: platformName))
                } else {
                    Text(GuestPreviewLabel.enabled ? L10n.AddContact.scanInstruction : L10n.AddContact.scanInstructionOr)
                }
            }
            .font(.lexend(14, .bold))
            .foregroundStyle(theme.muted)
            .multilineTextAlignment(.center)
            .lineSpacing(2.8)
            .frame(width: width)
            if !GuestPreviewLabel.enabled || scanPlatform != nil {
                searchField
                    .frame(width: fieldWidth)
                    .overlay(alignment: .topLeading) {
                        entryResults
                            .frame(width: fieldWidth)
                            .offset(y: 46 + 8)
                    }
            }
            if scanPlatform == nil && draft == nil && query.isEmpty {
                Button { importingSignal = true } label: {
                    Text(L10n.AddContact.importInstead).font(.lexend(12.5)).underline()
                        .foregroundStyle(theme.ink)
                }
                .buttonStyle(.pressableFlat)
                .padding(.top, -12)
                .accessibilityIdentifier("signal-open")
            }
        }
        .frame(width: width, alignment: .top)
    }

    private var searchPlaceholder: String {
        guard let scanPlatform else { return L10n.AddContact.searchUsername }
        return scanPlatform == .whatsapp ? L10n.AddContact.platformUsernameOrNumber(platform: platformName) : L10n.AddContact.platformUsername(platform: platformName)
    }

    private var searchField: some View {
        TextField(scanPlatform == nil ? L10n.AddContact.searchUsername : L10n.AddContact.enterPlatformUsername(platform: platformName),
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
        // A pasted live connection code (the Mac has no live camera scanner).
        if scanPlatform == nil, model.guest.isLive, ConnectionQR.parse(query) != nil {
            scanned(query, via: "paste")
            return
        }
        if let scanPlatform {
            if let platformLink { accept(platformLink, via: "paste") }
            else if !query.trimmingCharacters(in: .whitespaces).isEmpty { chooseTyped(scanPlatform) }
            return
        }
        guard let input else { return }
        switch input {
        case .link(let parsed): accept(parsed, via: "paste")
        case .socialHubLink(let person): select(person)
        case .handle, .phone: entryError = L10n.AddContact.chooseAppError
        default: break
        }
    }

    @ViewBuilder
    private var entryResults: some View {
        VStack(spacing: 8) {
            if let scanPlatform, !query.trimmingCharacters(in: .whitespaces).isEmpty {
                let shown = platformLink?.platform ?? scanPlatform.platform
                let trimmed = query.trimmingCharacters(in: .whitespaces)
                let value = platformLink.map { ContactLinks.displayText($0.label) } ?? (trimmed.hasPrefix("@") || scanPlatform == .whatsapp ? trimmed : "@" + trimmed)
                detectedButton(icon: shown, text: L10n.AddContact.addAccount(platform: shown.displayName, account: value), action: submitEntry)
            }
            if case .link(let parsed)? = input {
                detectedButton(icon: parsed.platform, text: L10n.AddContact.addAccount(platform: parsed.platform.displayName, account: ContactLinks.displayText(parsed.label))) {
                    accept(parsed, via: "paste")
                }
            }
            if case .socialHubLink(let person)? = input {
                Button { select(person) } label: {
                    HStack(spacing: 9.6) {
                        PersonPhoto(person: person, size: 32)
                        Text(L10n.AddContact.openOnSocialHub(name: person.name)).font(.lexend(13.6, .semibold)).foregroundStyle(theme.ink)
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
                .accessibilityLabel(L10n.AddContact.a11yWhichApp)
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
                Text(L10n.AddContact.noResults)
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
                            PersonPhoto(person: person, size: 38.4)
                            VStack(alignment: .leading, spacing: 3.2) {
                                Text(person.name).font(.lexend(12, .bold)).foregroundStyle(theme.ink)
                                Text(verbatim: "@\(person.handle) · \(person.location)").font(.lexend(9.6)) // i18n-ignore: user content.foregroundStyle(theme.ink)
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
        .accessibilityLabel(L10n.AddContact.a11ySearchResults)
    }

    // MARK: Sheet

    private func bottomSheet(height: CGFloat, width: CGFloat, layout: RevealFlow.Layout?, panelHeight: CGFloat) -> some View {
        let top = height - Self.sheetHeight
        // While moving, the text of where the move started (no flip mid-way).
        let backToForm = transitioning ? sheetBackToForm : draft != nil
        return VStack(spacing: 2.4) {
            if backToForm {
                Text(L10n.AddContact.backToEditing)
            } else {
                Text(L10n.AddContact.swipeUp)
                Text(L10n.AddContact.toEnterContact)
            }
        }
        .font(.lexend(16, .bold))
        .foregroundStyle(theme.muted)
        .shadow(color: theme.buttonShadow, radius: 1, x: 0, y: 2)
        .opacity(layout?.sheetTextOpacity ?? 1)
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
        .opacity(layout?.sheetOpacity ?? 1)
        .offset(y: top + CGFloat(layout?.circleOffset ?? 0))
        .onTapGesture { if !transitioning { openFromSheet() } }
        .gesture(revealDrag(height: panelHeight))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(backToForm ? L10n.AddContact.backToEditing : L10n.AddContact.a11yAddManually)
        .accessibilityHint(backToForm ? "" : L10n.AddContact.a11yManualHint)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { if !transitioning { openFromSheet() } }
        .accessibilityIdentifier("manual-entry")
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
                    .accessibilityLabel(L10n.AddContact.a11yCameraPreview)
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
                    Text(L10n.AddContact.cameraRetry)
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
        case .starting: L10n.AddContact.cameraOpening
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
                .accessibilityLabel(L10n.AddContact.a11yReadNfc)
                .accessibilityIdentifier("nfc-read")
            }
        }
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
                message = L10n.AddContact.nfcNoContact
            }
        }, onError: { text in
            message = text
        })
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
