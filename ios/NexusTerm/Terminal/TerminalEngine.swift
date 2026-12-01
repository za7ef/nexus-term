// محرك الطرفية: أوامر مدمجة تنفَّذ داخل التطبيق. ليست طرفية نظام حقيقية، فنظام iOS لا يسمح بتشغيل shell للتطبيقات.
import Foundation
import SwiftUI

struct TermLine: Identifiable, Equatable {
    enum Kind { case input, output, error, system, accent }
    let id = UUID()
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

    private(set) var history: [String] = []
    private var historyIndex: Int?
    private var runningTask: Task<Void, Never>?
    private let fs = FileStore.shared
    private let maxLines = 1500

    static let commands: [(String, String)] = [
        ("help", "show this list"),
        ("clear", "clear the screen"),
        ("sysinfo", "system overview (alias: neofetch)"),
        ("cpu", "per-core CPU load"),
        ("mem", "memory usage"),
        ("disk", "storage usage"),
        ("battery", "battery and thermal state"),
        ("net", "network status and traffic"),
        ("ip", "local and public IP addresses"),
        ("ping <host> [n]", "HTTPS round-trip time (n requests)"),
        ("nslookup <host>", "resolve a hostname"),
        ("curl <url>", "fetch a URL and print the start of it"),
        ("open <url|file>", "open in the built-in browser / viewer"),
        ("search <words>", "web search in the built-in browser"),
        ("web | files | sys", "switch view"),
        ("ls [-la] [path]", "list files"),
        ("cd <path>", "change directory"),
        ("pwd", "print working directory"),
        ("tree [path]", "directory tree"),
        ("cat <file>", "print a text file"),
        ("head/tail <file>", "first/last 10 lines"),
        ("touch <file>", "create an empty file"),
        ("mkdir <dir>", "create a directory"),
        ("rm [-r] <path>", "delete a file or directory"),
        ("mv <from> <to>", "move or rename"),
        ("cp <from> <to>", "copy"),
        ("du [path]", "size of a file or directory"),
        ("echo <text> [> file]", "print text, or write/append (>>) to a file"),
        ("history", "command history"),
        ("date | uptime | whoami | hostname | uname", "basics"),
        ("theme [name]", "list or switch color theme"),
        ("sound on|off", "toggle interface sounds"),
        ("settings | about", "open settings / about"),
    ]

    private init() {}

    var promptPath: String {
        let p = fs.displayPath(cwd)
        return p == "/" ? "~" : "~" + p
    }

    var prompt: String { "root@nexus:\(promptPath)$" }

    func boot() {
        guard lines.isEmpty else { return }
        print("NEXUS TERM — sci-fi system monitor", .accent)
        print("Built-in command shell. iOS does not allow a real system shell inside apps.", .system)
        print("Type `help` for the command list.", .system)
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
        guard !busy else { err("busy: press ^C to interrupt"); return }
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
            case "date": text = Date().formatted(date: .complete, time: .standard) + "\n"
            default: err("redirect is supported for echo and date only"); return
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
        case "search", "google", "ddg":
            guard !args.isEmpty else { err("usage: search <words>"); return }
            if let u = BrowserStore.urlFromInput(args.joined(separator: " ")) {
                Router.shared.openURL(u)
                print("searching: \(args.joined(separator: " "))", .system)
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
        case "date": print(Date().formatted(date: .complete, time: .standard))
        case "uptime": print("up \(formatDuration(ProcessInfo.processInfo.systemUptime))")
        case "whoami": print("root (sandboxed)")
        case "hostname": print(DeviceInfo.hostName)
        case "uname": print(args.contains("-a") ? "\(DeviceInfo.kernel) \(DeviceInfo.identifier) arm64" : "Darwin")
        case "theme": theme(args)
        case "sound", "sounds": sound(args)
        case "settings", "config": Router.shared.showSettings = true
        case "about", "version": about()
        case "exit", "logout": clear(); boot()
        case "sudo": err("sudo: permission denied. iOS apps run in a sandbox."); SoundFX.shared.play(.denied, volume: 0.6)
        default:
            err("\(cmd): command not found. Type `help`.")
            SoundFX.shared.play(.error, volume: 0.4)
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
        print("BUILT-IN COMMANDS", .accent)
        let width = (Self.commands.map { $0.0.count }.max() ?? 10) + 2
        for (c, d) in Self.commands {
            print(c.padding(toLength: width, withPad: " ", startingAt: 0) + d)
        }
        print("Keys: TAB completes, ↑/↓ history, ^C interrupts.", .system)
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
            "Device:  \(DeviceInfo.modelName) (\(DeviceInfo.identifier))",
            "OS:      \(DeviceInfo.systemVersion) (\(DeviceInfo.osBuild))",
            "Kernel:  \(DeviceInfo.kernel)",
            "Uptime:  \(formatDuration(m.uptime))",
            "CPU:     \(DeviceInfo.coreCount) cores @ \(Int(m.cpuTotal * 100))%",
            "Memory:  \(formatBytes(m.memUsed)) / \(formatBytes(m.memTotal))",
            "Disk:    \(formatBytes(m.diskTotal - m.diskFree)) / \(formatBytes(m.diskTotal))",
            "Battery: \(m.batteryText) \(m.batteryStateText)",
            "Network: \(m.connection)",
            "Screen:  \(DeviceInfo.screen)",
            "Theme:   \(AppSettings.shared.theme.name)",
        ]
        for i in 0..<max(logo.count, info.count) {
            let l = i < logo.count ? logo[i] : ""
            let r = i < info.count ? info[i] : ""
            print(l.padding(toLength: 14, withPad: " ", startingAt: 0) + "  " + r, i == 0 ? .accent : .output)
        }
    }

    private func bar(_ v: Double, width: Int = 20) -> String {
        let filled = Int((min(max(v, 0), 1) * Double(width)).rounded())
        return "[" + String(repeating: "█", count: filled) + String(repeating: "░", count: width - filled) + "]"
    }

    private func cpu() {
        let m = SystemMonitor.shared
        print("CPU  \(bar(m.cpuTotal)) \(String(format: "%5.1f%%", m.cpuTotal * 100))", .accent)
        for (i, c) in m.cores.enumerated() {
            print(String(format: "#%-3d", i) + " \(bar(c.usage)) \(String(format: "%5.1f%%", c.usage * 100))")
        }
        print("App threads: \(m.threads)", .system)
    }

    private func mem() {
        let m = SystemMonitor.shared
        print("MEM  \(bar(m.memUsed / max(m.memTotal, 1))) \(formatBytes(m.memUsed)) / \(formatBytes(m.memTotal))", .accent)
        print("active      \(formatBytes(m.memActive))")
        print("wired       \(formatBytes(m.memWired))")
        print("compressed  \(formatBytes(m.memCompressed))")
        print("this app    \(formatBytes(m.appMemory))")
    }

    private func disk() {
        let m = SystemMonitor.shared
        let used = m.diskTotal - m.diskFree
        print("DISK \(bar(used / max(m.diskTotal, 1))) \(formatBytes(used)) / \(formatBytes(m.diskTotal))", .accent)
        print("available   \(formatBytes(m.diskFree))")
        print("sandbox     \(formatBytes(Double(fs.sizeOfItem(fs.root))))")
    }

    private func battery() {
        let m = SystemMonitor.shared
        print("BATTERY \(bar(max(m.batteryLevel, 0))) \(m.batteryText)", .accent)
        print("state       \(m.batteryStateText)")
        print("low power   \(m.lowPower ? "ON" : "OFF")")
        print("thermal     \(m.thermalText)")
    }

    private func net() {
        let m = SystemMonitor.shared
        print("NETWORK  \(m.online ? "ONLINE" : "OFFLINE")  \(m.connection)\(m.expensive ? " (metered)" : "")", .accent)
        for (name, ip) in m.localIPs { print(name.padding(toLength: 10, withPad: " ", startingAt: 0) + ip) }
        print("rx \(formatBytes(m.rxRate))/s   tx \(formatBytes(m.txRate))/s")
        print("session total  rx \(formatBytes(m.rxTotal))  tx \(formatBytes(m.txTotal))", .system)
    }

    private func ip() async {
        for (name, ip) in SystemMonitor.shared.localIPs { print("local  \(name.padding(toLength: 9, withPad: " ", startingAt: 0)) \(ip)") }
        print("fetching public address…", .system)
        if let p = await NetInfo.fetchPublicIP() {
            print("public \(p)", .accent)
        } else {
            err("public address unavailable")
        }
    }

    private func ping(_ args: [String]) async {
        guard let host = args.first(where: { !$0.hasPrefix("-") }) else { err("usage: ping <host> [count]"); return }
        let count = min(max(Int(args.dropFirst().first(where: { Int($0) != nil }) ?? "4") ?? 4, 1), 20)
        print("PING \(host) over HTTPS (ICMP is not available to iOS apps)", .system)
        var times: [Double] = []
        for i in 1...count {
            if Task.isCancelled { return }
            let r = await NetInfo.httpPing(host: host)
            if let ms = r.ms {
                times.append(ms)
                print("seq=\(i) status=\(r.status ?? 0) time=\(String(format: "%.1f", ms)) ms")
            } else {
                err("seq=\(i) failed: \(r.error ?? "unknown")")
            }
            if i < count { try? await Task.sleep(nanoseconds: 700_000_000) }
        }
        guard !Task.isCancelled else { return }
        let loss = Int(Double(count - times.count) / Double(count) * 100)
        print("--- \(host) ---", .accent)
        if times.isEmpty {
            print("\(count) sent, 0 received, 100% loss")
        } else {
            let avg = times.reduce(0, +) / Double(times.count)
            print("\(count) sent, \(times.count) received, \(loss)% loss")
            print(String(format: "min/avg/max = %.1f/%.1f/%.1f ms", times.min() ?? 0, avg, times.max() ?? 0))
        }
    }

    private func nslookup(_ args: [String]) async {
        guard let host = args.first else { err("usage: nslookup <host>"); return }
        let list = await NetInfo.resolve(host: host)
        if list.isEmpty { err("\(host): could not resolve") }
        for a in list { print("\(host)  →  \(a)") }
    }

    private func curl(_ args: [String]) async {
        guard let raw = args.first(where: { !$0.hasPrefix("-") }),
              let url = BrowserStore.urlFromInput(raw), url.scheme?.hasPrefix("http") == true else {
            err("usage: curl <url>"); return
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
            if data.count > 4096 { print("… truncated (\(formatBytes(Double(data.count))) total)", .system) }
        } catch {
            err("curl: \(error.localizedDescription)")
        }
    }

    private func openTarget(_ args: [String]) {
        guard let target = args.first else { err("usage: open <url|file>"); return }
        if let url = try? fs.resolve(target, from: cwd), fs.exists(url).exists {
            if fs.exists(url).isDir {
                Router.shared.openFiles(at: url)
            } else if FileKind.of(url: url, isDirectory: false) == .html {
                Router.shared.openURL(url, newTab: true)
            } else {
                Router.shared.preview(url)
            }
            print("opening \(fs.displayPath(url))", .system)
            return
        }
        guard let u = BrowserStore.urlFromInput(args.joined(separator: " ")) else { err("open: invalid target"); return }
        Router.shared.openURL(u, newTab: true)
        print("opening \(u.absoluteString)", .system)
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
            if count > 400 { print("… output limited", .system) }
        } catch { err("tree: \(error.localizedDescription)") }
    }

    private func cat(_ args: [String]) {
        guard !args.isEmpty else { err("usage: cat <file>"); return }
        for a in args {
            do {
                let url = try fs.resolve(a, from: cwd)
                print(try fs.readText(url))
            } catch { err("cat: \(error.localizedDescription)") }
        }
    }

    private func headTail(_ cmd: String, _ args: [String]) {
        guard let a = args.last else { err("usage: \(cmd) <file>"); return }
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
        guard !paths.isEmpty else { err("usage: rm [-r] <path>"); return }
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
        guard !args.isEmpty else { err("usage: \(usage)"); return }
        for a in args {
            do { try action(try fs.resolve(a, from: cwd)) } catch { err("\(error.localizedDescription)") }
        }
    }

    private func twoPaths(_ args: [String], usage: String, _ action: (URL, URL) throws -> Void) {
        guard args.count == 2 else { err("usage: \(usage)"); return }
        do {
            try action(try fs.resolve(args[0], from: cwd), try fs.resolve(args[1], from: cwd))
        } catch { err("\(error.localizedDescription)") }
    }

    private func theme(_ args: [String]) {
        guard let name = args.first else {
            print("themes: " + AppTheme.all.map { $0.id + ($0.id == AppSettings.shared.themeID ? "*" : "") }.joined(separator: "  "))
            return
        }
        guard AppTheme.all.contains(where: { $0.id == name.lowercased() }) else { err("theme: unknown theme \(name)"); return }
        AppSettings.shared.themeID = name.lowercased()
        SoundFX.shared.play(.theme, volume: 0.6)
        print("theme set to \(name.uppercased())", .accent)
    }

    private func sound(_ args: [String]) {
        switch args.first?.lowercased() {
        case "on": AppSettings.shared.sounds = true; print("sounds on")
        case "off": AppSettings.shared.sounds = false; print("sounds off")
        default: print("sounds are \(AppSettings.shared.sounds ? "on" : "off"). usage: sound on|off")
        }
    }

    private func about() {
        print("NEXUS TERM \(UpdateChecker.currentVersion) (Build \(UpdateChecker.currentBuild))", .accent)
        print("Sci-fi system monitor inspired by eDEX-UI.")
        print("Developer: github.com/za7ef")
        print("License: GPL-3.0", .system)
    }
}
