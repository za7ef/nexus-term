// مدير الملفات الداخلي: يعرض ملفات حاوية التطبيق فقط، مع إنشاء مجلد وملف وإعادة تسمية ونسخ وحذف ومعاينة داخلية.
import SwiftUI

struct FilesView: View {
    @ObservedObject private var router = Router.shared
    @EnvironmentObject private var settings: AppSettings
    @State private var items: [FileItem] = []
    @State private var error: String?
    @State private var prompt: NamePrompt?
    @State private var promptText = ""
    @State private var promptFocused = false
    @State private var pendingDelete: FileItem?
    @State private var clipboard: URL?
    @State private var importSource: ImportSource?

    private let fs = FileStore.shared

    enum NamePrompt: Identifiable {
        case newFolder, newFile, rename(FileItem)
        var id: String {
            switch self {
            case .newFolder: return "folder"
            case .newFile: return "file"
            case .rename(let f): return "rename-" + f.id
            }
        }
        var title: String {
            switch self {
            case .newFolder: return tr("New folder", "مجلد جديد")
            case .newFile: return tr("New text file", "ملف نصي جديد")
            case .rename: return tr("Rename", "إعادة التسمية")
            }
        }
    }

    var body: some View {
        let t = settings.theme
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                Button { goUp() } label: { Image(systemName: "arrow.up") }
                    .buttonStyle(HUDButtonStyle()).disabled(fs.displayPath(router.filesPath) == "/")
                Text(fs.displayPath(router.filesPath))
                    .font(Mono.font(12, .semibold)).foregroundStyle(t.accent)
                    .lineLimit(1).truncationMode(.head)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Menu {
                    Button { promptText = ""; prompt = .newFolder } label: { Label(tr("New folder", "مجلد جديد"), systemImage: "folder.badge.plus") }
                    Button { promptText = "note.txt"; prompt = .newFile } label: { Label(tr("New text file", "ملف نصي جديد"), systemImage: "doc.badge.plus") }
                    if let clip = clipboard {
                        Button { paste(clip) } label: { Label(tr("Paste ", "لصق ") + clip.lastPathComponent, systemImage: "doc.on.clipboard") }
                    }
                    Button { importSource = .files } label: { Label(tr("Import from Files", "استيراد من الملفات"), systemImage: "square.and.arrow.down") }
                    Button { importSource = .photos } label: { Label(tr("Import from Photos", "استيراد من الصور"), systemImage: "photo.on.rectangle") }
                    Button { reload() } label: { Label(tr("Refresh", "تحديث"), systemImage: "arrow.clockwise") }
                } label: { Image(systemName: "plus") }
                    .buttonStyle(HUDButtonStyle())
            }
            if let error {
                Text(error).font(Mono.font(10)).foregroundStyle(t.accent)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            ScrollView {
                LazyVStack(spacing: 2) {
                    if items.isEmpty {
                        Text(tr("EMPTY DIRECTORY", "المجلد فارغ")).font(Mono.font(11)).foregroundStyle(t.dim).padding(.top, 30)
                    }
                    ForEach(items) { item in
                        row(item)
                    }
                }
            }
            HStack {
                Text("\(items.count) \(tr("ITEMS", "عنصر"))").font(Mono.font(9))
                Spacer()
                Text(tr("SANDBOX: PRIVATE", "الحاوية: خاصة")).font(Mono.font(9))
            }
            .foregroundStyle(t.dim)
        }
        .onAppear(perform: reload)
        .onChange(of: router.filesPath) { _, _ in reload() }
        .sheet(item: $importSource) { src in
            let done: (Int) -> Void = { n in
                importSource = nil
                reload()
                if n > 0 { router.showToast(tr("IMPORTED \(n) FILE(S)", "تم استيراد \(n) ملف")); SoundFX.shared.play(.granted, volume: 0.5) }
                else if n == 0 { router.showToast(tr("IMPORT FAILED", "تعذّر الاستيراد")) }
            }
            switch src {
            case .files: DocumentImportPicker(destination: router.filesPath, onDone: done).ignoresSafeArea()
            case .photos: PhotoImportPicker(destination: router.filesPath, onDone: done).ignoresSafeArea()
            }
        }
        .overlay {
            if let p = prompt {
                HUDDialog(title: p.title) {
                    AppTextField(text: $promptText, placeholder: tr("Name", "الاسم"), fontSize: 13, returnKey: .done,
                                 focused: $promptFocused) { commitPrompt() }
                        .frame(height: 22)
                        .padding(.horizontal, 8).padding(.vertical, 5)
                        .background(t.faint)
                        .overlay(RoundedRectangle(cornerRadius: 3).stroke(t.accent, lineWidth: 1))
                    HStack(spacing: 10) {
                        Button { prompt = nil } label: { Text(tr("Cancel", "إلغاء")).frame(maxWidth: .infinity) }
                            .buttonStyle(HUDButtonStyle())
                        Button { commitPrompt() } label: { Text(tr("Save", "حفظ")).frame(maxWidth: .infinity) }
                            .buttonStyle(HUDButtonStyle(active: true))
                    }
                }
                .onAppear { promptFocused = true }
            } else if let f = pendingDelete {
                HUDDialog(title: tr("Delete \(f.name)?", "حذف \(f.name)؟")) {
                    Text(tr("This cannot be undone.", "لا يمكن استرجاع الملف بعد حذفه.")).font(Mono.font(11)).foregroundStyle(t.accent.opacity(0.7))
                    HStack(spacing: 10) {
                        Button { pendingDelete = nil } label: { Text(tr("Cancel", "إلغاء")).frame(maxWidth: .infinity) }
                            .buttonStyle(HUDButtonStyle())
                        Button {
                            perform { try fs.delete(f.url) }
                            pendingDelete = nil
                        } label: { Text(tr("Delete", "حذف")).frame(maxWidth: .infinity) }
                            .buttonStyle(HUDButtonStyle(active: true))
                    }
                }
            }
        }
        .animation(.easeOut(duration: 0.15), value: prompt == nil && pendingDelete == nil)
    }

    private func row(_ item: FileItem) -> some View {
        let t = settings.theme
        return HStack(spacing: 10) {
            Image(systemName: item.kind.icon).frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).font(Mono.font(12)).lineLimit(1)
                Text(item.isDirectory ? tr("DIR", "مجلد") : formatBytes(Double(item.size)))
                    .font(Mono.font(9)).foregroundStyle(t.accent.opacity(0.55))
            }
            Spacer()
            Text(item.modified, format: .dateTime.year().month(.twoDigits).day(.twoDigits))
                .font(Mono.font(9)).foregroundStyle(t.accent.opacity(0.45))
        }
        .foregroundStyle(t.accent)
        .padding(.vertical, 6).padding(.horizontal, 8)
        .background(t.faint.opacity(0.5))
        .contentShape(Rectangle())
        .onTapGesture { open(item) }
        .contextMenu {
            Button { open(item) } label: { Label(tr("Open", "فتح"), systemImage: "eye") }
            if item.kind == .html {
                Button { router.openURL(item.url, newTab: true) } label: { Label(tr("Open in browser", "فتح في المتصفح"), systemImage: "globe") }
            }
            Button { promptText = item.name; prompt = .rename(item) } label: { Label(tr("Rename", "إعادة التسمية"), systemImage: "pencil") }
            Button { clipboard = item.url; router.showToast(tr("COPIED: ", "تم النسخ: ") + item.name) } label: { Label(tr("Copy", "نسخ"), systemImage: "doc.on.doc") }
            Button(role: .destructive) { pendingDelete = item } label: { Label(tr("Delete", "حذف"), systemImage: "trash") }
        }
    }

    private func open(_ item: FileItem) {
        if item.isDirectory {
            SoundFX.shared.play(.folder, volume: 0.6)
            router.filesPath = item.url
        } else {
            SoundFX.shared.play(.expand, volume: 0.5)
            router.preview(item.url)
        }
    }

    private func goUp() {
        guard fs.displayPath(router.filesPath) != "/" else { return }
        SoundFX.shared.play(.folder, volume: 0.6)
        router.filesPath = router.filesPath.deletingLastPathComponent()
    }

    private func reload() {
        do {
            items = try fs.list(router.filesPath)
            error = nil
        } catch {
            items = []
            self.error = tr("ERR: ", "خطأ: ") + error.localizedDescription
            if !fs.isInside(router.filesPath) { router.filesPath = fs.root }
        }
    }

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
            error = nil
        } catch {
            self.error = tr("ERR: ", "خطأ: ") + error.localizedDescription
            SoundFX.shared.play(.error, volume: 0.5)
        }
        reload()
    }

    private func paste(_ source: URL) {
        perform { try fs.copy(source, to: fs.uniqueURL(in: router.filesPath, name: source.lastPathComponent)) }
    }

    private func commitPrompt() {
        let name = promptText.trimmingCharacters(in: .whitespaces)
        guard let p = prompt else { return }
        prompt = nil
        guard fs.validName(name) else { error = tr("ERR: invalid name", "خطأ: اسم غير صالح"); return }
        switch p {
        case .newFolder:
            perform { _ = try fs.makeDirectory(router.filesPath.appendingPathComponent(name)) }
        case .newFile:
            perform { try fs.touch(router.filesPath.appendingPathComponent(name)) }
        case .rename(let item):
            perform { _ = try fs.rename(item.url, to: name) }
        }
    }
}

/// نافذة صغيرة بنمط الواجهة بدل التنبيهات الرمادية في iOS.
struct HUDDialog<Content: View>: View {
    let title: String
    @ViewBuilder var content: () -> Content
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()
            Panel(title: title) {
                VStack(alignment: .leading, spacing: 12) { content() }.padding(.top, 4)
            }
            .frame(maxWidth: 340)
            .background(settings.theme.background)
            .padding(24)
        }
        .transition(.opacity)
    }
}
