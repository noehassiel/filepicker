import Foundation
import PhotosUI
import UIKit
import UniformTypeIdentifiers

/// Camera capture and photo-library selection, presented on the TOPMOST
/// view controller.
///
/// ## Why this exists alongside nativephp/mobile-camera
///
/// That plugin presents on the window's bare `rootViewController` without
/// walking the presentation chain. UIKit ignores `present()` on a controller
/// that is already presenting, silently — so its camera and gallery pickers
/// do nothing at all when launched from a `<native:bottom-sheet>`, which is
/// exactly where an "attach" menu lives. Reported upstream as
/// NativePHP/mobile-camera#11; until it lands, these two carry the load.
///
/// Everything here emits the plugin's existing `FilesPicked` event with the
/// same `{files: [...]}` payload as the document picker. A captured photo IS
/// a file as far as the app is concerned, so consumers need no new listener
/// and no new branch — swapping backends changes nothing above the bridge.
///
/// iOS only. Android's camera goes through `registerForActivityResult`
/// launchers, which start an Activity and are unaffected by the bug, so the
/// app keeps using nativephp/mobile-camera there rather than carrying a
/// second Kotlin implementation of something that already works.

// MARK: - Shared helpers

enum MediaCaptureSupport {
    /// Durable home for captured media. The system hands us URLs in tmp/,
    /// which is reaped whenever iOS feels like it — and an upload queued in
    /// the outbox may not drain for hours.
    static func storageDirectory() -> URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("FilePicker", isDirectory: true)

        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        return dir
    }

    /// The controller actually on screen. The whole point of this file: a
    /// sheet, an alert, or a sheet over a sheet all become the presenter,
    /// instead of being something we collide with.
    static func topViewController() -> UIViewController? {
        guard let windowScene = UIApplication.shared.connectedScenes
            .first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene,
            let rootVC = windowScene.windows.first(where: { $0.isKeyWindow })?.rootViewController else {
            return nil
        }

        var topVC = rootVC
        while let presented = topVC.presentedViewController {
            topVC = presented
        }

        return topVC
    }

    static func descriptor(for url: URL) -> [String: Any] {
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0

        return [
            "path": url.path,
            "name": url.lastPathComponent,
            "mimeType": FilePickerDelegate.mimeType(for: url),
            "size": size ?? 0,
        ]
    }

    /// One event shape for every source, so PHP has a single listener.
    static func emit(files: [[String: Any]]) {
        DispatchQueue.main.async {
            LaravelBridge.shared.send?(
                "Noehassiel\\FilePicker\\Events\\FilesPicked",
                ["files": files]
            )
        }
    }

    static func emitCancelled() {
        DispatchQueue.main.async {
            LaravelBridge.shared.send?(
                "Noehassiel\\FilePicker\\Events\\FilePickerCancelled",
                [:]
            )
        }
    }
}

// MARK: - Camera

/// Retained for the same reason FilePickerDelegate is: UIKit holds picker
/// delegates weakly, and a local one dies before the user takes the shot.
class CameraCaptureDelegate: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    static let shared = CameraCaptureDelegate()

    func imagePickerController(
        _ picker: UIImagePickerController,
        didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
    ) {
        picker.dismiss(animated: true)

        guard let image = (info[.editedImage] as? UIImage) ?? (info[.originalImage] as? UIImage),
              let data = image.jpegData(compressionQuality: 0.85) else {
            MediaCaptureSupport.emitCancelled()

            return
        }

        let target = MediaCaptureSupport.storageDirectory()
            .appendingPathComponent(UUID().uuidString + ".jpg")

        guard (try? data.write(to: target)) != nil else {
            MediaCaptureSupport.emitCancelled()

            return
        }

        MediaCaptureSupport.emit(files: [MediaCaptureSupport.descriptor(for: target)])
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
        picker.dismiss(animated: true)
        MediaCaptureSupport.emitCancelled()
    }
}

// MARK: - Photo library

class MediaPickerDelegate: NSObject, PHPickerViewControllerDelegate {
    static let shared = MediaPickerDelegate()

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)

        guard !results.isEmpty else {
            MediaCaptureSupport.emitCancelled()

            return
        }

        // Each item loads asynchronously and the temp URL is valid only
        // inside its completion, so every file is copied there and the
        // group reports once they have all landed. Emitting per item would
        // give PHP N events for one selection.
        let group = DispatchGroup()
        let lock = NSLock()
        var files: [[String: Any]] = []

        for result in results {
            let provider = result.itemProvider

            let typeId = provider.hasItemConformingToTypeIdentifier(UTType.movie.identifier)
                ? UTType.movie.identifier
                : UTType.image.identifier

            group.enter()

            provider.loadFileRepresentation(forTypeIdentifier: typeId) { url, _ in
                defer { group.leave() }

                guard let url else {
                    return
                }

                let name = provider.suggestedName.map { $0 + "." + url.pathExtension } ?? url.lastPathComponent
                let target = MediaCaptureSupport.storageDirectory()
                    .appendingPathComponent(UUID().uuidString + "-" + name)

                // Copy, not move: the URL points into a system-owned
                // sandbox we do not get to mutate.
                guard (try? FileManager.default.copyItem(at: url, to: target)) != nil else {
                    return
                }

                lock.lock()
                files.append(MediaCaptureSupport.descriptor(for: target))
                lock.unlock()
            }
        }

        group.notify(queue: .main) {
            if files.isEmpty {
                MediaCaptureSupport.emitCancelled()

                return
            }

            MediaCaptureSupport.emit(files: files)
        }
    }
}

// MARK: - Bridge functions

extension FilePickerFunctions {

    /// Open the camera for a single photo.
    ///
    /// Returns: { presented: Bool }. The photo arrives as a FilesPicked
    /// event carrying one file; a cancel arrives as FilePickerCancelled.
    class CapturePhoto: BridgeFunction {
        func execute(parameters: [String: Any]) throws -> [String: Any] {
            guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
                // The simulator has no camera. Reported rather than
                // swallowed, so PHP can say so instead of looking broken.
                return BridgeResponse.error(code: "CAMERA_UNAVAILABLE", message: "This device has no camera available.")
            }

            guard let topVC = MediaCaptureSupport.topViewController() else {
                return BridgeResponse.error(code: "NO_VIEW_CONTROLLER", message: "Cannot present the camera.")
            }

            DispatchQueue.main.async {
                let picker = UIImagePickerController()
                picker.sourceType = .camera
                picker.mediaTypes = [UTType.image.identifier]
                picker.cameraCaptureMode = .photo
                picker.delegate = CameraCaptureDelegate.shared
                topVC.present(picker, animated: true)
            }

            return BridgeResponse.success(data: ["presented": true])
        }
    }

    /// Open the photo library.
    ///
    /// Parameters:
    /// - multiple: Bool (default true)
    /// - maxItems: Int (default 10; 0 = unlimited)
    /// - mediaType: String — "images", "videos" or "all" (default "images")
    ///
    /// Returns: { presented: Bool }. Selection arrives as FilesPicked.
    class PickMedia: BridgeFunction {
        func execute(parameters: [String: Any]) throws -> [String: Any] {
            let multiple = parameters["multiple"] as? Bool ?? true
            let maxItems = parameters["maxItems"] as? Int ?? 10
            let mediaType = (parameters["mediaType"] as? String ?? "images").lowercased()

            guard let topVC = MediaCaptureSupport.topViewController() else {
                return BridgeResponse.error(code: "NO_VIEW_CONTROLLER", message: "Cannot present the photo library.")
            }

            // PHPicker runs out of process and hands back only what was
            // chosen, so it needs no photo-library authorization at all —
            // hence no NSPhotoLibraryUsageDescription in the manifest.
            var configuration = PHPickerConfiguration()

            switch mediaType {
            case "videos", "video":
                configuration.filter = .videos
            case "all":
                configuration.filter = .any(of: [.images, .videos])
            default:
                configuration.filter = .images
            }

            configuration.selectionLimit = multiple ? max(0, maxItems) : 1
            configuration.preferredAssetRepresentationMode = .current

            DispatchQueue.main.async {
                let picker = PHPickerViewController(configuration: configuration)
                picker.delegate = MediaPickerDelegate.shared
                topVC.present(picker, animated: true)
            }

            return BridgeResponse.success(data: ["presented": true])
        }
    }
}
