// نوافذ عائمة لعرض الملفات: كل ملف في نافذة مستقلة تُسحب ويتغيّر حجمها وتُصغَّر وتُغلق،
// ويمكن فتح عدة نوافذ معًا. لا يُستخدم fullScreenCover ولا sheet لعرض الملفات.
import SwiftUI

struct FileWindow: Identifiable, Equatable {
    let id = UUID()
    let url: URL
    var minimized = false
}

@MainActor
final class FileWindows: ObservableObject {
    static let shared = FileWindows()
    /// آخر عنصر هو الأعلى.
    @Published var windows: [FileWindow] = []
    private init() {}

    func open(_ url: URL) {
        if let i = windows.firstIndex(where: { $0.url == url }) {
            windows[i].minimized = false
            bringToFront(windows[i].id)
        } else {
            if windows.count >= 6 { windows.removeFirst() }
            windows.append(FileWindow(url: url))
        }
        SoundFX.shared.play(.expand, volume: 0.5)
    }

    func close(_ id: UUID) {
        windows.removeAll { $0.id == id }
        SoundFX.shared.play(.folder, volume: 0.4)
    }

    func setMinimized(_ id: UUID, _ v: Bool) {
        guard let i = windows.firstIndex(where: { $0.id == id }) else { return }
        windows[i].minimized = v
        if !v { bringToFront(id) }
    }

    func bringToFront(_ id: UUID) {
        guard let i = windows.firstIndex(where: { $0.id == id }), i != windows.count - 1 else { return }
        let w = windows.remove(at: i)
        windows.append(w)
    }
}

struct FileWindowsOverlay: View {
    @ObservedObject private var wm = FileWindows.shared

    var body: some View {
        GeometryReader { geo in
            ZStack {
                ForEach(Array(wm.windows.enumerated()), id: \.element.id) { index, w in
                    FloatingFileWindow(window: w, index: index, bounds: geo.size)
                }
            }
        }
        .animation(.easeOut(duration: 0.18), value: wm.windows)
        // طبقة النوافذ بإحداثيات LTR ثابتة حتى يتبع السحب الإصبع في الواجهة العربية؛ المحتوى يرجع لاتجاه اللغة
        .environment(\.layoutDirection, .leftToRight)
    }
}

private struct FloatingFileWindow: View {
    let window: FileWindow
    let index: Int
    let bounds: CGSize
    @ObservedObject private var wm = FileWindows.shared
    @EnvironmentObject private var settings: AppSettings
    @State private var center: CGPoint?
    @State private var size = CGSize(width: 340, height: 420)
    @State private var dragStart: CGPoint?
    @State private var resizeStart: CGSize?

    var body: some View {
        let s = window.minimized ? CGSize(width: min(220, bounds.width - 16), height: 40) : clamp(size)
        let c = clampCenter(center ?? defaultCenter(s), s)
        Group {
            if window.minimized { mini(s) } else { full(s) }
        }
        .frame(width: s.width, height: s.height)
        .position(c)
        .simultaneousGesture(TapGesture().onEnded { wm.bringToFront(window.id) })
        .transition(.scale(scale: 0.9).combined(with: .opacity))
        .onAppear { if center == nil { center = c } }
    }

    private func defaultCenter(_ s: CGSize) -> CGPoint {
        // كل نافذة جديدة تُزاح قليلًا حتى لا تغطي التي قبلها تمامًا
        let off = CGFloat(index % 5) * 24
        return CGPoint(x: bounds.width / 2 + off, y: s.height / 2 + 50 + off)
    }

    private func clamp(_ s: CGSize) -> CGSize {
        CGSize(width: min(max(s.width, 240), bounds.width - 8), height: min(max(s.height, 200), bounds.height - 8))
    }

    private func clampCenter(_ c: CGPoint, _ s: CGSize) -> CGPoint {
        CGPoint(x: min(max(c.x, s.width / 2 + 4), bounds.width - s.width / 2 - 4),
                y: min(max(c.y, s.height / 2 + 4), bounds.height - s.height / 2 - 4))
    }

    private func move(_ s: CGSize) -> some Gesture {
        DragGesture(coordinateSpace: .global)
            .onChanged { g in
                let start = dragStart ?? clampCenter(center ?? defaultCenter(s), s)
                if dragStart == nil { dragStart = start; wm.bringToFront(window.id) }
                center = clampCenter(CGPoint(x: start.x + g.translation.width, y: start.y + g.translation.height), s)
            }
            .onEnded { _ in dragStart = nil }
    }

    private func chrome<V: View>(_ v: V) -> some View {
        let t = settings.theme
        return v
            .environment(\.layoutDirection, settings.arabic ? .rightToLeft : .leftToRight)
            .background(t.background.opacity(0.95))
            .overlay(CornerBrackets().stroke(t.accent, lineWidth: 1.5))
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(t.dim, lineWidth: 0.6))
            .shadow(color: t.accent.opacity(0.45), radius: 12)
    }

    private var icon: String { FileKind.of(url: window.url, isDirectory: false).icon }

    private func mini(_ s: CGSize) -> some View {
        let t = settings.theme
        return chrome(HStack(spacing: 6) {
            Image(systemName: icon).foregroundStyle(t.accent)
            Text(window.url.lastPathComponent).font(Mono.font(10, .semibold)).lineLimit(1).foregroundStyle(t.accent)
            Spacer(minLength: 2)
            Button { wm.setMinimized(window.id, false) } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }
                .buttonStyle(HUDButtonStyle())
                .accessibilityLabel(tr("Expand", "تكبير"))
            Button { wm.close(window.id) } label: { Image(systemName: "xmark") }
                .buttonStyle(HUDButtonStyle())
                .accessibilityLabel(tr("Close", "إغلاق"))
        }
        .padding(.horizontal, 8)
        .frame(width: s.width, height: s.height))
        .gesture(move(s))
    }

    private func full(_ s: CGSize) -> some View {
        let t = settings.theme
        return chrome(VStack(spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                Text(window.url.lastPathComponent).font(Mono.font(10, .bold)).lineLimit(1)
                Spacer(minLength: 4)
                Button { wm.setMinimized(window.id, true) } label: { Image(systemName: "minus").frame(width: 12, height: 10) }
                    .buttonStyle(HUDButtonStyle())
                    .accessibilityLabel(tr("Minimize", "تصغير"))
                Button { wm.close(window.id) } label: { Image(systemName: "xmark").frame(width: 12, height: 10) }
                    .buttonStyle(HUDButtonStyle())
                    .accessibilityLabel(tr("Close", "إغلاق"))
            }
            .foregroundStyle(t.accent)
            .contentShape(Rectangle())
            .gesture(move(s))
            Rectangle().fill(t.dim).frame(height: 1)
            FilePreviewContent(url: window.url) { wm.close(window.id) }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
        }
        .padding(.horizontal, 8).padding(.top, 8).padding(.bottom, 18)   // شريط سفلي خاص بمقبض تغيير الحجم
        .frame(width: s.width, height: s.height))
        .overlay(alignment: .bottomTrailing) { resizeHandle(s).offset(x: 5, y: 5) }   // المقبض على الحافة خارج منطقة الأزرار
    }

    private func resizeHandle(_ s: CGSize) -> some View {
        let t = settings.theme
        return Image(systemName: "arrow.down.right.and.arrow.up.left")
            .rotationEffect(.degrees(90))
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(t.accent.opacity(0.8))
            .frame(width: 18, height: 18)
            .background(t.background.opacity(0.6))
            .contentShape(Rectangle())
            .gesture(DragGesture(coordinateSpace: .global)
                .onChanged { g in
                    let start = resizeStart ?? s
                    if resizeStart == nil { resizeStart = start; dragStart = clampCenter(center ?? defaultCenter(s), s) }
                    let ns = clamp(CGSize(width: start.width + g.translation.width, height: start.height + g.translation.height))
                    size = ns
                    if let c0 = dragStart {
                        center = CGPoint(x: c0.x - start.width / 2 + ns.width / 2, y: c0.y - start.height / 2 + ns.height / 2)
                    }
                }
                .onEnded { _ in resizeStart = nil; dragStart = nil })
            .environment(\.layoutDirection, .leftToRight)
    }
}
