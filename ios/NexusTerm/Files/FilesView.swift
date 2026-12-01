// مدير الملفات الداخلي: يعرض ملفات حاوية التطبيق فقط، مع إنشاء مجلد وملف وإعادة تسمية ونسخ وحذف ومعاينة داخلية.
import SwiftUI

struct FilesView: View {
    @ObservedObject private var router = Router.shared
    @EnvironmentObject private var settings: AppSettings
    @State private var items: [FileItem] = []
    @State private var error: String?
    @State private var prompt: NamePrompt?
    @State private var promptText = ""
    @State private var pendingDelete: FileItem?
    @State private var clipboard: URL?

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
            case .newFolder: return "مجلد جديد"
            case .newFile: return "ملف نصي جديد"
            case .rename: return "إعادة التسمية"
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
                    Button { promptText = ""; prompt = .newFolder } label: { Label("مجلد جديد", systemImage: "folder.badge.plus") }
                    Button { promptText = "note.txt"; prompt = .newFile } label: { Label("ملف نصي جديد", systemImage: "doc.badge.plus") }
                    if let clip = clipboard {
                        Button { paste(clip) } label: { Label("لصق \(clip.lastPathComponent)", systemImage: "doc.on.clipboard") }
                    }
                    Button { reload() } label: { Label("تحديث", systemImage: "arrow.clockwise") }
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
                        Text("EMPTY DIRECTORY").font(Mono.font(11)).foregroundStyle(t.dim).padding(.top, 30)
                    }
                    ForEach(items) { item in
                        row(item)
                    }
                }
            }
            HStack {
                Text("\(items.count) ITEMS").font(Mono.font(9))
                Spacer()
                Text("SANDBOX: PRIVATE").font(Mono.font(9))
            }
            .foregroundStyle(t.dim)
        }
        .onAppear(perform: reload)
        .onChange(of: router.filesPath) { _, _ in reload() }
        .alert(prompt?.title ?? "", isPresented: Binding(get: { prompt != nil }, set: { if !$0 { prompt = nil } })) {
            TextField("الاسم", text: $promptText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("إلغاء", role: .cancel) { prompt = nil }
            Button("حفظ") { commitPrompt() }
        }
        .confirmationDialog("حذف \(pendingDelete?.name ?? "")؟", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }), titleVisibility: .visible) {
            Button("حذف", role: .destructive) {
                if let f = pendingDelete { perform { try fs.delete(f.url) } }
                pendingDelete = nil
            }
        }
    }

    private func row(_ item: FileItem) -> some View {
        let t = settings.theme
        return HStack(spacing: 10) {
            Image(systemName: item.kind.icon).frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).font(Mono.font(12)).lineLimit(1)
                Text(item.isDirectory ? "DIR" : formatBytes(Double(item.size)))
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
            Button { open(item) } label: { Label("فتح", systemImage: "eye") }
            if item.kind == .html {
                Button { router.openURL(item.url, newTab: true) } label: { Label("فتح في المتصفح", systemImage: "globe") }
            }
            Button { promptText = item.name; prompt = .rename(item) } label: { Label("إعادة التسمية", systemImage: "pencil") }
            Button { clipboard = item.url; router.showToast("COPIED: \(item.name)") } label: { Label("نسخ", systemImage: "doc.on.doc") }
            Button(role: .destructive) { pendingDelete = item } label: { Label("حذف", systemImage: "trash") }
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
            self.error = "ERR: \(error.localizedDescription)"
            if !fs.isInside(router.filesPath) { router.filesPath = fs.root }
        }
    }

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
            error = nil
        } catch {
            self.error = "ERR: \(error.localizedDescription)"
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
        guard fs.validName(name) else { error = "ERR: invalid name"; return }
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
