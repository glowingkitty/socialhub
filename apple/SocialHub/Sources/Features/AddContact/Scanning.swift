// Native-only scanning for the add-contact screen: the live QR camera (VisionKit
// DataScannerViewController where supported, else AVFoundation metadata output), camera
// availability and permission, decoding a QR code from a chosen photo (Core Image), and
// reading an NFC NDEF URI/text record (Core NFC). Every result is raw text that goes through
// the ported contact-link parser.
//
// NFC needs the "Near Field Communication Tag Reading" entitlement and a paid team; without
// it the session fails and the screen shows a message. Simulators have no camera or NFC.
// macOS: no live scanner (the "No camera was found" state), NFC reports unavailable, and
// (no live scanner off iOS).
//
// Web counterparts: frontend/src/lib/qr-scanner.ts (camera problems and messages, scanVideo)
import SwiftUI
import SocialHubKit
import CoreImage
#if os(iOS)
import UIKit
import AVFoundation
import VisionKit
#endif
#if canImport(CoreNFC) && os(iOS)
import CoreNFC
#endif

// MARK: Camera state

enum CameraProblem: Equatable {
    case denied, missing, busy, failed, unsupported

    /// Web `cameraMessages`, worded for the app (Settings instead of browser settings).
    var message: String {
        switch self {
        case .unsupported: "This device can't open the camera. Search a username or paste a link below."
        case .denied: "Camera access was denied. Allow it in Settings, or search a username or paste a link below."
        case .missing: "No camera was found. Search a username or paste a link below."
        case .busy: "The camera is in use by another app. Close it and try again, or paste a link below."
        case .failed: "The camera couldn't start. Search a username or paste a link below."
        }
    }

    /// "Try camera again" makes sense for these (web: not for insecure/unsupported).
    var retryable: Bool { self != .unsupported }
}

enum CameraStatus: Equatable {
    case starting, live, problem(CameraProblem)
}

@MainActor
enum CameraAccess {
    /// Checks for a camera and asks for permission once.
    static func prepare() async -> CameraProblem? {
        #if os(iOS)
        #if targetEnvironment(simulator)
        return .missing
        #else
        guard AVCaptureDevice.default(for: .video) != nil else { return .missing }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return nil
        case .notDetermined:
            let granted = await AVCaptureDevice.requestAccess(for: .video)
            return granted ? nil : .denied
        default: return .denied
        }
        #endif
        #else
        // macOS: no live QR scanner yet; show the web's no-camera state (search/paste still work).
        return .missing
        #endif
    }

    /// VisionKit's scanner (iOS 16+, A12 and later) is preferred over the AVFoundation one.
    static var dataScannerAvailable: Bool {
        #if os(iOS) && !targetEnvironment(simulator)
        return DataScannerViewController.isSupported && DataScannerViewController.isAvailable
        #else
        return false
        #endif
    }
}

// MARK: Live scanner

#if os(iOS)
/// The camera preview that reports each newly recognised QR payload.
struct QRCameraView: UIViewControllerRepresentable {
    let onCode: (String) -> Void
    let onProblem: (CameraProblem) -> Void

    func makeUIViewController(context: Context) -> UIViewController {
        if CameraAccess.dataScannerAvailable {
            return DataScannerHost(onCode: onCode, onProblem: onProblem)
        }
        return MetadataScannerController(onCode: onCode, onProblem: onProblem)
    }

    func updateUIViewController(_ controller: UIViewController, context: Context) {}

    static func dismantleUIViewController(_ controller: UIViewController, coordinator: ()) {
        (controller as? MetadataScannerController)?.stop()
        (controller as? DataScannerHost)?.stop()
    }
}

/// Hosts VisionKit's DataScannerViewController and starts it once on screen.
final class DataScannerHost: UIViewController, DataScannerViewControllerDelegate {
    private let onCode: (String) -> Void
    private let onProblem: (CameraProblem) -> Void
    private let scanner = DataScannerViewController(
        recognizedDataTypes: [.barcode(symbologies: [.qr])],
        qualityLevel: .balanced,
        recognizesMultipleItems: false,
        isHighFrameRateTrackingEnabled: false,
        isPinchToZoomEnabled: true,
        isGuidanceEnabled: false,
        isHighlightingEnabled: false
    )

    init(onCode: @escaping (String) -> Void, onProblem: @escaping (CameraProblem) -> Void) {
        self.onCode = onCode
        self.onProblem = onProblem
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        scanner.delegate = self
        addChild(scanner)
        scanner.view.frame = view.bounds
        scanner.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(scanner.view)
        scanner.didMove(toParent: self)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !scanner.isScanning else { return }
        do { try scanner.startScanning() } catch { onProblem(.failed) }
    }

    func stop() {
        if scanner.isScanning { scanner.stopScanning() }
    }

    func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
        for item in addedItems {
            if case .barcode(let barcode) = item, let text = barcode.payloadStringValue, !text.isEmpty {
                onCode(text)
                return
            }
        }
    }

    func dataScanner(_ dataScanner: DataScannerViewController, becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable) {
        onProblem(.busy)
    }
}

/// Receives AVFoundation metadata on the main queue (kept off the view controller so the
/// delegate needs no actor isolation).
final class MetadataReceiver: NSObject, AVCaptureMetadataOutputObjectsDelegate {
    var handler: ((String) -> Void)?

    func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject], from connection: AVCaptureConnection) {
        for object in metadataObjects {
            if let code = object as? AVMetadataMachineReadableCodeObject, code.type == .qr,
               let text = code.stringValue, !text.isEmpty {
                handler?(text)
                return
            }
        }
    }
}

/// Fallback scanner: AVCaptureSession + AVCaptureMetadataOutput (.qr) with a preview layer.
final class MetadataScannerController: UIViewController {
    private let onCode: (String) -> Void
    private let onProblem: (CameraProblem) -> Void
    private let session = AVCaptureSession()
    private let receiver = MetadataReceiver()
    private var preview: AVCaptureVideoPreviewLayer?
    private var configured = false

    init(onCode: @escaping (String) -> Void, onProblem: @escaping (CameraProblem) -> Void) {
        self.onCode = onCode
        self.onProblem = onProblem
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        configured = configure()
    }

    private func configure() -> Bool {
        let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
            ?? AVCaptureDevice.default(for: .video)
        guard let device else { onProblem(.missing); return false }
        guard let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) else {
            onProblem(.failed); return false
        }
        session.beginConfiguration()
        session.addInput(input)
        let output = AVCaptureMetadataOutput()
        guard session.canAddOutput(output) else {
            session.commitConfiguration()
            onProblem(.failed); return false
        }
        session.addOutput(output)
        receiver.handler = { [weak self] text in self?.onCode(text) }
        output.setMetadataObjectsDelegate(receiver, queue: .main)
        if output.availableMetadataObjectTypes.contains(.qr) { output.metadataObjectTypes = [.qr] }
        session.commitConfiguration()

        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        layer.frame = view.bounds
        view.layer.addSublayer(layer)
        preview = layer
        return true
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        preview?.frame = view.bounds
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard configured, !session.isRunning else { return }
        let session = self.session
        DispatchQueue.global(qos: .userInitiated).async { session.startRunning() }
    }

    func stop() {
        let session = self.session
        DispatchQueue.global(qos: .userInitiated).async { if session.isRunning { session.stopRunning() } }
    }
}
#endif

// MARK: NFC

/// Reads one NDEF message (URI or text record) by tapping another phone or a tag.
@MainActor
final class NFCContactReader {
    static let shared = NFCContactReader()

    /// Why NFC cannot read here, in plain words (nil when it can).
    /// Core NFC reports `readingAvailable == false` both on devices without a reader and when the
    /// signed build lacks the "NFC Tag Reading" entitlement, so on an iPhone the likely cause is
    /// the build's provisioning profile.
    var unavailableReason: String? {
        #if targetEnvironment(simulator)
        return "NFC needs a real iPhone: the simulator has no NFC reader. Scan the QR code or search below."
        #elseif canImport(CoreNFC) && os(iOS)
        if NFCNDEFReaderSession.readingAvailable { return nil }
        if UIDevice.current.userInterfaceIdiom != .phone {
            return "This device has no NFC reader (only iPhones do). Scan the QR code or search below."
        }
        return "NFC reading isn't enabled in this build: its provisioning profile needs the NFC Tag Reading capability. Scan the QR code or search below."
        #else
        return "This device has no NFC reader. Scan the QR code or search below."
        #endif
    }

    /// Kept for callers that need one generic line.
    static let unavailableMessage = "NFC isn't available on this device. Scan the QR code or search below."

    var isAvailable: Bool { unavailableReason == nil }

    #if canImport(CoreNFC) && os(iOS)
    private var session: NFCNDEFReaderSession?
    private var delegate: NFCSessionDelegate?
    #endif

    /// Starts a reading session; `onText` gets the first URI/text payload, `onError` a message.
    func read(onText: @escaping (String) -> Void, onError: @escaping (String) -> Void) {
        if let reason = unavailableReason { onError(reason); return }
        #if canImport(CoreNFC) && os(iOS)
        let delegate = NFCSessionDelegate(
            onText: { text in DispatchQueue.main.async { onText(text) } },
            onError: { message in DispatchQueue.main.async { onError(message) } }
        )
        let session = NFCNDEFReaderSession(delegate: delegate, queue: nil, invalidateAfterFirstRead: true)
        session.alertMessage = "Hold your iPhone near the other phone or the SocialHub tag."
        self.delegate = delegate
        self.session = session
        session.begin()
        #endif
    }
}

#if canImport(CoreNFC) && os(iOS)
final class NFCSessionDelegate: NSObject, NFCNDEFReaderSessionDelegate {
    private let onText: (String) -> Void
    private let onError: (String) -> Void
    private var delivered = false

    init(onText: @escaping (String) -> Void, onError: @escaping (String) -> Void) {
        self.onText = onText
        self.onError = onError
    }

    func readerSession(_ session: NFCNDEFReaderSession, didDetectNDEFs messages: [NFCNDEFMessage]) {
        for message in messages {
            for record in message.records {
                if let url = record.wellKnownTypeURIPayload() {
                    deliver(url.absoluteString)
                    return
                }
                let (text, _) = record.wellKnownTypeTextPayload()
                if let text, !text.isEmpty {
                    deliver(text)
                    return
                }
            }
        }
        onError("This tag has no link or text SocialHub can read.")
    }

    private func deliver(_ text: String) {
        guard !delivered else { return }
        delivered = true
        onText(text)
    }

    func readerSession(_ session: NFCNDEFReaderSession, didInvalidateWithError error: Error) {
        guard !delivered else { return }
        if let nfcError = error as? NFCReaderError {
            switch nfcError.code {
            case .readerSessionInvalidationErrorFirstNDEFTagRead, .readerSessionInvalidationErrorUserCanceled:
                return
            case .readerErrorUnsupportedFeature:
                onError("This iPhone can't read NFC tags. Scan the QR code or search below.")
                return
            case .readerErrorSecurityViolation:
                onError("NFC reading isn't enabled in this build: its provisioning profile needs the NFC Tag Reading capability.")
                return
            default:
                break
            }
        }
        onError("NFC reading stopped. Try again or scan the QR code.")
    }
}
#endif
