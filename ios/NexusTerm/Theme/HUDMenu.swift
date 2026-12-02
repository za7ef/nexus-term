// قائمة الضغط المطوّل بثيم الواجهة بدل قائمة iOS الرمادية.
import SwiftUI

struct HUDMenuItem: Identifiable {
    let id = UUID()
    let title: String
    let icon: String
    var destructive = false
    let action: () -> Void
}

@MainActor
final class HUDMenuCenter: ObservableObject {
    static let shared = HUDMenuCenter()
    @Published private(set) var items: [HUDMenuItem] = []
    @Published private(set) var title: String = ""
    /// إطار العنصر بالإحداثيات العامة (global) للشاشة.
    @Published private(set) var anchor: CGRect = .zero
    @Published private(set) var visible = false

    func show(title: String, items: [HUDMenuItem], anchor: CGRect) {
        guard !items.isEmpty else { return }
        self.title = title
        self.items = items
        self.anchor = anchor
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        SoundFX.shared.play(.expand, volume: 0.5)
        withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) { visible = true }
    }

    func dismiss() {
        withAnimation(.easeOut(duration: 0.15)) { visible = false }
    }

    func run(_ item: HUDMenuItem) {
        dismiss()
        SoundFX.shared.play(item.destructive ? .denied : .stdin, volume: 0.4)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { item.action() }
    }
}

/// طبقة القائمة فوق كل الواجهة؛ تُركَّب مرة واحدة في MainView.
struct HUDMenuLayer: View {
    @ObservedObject private var center = HUDMenuCenter.shared
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        GeometryReader { geo in
            if center.visible {
                let t = settings.theme
                let w: CGFloat = min(250, geo.size.width - 24)
                let h = CGFloat(center.items.count) * 38 + (center.title.isEmpty ? 10 : 34)
                let a = center.anchor
                let below = a.maxY + 6 + h < geo.size.height - 20
                let y = below ? a.maxY + 6 + h / 2 : max(h / 2 + 20, a.minY - 6 - h / 2)
                let x = min(max(a.midX, w / 2 + 12), geo.size.width - w / 2 - 12)
                ZStack(alignment: .topLeading) {
                    Color.black.opacity(0.55)
                        .contentShape(Rectangle())
                        .onTapGesture { center.dismiss() }
                        .transition(.opacity)
                    menu(t)
                        .frame(width: w)
                        .position(x: x, y: y)
                        .transition(.scale(scale: 0.85, anchor: below ? .top : .bottom).combined(with: .opacity))
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(center.visible)
        // الإحداثيات هندسية ثابتة؛ محتوى القائمة يرجع لاتجاه اللغة
        .environment(\.layoutDirection, .leftToRight)
    }

    private func menu(_ t: AppTheme) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if !center.title.isEmpty {
                Text(center.title)
                    .font(Mono.font(10, .bold)).tracking(hudTracking(center.title, 1))
                    .foregroundStyle(t.accent.opacity(0.7)).lineLimit(1).truncationMode(.middle)
                    .padding(.horizontal, 12).padding(.top, 10).padding(.bottom, 6)
                Rectangle().fill(t.dim).frame(height: 1)
            }
            ForEach(center.items) { item in
                let c: Color = item.destructive ? Color(red: 1, green: 0.32, blue: 0.32) : t.accent
                Button { center.run(item) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: item.icon).frame(width: 18)
                        Text(item.title).font(Mono.font(12, .semibold))
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(c)
                    .shadow(color: c.opacity(0.5), radius: 3)
                    .padding(.horizontal, 12)
                    .frame(height: 38)
                    .contentShape(Rectangle())
                }
                .buttonStyle(HUDMenuRowStyle(color: c))
            }
        }
        .padding(.bottom, center.title.isEmpty ? 5 : 0)
        .padding(.top, center.title.isEmpty ? 5 : 0)
        .environment(\.layoutDirection, settings.arabic ? .rightToLeft : .leftToRight)
        .background(t.background.opacity(0.96))
        .overlay(RoundedRectangle(cornerRadius: 3).stroke(t.accent.opacity(0.8), lineWidth: 1))
        .overlay(CornerBrackets().stroke(t.accent, lineWidth: 2))
        .shadow(color: t.accent.opacity(0.45), radius: 10)
    }
}

private struct HUDMenuRowStyle: ButtonStyle {
    let color: Color
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.background(configuration.isPressed ? color.opacity(0.18) : .clear)
    }
}

/// بديل contextMenu: ضغط مطوّل يفتح قائمة الثيم بجانب العنصر.
struct HUDContextMenu: ViewModifier {
    let title: String
    let items: () -> [HUDMenuItem]
    @State private var frame: CGRect = .zero

    func body(content: Content) -> some View {
        content
            .background(GeometryReader { g in
                Color.clear
                    .onAppear { frame = g.frame(in: .global) }
                    .onChange(of: g.frame(in: .global)) { _, f in frame = f }
            })
            .onLongPressGesture(minimumDuration: 0.4) {
                HUDMenuCenter.shared.show(title: title, items: items(), anchor: frame)
            }
    }
}

extension View {
    func hudContextMenu(_ title: String = "", items: @escaping () -> [HUDMenuItem]) -> some View {
        modifier(HUDContextMenu(title: title, items: items))
    }
}
