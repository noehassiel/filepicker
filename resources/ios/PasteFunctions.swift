import Foundation
import ObjectiveC
import UIKit
import UniformTypeIdentifiers

/// Pasting images and files into a text field, for chat composers.
///
/// A text field only pastes text. With `AcceptPaste` on, the edit menu's
/// Paste (and ⌘V on a hardware keyboard) instead hands any images or files
/// on the clipboard to PHP as `FilesPasted`, in the same `{path, name,
/// mimeType, size}` shape as `FilesPicked`, and leaves the text alone.
/// A clipboard holding only text pastes as it always did.
///
/// It hooks `paste(_:)` on UITextView and UITextField rather than reading
/// the clipboard from a button: a paste the user started from the edit menu
/// never shows iOS's "Allow Paste" prompt, and it is how people already
/// paste. `canPerformAction` adds Paste to the menu when the clipboard holds
/// an image, which a text field would otherwise hide; `hasImages` is one of
/// the checks that doesn't count as reading the clipboard.
final class FilePickerPaste {
    /// Set from PHP by the screen that wants pasted files.
    static var accepting = false

    private static var installed = false

    static func install() {
        guard !installed else { return }
        installed = true

        for cls in [UITextView.self, UITextField.self] as [AnyClass] {
            swizzle(cls, #selector(UIResponder.canPerformAction(_:withSender:)), #selector(UIView.filePicker_canPerformAction(_:withSender:)))
            swizzle(cls, #selector(UIResponderStandardEditActions.paste(_:)), #selector(UIView.filePicker_paste(_:)))
        }
    }

    /// Gives `cls` its own copy of the replacement before exchanging, so
    /// swizzling a second class never re-exchanges the first one's methods.
    private static func swizzle(_ cls: AnyClass, _ original: Selector, _ replacement: Selector) {
        guard let source = class_getInstanceMethod(cls, replacement),
              let originalMethod = class_getInstanceMethod(cls, original) else { return }

        class_addMethod(cls, replacement, method_getImplementation(source), method_getTypeEncoding(source))

        guard let ownReplacement = class_getInstanceMethod(cls, replacement) else { return }

        if class_addMethod(cls, original, method_getImplementation(ownReplacement), method_getTypeEncoding(ownReplacement)) {
            // `original` was inherited: `cls` now answers it with the
            // replacement, and the replacement calls the inherited one.
            class_replaceMethod(cls, replacement, method_getImplementation(originalMethod), method_getTypeEncoding(originalMethod))
        } else {
            method_exchangeImplementations(originalMethod, ownReplacement)
        }
    }

    /// The clipboard's images and files, one provider per item. Only called
    /// from a paste the user started, so reading it shows no prompt.
    static func fileProviders() -> [(NSItemProvider, UTType)] {
        UIPasteboard.general.itemProviders.compactMap { provider in
            guard let type = fileType(of: provider) else { return nil }
            return (provider, type)
        }
    }

    /// The first type of an item that is a file rather than text or a link.
    private static func fileType(of provider: NSItemProvider) -> UTType? {
        for identifier in provider.registeredTypeIdentifiers {
            guard let type = UTType(identifier),
                  !type.isDynamic,
                  !identifier.hasPrefix("com.apple."),
                  type.conforms(to: .data),
                  !type.conforms(to: .text),
                  !type.conforms(to: .url) else { continue }
            return type
        }

        return nil
    }

    /// Copies every file into app storage and sends them to PHP together,
    /// in clipboard order.
    static func paste(_ items: [(NSItemProvider, UTType)]) {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("FilePicker", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        var files = [[String: Any]?](repeating: nil, count: items.count)
        let lock = NSLock()
        let group = DispatchGroup()

        for (index, (provider, type)) in items.enumerated() {
            group.enter()
            provider.loadFileRepresentation(forTypeIdentifier: type.identifier) { url, _ in
                defer { group.leave() }
                // The temporary file is deleted when this returns: copy it now.
                guard let url, let file = store(url, type: type, suggestedName: provider.suggestedName, in: dir) else { return }
                lock.lock()
                files[index] = file
                lock.unlock()
            }
        }

        group.notify(queue: .main) {
            let pasted = files.compactMap { $0 }
            guard !pasted.isEmpty else { return }
            LaravelBridge.shared.send?(
                "Noehassiel\\FilePicker\\Events\\FilesPasted",
                ["files": pasted]
            )
        }
    }

    /// HEIC photos become JPEG, which every browser and the web app can show.
    private static func store(_ url: URL, type: UTType, suggestedName: String?, in dir: URL) -> [String: Any]? {
        let isHeic = type.conforms(to: .heic) || type.conforms(to: .heif)
        let outType: UTType = isHeic ? .jpeg : type
        let ext = outType.preferredFilenameExtension ?? url.pathExtension
        var base = (suggestedName?.isEmpty == false ? suggestedName! : (type.conforms(to: .image) ? "Pasted image" : "Pasted file"))
        if !ext.isEmpty, base.lowercased().hasSuffix("." + ext.lowercased()) {
            base = String(base.dropLast(ext.count + 1))
        }
        let name = ext.isEmpty ? base : base + "." + ext
        let target = dir.appendingPathComponent(UUID().uuidString + "-" + name)

        if isHeic {
            guard let image = UIImage(contentsOfFile: url.path),
                  let data = image.jpegData(compressionQuality: 0.85),
                  (try? data.write(to: target)) != nil else { return nil }
        } else {
            guard (try? FileManager.default.copyItem(at: url, to: target)) != nil else { return nil }
        }

        let size = (try? FileManager.default.attributesOfItem(atPath: target.path)[.size] as? Int) ?? 0

        return [
            "path": target.path,
            "name": name,
            "mimeType": outType.preferredMIMEType ?? "application/octet-stream",
            "size": size,
        ]
    }
}

extension UIView {
    /// After the swizzle these names swap: calling the `filePicker_` method
    /// inside runs the text field's own implementation.
    @objc func filePicker_canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if action == #selector(UIResponderStandardEditActions.paste(_:)),
           FilePickerPaste.accepting,
           isFirstResponder,
           UIPasteboard.general.hasImages {
            return true
        }

        return filePicker_canPerformAction(action, withSender: sender)
    }

    @objc func filePicker_paste(_ sender: Any?) {
        if FilePickerPaste.accepting {
            let items = FilePickerPaste.fileProviders()
            if !items.isEmpty {
                FilePickerPaste.paste(items)
                return
            }
        }

        filePicker_paste(sender)
    }
}

enum PasteFunctions {

    /// Turn pasting images and files on or off for the app's text fields.
    ///
    /// Parameters:
    /// - enabled: Bool (default true)
    ///
    /// Returns: { enabled: Bool }. Pastes arrive as FilesPasted events.
    class AcceptPaste: BridgeFunction {
        func execute(parameters: [String: Any]) throws -> [String: Any] {
            let enabled = parameters["enabled"] as? Bool ?? true

            DispatchQueue.main.async {
                FilePickerPaste.install()
                FilePickerPaste.accepting = enabled
            }

            return BridgeResponse.success(data: ["enabled": enabled])
        }
    }
}
