import Foundation
import UIKit
import UniformTypeIdentifiers

/// Retained delegate — UIDocumentPickerViewController holds its delegate
/// weakly, so a locally-scoped delegate would be deallocated before the
/// user picks anything.
class FilePickerDelegate: NSObject, UIDocumentPickerDelegate {
    static let shared = FilePickerDelegate()

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        var files: [[String: Any]] = []

        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("FilePicker", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        for url in urls {
            // Picker was presented with asCopy: true, so these URLs are
            // app-owned temporary copies (no security scoping needed) —
            // but they live in tmp/, so move them somewhere durable.
            let target = dir.appendingPathComponent(UUID().uuidString + "-" + url.lastPathComponent)

            do {
                try FileManager.default.moveItem(at: url, to: target)
            } catch {
                // Fall back to a copy if the move crosses volumes.
                guard (try? FileManager.default.copyItem(at: url, to: target)) != nil else { continue }
            }

            let size = (try? FileManager.default.attributesOfItem(atPath: target.path)[.size] as? Int) ?? 0

            files.append([
                "path": target.path,
                "name": url.lastPathComponent,
                "mimeType": Self.mimeType(for: target),
                "size": size ?? 0,
            ])
        }

        DispatchQueue.main.async {
            LaravelBridge.shared.send?(
                "Noehassiel\\FilePicker\\Events\\FilesPicked",
                ["files": files]
            )
        }
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        DispatchQueue.main.async {
            LaravelBridge.shared.send?(
                "Noehassiel\\FilePicker\\Events\\FilePickerCancelled",
                [:]
            )
        }
    }

    static func mimeType(for url: URL) -> String {
        if let type = UTType(filenameExtension: url.pathExtension),
           let mime = type.preferredMIMEType {
            return mime
        }

        return "application/octet-stream"
    }
}

enum FilePickerFunctions {

    /// Present the system document picker.
    ///
    /// Parameters:
    /// - multiple: Bool (default true) — allow multi-selection
    /// - types: [String] (default any) — UTI identifiers, e.g. "com.adobe.pdf"
    ///
    /// Returns: { presented: Bool }. Selection arrives via FilesPicked /
    /// FilePickerCancelled events.
    class Open: BridgeFunction {
        func execute(parameters: [String: Any]) throws -> [String: Any] {
            let multiple = parameters["multiple"] as? Bool ?? true
            let typeIds = parameters["types"] as? [String] ?? []

            let contentTypes: [UTType] = typeIds.isEmpty
                ? [.item]
                : typeIds.compactMap { UTType($0) }

            guard let windowScene = UIApplication.shared.connectedScenes
                .first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene,
                let rootVC = windowScene.windows.first(where: { $0.isKeyWindow })?.rootViewController else {
                return BridgeResponse.error(code: "NO_VIEW_CONTROLLER", message: "Cannot present the document picker.")
            }

            var topVC = rootVC
            while let presented = topVC.presentedViewController {
                topVC = presented
            }

            DispatchQueue.main.async {
                // asCopy: true — the app receives its own temporary copies,
                // sidestepping security-scoped resource bookkeeping entirely.
                let picker = UIDocumentPickerViewController(
                    forOpeningContentTypes: contentTypes.isEmpty ? [.item] : contentTypes,
                    asCopy: true
                )
                picker.allowsMultipleSelection = multiple
                picker.delegate = FilePickerDelegate.shared
                topVC.present(picker, animated: true)
            }

            return BridgeResponse.success(data: ["presented": true])
        }
    }
}
