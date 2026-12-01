// نظام الملفات الخاص بالتطبيق: كل المسارات داخل مجلد Documents في حاوية التطبيق، ولا يُسمح بالخروج منه.
import Foundation
import UniformTypeIdentifiers

struct FileItem: Identifiable, Hashable {
    var id: String { url.path }
    let url: URL
    let name: String
    let isDirectory: Bool
    let size: Int64
    let modified: Date

    var type: UTType? { UTType(filenameExtension: url.pathExtension) }

    var kind: FileKind { FileKind.of(url: url, isDirectory: isDirectory) }
}

enum FileKind {
    case folder, image, video, audio, pdf, text, html, archive, other

    static func of(url: URL, isDirectory: Bool) -> FileKind {
        if isDirectory { return .folder }
        let ext = url.pathExtension.lowercased()
        if ["html", "htm", "xhtml"].contains(ext) { return .html }
        if ["txt", "md", "json", "log", "csv", "xml", "swift", "js", "css", "py", "sh", "yml", "yaml", "ini", "conf", "plist", "srt", "vtt"].contains(ext) { return .text }
        guard let t = UTType(filenameExtension: ext) else { return .other }
        if t.conforms(to: .image) { return .image }
        if t.conforms(to: .movie) || t.conforms(to: .video) { return .video }
        if t.conforms(to: .audio) { return .audio }
        if t.conforms(to: .pdf) { return .pdf }
        if t.conforms(to: .archive) { return .archive }
        if t.conforms(to: .text) || t.conforms(to: .sourceCode) { return .text }
        return .other
    }

    var icon: String {
        switch self {
        case .folder: return "folder"
        case .image: return "photo"
        case .video: return "film"
        case .audio: return "waveform"
        case .pdf: return "doc.richtext"
        case .text: return "doc.text"
        case .html: return "globe"
        case .archive: return "archivebox"
        case .other: return "doc"
        }
    }
}

enum FileError: LocalizedError {
    case outsideRoot, notFound(String), exists(String), notDirectory(String), isDirectory(String), invalidName

    var errorDescription: String? {
        switch self {
        case .outsideRoot: return tr("path is outside the sandbox", "المسار خارج حاوية التطبيق")
        case .notFound(let p): return tr("\(p): no such file or directory", "\(p): لا يوجد ملف أو مجلد بهذا الاسم")
        case .exists(let p): return tr("\(p): already exists", "\(p): موجود من قبل")
        case .notDirectory(let p): return tr("\(p): not a directory", "\(p): ليس مجلدًا")
        case .isDirectory(let p): return tr("\(p): is a directory", "\(p): مجلد (استخدم rm -r)")
        case .invalidName: return tr("invalid name", "اسم غير صالح")
        }
    }
}

final class FileStore {
    static let shared = FileStore()
    private let fm = FileManager.default

    let root: URL

    private init() {
        root = fm.urls(for: .documentDirectory, in: .userDomainMask)[0].standardizedFileURL
        // مجلدات البداية
        for name in ["Downloads", "Notes"] {
            try? fm.createDirectory(at: root.appendingPathComponent(name), withIntermediateDirectories: true)
        }
        refreshReadme()
    }

    private static let readmeEN = """
    NEXUS TERM — PRIVATE SANDBOX
    ============================
    This storage lives only inside the app.
    Browser downloads are saved in /Downloads.
    Type `help` in the terminal for available commands.
    """

    private static let readmeAR = """
    NEXUS TERM — مساحة خاصة
    ============================
    هذه المساحة موجودة داخل التطبيق فقط.
    تنزيلات المتصفح تُحفظ في /Downloads.
    اكتب help في الطرفية لعرض الأوامر.
    """

    /// ملف README.txt الافتراضي يتبع لغة التطبيق، ولا يُمس إذا عدّله المستخدم.
    func refreshReadme() {
        let readme = root.appendingPathComponent("README.txt")
        let wanted = AppSettings.shared.arabic ? Self.readmeAR : Self.readmeEN
        if let current = try? String(contentsOf: readme, encoding: .utf8) {
            let isDefault = current == Self.readmeEN || current == Self.readmeAR
                || (current.contains("NEXUS TERM — PRIVATE SANDBOX") && current.contains("اكتب help أو مساعدة"))
            guard isDefault, current != wanted else { return }
        }
        try? wanted.write(to: readme, atomically: true, encoding: .utf8)
    }

    var downloads: URL { root.appendingPathComponent("Downloads", isDirectory: true) }

    /// المسار الظاهر للمستخدم، مثل /Downloads/file.txt
    func displayPath(_ url: URL) -> String {
        let r = norm(root)
        let p = norm(url)
        if p == r { return "/" }
        if p.hasPrefix(r + "/") { return String(p.dropFirst(r.count)) }
        return "/"
    }

    /// مسار موحّد دون البادئة /private (في iOS المجلد /var رابط إلى /private/var).
    private func norm(_ url: URL) -> String {
        var p = url.standardizedFileURL.path
        if p.hasPrefix("/private/") { p.removeFirst("/private".count) }
        while p.count > 1 && p.hasSuffix("/") { p.removeLast() }
        return p
    }

    func isInside(_ url: URL) -> Bool {
        let p = norm(url)
        let r = norm(root)
        return p == r || p.hasPrefix(r + "/")
    }

    /// يحلّ مسارًا نسبيًا أو مطلقًا (بالنسبة لجذر الحاوية) انطلاقًا من مجلد حالي.
    func resolve(_ path: String, from cwd: URL) throws -> URL {
        let trimmed = path.trimmingCharacters(in: .whitespaces)
        var comps: [String]
        if trimmed.hasPrefix("/") || trimmed.hasPrefix("~") {
            comps = []
        } else {
            let rel = displayPath(cwd)
            comps = rel.split(separator: "/").map(String.init)
        }
        var rest = trimmed
        if rest.hasPrefix("~") { rest.removeFirst() }
        for part in rest.split(separator: "/").map(String.init) {
            switch part {
            case "", ".": continue
            case "..": if !comps.isEmpty { comps.removeLast() }
            default: comps.append(part)
            }
        }
        var url = root
        for c in comps { url.appendPathComponent(c) }
        url = url.standardizedFileURL
        guard isInside(url) else { throw FileError.outsideRoot }
        return url
    }

    func exists(_ url: URL) -> (exists: Bool, isDir: Bool) {
        var isDir: ObjCBool = false
        let e = fm.fileExists(atPath: url.path, isDirectory: &isDir)
        return (e, isDir.boolValue)
    }

    func list(_ dir: URL, showHidden: Bool = false) throws -> [FileItem] {
        guard isInside(dir) else { throw FileError.outsideRoot }
        let st = exists(dir)
        guard st.exists else { throw FileError.notFound(displayPath(dir)) }
        guard st.isDir else { throw FileError.notDirectory(displayPath(dir)) }
        let keys: [URLResourceKey] = [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey]
        let urls = try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys,
                                              options: showHidden ? [] : [.skipsHiddenFiles])
        return urls.map { u in
            let v = try? u.resourceValues(forKeys: Set(keys))
            return FileItem(url: u, name: u.lastPathComponent, isDirectory: v?.isDirectory ?? false,
                            size: Int64(v?.fileSize ?? 0), modified: v?.contentModificationDate ?? Date())
        }
        .sorted { a, b in
            if a.isDirectory != b.isDirectory { return a.isDirectory }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }

    func validName(_ name: String) -> Bool {
        let n = name.trimmingCharacters(in: .whitespaces)
        return !n.isEmpty && n != "." && n != ".." && !n.contains("/")
    }

    @discardableResult
    func makeDirectory(_ url: URL) throws -> URL {
        guard isInside(url) else { throw FileError.outsideRoot }
        if exists(url).exists { throw FileError.exists(displayPath(url)) }
        try fm.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func touch(_ url: URL) throws {
        guard isInside(url) else { throw FileError.outsideRoot }
        if exists(url).exists {
            try fm.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
        } else {
            guard fm.createFile(atPath: url.path, contents: Data()) else { throw FileError.notFound(displayPath(url)) }
        }
    }

    func delete(_ url: URL) throws {
        guard isInside(url), norm(url) != norm(root) else { throw FileError.outsideRoot }
        guard exists(url).exists else { throw FileError.notFound(displayPath(url)) }
        try fm.removeItem(at: url)
    }

    func move(_ from: URL, to: URL) throws {
        guard isInside(from), isInside(to), norm(from) != norm(root) else { throw FileError.outsideRoot }
        guard exists(from).exists else { throw FileError.notFound(displayPath(from)) }
        var dest = to
        if exists(to).isDir { dest = to.appendingPathComponent(from.lastPathComponent) }
        if exists(dest).exists { throw FileError.exists(displayPath(dest)) }
        try fm.moveItem(at: from, to: dest)
    }

    func copy(_ from: URL, to: URL) throws {
        guard isInside(from), isInside(to) else { throw FileError.outsideRoot }
        guard exists(from).exists else { throw FileError.notFound(displayPath(from)) }
        var dest = to
        if exists(to).isDir { dest = to.appendingPathComponent(from.lastPathComponent) }
        if exists(dest).exists { throw FileError.exists(displayPath(dest)) }
        try fm.copyItem(at: from, to: dest)
    }

    func rename(_ url: URL, to newName: String) throws -> URL {
        guard validName(newName) else { throw FileError.invalidName }
        let dest = url.deletingLastPathComponent().appendingPathComponent(newName.trimmingCharacters(in: .whitespaces))
        guard isInside(dest) else { throw FileError.outsideRoot }
        if exists(dest).exists { throw FileError.exists(displayPath(dest)) }
        try fm.moveItem(at: url, to: dest)
        return dest
    }

    func readText(_ url: URL, limit: Int = 64 * 1024) throws -> String {
        guard isInside(url) else { throw FileError.outsideRoot }
        let st = exists(url)
        guard st.exists else { throw FileError.notFound(displayPath(url)) }
        guard !st.isDir else { throw FileError.isDirectory(displayPath(url)) }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: limit) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    func write(_ text: String, to url: URL, append: Bool) throws {
        guard isInside(url) else { throw FileError.outsideRoot }
        if exists(url).isDir { throw FileError.isDirectory(displayPath(url)) }
        let data = Data(text.utf8)
        if append, exists(url).exists {
            let h = try FileHandle(forWritingTo: url)
            defer { try? h.close() }
            try h.seekToEnd()
            try h.write(contentsOf: data)
        } else {
            try data.write(to: url, options: .atomic)
        }
    }

    /// اسم متاح داخل مجلد، بإضافة رقم إن كان الاسم مستخدمًا.
    func uniqueURL(in dir: URL, name: String) -> URL {
        var candidate = dir.appendingPathComponent(name)
        guard exists(candidate).exists else { return candidate }
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        var i = 2
        repeat {
            candidate = dir.appendingPathComponent(ext.isEmpty ? "\(base) (\(i))" : "\(base) (\(i)).\(ext)")
            i += 1
        } while exists(candidate).exists
        return candidate
    }

    func sizeOfItem(_ url: URL) -> Int64 {
        let st = exists(url)
        if !st.isDir {
            return Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        var total: Int64 = 0
        if let e = fm.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey]) {
            for case let u as URL in e {
                total += Int64((try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            }
        }
        return total
    }
}
