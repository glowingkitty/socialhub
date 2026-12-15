// iPhone and iPad: the composer's camera button opens the system camera with photo and video
// (web PostComposer.tsx: `<input type="file" accept="image/*,video/*" capture="environment">`,
// which iOS Safari opens as the camera with both modes). A photo goes through the photo
// preparation, a recorded video through the same video preparation as a chosen one (3-minute
// limit; the camera stops recording at 3 minutes too). The camera UI is the system's (allowed
// difference: an OS-owned flow). macOS keeps the inline camera (web desktop `CameraPreview`).
//
// Web counterparts: frontend/src/lib/components/PostComposer.tsx (camera input, CameraPreview)
#if os(iOS)
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import SocialHubKit

struct SystemPostCamera: UIViewControllerRepresentable {
    let onPhoto: (Data) -> Void
    let onVideo: (URL) -> Void
    let onClose: () -> Void
    /// A video message after an unanswered video call: front camera, video only, at most this long.
    var videoMessageSeconds: Int?

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.mediaTypes = [UTType.image.identifier, UTType.movie.identifier]
        picker.cameraCaptureMode = .photo
        picker.videoQuality = .typeHigh
        picker.videoMaximumDuration = PostMediaLimits.maxVideoSeconds
        if let seconds = videoMessageSeconds {
            picker.mediaTypes = [UTType.movie.identifier]
            picker.cameraCaptureMode = .video
            picker.videoMaximumDuration = TimeInterval(seconds)
            if UIImagePickerController.isCameraDeviceAvailable(.front) { picker.cameraDevice = .front }
        }
        picker.delegate = context.coordinator
        picker.accessibilityLabel = videoMessageSeconds == nil ? L10n.Composer.a11yTakePhoto : L10n.Chats.a11yCamera
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {
        context.coordinator.parent = self
    }

    @MainActor
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        var parent: SystemPostCamera
        init(_ parent: SystemPostCamera) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            let type = (info[.mediaType] as? String).flatMap { UTType($0) }
            if type?.conforms(to: .movie) == true, let recorded = info[.mediaURL] as? URL {
                // The picker removes its file when it closes: keep an own copy for the preparation
                // (PostComposerModel deletes it once the video is prepared).
                let copy = FileManager.default.temporaryDirectory
                    .appendingPathComponent(UUID().uuidString)
                    .appendingPathExtension(recorded.pathExtension.isEmpty ? "mov" : recorded.pathExtension)
                if (try? FileManager.default.copyItem(at: recorded, to: copy)) != nil { parent.onVideo(copy) }
            } else if let image = (info[.editedImage] ?? info[.originalImage]) as? UIImage,
                      let data = image.jpegData(compressionQuality: 0.95) {
                parent.onPhoto(data)
            }
            parent.onClose()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.onClose()
        }
    }
}
#endif
