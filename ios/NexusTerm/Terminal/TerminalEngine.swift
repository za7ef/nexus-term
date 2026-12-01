// محرك الطرفية: أوامر مدمجة تنفَّذ داخل التطبيق. ليست طرفية نظام حقيقية، فنظام iOS لا يسمح بتشغيل shell للتطبيقات.
import Foundation
import SwiftUI

struct TermLine: Identifiable, Equatable {
    enum Kind { case input, output, error, system, accent }
    var id = UUID()
    let text: String
    let kind: Kind
}

@MainActor
final class TerminalEngine: ObservableObject {
    static let shared = TerminalEngine()

    @Published var lines: [TermLine] = []
    @Published var input: String = ""
    @Published var cwd: URL = FileStore.shared.root
    @Published var busy = false
    /// وضع المحادثة المتواصلة مع نموذج الجهاز (أمر ai).
    @Published var aiMode = false

    private(set) var history: [String] = []
    private var historyIndex: Int?
    private var runningTask: Task<Void, Never>?
    private let fs = FileStore.shared
    private let maxLines = 1500

    /// الأمر (يُكتب بالإنجليزي دائمًا)، ووصفه بالإنجليزي والعربي.
    static let commands: [(cmd: String, en: String, ar: String)] = [
        ("help", "show this list", "عرض هذه القائمة"),
        ("clear", "clear the screen", "مسح الشاشة"),
        ("sysinfo", "system overview (alias: neofetch)", "نظرة عامة على النظام (أو neofetch)"),
        ("cpu", "per-core CPU load", "حمل CPU لكل نواة"),
        ("mem", "memory usage", "استهلاك RAM"),
        ("disk", "storage usage", "استهلاك التخزين"),
        ("battery", "battery and thermal state", "البطارية والحالة الحرارية"),
        ("net", "network status and traffic", "حالة الشبكة وحركة البيانات"),
        ("ip", "local and public IP addresses", "عناوين IP المحلية والعامة"),
        ("ping <host> [n]", "HTTPS round-trip time (n requests)", "زمن الاستجابة عبر HTTPS (عدد n من الطلبات)"),
        ("nslookup <host>", "resolve a hostname", "استعلام DNS عن اسم نطاق"),
        ("curl <url>", "fetch a URL and print the start of it", "جلب رابط وعرض بدايته"),
        ("play <file>", "play audio/video in the floating player", "تشغيل صوت أو فيديو في المشغل العائم"),
        ("ai [question]", "chat with the on-device model (exit to leave)", "محادثة مع نموذج الجهاز (exit للخروج)"),
        ("open <url|file>", "open in the built-in browser / viewer", "فتح في المتصفح أو العارض الداخلي"),
        ("search <words>", "web search in the built-in browser", "بحث في الويب داخل المتصفح"),
        ("web | files | sys", "switch view", "التنقل بين الأقسام"),
        ("ls [-la] [path]", "list files", "عرض الملفات"),
        ("cd <path>", "change directory", "تغيير المجلد"),
        ("pwd", "print working directory", "عرض المجلد الحالي"),
        ("tree [path]", "directory tree", "شجرة المجلدات"),
        ("cat <file>", "print a text file", "عرض ملف نصي"),
        ("head/tail <file>", "first/last 10 lines", "أول أو آخر 10 أسطر"),
        ("touch <file>", "create an empty file", "إنشاء ملف فارغ"),
        ("mkdir <dir>", "create a directory", "إنشاء مجلد"),
        ("rm [-r] <path>", "delete a file or directory", "حذف ملف أو مجلد"),
        ("mv <from> <to>", "move or rename", "نقل أو إعادة تسمية"),
        ("cp <from> <to>", "copy", "نسخ"),
        ("du [path]", "size of a file or directory", "حجم ملف أو مجلد"),
        ("echo <text> [> file]", "print text, or write/append (>>) to a file", "طباعة نص، أو كتابته في ملف (> أو >>)"),
        ("history", "command history", "سجل الأوامر"),
        ("date | uptime | whoami | hostname | uname", "basics", "أوامر أساسية"),
        ("theme [name]", "list or switch color theme", "عرض الثيمات أو تغييره"),
        ("sound on|off", "toggle interface sounds", "تشغيل أصوات الواجهة أو إيقافها"),
        ("settings | about", "open settings / about", "فتح الإعدادات أو حول التطبيق"),
    ]

    private init() {}

    var promptPath: String {
        let p = fs.displayPath(cwd)
        return p == "/" ? "~" : "~" + p
    }

    var prompt: String { aiMode ? "ai>" : "root@nexus:\(promptPath)$" }

    func boot() {
        guard lines.isEmpty else { return }
        print(tr("NEXUS TERM — sci-fi system monitor", "NEXUS TERM — مراقب نظام بأسلوب الخيال العلمي"), .accent)
        print(tr("Built-in command shell. iOS does not allow a real system shell inside apps.",
                 "طرفية بأوامر مدمجة. نظام iOS لا يسمح للتطبيقات بتشغيل طرفية نظام حقيقية."), .system)
        print(tr("Type `help` for the command list.", "اكتب help لعرض قائمة الأوامر."), .system)
        print("")
    }

    // MARK: - الإخراج

    func print(_ text: String, _ kind: TermLine.Kind = .output) {
        for part in text.components(separatedBy: "\n") {
            lines.append(TermLine(text: part, kind: kind))
        }
        if lines.count > maxLines { lines.removeFirst(lines.count - maxLines) }
        if kind != .input { SoundFX.shared.play(.stdout, volume: 0.35, minInterval: 0.05) }
    }

    private func err(_ text: String) { print(text, .error) }

    func clear() { lines.removeAll() }

    // MARK: - الإدخال

    func type(_ s: String) {
        input += s
        historyIndex = nil
    }

    func backspace() {
        if !input.isEmpty { input.removeLast() }
    }

    func historyUp() {
        guard !history.isEmpty else { return }
        let i = max((historyIndex ?? history.count) - 1, 0)
        historyIndex = i
        input = history[i]
    }

    func historyDown() {
        guard let i = historyIndex else { return }
        if i + 1 < history.count {
            historyIndex = i + 1
            input = history[i + 1]
        } else {
            historyIndex = nil
            input = ""
        }
    }

    /// إكمال تلقائي لاسم الأمر أو اسم الملف.
    func complete() {
        let parts = input.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        if parts.count <= 1 {
            let names = Self.commandNames.filter { $0.hasPrefix(input) }
            if names.count == 1 { input = names[0] + " " }
            else if names.count > 1 { print(names.joined(separator: "  "), .system) }
            return
        }
        let last = parts.last ?? ""
        let dirPart = (last as NSString).deletingLastPathComponent
        let namePart = (last as NSString).lastPathComponent
        let prefix = last.hasSuffix("/") ? "" : namePart
        guard let dir = try? fs.resolve(last.hasSuffix("/") ? last : (dirPart.isEmpty ? "." : dirPart), from: cwd),
              let items = try? fs.list(dir) else { return }
        let matches = items.filter { $0.name.hasPrefix(prefix) }
        if matches.count == 1 {
            let m = matches[0]
            let base = last.hasSuffix("/") ? last : (dirPart.isEmpty ? "" : dirPart + "/")
            var newParts = parts
            newParts[newParts.count - 1] = base + quoteIfNeeded(m.name) + (m.isDirectory ? "/" : "")
            input = newParts.joined(separator: " ")
        } else if matches.count > 1 {
            print(matches.map { $0.name + ($0.isDirectory ? "/" : "") }.joined(separator: "  "), .system)
        }
    }

    private func quoteIfNeeded(_ s: String) -> String { s.contains(" ") ? "\"\(s)\"" : s }

    static var commandNames: [String] {
        ["help", "clear", "sysinfo", "neofetch", "cpu", "mem", "disk", "battery", "net", "ip", "ping", "nslookup", "curl",
         "open", "search", "web", "files", "sys", "term", "ls", "cd", "pwd", "tree", "cat", "head", "tail", "touch", "mkdir",
         "rm", "mv", "cp", "du", "echo", "history", "date", "uptime", "whoami", "hostname", "uname", "theme", "sound",
         "settings", "about", "exit"]
    }

    func interrupt() {
        if let t = runningTask {
            t.cancel()
            runningTask = nil
            busy = false
            print("^C", .error)
        } else {
            print("\(prompt) \(input)^C", .input)
            input = ""
        }
    }

    func submit() {
        let line = input
        input = ""
        historyIndex = nil
        print("\(prompt) \(line)", .input)
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        if history.last != trimmed { history.append(trimmed) }
        if history.count > 200 { history.removeFirst() }
        guard !busy else { err(tr("busy: press ^C to interrupt", "أمر قيد التنفيذ: اضغط ^C لإيقافه")); return }
        if aiMode {
            switch trimmed.lowercased() {
            case "exit", "quit", "q":
                aiMode = false
                TerminalAI.shared.resetChat()
                print(tr("left AI chat.", "تم الخروج من محادثة الذكاء الاصطناعي."), .system)
            case "clear", "cls": clear()
            default: askAI(trimmed, keepContext: true)
            }
            return
        }
        run(trimmed)
    }

    // MARK: - التحليل

    static func tokenize(_ s: String) -> [String] {
        var out: [String] = []
        var cur = ""
        var quote: Character?
        var hasToken = false
        for ch in s {
            if let q = quote {
                if ch == q { quote = nil } else { cur.append(ch) }
            } else if ch == "\"" || ch == "'" {
                quote = ch
                hasToken = true
            } else if ch == " " {
                if hasToken || !cur.isEmpty { out.append(cur); cur = ""; hasToken = false }
            } else {
                cur.append(ch)
                hasToken = true
            }
        }
        if hasToken || !cur.isEmpty { out.append(cur) }
        return out
    }

    func run(_ line: String) {
        var tokens = Self.tokenize(line)
        guard !tokens.isEmpty else { return }
        // إعادة التوجيه إلى ملف: > أو >>
        var redirect: (path: String, append: Bool)?
        if let i = tokens.lastIndex(where: { $0 == ">" || $0 == ">>" }), i + 1 < tokens.count {
            redirect = (tokens[i + 1], tokens[i] == ">>")
            tokens.removeSubrange(i..<tokens.count)
        }
        let cmd = tokens[0].lowercased()
        let args = Array(tokens.dropFirst())

        if let redirect {
            let text: String
            switch cmd {
            case "echo": text = args.joined(separator: " ") + "\n"
            case "date": text = dateText() + "\n"
            default: err(tr("redirect is supported for echo and date only", "إعادة التوجيه متاحة لأمري echo وdate فقط")); return
            }
            do {
                let url = try fs.resolve(redirect.path, from: cwd)
                try fs.write(text, to: url, append: redirect.append)
            } catch { err("\(cmd): \(error.localizedDescription)") }
            return
        }

        switch cmd {
        case "help", "?": help()
        case "clear", "cls": clear()
        case "sysinfo", "neofetch", "fastfetch": sysinfo()
        case "cpu": cpu()
        case "mem", "free": mem()
        case "disk", "df": disk()
        case "battery", "bat": battery()
        case "net", "ifconfig": net()
        case "ip": runAsync { await self.ip() }
        case "ping": runAsync { await self.ping(args) }
        case "nslookup", "dig", "host": runAsync { await self.nslookup(args) }
        case "curl", "wget": runAsync { await self.curl(args) }
        case "open": openTarget(args)
        case "play": playMedia(args)
        case "ai": startAI(args)
        case "search", "google", "ddg":
            guard !args.isEmpty else { err(tr("usage: search <words>", "الاستخدام: search <كلمات>")); return }
            if let u = BrowserStore.urlFromInput(args.joined(separator: " ")) {
                Router.shared.openURL(u)
                print(tr("searching: ", "جارٍ البحث: ") + args.joined(separator: " "), .system)
            }
        case "web", "browser": BrowserStore.shared.ensureTab(); Router.shared.tab = .web
        case "files", "explorer": Router.shared.openFiles(at: cwd)
        case "sys", "monitor": Router.shared.tab = .sys
        case "term": Router.shared.tab = .term
        case "ls", "dir": ls(args)
        case "cd": cd(args.first ?? "/")
        case "pwd": print(fs.displayPath(cwd))
        case "tree": tree(args)
        case "cat": cat(args)
        case "head", "tail": headTail(cmd, args)
        case "touch": eachPath(args, usage: "touch <file>") { try self.fs.touch($0) }
        case "mkdir": eachPath(args.filter { $0 != "-p" }, usage: "mkdir <dir>") { _ = try self.fs.makeDirectory($0) }
        case "rm", "del": rm(args)
        case "mv": twoPaths(args, usage: "mv <from> <to>") { try self.fs.move($0, to: $1) }
        case "cp": twoPaths(args.filter { $0 != "-r" }, usage: "cp <from> <to>") { try self.fs.copy($0, to: $1) }
        case "du": du(args)
        case "echo": print(args.joined(separator: " "))
        case "history":
            for (i, h) in history.enumerated() { print(String(format: "%4d  ", i + 1) + h) }
        case "date": print(dateText())
        case "uptime": print(tr("up ", "يعمل منذ ") + formatDuration(ProcessInfo.processInfo.systemUptime))
        case "whoami": print(tr("root (sandboxed)", "root (داخل حاوية التطبيق)"))
        case "hostname": print(DeviceInfo.hostName)
        case "uname": print(args.contains("-a") ? "\(DeviceInfo.kernel) \(DeviceInfo.identifier) arm64" : "Darwin")
        case "theme": theme(args)
        case "sound", "sounds": sound(args)
        case "settings", "config": Router.shared.showSettings = true
        case "about", "version": about()
        case "exit", "logout": clear(); boot()
        case "sudo": err(tr("sudo: permission denied. iOS apps run in a sandbox.", "sudo: الصلاحية مرفوضة. تطبيقات iOS تعمل داخل حاوية معزولة.")); SoundFX.shared.play(.denied, volume: 0.6)
        default:
            // أي إدخال ليس أمرًا معروفًا يذهب إلى نموذج الجهاز
            askAI(line, keepContext: false)
        }
    }

    private func runAsync(_ work: @escaping @MainActor () async -> Void) {
        busy = true
        runningTask = Task { @MainActor in
            await work()
            self.busy = false
            self.runningTask = nil
        }
    }

    // MARK: - الأوامر

    private func help() {
        let ar = AppSettings.shared.arabic
        print(tr("BUILT-IN COMMANDS", "الأوامر المدمجة"), .accent)
        let width = (Self.commands.map { $0.cmd.count }.max() ?? 10) + 2
        for c in Self.commands {
            print(c.cmd.padding(toLength: width, withPad: " ", startingAt: 0) + (ar ? c.ar : c.en))
        }
        print(tr("Keys: TAB completes, ↑/↓ history, ^C interrupts.", "المفاتيح: TAB للإكمال، ↑/↓ للسجل، ^C للإيقاف."), .system)
    }

    private func sysinfo() {
        let m = SystemMonitor.shared
        let logo = [
            "  ███╗   ██╗",
            "  ████╗  ██║",
            "  ██╔██╗ ██║",
            "  ██║╚██╗██║",
            "  ██║ ╚████║",
            "  ╚═╝  ╚═══╝",
        ]
        let info = [
            "root@\(DeviceInfo.hostName)",
            "--------------",
            kv(tr("Device", "الجهاز"), "\(DeviceInfo.modelName) (\(DeviceInfo.identifier))"),
            kv(tr("OS", "النظام"), "\(DeviceInfo.systemVersion) (\(DeviceInfo.osBuild))"),
            kv(tr("Kernel", "Kernel"), DeviceInfo.kernel),
            kv(tr("Uptime", "التشغيل"), formatDuration(m.uptime)),
            kv("CPU", "\(DeviceInfo.coreCount) \(tr("cores", "أنوية")) @ \(Int(m.cpuTotal * 100))%"),
            kv(tr("Memory", "RAM"), "\(formatBytes(m.memUsed)) / \(formatBytes(m.memTotal))"),
            kv(tr("Disk", "التخزين"), "\(formatBytes(m.diskTotal - m.diskFree)) / \(formatBytes(m.diskTotal))"),
            kv(tr("Battery", "البطارية"), "\(m.batteryText) \(m.batteryStateText)"),
            kv(tr("Network", "الشبكة"), SystemMonitor.connectionLabel(m.connection)),
            kv(tr("Screen", "الشاشة"), DeviceInfo.screen),
            kv(tr("Theme", "الثيم"), AppSettings.shared.theme.name),
        ]
        for i in 0..<max(logo.count, info.count) {
            let l = i < logo.count ? logo[i] : ""
            let r = i < info.count ? info[i] : ""
            print(l.padding(toLength: 14, withPad: " ", startingAt: 0) + "  " + r, i == 0 ? .accent : .output)
        }
    }

    private func kv(_ k: String, _ v: String) -> String {
        (k + ":").padding(toLength: 10, withPad: " ", startingAt: 0) + v
    }

    private func dateText() -> String {
        Date().formatted(Date.FormatStyle(date: .complete, time: .standard).locale(Locale(identifier: AppSettings.shared.arabic ? "ar" : "en")))
    }

    private func bar(_ v: Double, width: Int = 20) -> String {
        let filled = Int((min(max(v, 0), 1) * Double(width)).rounded())
        return "[" + String(repeating: "█", count: filled) + String(repeating: "░", count: width - filled) + "]"
    }

    private func cpu() {
        let m = SystemMonitor.shared
        print("\("CPU ") \(bar(m.cpuTotal)) \(String(format: "%5.1f%%", m.cpuTotal * 100))", .accent)
        for (i, c) in m.cores.enumerated() {
            print(String(format: "#%-3d", i) + " \(bar(c.usage)) \(String(format: "%5.1f%%", c.usage * 100))")
        }
        print(tr("App threads: ", "خيوط التطبيق: ") + "\(m.threads)", .system)
    }

    private func mem() {
        let m = SystemMonitor.shared
        print("\("RAM ") \(bar(m.memUsed / max(m.memTotal, 1))) \(formatBytes(m.memUsed)) / \(formatBytes(m.memTotal))", .accent)
        print(kv(tr("active", "نشطة"), formatBytes(m.memActive)))
        print(kv(tr("wired", "مثبتة"), formatBytes(m.memWired)))
        print(kv(tr("compressed", "مضغوطة"), formatBytes(m.memCompressed)))
        print(kv(tr("this app", "التطبيق"), formatBytes(m.appMemory)))
    }

    private func disk() {
        let m = SystemMonitor.shared
        let used = m.diskTotal - m.diskFree
        print("\(tr("DISK", "التخزين")) \(bar(used / max(m.diskTotal, 1))) \(formatBytes(used)) / \(formatBytes(m.diskTotal))", .accent)
        print(kv(tr("available", "المتاح"), formatBytes(m.diskFree)))
        print(kv(tr("sandbox", "الحاوية"), formatBytes(Double(fs.sizeOfItem(fs.root)))))
    }

    private func battery() {
        let m = SystemMonitor.shared
        print("\(tr("BATTERY", "البطارية")) \(bar(max(m.batteryLevel, 0))) \(m.batteryText)", .accent)
        print(kv(tr("state", "الحالة"), m.batteryStateText))
        print(kv(tr("low power", "التوفير"), m.lowPower ? tr("ON", "مفعّل") : tr("OFF", "متوقف")))
        print(kv(tr("thermal", "الحرارة"), m.thermalText))
    }

    private func net() {
        let m = SystemMonitor.shared
        print("\(tr("NETWORK", "الشبكة"))  \(m.online ? tr("ONLINE", "متصل") : tr("OFFLINE", "غير متصل"))  \(SystemMonitor.connectionLabel(m.connection))\(m.expensive ? tr(" (metered)", " (محدودة)") : "")", .accent)
        for (name, ip) in m.localIPs { print(name.padding(toLength: 10, withPad: " ", startingAt: 0) + ip) }
        print("\(tr("rx", "تنزيل")) \(formatBytes(m.rxRate))/s   \(tr("tx", "رفع")) \(formatBytes(m.txRate))/s")
        print("\(tr("session total", "إجمالي الجلسة"))  \(tr("rx", "تنزيل")) \(formatBytes(m.rxTotal))  \(tr("tx", "رفع")) \(formatBytes(m.txTotal))", .system)
    }

    private func ip() async {
        for (name, ip) in SystemMonitor.shared.localIPs { print("\(tr("local ", "IP محلي "))  \(name.padding(toLength: 9, withPad: " ", startingAt: 0)) \(ip)") }
        print(tr("fetching public address…", "جارٍ جلب IP العام…"), .system)
        if let p = await NetInfo.fetchPublicIP() {
            print(tr("public ", "IP العام ") + p, .accent)
        } else {
            err(tr("public address unavailable", "تعذّر جلب IP العام"))
        }
    }

    private func ping(_ args: [String]) async {
        guard let host = args.first(where: { !$0.hasPrefix("-") }) else { err(tr("usage: ping <host> [count]", "الاستخدام: ping <عنوان> [عدد]")); return }
        let count = min(max(Int(args.dropFirst().first(where: { Int($0) != nil }) ?? "4") ?? 4, 1), 20)
        print(tr("PING \(host) over HTTPS (ICMP is not available to iOS apps)", "PING \(host) عبر HTTPS (حزم ICMP غير متاحة لتطبيقات iOS)"), .system)
        var times: [Double] = []
        for i in 1...count {
            if Task.isCancelled { return }
            let r = await NetInfo.httpPing(host: host)
            if let ms = r.ms {
                times.append(ms)
                print(tr("seq=\(i) status=\(r.status ?? 0) time=\(String(format: "%.1f", ms)) ms", "طلب \(i): الحالة \(r.status ?? 0)، الزمن \(String(format: "%.1f", ms)) ms"))
            } else {
                err(tr("seq=\(i) failed: ", "طلب \(i) فشل: ") + (r.error ?? tr("unknown", "سبب غير معروف")))
            }
            if i < count { try? await Task.sleep(nanoseconds: 700_000_000) }
        }
        guard !Task.isCancelled else { return }
        let loss = Int(Double(count - times.count) / Double(count) * 100)
        print("--- \(host) ---", .accent)
        if times.isEmpty {
            print(tr("\(count) sent, 0 received, 100% loss", "أُرسل \(count)، ووصل 0، والفقد 100%"))
        } else {
            let avg = times.reduce(0, +) / Double(times.count)
            print(tr("\(count) sent, \(times.count) received, \(loss)% loss", "أُرسل \(count)، ووصل \(times.count)، والفقد \(loss)%"))
            print(String(format: tr("min/avg/max = %.1f/%.1f/%.1f ms", "الأقل/المتوسط/الأعلى = %.1f/%.1f/%.1f ms"), times.min() ?? 0, avg, times.max() ?? 0))
        }
    }

    private func nslookup(_ args: [String]) async {
        guard let host = args.first else { err(tr("usage: nslookup <host>", "الاستخدام: nslookup <عنوان>")); return }
        let list = await NetInfo.resolve(host: host)
        if list.isEmpty { err(tr("\(host): could not resolve", "\(host): تعذّر حل اسم النطاق عبر DNS")) }
        for a in list { print("\(host)  →  \(a)") }
    }

    private func curl(_ args: [String]) async {
        guard let raw = args.first(where: { !$0.hasPrefix("-") }),
              let url = BrowserStore.urlFromInput(raw), url.scheme?.hasPrefix("http") == true else {
            err(tr("usage: curl <url>", "الاستخدام: curl <رابط>")); return
        }
        do {
            var req = URLRequest(url: url)
            req.timeoutInterval = 15
            let (data, resp) = try await URLSession.shared.data(for: req)
            if let http = resp as? HTTPURLResponse {
                print("HTTP \(http.statusCode)  \(http.value(forHTTPHeaderField: "Content-Type") ?? "")  \(formatBytes(Double(data.count)))", .accent)
            }
            let text = String(decoding: data.prefix(4096), as: UTF8.self)
            print(text)
            if data.count > 4096 { print(tr("… truncated (\(formatBytes(Double(data.count))) total)", "… النص مقطوع (الحجم الكامل \(formatBytes(Double(data.count))))"), .system) }
        } catch {
            err("curl: \(error.localizedDescription)")
        }
    }

    // MARK: - المشغل والذكاء الاصطناعي

    private func playMedia(_ args: [String]) {
        let mp = MediaPlayer.shared
        guard let target = args.first else {
            if mp.current != nil { mp.visible = true; mp.toggle(); return }
            err(tr("usage: play <file>", "الاستخدام: play <ملف>")); return
        }
        guard let url = try? fs.resolve(args.joined(separator: " "), from: cwd), fs.exists(url).exists, !fs.exists(url).isDir else {
            err(tr("play: \(target): no such file", "play: \(target): الملف غير موجود")); return
        }
        guard MediaPlayer.isMedia(url) else {
            err(tr("play: \(target): not an audio or video file", "play: \(target): ليس ملف صوت أو فيديو")); return
        }
        mp.open(url)
        print(tr("playing ", "جارٍ تشغيل ") + fs.displayPath(url), .system)
    }

    private func startAI(_ args: [String]) {
        if let reason = TerminalAI.shared.unavailableReason() {
            err("ai: " + reason)
            SoundFX.shared.play(.denied, volume: 0.5)
            return
        }
        if !args.isEmpty {
            askAI(args.joined(separator: " "), keepContext: false)
            return
        }
        aiMode = true
        TerminalAI.shared.resetChat()
        print(tr("AI chat (on-device model, offline). Type `exit` to leave.",
                 "محادثة الذكاء الاصطناعي (نموذج الجهاز، بدون إنترنت). اكتب exit للخروج."), .accent)
        SoundFX.shared.play(.granted, volume: 0.5)
    }

    private func askAI(_ text: String, keepContext: Bool) {
        let anchor = UUID()
        var started = false
        runAsync {
            let failure = await TerminalAI.shared.ask(text, keepContext: keepContext) { full in
                self.replaceStream(anchor: anchor, text: full, started: started)
                started = true
            }
            switch failure {
            case .none: break
            case .unavailable(let reason)?:
                self.err("ai: " + reason)
                SoundFX.shared.play(.denied, volume: 0.5)
            case .failed(let reason)?:
                if reason != "^C" { self.err("ai: " + reason); SoundFX.shared.play(.error, volume: 0.4) }
            }
        }
    }

    /// يستبدل أسطر الرد الجاري بالنص الكامل حتى الآن، مع صوت الكتابة.
    private func replaceStream(anchor: UUID, text: String, started: Bool) {
        if started, let i = lines.firstIndex(where: { $0.id == anchor }) {
            lines.removeSubrange(i..<lines.count)
        }
        let parts = text.components(separatedBy: "\n")
        for (k, part) in parts.enumerated() {
            lines.append(TermLine(id: k == 0 ? anchor : UUID(), text: part, kind: .output))
        }
        if lines.count > maxLines { lines.removeFirst(lines.count - maxLines) }
        SoundFX.shared.play(.stdout, volume: 0.3, minInterval: 0.06)
    }

    private func openTarget(_ args: [String]) {
        guard let target = args.first else { err(tr("usage: open <url|file>", "الاستخدام: open <رابط|ملف>")); return }
        if let url = try? fs.resolve(target, from: cwd), fs.exists(url).exists {
            if fs.exists(url).isDir {
                Router.shared.openFiles(at: url)
            } else if FileKind.of(url: url, isDirectory: false) == .html {
                Router.shared.openURL(url, newTab: true)
            } else {
                Router.shared.preview(url)
            }
            print(tr("opening ", "جارٍ فتح ") + fs.displayPath(url), .system)
            return
        }
        guard let u = BrowserStore.urlFromInput(args.joined(separator: " ")) else { err(tr("open: invalid target", "open: الهدف غير صالح")); return }
        Router.shared.openURL(u, newTab: true)
        print(tr("opening ", "جارٍ فتح ") + u.absoluteString, .system)
    }

    private func ls(_ args: [String]) {
        let flags = args.filter { $0.hasPrefix("-") }.joined()
        let long = flags.contains("l")
        let all = flags.contains("a")
        let path = args.first { !$0.hasPrefix("-") } ?? "."
        do {
            let dir = try fs.resolve(path, from: cwd)
            let st = fs.exists(dir)
            guard st.exists else { throw FileError.notFound(path) }
            if !st.isDir { print(dir.lastPathComponent); return }
            let items = try fs.list(dir, showHidden: all)
            if items.isEmpty { return }
            if long {
                let df = DateFormatter()
                df.dateFormat = "yyyy-MM-dd HH:mm"
                for i in items {
                    let size = i.isDirectory ? "-" : formatBytes(Double(i.size))
                    print("\(i.isDirectory ? "d" : "-")  \(size.padding(toLength: 10, withPad: " ", startingAt: 0)) \(df.string(from: i.modified))  \(i.name)\(i.isDirectory ? "/" : "")",
                          i.isDirectory ? .accent : .output)
                }
            } else {
                print(items.map { $0.name + ($0.isDirectory ? "/" : "") }.joined(separator: "   "))
            }
        } catch { err("ls: \(error.localizedDescription)") }
    }

    private func cd(_ path: String) {
        do {
            let url = try fs.resolve(path, from: cwd)
            let st = fs.exists(url)
            guard st.exists else { throw FileError.notFound(path) }
            guard st.isDir else { throw FileError.notDirectory(path) }
            cwd = url
            SoundFX.shared.play(.folder, volume: 0.5)
        } catch { err("cd: \(error.localizedDescription)") }
    }

    private func tree(_ args: [String]) {
        do {
            let dir = try fs.resolve(args.first ?? ".", from: cwd)
            print(fs.displayPath(dir), .accent)
            var count = 0
            func walk(_ url: URL, _ prefix: String, _ depth: Int) throws {
                let items = try fs.list(url)
                for (i, item) in items.enumerated() {
                    count += 1
                    if count > 400 { return }
                    let last = i == items.count - 1
                    print(prefix + (last ? "└── " : "├── ") + item.name + (item.isDirectory ? "/" : ""))
                    if item.isDirectory && depth < 6 {
                        try walk(item.url, prefix + (last ? "    " : "│   "), depth + 1)
                    }
                }
            }
            try walk(dir, "", 0)
            if count > 400 { print(tr("… output limited", "… عُرض جزء من النتائج فقط"), .system) }
        } catch { err("tree: \(error.localizedDescription)") }
    }

    private func cat(_ args: [String]) {
        guard !args.isEmpty else { err(tr("usage: cat <file>", "الاستخدام: cat <ملف>")); return }
        for a in args {
            do {
                let url = try fs.resolve(a, from: cwd)
                print(try fs.readText(url))
            } catch { err("cat: \(error.localizedDescription)") }
        }
    }

    private func headTail(_ cmd: String, _ args: [String]) {
        guard let a = args.last else { err(tr("usage: \(cmd) <file>", "الاستخدام: \(cmd) <ملف>")); return }
        do {
            let url = try fs.resolve(a, from: cwd)
            let lines = try fs.readText(url, limit: 1024 * 1024).components(separatedBy: "\n")
            let part = cmd == "head" ? Array(lines.prefix(10)) : Array(lines.suffix(10))
            print(part.joined(separator: "\n"))
        } catch { err("\(cmd): \(error.localizedDescription)") }
    }

    private func rm(_ args: [String]) {
        let flags = args.filter { $0.hasPrefix("-") }.joined()
        let recursive = flags.contains("r") || flags.contains("R")
        let paths = args.filter { !$0.hasPrefix("-") }
        guard !paths.isEmpty else { err(tr("usage: rm [-r] <path>", "الاستخدام: rm [-r] <مسار>")); return }
        for p in paths {
            do {
                let url = try fs.resolve(p, from: cwd)
                if fs.exists(url).isDir && !recursive { throw FileError.isDirectory(p) }
                try fs.delete(url)
                if !fs.isInside(cwd) || !fs.exists(cwd).exists { cwd = fs.root }
            } catch { err("rm: \(error.localizedDescription)") }
        }
    }

    private func du(_ args: [String]) {
        do {
            let url = try fs.resolve(args.first ?? ".", from: cwd)
            guard fs.exists(url).exists else { throw FileError.notFound(args.first ?? ".") }
            print("\(formatBytes(Double(fs.sizeOfItem(url))))  \(fs.displayPath(url))")
        } catch { err("du: \(error.localizedDescription)") }
    }

    private func eachPath(_ args: [String], usage: String, _ action: (URL) throws -> Void) {
        guard !args.isEmpty else { err(tr("usage: ", "الاستخدام: ") + usage); return }
        for a in args {
            do { try action(try fs.resolve(a, from: cwd)) } catch { err("\(error.localizedDescription)") }
        }
    }

    private func twoPaths(_ args: [String], usage: String, _ action: (URL, URL) throws -> Void) {
        guard args.count == 2 else { err(tr("usage: ", "الاستخدام: ") + usage); return }
        do {
            try action(try fs.resolve(args[0], from: cwd), try fs.resolve(args[1], from: cwd))
        } catch { err("\(error.localizedDescription)") }
    }

    private func theme(_ args: [String]) {
        guard let name = args.first else {
            print(tr("themes: ", "الثيمات: ") + AppTheme.all.map { $0.id + ($0.id == AppSettings.shared.themeID ? "*" : "") }.joined(separator: "  "))
            return
        }
        guard AppTheme.all.contains(where: { $0.id == name.lowercased() }) else { err(tr("theme: unknown theme \(name)", "theme: لا يوجد ثيم باسم \(name)")); return }
        AppSettings.shared.themeID = name.lowercased()
        SoundFX.shared.play(.theme, volume: 0.6)
        print(tr("theme set to ", "تم تغيير الثيم إلى ") + AppSettings.shared.theme.name, .accent)
    }

    private func sound(_ args: [String]) {
        switch args.first?.lowercased() {
        case "on": AppSettings.shared.sounds = true; print(tr("sounds on", "الأصوات مفعّلة"))
        case "off": AppSettings.shared.sounds = false; print(tr("sounds off", "الأصوات متوقفة"))
        default: print(tr("sounds are \(AppSettings.shared.sounds ? "on" : "off"). usage: sound on|off",
                          "الأصوات \(AppSettings.shared.sounds ? "مفعّلة" : "متوقفة"). الاستخدام: sound on|off"))
        }
    }

    private func about() {
        print(tr("NEXUS TERM \(UpdateChecker.currentVersion) (Build \(UpdateChecker.currentBuild))", "NEXUS TERM \(UpdateChecker.currentVersion) (بناء \(UpdateChecker.currentBuild))"), .accent)
        print(tr("Sci-fi system monitor inspired by eDEX-UI.", "مراقب نظام بأسلوب الخيال العلمي، مستوحى من eDEX-UI."))
        print(tr("Developer: ", "المطوّر: ") + "github.com/za7ef")
        print(tr("License: ", "الرخصة: ") + "GPL-3.0", .system)
    }
}
