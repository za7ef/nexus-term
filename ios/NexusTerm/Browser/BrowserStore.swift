// المتصفح الداخلي: تبويبات WKWebView، وكل الروابط (ومنها target=_blank وwindow.open) تُفتح داخل التطبيق فقط.
// التنزيلات تُحفظ في مجلد Downloads داخل حاوية التطبيق.
import SwiftUI
import WebKit
import Combine

struct DownloadItem: Identifiable {
    let id = UUID()
    var name: String
    var destination: URL?
    var progress: Double = 0
    var finished = false
    var failed: String?
}

struct JSDialog: Identifiable {
    let id = UUID()
    let message: String
    let isConfirm: Bool
    let respond: (Bool) -> Void
}

/// WKWebView دون خيارات «مشاركة» و«بحث في الويب» و«بحث عن» في قائمة النص، حتى لا يخرج أي محتوى من التطبيق.
final class SandboxWebView: WKWebView {
    override init(frame: CGRect, configuration: WKWebViewConfiguration) {
        super.init(frame: frame, configuration: configuration)
        WebKeyboard.install(in: self)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        // يُعاد التركيب لأن WebKit قد ينشئ عرض المحتوى من جديد بعد تعطّل عملية الويب
        WebKeyboard.install(in: self)
    }

    override func buildMenu(with builder: UIMenuBuilder) {
        super.buildMenu(with: builder)
        builder.remove(menu: .share)
        builder.remove(menu: .lookup)
    }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if SandboxMenu.blocked(action) { return false }
        return super.canPerformAction(action, withSender: sender)
    }
}

enum SandboxMenu {
    /// أوامر القائمة التي تفتح واجهات أو تطبيقات خارج التطبيق.
    static func blocked(_ action: Selector) -> Bool {
        let name = NSStringFromSelector(action).lowercased()
        return ["share", "lookup", "define", "searchweb", "_openin", "addtoreadinglist"].contains { name.contains($0) }
    }
}

@MainActor
final class BrowserTab: NSObject, ObservableObject, Identifiable {
    let id = UUID()
    let webView: WKWebView
    @Published var title: String = tr("NEW TAB", "تبويب جديد")
    @Published var url: URL?
    @Published var canGoBack = false
    @Published var canGoForward = false
    @Published var isLoading = false
    @Published var progress: Double = 0
    @Published var blockedMessage: String?
    @Published var dialog: JSDialog?

    private var bag = Set<AnyCancellable>()
    weak var store: BrowserStore?

    init(configuration: WKWebViewConfiguration, store: BrowserStore) {
        self.store = store
        webView = SandboxWebView(frame: .zero, configuration: configuration)
        super.init()
        webView.allowsBackForwardNavigationGestures = true
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.scrollView.backgroundColor = .black
        webView.navigationDelegate = self
        webView.uiDelegate = self

        webView.publisher(for: \.title).receive(on: RunLoop.main).sink { [weak self] t in
            if let t, !t.isEmpty { self?.title = t }
        }.store(in: &bag)
        webView.publisher(for: \.url).receive(on: RunLoop.main).sink { [weak self] u in self?.url = u }.store(in: &bag)
        webView.publisher(for: \.canGoBack).receive(on: RunLoop.main).sink { [weak self] v in self?.canGoBack = v }.store(in: &bag)
        webView.publisher(for: \.canGoForward).receive(on: RunLoop.main).sink { [weak self] v in self?.canGoForward = v }.store(in: &bag)
        webView.publisher(for: \.isLoading).receive(on: RunLoop.main).sink { [weak self] v in self?.isLoading = v }.store(in: &bag)
        webView.publisher(for: \.estimatedProgress).receive(on: RunLoop.main).sink { [weak self] v in self?.progress = v }.store(in: &bag)
    }

    func load(_ url: URL) {
        if url.isFileURL {
            // ملفات الحاوية تُعرض داخل المتصفح مع السماح بقراءة مجلد Documents فقط
            webView.loadFileURL(url, allowingReadAccessTo: FileStore.shared.root)
        } else {
            webView.load(URLRequest(url: url))
        }
    }

    static func allowedScheme(_ url: URL?) -> Bool {
        guard let s = url?.scheme?.lowercased() else { return true }
        return ["http", "https", "about", "blob", "data", "file"].contains(s)
    }
}

extension BrowserTab: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 preferences: WKWebpagePreferences) async -> (WKNavigationActionPolicy, WKWebpagePreferences) {
        let url = navigationAction.request.url
        if !Self.allowedScheme(url) {
            // لا يُسلَّم أي رابط لتطبيق آخر أو لسفاري
            blockedMessage = tr("BLOCKED EXTERNAL SCHEME: ", "رابط خارجي محظور: ") + "\(url?.scheme ?? "?")://"
            SoundFX.shared.play(.denied, volume: 0.6)
            return (.cancel, preferences)
        }
        if let url, url.isFileURL, !FileStore.shared.isInside(url) {
            return (.cancel, preferences)
        }
        if navigationAction.shouldPerformDownload {
            return (.download, preferences)
        }
        return (.allow, preferences)
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        if let http = navigationResponse.response as? HTTPURLResponse,
           let disp = http.value(forHTTPHeaderField: "Content-Disposition"),
           disp.lowercased().contains("attachment") {
            return .download
        }
        if !navigationResponse.canShowMIMEType { return .download }
        return .allow
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        store?.track(download)
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        store?.track(download)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        blockedMessage = nil
        store?.saveSession()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let ns = error as NSError
        // إلغاء التحميل لصالح تنزيل أو تنقل جديد ليس خطأ
        if ns.code == NSURLErrorCancelled || ns.code == 102 { return }
        blockedMessage = tr("ERROR: ", "خطأ: ") + error.localizedDescription
        SoundFX.shared.play(.error, volume: 0.5)
    }
}

extension BrowserTab: WKUIDelegate {
    /// روابط target=_blank وwindow.open تُفتح في تبويب جديد داخل المتصفح نفسه.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        guard let store else { return nil }
        if !Self.allowedScheme(navigationAction.request.url) { return nil }
        let tab = store.addTab(configuration: configuration)
        return tab.webView
    }

    /// قائمة الضغط المطوّل على الروابط: فتح، فتح في تبويب جديد، نسخ الرابط فقط.
    func webView(_ webView: WKWebView, contextMenuConfigurationFor elementInfo: WKContextMenuElementInfo) async -> UIContextMenuConfiguration? {
        guard let link = elementInfo.linkURL, Self.allowedScheme(link) else { return nil }
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            UIMenu(title: link.absoluteString, children: [
                UIAction(title: tr("Open", "فتح"), image: UIImage(systemName: "arrow.up.right.square")) { _ in
                    Task { @MainActor in self?.load(link) }
                },
                UIAction(title: tr("Open in new tab", "فتح في تبويب جديد"), image: UIImage(systemName: "plus.square.on.square")) { _ in
                    Task { @MainActor in self?.store?.addTab(url: link) }
                },
                UIAction(title: tr("Copy link", "نسخ الرابط"), image: UIImage(systemName: "link")) { _ in
                    UIPasteboard.general.url = link
                },
            ])
        }
    }

    func webViewDidClose(_ webView: WKWebView) {
        store?.close(self)
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo) async {
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            dialog = JSDialog(message: message, isConfirm: false) { _ in cont.resume() }
        }
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo) async -> Bool {
        await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
            dialog = JSDialog(message: message, isConfirm: true) { ok in cont.resume(returning: ok) }
        }
    }
}

@MainActor
final class BrowserStore: NSObject, ObservableObject {
    static let shared = BrowserStore()

    @Published var tabs: [BrowserTab] = []
    @Published var selectedID: UUID?
    @Published var downloads: [DownloadItem] = []

    private var downloadMap: [ObjectIdentifier: UUID] = [:]
    private var progressBag: [UUID: AnyCancellable] = [:]
    private let baseConfig: WKWebViewConfiguration = {
        let c = WKWebViewConfiguration()
        c.allowsInlineMediaPlayback = true
        c.websiteDataStore = .default()
        return c
    }()

    var selected: BrowserTab? { tabs.first { $0.id == selectedID } ?? tabs.first }

    private override init() {
        super.init()
    }

    @discardableResult
    func addTab(configuration: WKWebViewConfiguration? = nil, url: URL? = nil) -> BrowserTab {
        let tab = BrowserTab(configuration: configuration ?? baseConfig, store: self)
        tabs.append(tab)
        selectedID = tab.id
        if let url { tab.load(url) }
        SoundFX.shared.play(.expand, volume: 0.4)
        return tab
    }

    func ensureTab() {
        if tabs.isEmpty {
            let saved = UserDefaults.standard.stringArray(forKey: "browserTabs") ?? []
            let urls = saved.compactMap { URL(string: $0) }.filter { !$0.isFileURL }
            if urls.isEmpty {
                addTab(url: URL(string: AppSettings.shared.homePage))
            } else {
                for u in urls { addTab(url: u) }
            }
        }
    }

    func open(_ url: URL, newTab: Bool) {
        if newTab || tabs.isEmpty {
            addTab(url: url)
        } else {
            selected?.load(url)
        }
    }

    func close(_ tab: BrowserTab) {
        tab.webView.stopLoading()
        tabs.removeAll { $0.id == tab.id }
        if selectedID == tab.id { selectedID = tabs.last?.id }
        saveSession()
    }

    func saveSession() {
        let urls = tabs.compactMap { $0.url }.filter { !$0.isFileURL }.map { $0.absoluteString }
        UserDefaults.standard.set(urls, forKey: "browserTabs")
    }

    /// يحوّل نص شريط العنوان إلى رابط، أو بحث إن لم يكن رابطًا.
    static func urlFromInput(_ input: String) -> URL? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let lower = text.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") || lower.hasPrefix("about:") {
            return URL(string: text)
        }
        if !text.contains(" "), text.contains(".") || lower.hasPrefix("localhost"),
           let u = URL(string: "https://" + text), u.host != nil {
            return u
        }
        var comps = URLComponents(string: "https://duckduckgo.com/")
        comps?.queryItems = [URLQueryItem(name: "q", value: text)]
        return comps?.url
    }

    // MARK: - التنزيلات

    func track(_ download: WKDownload) {
        let item = DownloadItem(name: "download")
        downloads.insert(item, at: 0)
        downloadMap[ObjectIdentifier(download)] = item.id
        download.delegate = self
        let itemID = item.id
        progressBag[itemID] = download.progress.publisher(for: \.fractionCompleted)
            .receive(on: RunLoop.main)
            .sink { [weak self] v in self?.update(itemID) { $0.progress = v } }
        Router.shared.showToast(tr("DOWNLOAD STARTED", "بدأ التنزيل"))
    }

    private func update(_ id: UUID, _ change: (inout DownloadItem) -> Void) {
        guard let i = downloads.firstIndex(where: { $0.id == id }) else { return }
        change(&downloads[i])
    }

    func clearFinishedDownloads() {
        downloads.removeAll { $0.finished || $0.failed != nil }
    }
}

extension BrowserStore: WKDownloadDelegate {
    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                  suggestedFilename: String) async -> URL? {
        let fs = FileStore.shared
        try? FileManager.default.createDirectory(at: fs.downloads, withIntermediateDirectories: true)
        let safe = suggestedFilename.replacingOccurrences(of: "/", with: "_")
        let dest = fs.uniqueURL(in: fs.downloads, name: safe.isEmpty ? "download" : safe)
        if let id = downloadMap[ObjectIdentifier(download)] {
            update(id) { $0.name = dest.lastPathComponent; $0.destination = dest }
        }
        return dest
    }

    func downloadDidFinish(_ download: WKDownload) {
        if let id = downloadMap[ObjectIdentifier(download)] {
            update(id) { $0.finished = true; $0.progress = 1 }
            progressBag[id] = nil
            let name = downloads.first { $0.id == id }?.name ?? ""
            Router.shared.showToast(tr("SAVED ", "حُفظ في ") + "/Downloads/\(name)")
        }
        SoundFX.shared.play(.granted, volume: 0.6)
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        if let id = downloadMap[ObjectIdentifier(download)] {
            update(id) { $0.failed = error.localizedDescription }
            progressBag[id] = nil
        }
        SoundFX.shared.play(.error, volume: 0.6)
    }
}
