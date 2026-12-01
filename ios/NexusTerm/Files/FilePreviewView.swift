// معاينة الملفات داخل التطبيق: صور، فيديو وصوت، PDF، نصوص قابلة للتعديل، وعرض ست عشري لبقية الأنواع.
// لا تحتوي المعاينة على أي زر مشاركة أو فتح في تطبيق آخر.
import SwiftUI
import AVKit
import PDFKit

struct PreviewTarget: Identifiable {
    let url: URL
    var id: String { url.path }
}

struct FilePreviewView: View {
    let url: URL
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let t = settings.theme
        let kind = FileKind.of(url: url, isDirectory: false)
        NavigationStack {
            ZStack {
                t.background.ignoresSafeArea()
                switch kind {
                case .image: ImagePreview(url: url)
                case .video, .audio: MediaPreview(url: url)
                case .pdf: PDFPreview(url: url)
                case .text: TextPreview(url: url)
                case .html: HTMLPreview(url: url)
                default: HexPreview(url: url)
                }
            }
            .hudScreen(url.lastPathComponent)
            .hudCloseButton(tr("Close", "إغلاق")) { dismiss() }
        }
    }
}

private struct ImagePreview: View {
    let url: URL
    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1

    var body: some View {
        if let img = UIImage(contentsOfFile: url.path) {
            GeometryReader { geo in
                ScrollView([.horizontal, .vertical], showsIndicators: false) {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFit()
                        .frame(width: geo.size.width * scale, height: geo.size.height * scale)
                }
                .gesture(MagnificationGesture()
                    .onChanged { v in scale = min(max(lastScale * v, 1), 6) }
                    .onEnded { _ in lastScale = scale })
                .onTapGesture(count: 2) { scale = 1; lastScale = 1 }
            }
        } else {
            Text(tr("UNREADABLE IMAGE", "تعذّر عرض الصورة")).font(Mono.font(12))
        }
    }
}

private struct MediaPreview: View {
    let url: URL
    @State private var player: AVPlayer?

    var body: some View {
        VideoPlayer(player: player)
            .onAppear {
                let p = AVPlayer(url: url)
                player = p
                p.play()
            }
            .onDisappear { player?.pause() }
    }
}

private struct PDFPreview: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> PDFView {
        let v = PDFView()
        v.autoScales = true
        v.backgroundColor = .black
        v.document = PDFDocument(url: url)
        return v
    }

    func updateUIView(_ uiView: PDFView, context: Context) {}
}

private struct HTMLPreview: View {
    let url: URL
    @ObservedObject private var router = Router.shared
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "globe").font(.system(size: 40))
            Text(url.lastPathComponent).font(Mono.font(12))
            Button(tr("OPEN IN BROWSER", "فتح في المتصفح")) {
                dismiss()
                router.openURL(url, newTab: true)
            }
            .buttonStyle(HUDButtonStyle())
        }
        .foregroundStyle(settings.theme.accent)
    }
}

private struct TextPreview: View {
    let url: URL
    @State private var text = ""
    @State private var original = ""
    @State private var truncated = false
    @State private var status: String?
    @EnvironmentObject private var settings: AppSettings

    private let limit = 512 * 1024

    var body: some View {
        let t = settings.theme
        VStack(spacing: 4) {
            SandboxTextEditor(text: $text, color: UIColor(t.accent), editable: !truncated)
                .background(t.background)
            HStack {
                Text(truncated ? tr("READ ONLY: FILE TOO LARGE", "للقراءة فقط: الملف كبير") : (status ?? "\(text.count) \(tr("CHARS", "حرف"))"))
                    .font(Mono.font(9)).foregroundStyle(t.dim)
                Spacer()
                if !truncated && text != original {
                    Button(tr("SAVE", "حفظ")) { save() }.buttonStyle(HUDButtonStyle())
                }
            }
            .padding(.horizontal, 8).padding(.bottom, 6)
        }
        .onAppear(perform: load)
    }

    private func load() {
        let size = FileStore.shared.sizeOfItem(url)
        truncated = size > Int64(limit)
        let s = (try? FileStore.shared.readText(url, limit: limit)) ?? ""
        text = s
        original = s
    }

    private func save() {
        do {
            try FileStore.shared.write(text, to: url, append: false)
            original = text
            status = tr("SAVED", "تم الحفظ")
            SoundFX.shared.play(.granted, volume: 0.5)
        } catch {
            status = tr("ERR: ", "خطأ: ") + error.localizedDescription
            SoundFX.shared.play(.error, volume: 0.5)
        }
    }
}

private struct HexPreview: View {
    let url: URL
    @State private var dump = ""
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        ScrollView {
            Text(dump)
                .environment(\.layoutDirection, .leftToRight)
                .font(Mono.font(10))
                .foregroundStyle(settings.theme.accent)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
        }
        .onAppear {
            let size = FileStore.shared.sizeOfItem(url)
            var out = tr("FILE: ", "الملف: ") + url.lastPathComponent + "\n" + tr("SIZE: ", "الحجم: ") + "\(formatBytes(Double(size))) (\(size) \(tr("bytes", "بايت")))\n" + tr("TYPE: ", "النوع: ") + (url.pathExtension.isEmpty ? tr("unknown", "غير معروف") : url.pathExtension.uppercased()) + "\n\n"
            if let h = try? FileHandle(forReadingFrom: url) {
                let data = (try? h.read(upToCount: 1024)) ?? Data()
                try? h.close()
                out += HexPreview.hexDump(data)
                if size > 1024 { out += tr("\n… (first 1024 bytes)", "\n… (أول 1024 بايت)") }
            }
            dump = out
        }
    }

    static func hexDump(_ data: Data) -> String {
        var lines: [String] = []
        let bytes = [UInt8](data)
        var offset = 0
        while offset < bytes.count {
            let chunk = bytes[offset..<min(offset + 8, bytes.count)]
            let hex = chunk.map { String(format: "%02x", $0) }.joined(separator: " ")
            let ascii = String(chunk.map { (0x20...0x7e).contains($0) ? Character(UnicodeScalar($0)) : "." })
            lines.append(String(format: "%06lx  ", offset) + hex.padding(toLength: 24, withPad: " ", startingAt: 0) + " " + ascii)
            offset += 8
        }
        return lines.joined(separator: "\n")
    }
}

/// محرر نص مبني على UITextView دون خيارات المشاركة والبحث في الويب في قائمة التحديد.
private final class SandboxUITextView: UITextView {
    override var inputView: UIView? {
        get { AppKeyboardInputView.active ?? super.inputView }
        set { super.inputView = newValue }
    }

    override var inputAccessoryView: UIView? {
        get { AppKeyboardInputView.wanted && AppKeyboardInputView.instance != nil ? nil : super.inputAccessoryView }
        set { super.inputAccessoryView = newValue }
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

private struct SandboxTextEditor: UIViewRepresentable {
    @Binding var text: String
    let color: UIColor
    let editable: Bool

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    func makeUIView(context: Context) -> UITextView {
        let v = SandboxUITextView()
        v.backgroundColor = .clear
        v.font = UIFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        v.autocorrectionType = .no
        v.autocapitalizationType = .none
        v.smartQuotesType = .no
        v.smartDashesType = .no
        v.spellCheckingType = .no
        v.keyboardAppearance = .dark
        v.delegate = context.coordinator
        return v
    }

    func updateUIView(_ v: UITextView, context: Context) {
        if v.text != text { v.text = text }
        v.textColor = color
        v.tintColor = color
        v.isEditable = editable
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var text: Binding<String>
        init(text: Binding<String>) { self.text = text }
        func textViewDidChange(_ textView: UITextView) { text.wrappedValue = textView.text }
    }
}
