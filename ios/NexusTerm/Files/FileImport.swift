// استيراد باتجاه واحد: من تطبيق الملفات أو الصور إلى داخل التطبيق فقط.
// تُنسخ الملفات إلى المجلد الحالي، ولا يوجد أي تصدير أو مشاركة إلى خارج التطبيق.
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

enum ImportSource: String, Identifiable {
    case files, photos
    var id: String { rawValue }
}

enum FileImport {
    /// ينسخ ملفًا إلى المجلد باسم غير مكرر ويعيد اسمه.
    @discardableResult
    static func copyIn(_ src: URL, to dir: URL, name: String? = nil) throws -> URL {
        let dest = FileStore.shared.uniqueURL(in: dir, name: name ?? src.lastPathComponent)
        try FileManager.default.copyItem(at: src, to: dest)
        return dest
    }
}

/// منتقي المستندات في وضع الاستيراد كنسخة (asCopy) فقط.
struct DocumentImportPicker: UIViewControllerRepresentable {
    let destination: URL
    let onDone: (Int) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let vc = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)
        vc.allowsMultipleSelection = true
        vc.delegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ vc: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let parent: DocumentImportPicker
        init(_ p: DocumentImportPicker) { parent = p }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            var n = 0
            for u in urls {
                let scoped = u.startAccessingSecurityScopedResource()
                if (try? FileImport.copyIn(u, to: parent.destination)) != nil { n += 1 }
                if scoped { u.stopAccessingSecurityScopedResource() }
            }
            parent.onDone(n)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { parent.onDone(-1) }
    }
}

/// منتقي الصور والفيديو من النظام (لا يحتاج صلاحية مكتبة الصور).
struct PhotoImportPicker: UIViewControllerRepresentable {
    let destination: URL
    let onDone: (Int) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var config = PHPickerConfiguration()
        config.selectionLimit = 0
        config.filter = .any(of: [.images, .videos, .livePhotos])
        config.preferredAssetRepresentationMode = .current
        let vc = PHPickerViewController(configuration: config)
        vc.delegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ vc: PHPickerViewController, context: Context) {}

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let parent: PhotoImportPicker
        init(_ p: PhotoImportPicker) { parent = p }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            guard !results.isEmpty else { parent.onDone(-1); return }
            let dest = parent.destination
            let group = DispatchGroup()
            let lock = NSLock()
            var n = 0
            for r in results {
                let p = r.itemProvider
                let type = [UTType.movie, .image].first { p.hasItemConformingToTypeIdentifier($0.identifier) }
                guard let type else { continue }
                group.enter()
                // الملف المؤقت يُحذف بعد انتهاء الاستدعاء، فيُنسخ داخله مباشرة
                p.loadFileRepresentation(forTypeIdentifier: type.identifier) { url, _ in
                    defer { group.leave() }
                    guard let url else { return }
                    let name = (p.suggestedName ?? url.deletingPathExtension().lastPathComponent) + "." + url.pathExtension
                    if (try? FileImport.copyIn(url, to: dest, name: name)) != nil {
                        lock.lock(); n += 1; lock.unlock()
                    }
                }
            }
            group.notify(queue: .main) { self.parent.onDone(n) }
        }
    }
}
