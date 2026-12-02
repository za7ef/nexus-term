// مدير الملفات الداخلي: يعرض ملفات حاوية التطبيق فقط، مع إنشاء مجلد وملف وإعادة تسمية ونسخ وحذف ومعاينة داخلية.
import SwiftUI
import QuickLookThumbnailing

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
    @AppStorage("filesViewMode") private var viewModeRaw = FilesViewMode.list.rawValue
    @AppStorage("filesSortMode") private var sortRaw = FilesSortMode.name.rawValue
    // السحب والإفلات: كل المواقع بإحداثيات الشاشة (global) لأنها هندسية ولا تنقلب في الواجهة العربية
    @State private var frames: [String: CGRect] = [:]
    @State private var upFrame: CGRect = .zero
    @State private var dragging: FileItem?
    @State private var dragPoint: CGPoint = .zero
    @State private var dragMoved = false
    @State private var hover: DropTarget?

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

    private var viewMode: FilesViewMode { FilesViewMode(rawValue: viewModeRaw) ?? .list }
    private var sortMode: FilesSortMode { FilesSortMode(rawValue: sortRaw) ?? .name }

    enum DropTarget: Equatable { case folder(String), up, reorder(String) }

    var body: some View {
        let t = settings.theme
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                Button { goUp() } label: { Image(systemName: "arrow.up") }
                    .buttonStyle(HUDButtonStyle(active: hover == .up)).disabled(atRoot)
                    .shadow(color: hover == .up ? t.accent : .clear, radius: 8)
                    .background(GeometryReader { g in
                        Color.clear.onAppear { upFrame = g.frame(in: .global) }
                            .onChange(of: g.frame(in: .global)) { _, f in upFrame = f }
                    })
                Text(fs.displayPath(router.filesPath))
                    .font(Mono.font(12, .semibold)).foregroundStyle(t.accent)
                    .lineLimit(1).truncationMode(.head)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button { showViewMenu() } label: { Image(systemName: viewMode.icon) }
                    .buttonStyle(HUDButtonStyle())
                    .accessibilityLabel(tr("View and sort", "العرض والترتيب"))
                    .background(FrameReader(id: "viewButton"))
                Button { showAddMenu() } label: { Image(systemName: "plus") }
                    .buttonStyle(HUDButtonStyle())
                    .background(FrameReader(id: "addButton"))
            }
            if let error {
                Text(error).font(Mono.font(10)).foregroundStyle(t.accent)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            ScrollView {
              VStack(spacing: 0) {
                if items.isEmpty {
                    Text(tr("EMPTY DIRECTORY", "المجلد فارغ")).font(Mono.font(11)).foregroundStyle(t.dim).padding(.top, 30)
                }
                switch viewMode {
                case .list:
                    LazyVStack(spacing: 2) {
                        ForEach(items) { item in cell(item) { listRow(item) } }
                    }
                case .medium, .large:
                    let size: CGFloat = viewMode == .large ? 104 : 74
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: size, maximum: size + 30), spacing: 6)], spacing: 8) {
                        ForEach(items) { item in cell(item) { gridCell(item, size: size) } }
                    }
                    .padding(.top, 2)
                }
              }
            }
            .scrollDisabled(dragging != nil)
            HStack {
                Text("\(items.count) \(tr("ITEMS", "عنصر"))").font(Mono.font(9))
                Spacer()
                Text(sortMode.title).font(Mono.font(9))
                Text("·").font(Mono.font(9))
                Text(tr("SANDBOX: PRIVATE", "الحاوية: خاصة")).font(Mono.font(9))
            }
            .foregroundStyle(t.dim)
        }
        .onPreferenceChange(FrameKey.self) { frames.merge($0) { _, new in new } }
        .overlay { dragGhost }
        .onAppear(perform: reload)
        .onChange(of: router.filesPath) { _, _ in reload() }
        .onChange(of: sortRaw) { _, _ in reload() }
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
        .overlay { dialogs }
        .animation(.easeOut(duration: 0.15), value: prompt == nil && pendingDelete == nil)
    }

    private var atRoot: Bool { fs.displayPath(router.filesPath) == "/" }

    @ViewBuilder private var dialogs: some View {
        let t = settings.theme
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

    // MARK: - قوائم الشريط

    private func showAddMenu() {
        var list: [HUDMenuItem] = [
            HUDMenuItem(title: tr("New folder", "مجلد جديد"), icon: "folder.badge.plus") { promptText = ""; prompt = .newFolder },
            HUDMenuItem(title: tr("New text file", "ملف نصي جديد"), icon: "doc.badge.plus") { promptText = "note.txt"; prompt = .newFile },
        ]
        if let clip = clipboard {
            list.append(HUDMenuItem(title: tr("Paste ", "لصق ") + clip.lastPathComponent, icon: "doc.on.clipboard") { paste(clip) })
        }
        list += [
            HUDMenuItem(title: tr("Import from Files", "استيراد من الملفات"), icon: "square.and.arrow.down") { importSource = .files },
            HUDMenuItem(title: tr("Import from Photos", "استيراد من الصور"), icon: "photo.on.rectangle") { importSource = .photos },
            HUDMenuItem(title: tr("Refresh", "تحديث"), icon: "arrow.clockwise") { reload() },
        ]
        HUDMenuCenter.shared.show(title: "", items: list, anchor: globalFrame("addButton"))
    }

    private func showViewMenu() {
        var list = FilesViewMode.allCases.map { m in
            HUDMenuItem(title: (m == viewMode ? "● " : "○ ") + m.title, icon: m.icon) { viewModeRaw = m.rawValue }
        }
        list += FilesSortMode.allCases.map { m in
            HUDMenuItem(title: (m == sortMode ? "● " : "○ ") + tr("Sort: ", "ترتيب: ") + m.title, icon: m.icon) { sortRaw = m.rawValue }
        }
        HUDMenuCenter.shared.show(title: tr("VIEW", "العرض"), items: list, anchor: globalFrame("viewButton"))
    }

    private func globalFrame(_ id: String) -> CGRect { FrameReader.global[id] ?? CGRect(x: 200, y: 120, width: 1, height: 1) }

    private func itemMenu(_ item: FileItem) {
        var list = [HUDMenuItem(title: tr("Open", "فتح"), icon: item.isDirectory ? "folder" : "eye") { open(item) }]
        if item.kind == .html {
            list.append(HUDMenuItem(title: tr("Open in browser", "فتح في المتصفح"), icon: "globe") { router.openURL(item.url, newTab: true) })
        }
        list += [
            HUDMenuItem(title: tr("Rename", "إعادة التسمية"), icon: "pencil") { promptText = item.name; prompt = .rename(item) },
            HUDMenuItem(title: tr("Copy", "نسخ"), icon: "doc.on.doc") { clipboard = item.url; router.showToast(tr("COPIED: ", "تم النسخ: ") + item.name) },
            HUDMenuItem(title: tr("Delete", "حذف"), icon: "trash", destructive: true) { pendingDelete = item },
        ]
        HUDMenuCenter.shared.show(title: item.name, items: list, anchor: FrameReader.global["item:" + item.id] ?? .zero)
    }

    // MARK: - الخلايا

    /// غلاف كل عنصر: النقر يفتح، الضغط المطوّل ثم السحب ينقل/يرتّب، والضغط المطوّل بلا حركة يفتح القائمة.
    private func cell<C: View>(_ item: FileItem, @ViewBuilder _ content: () -> C) -> some View {
        let t = settings.theme
        let isTarget = hover == .folder(item.id)
        let isReorder = hover == .reorder(item.id)
        return content()
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(t.accent, lineWidth: isTarget ? 1.5 : 0))
            .shadow(color: isTarget ? t.accent.opacity(0.8) : .clear, radius: 8)
            .overlay(alignment: .top) {
                if isReorder { Rectangle().fill(t.accent).frame(height: 2).shadow(color: t.accent, radius: 4).offset(y: -2) }
            }
            .opacity(dragging?.id == item.id ? 0.35 : 1)
            .background(GeometryReader { g in
                Color.clear.preference(key: FrameKey.self, value: [item.id: g.frame(in: .global)])
            })
            .background(FrameReader(id: "item:" + item.id))
            .contentShape(Rectangle())
            .onTapGesture { open(item) }
            .gesture(
                LongPressGesture(minimumDuration: 0.4)
                    .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .global))
                    .onChanged { v in
                        switch v {
                        case .second(true, let drag):
                            if dragging == nil {
                                dragging = item
                                dragMoved = false
                                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                            }
                            if let drag {
                                dragPoint = drag.location
                                if !dragMoved && hypot(drag.translation.width, drag.translation.height) > 8 {
                                    dragMoved = true
                                    SoundFX.shared.play(.scan, volume: 0.4)
                                }
                                if dragMoved { updateHover(drag.location, dragged: item) }
                            }
                        default: break
                        }
                    }
                    .onEnded { _ in endDrag(item) }
            )
    }

    private func listRow(_ item: FileItem) -> some View {
        let t = settings.theme
        return HStack(spacing: 10) {
            FileThumb(item: item, size: 22)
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
    }

    private func gridCell(_ item: FileItem, size: CGFloat) -> some View {
        let t = settings.theme
        return VStack(spacing: 4) {
            FileThumb(item: item, size: size - 22)
                .frame(width: size - 14, height: size - 14)
            Text(item.name).font(Mono.font(size > 80 ? 10 : 9)).lineLimit(2).multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
        }
        .foregroundStyle(t.accent)
        .padding(5)
        .frame(maxWidth: .infinity)
        .background(t.faint.opacity(0.5))
    }

    @ViewBuilder private var dragGhost: some View {
        if let d = dragging, dragMoved {
            let t = settings.theme
            HStack(spacing: 6) {
                FileThumb(item: d, size: 18)
                Text(d.name).font(Mono.font(11, .semibold)).lineLimit(1)
            }
            .foregroundStyle(t.accent)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(t.background.opacity(0.95))
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(t.accent, lineWidth: 1))
            .shadow(color: t.accent.opacity(0.6), radius: 8)
            .fixedSize()
            .environment(\.layoutDirection, settings.arabic ? .rightToLeft : .leftToRight)
            .overlayPosition(global: CGPoint(x: dragPoint.x, y: dragPoint.y - 30))
            .allowsHitTesting(false)
            // الموضع بإحداثيات هندسية ثابتة حتى يتبع الإصبع في الواجهة العربية
            .environment(\.layoutDirection, .leftToRight)
        }
    }

    // MARK: - منطق السحب

    private func updateHover(_ p: CGPoint, dragged: FileItem) {
        var target: DropTarget?
        if !atRoot && upFrame.insetBy(dx: -6, dy: -6).contains(p) {
            target = .up
        } else if let it = items.first(where: { candidate in
            candidate.id != dragged.id && (frames[candidate.id]?.contains(p) ?? false)
        }) {
            target = it.isDirectory ? .folder(it.id) : .reorder(it.id)
        }
        if target != hover {
            hover = target
            if target != nil { UISelectionFeedbackGenerator().selectionChanged() }
        }
    }

    private func endDrag(_ item: FileItem) {
        defer { dragging = nil; hover = nil; dragMoved = false }
        guard dragging != nil else { return }
        if !dragMoved {
            itemMenu(item)
            return
        }
        switch hover {
        case .up:
            moveItem(item, into: router.filesPath.deletingLastPathComponent())
        case .folder(let id):
            if let f = items.first(where: { $0.id == id }) { moveItem(item, into: f.url) }
        case .reorder(let id):
            reorder(item, before: id)
        case nil:
            SoundFX.shared.play(.denied, volume: 0.3)
        }
    }

    private func moveItem(_ item: FileItem, into dir: URL) {
        perform { try fs.move(item.url, to: dir) }
        if error == nil {
            SoundFX.shared.play(.granted, volume: 0.5)
            router.showToast(tr("MOVED: ", "نُقل: ") + item.name + " → " + dir.lastPathComponent)
        }
    }

    private func reorder(_ item: FileItem, before id: String) {
        var names = items.map(\.name)
        guard let from = names.firstIndex(of: item.name), let target = items.first(where: { $0.id == id }) else { return }
        names.remove(at: from)
        let to = names.firstIndex(of: target.name) ?? names.count
        names.insert(item.name, at: to)
        FilesOrder.set(names, for: fs.displayPath(router.filesPath))
        sortRaw = FilesSortMode.manual.rawValue
        withAnimation(.easeOut(duration: 0.2)) { reload() }
        SoundFX.shared.play(.stdout, volume: 0.4)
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
            items = sorted(try fs.list(router.filesPath))
            error = nil
        } catch {
            items = []
            self.error = tr("ERR: ", "خطأ: ") + error.localizedDescription
            if !fs.isInside(router.filesPath) { router.filesPath = fs.root }
        }
    }

    private func sorted(_ list: [FileItem]) -> [FileItem] {
        let dirsFirst: (FileItem, FileItem) -> Bool? = { a, b in a.isDirectory != b.isDirectory ? a.isDirectory : nil }
        switch sortMode {
        case .name:
            return list
        case .date:
            return list.sorted { dirsFirst($0, $1) ?? ($0.modified > $1.modified) }
        case .size:
            return list.sorted { dirsFirst($0, $1) ?? ($0.size > $1.size) }
        case .manual:
            let order = FilesOrder.get(fs.displayPath(router.filesPath))
            let rank = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
            return list.enumerated().sorted { x, y in
                let rx = rank[x.element.name] ?? Int.max, ry = rank[y.element.name] ?? Int.max
                return rx != ry ? rx < ry : x.offset < y.offset
            }.map(\.element)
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

enum FilesViewMode: String, CaseIterable {
    case list, medium, large
    var title: String {
        switch self {
        case .list: return tr("List", "قائمة")
        case .medium: return tr("Medium icons", "أيقونات متوسطة")
        case .large: return tr("Large icons", "أيقونات كبيرة")
        }
    }
    var icon: String {
        switch self {
        case .list: return "list.bullet"
        case .medium: return "square.grid.3x3"
        case .large: return "square.grid.2x2"
        }
    }
}

enum FilesSortMode: String, CaseIterable {
    case name, date, size, manual
    var title: String {
        switch self {
        case .name: return tr("Name", "الاسم")
        case .date: return tr("Date", "التاريخ")
        case .size: return tr("Size", "الحجم")
        case .manual: return tr("Manual", "يدوي")
        }
    }
    var icon: String {
        switch self {
        case .name: return "textformat"
        case .date: return "calendar"
        case .size: return "internaldrive"
        case .manual: return "hand.draw"
        }
    }
}

/// الترتيب اليدوي محفوظ لكل مجلد (بأسماء العناصر).
enum FilesOrder {
    private static let key = "filesManualOrder"
    static func get(_ folder: String) -> [String] {
        (UserDefaults.standard.dictionary(forKey: key) as? [String: [String]])?[folder] ?? []
    }
    static func set(_ names: [String], for folder: String) {
        var all = (UserDefaults.standard.dictionary(forKey: key) as? [String: [String]]) ?? [:]
        all[folder] = names
        UserDefaults.standard.set(all, forKey: key)
    }
}

private struct FrameKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

/// يحفظ الإطار العام لعنصر حتى تظهر القائمة بجانبه.
struct FrameReader: View {
    @MainActor static var global: [String: CGRect] = [:]
    let id: String
    var body: some View {
        GeometryReader { g in
            Color.clear
                .onAppear { FrameReader.global[id] = g.frame(in: .global) }
                .onChange(of: g.frame(in: .global)) { _, f in FrameReader.global[id] = f }
        }
    }
}

/// أيقونة العنصر، مع مصغّر حقيقي للصور والفيديو.
struct FileThumb: View {
    let item: FileItem
    let size: CGFloat
    @State private var image: UIImage?
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
                    .frame(width: size, height: size).clipped()
                    .overlay(RoundedRectangle(cornerRadius: 2).stroke(settings.theme.dim, lineWidth: 0.6))
            } else {
                Image(systemName: item.kind.icon)
                    .font(.system(size: max(size * 0.55, 12)))
                    .frame(width: size, height: size)
            }
        }
        .task(id: item.id + "\(Int(size))") {
            guard size >= 20, item.kind == .image || item.kind == .video else { image = nil; return }
            image = await ThumbCache.shared.thumb(item.url, size: size)
        }
    }
}

@MainActor
final class ThumbCache {
    static let shared = ThumbCache()
    private let cache = NSCache<NSString, UIImage>()

    func thumb(_ url: URL, size: CGFloat) async -> UIImage? {
        let key = "\(url.path)#\(Int(size))" as NSString
        if let c = cache.object(forKey: key) { return c }
        let scale = UIScreen.main.scale
        let req = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: size, height: size), scale: scale, representationTypes: .thumbnail)
        guard let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: req) else { return nil }
        cache.setObject(rep.uiImage, forKey: key)
        return rep.uiImage
    }
}

extension View {
    /// يضع العنصر عند نقطة بإحداثيات الشاشة داخل حاوية بإحداثيات LTR ثابتة.
    func overlayPosition(global p: CGPoint) -> some View {
        GeometryReader { g in
            let o = g.frame(in: .global).origin
            self.position(x: p.x - o.x, y: p.y - o.y)
        }
        .environment(\.layoutDirection, .leftToRight)
    }
}
