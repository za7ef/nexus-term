// التنقل بين أقسام التطبيق، ويستخدمه أيضًا محرك الطرفية لفتح المتصفح أو الملفات.
import SwiftUI

enum MainTab: String, CaseIterable, Identifiable {
    case term = "TERM", sys = "SYS", files = "FILES", web = "WEB"
    var id: String { rawValue }

    var title: String {
        switch self {
        case .term: return tr("TERMINAL", "الطرفية")
        case .sys: return tr("SYSTEM", "النظام")
        case .files: return tr("FILES", "الملفات")
        case .web: return tr("BROWSER", "المتصفح")
        }
    }

    var icon: String {
        switch self {
        case .term: return "terminal"
        case .sys: return "cpu"
        case .files: return "folder"
        case .web: return "globe"
        }
    }
}

@MainActor
final class Router: ObservableObject {
    static let shared = Router()

    @Published var tab: MainTab = .term {
        didSet { if oldValue != tab { SoundFX.shared.play(.panels, volume: 0.5) } }
    }
    @Published var showSettings = false
    @Published var filesPath: URL = FileStore.shared.root
    @Published var previewFile: URL?
    @Published var toast: String?

    func openURL(_ url: URL, newTab: Bool = false) {
        BrowserStore.shared.open(url, newTab: newTab)
        tab = .web
    }

    func openFiles(at url: URL) {
        filesPath = url
        tab = .files
    }

    func preview(_ url: URL) {
        // الصوت والفيديو يفتحان في المشغل العائم
        if MediaPlayer.isMedia(url) { MediaPlayer.shared.open(url); return }
        previewFile = url
    }

    func showToast(_ text: String) {
        toast = text
        let current = text
        Task {
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            if toast == current { toast = nil }
        }
    }
}
