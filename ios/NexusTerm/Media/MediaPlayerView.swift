// نافذة المشغل العائمة بأسلوب eDEX: تُسحب من شريط العنوان، ويتغيّر حجمها من الزاوية،
// وتُصغَّر إلى شريط صغير، ويستمر التشغيل أثناء التنقل بين الطرفية والمتصفح والملفات.
import AVFoundation
import SwiftUI
import UIKit

/// عرض الفيديو بطبقة AVPlayerLayer، مع فصلها في الخلفية حتى يستمر الصوت.
struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer

    final class LayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
        weak var player: AVPlayer?
        private var observers: [NSObjectProtocol] = []

        func observe() {
            let nc = NotificationCenter.default
            observers.append(nc.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
                self?.playerLayer.player = nil
            })
            observers.append(nc.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
                self?.playerLayer.player = self?.player
            })
        }

        deinit { observers.forEach { NotificationCenter.default.removeObserver($0) } }
    }

    func makeUIView(context: Context) -> LayerView {
        let v = LayerView()
        v.backgroundColor = .black
        v.player = player
        v.playerLayer.player = player
        v.playerLayer.videoGravity = .resizeAspect
        v.observe()
        return v
    }

    func updateUIView(_ v: LayerView, context: Context) {
        if v.playerLayer.player !== player && UIApplication.shared.applicationState != .background {
            v.player = player
            v.playerLayer.player = player
        }
    }
}

struct SpectrumView: View {
    let bands: [Float]
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        let t = settings.theme
        Canvas { ctx, size in
            let n = bands.count
            guard n > 0 else { return }
            let gap: CGFloat = 2
            let w = (size.width - gap * CGFloat(n - 1)) / CGFloat(n)
            for (i, v) in bands.enumerated() {
                let h = max(2, CGFloat(v) * size.height)
                let rect = CGRect(x: CGFloat(i) * (w + gap), y: size.height - h, width: w, height: h)
                ctx.fill(Path(rect), with: .color(t.accent.opacity(0.35 + Double(v) * 0.65)))
            }
        }
        .shadow(color: t.accent.opacity(0.6), radius: 4)
        .environment(\.layoutDirection, .leftToRight)
    }
}

/// شريط تقدم متوهج يمكن سحبه للتقديم.
struct GlowProgress: View {
    let value: Double
    let duration: Double
    let onSeek: (Double) -> Void
    @EnvironmentObject private var settings: AppSettings
    @State private var dragging: Double?

    var body: some View {
        let t = settings.theme
        GeometryReader { geo in
            let shown = dragging ?? (duration > 0 ? value / duration : 0)
            let w = geo.size.width * CGFloat(min(max(shown, 0), 1))
            ZStack(alignment: .leading) {
                Rectangle().fill(t.faint).frame(height: 4)
                Rectangle().fill(t.accent).frame(width: w, height: 4).shadow(color: t.accent, radius: 5)
                Rectangle().fill(t.accent).frame(width: 3, height: 12).offset(x: max(w - 1.5, 0)).shadow(color: t.accent, radius: 6)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { g in dragging = min(max(g.location.x / max(geo.size.width, 1), 0), 1) }
                .onEnded { g in
                    let f = min(max(g.location.x / max(geo.size.width, 1), 0), 1)
                    dragging = nil
                    if duration > 0 { onSeek(f * duration) }
                })
        }
        .frame(height: 16)
        .environment(\.layoutDirection, .leftToRight)
    }
}

/// شريط صوت بنفس الأسلوب.
struct GlowSlider: View {
    @Binding var value: Float
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        let t = settings.theme
        GeometryReader { geo in
            let w = geo.size.width * CGFloat(value)
            ZStack(alignment: .leading) {
                Rectangle().fill(t.faint).frame(height: 3)
                Rectangle().fill(t.accent).frame(width: w, height: 3).shadow(color: t.accent, radius: 4)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                value = Float(min(max(g.location.x / max(geo.size.width, 1), 0), 1))
            })
        }
        .frame(height: 16)
        .environment(\.layoutDirection, .leftToRight)
    }
}

func formatClock(_ s: Double) -> String {
    guard s.isFinite, s >= 0 else { return "0:00" }
    let t = Int(s)
    return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, (t / 60) % 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60)
}

struct MediaPlayerOverlay: View {
    @ObservedObject private var mp = MediaPlayer.shared
    @EnvironmentObject private var settings: AppSettings
    @State private var center: CGPoint?
    @State private var size = CGSize(width: 340, height: 300)
    @State private var dragStart: CGPoint?
    @State private var resizeStart: CGSize?

    var body: some View {
        GeometryReader { geo in
            if mp.visible {
                let bounds = geo.size
                let s = mp.minimized ? CGSize(width: min(260, bounds.width - 16), height: 44) : clamp(size, in: bounds)
                let c = clampCenter(center ?? CGPoint(x: bounds.width / 2, y: bounds.height - s.height / 2 - 24), size: s, in: bounds)
                Group {
                    if mp.minimized { miniBar(bounds: bounds) } else { window(size: s, bounds: bounds) }
                }
                .frame(width: s.width, height: s.height)
                .position(c)
                .transition(.scale(scale: 0.9).combined(with: .opacity))
                .onAppear { if center == nil { center = c } }
            }
        }
        .animation(.easeOut(duration: 0.18), value: mp.minimized)
        .animation(.easeOut(duration: 0.18), value: mp.visible)
        // طبقة النوافذ بإحداثيات LTR ثابتة حتى يتبع السحب الإصبع في الواجهة العربية؛ المحتوى يرجع لاتجاه اللغة
        .environment(\.layoutDirection, .leftToRight)
    }

    private func clamp(_ s: CGSize, in b: CGSize) -> CGSize {
        CGSize(width: min(max(s.width, 260), b.width - 8), height: min(max(s.height, mp.isVideo ? 260 : 210), b.height - 8))
    }

    private func clampCenter(_ c: CGPoint, size s: CGSize, in b: CGSize) -> CGPoint {
        CGPoint(x: min(max(c.x, s.width / 2 + 4), b.width - s.width / 2 - 4),
                y: min(max(c.y, s.height / 2 + 4), b.height - s.height / 2 - 4))
    }

    private func moveGesture(size s: CGSize, bounds: CGSize) -> some Gesture {
        DragGesture(coordinateSpace: .global)
            .onChanged { g in
                let start = dragStart ?? clampCenter(center ?? .zero, size: s, in: bounds)
                if dragStart == nil { dragStart = start }
                center = clampCenter(CGPoint(x: start.x + g.translation.width, y: start.y + g.translation.height), size: s, in: bounds)
            }
            .onEnded { _ in dragStart = nil }
    }

    // MARK: - الشريط المصغّر

    private func miniBar(bounds: CGSize) -> some View {
        let t = settings.theme
        return GeometryReader { geo in
            HStack(spacing: 8) {
                Image(systemName: mp.isVideo ? "film" : "waveform").foregroundStyle(t.accent)
                Text(mp.current?.lastPathComponent ?? "").font(Mono.font(10, .semibold)).lineLimit(1).foregroundStyle(t.accent)
                Spacer(minLength: 2)
                Button { mp.toggle() } label: { Image(systemName: mp.isPlaying ? "pause.fill" : "play.fill") }
                    .buttonStyle(HUDButtonStyle())
                Button { mp.minimized = false } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }
                    .buttonStyle(HUDButtonStyle())
                    .accessibilityLabel(tr("Expand", "تكبير"))
            }
            .padding(.horizontal, 8)
            .frame(width: geo.size.width, height: geo.size.height)
            .environment(\.layoutDirection, settings.arabic ? .rightToLeft : .leftToRight)
            .background(t.background.opacity(0.92))
            .overlay(CornerBrackets().stroke(t.accent, lineWidth: 1.5))
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(t.dim, lineWidth: 0.6))
            .shadow(color: t.accent.opacity(0.45), radius: 10)
            .gesture(moveGesture(size: geo.size, bounds: bounds))
        }
    }

    // MARK: - النافذة الكاملة

    private func window(size s: CGSize, bounds: CGSize) -> some View {
        let t = settings.theme
        return VStack(spacing: 6) {
            // شريط العنوان: للسحب
            HStack(spacing: 6) {
                Text(tr("MEDIA", "المشغل")).font(Mono.font(10, .bold)).tracking(hudTracking(tr("MEDIA", "المشغل"), 1.5))
                Text(mp.current?.lastPathComponent ?? "").font(Mono.font(10)).lineLimit(1)
                    .foregroundStyle(t.accent.opacity(0.7))
                Spacer(minLength: 4)
                Button { mp.minimized = true; SoundFX.shared.play(.folder, volume: 0.4) } label: { Image(systemName: "minus").frame(width: 12, height: 10) }
                    .buttonStyle(HUDButtonStyle())
                    .accessibilityLabel(tr("Minimize", "تصغير"))
                Button { mp.close(); SoundFX.shared.play(.folder, volume: 0.4) } label: { Image(systemName: "xmark").frame(width: 12, height: 10) }
                    .buttonStyle(HUDButtonStyle())
                    .accessibilityLabel(tr("Close", "إغلاق"))
            }
            .foregroundStyle(t.accent)
            .contentShape(Rectangle())
            .gesture(moveGesture(size: s, bounds: bounds))
            Rectangle().fill(t.dim).frame(height: 1)

            if mp.showPlaylist {
                playlistView
            } else if mp.isVideo {
                PlayerLayerView(player: mp.player)
                    .overlay(RoundedRectangle(cornerRadius: 2).stroke(t.dim, lineWidth: 0.6))
                    .onTapGesture { mp.toggle() }
                SpectrumView(bands: mp.bands).frame(height: 22)
            } else {
                SpectrumView(bands: mp.bands).frame(maxHeight: .infinity)
            }

            if let f = mp.failed {
                Text(tr("Can't play: ", "تعذّر التشغيل: ") + f).font(Mono.font(9)).foregroundStyle(Color(red: 1, green: 0.4, blue: 0.4)).lineLimit(2)
            }

            GlowProgress(value: mp.time, duration: mp.duration) { mp.seek(to: $0) }
            HStack {
                Text(formatClock(mp.time))
                Spacer()
                Text(formatClock(mp.duration))
            }
            .font(Mono.font(9)).foregroundStyle(t.accent.opacity(0.7))
            .environment(\.layoutDirection, .leftToRight)

            // أزرار النقل تبقى من اليسار إلى اليمين كما في مشغلات iOS؛ في النافذة الضيقة تُحذف أزرار القفز ±10
            ViewThatFits(in: .horizontal) {
                transport(full: true)
                transport(full: false)
            }
            .environment(\.layoutDirection, .leftToRight)

            ViewThatFits(in: .horizontal) {
                optionsRow(volumeWidth: 110)
                optionsRow(volumeWidth: 60)
                HStack(spacing: 4) {
                    rateButton
                    repeatButton
                    playlistButton
                }
            }
            .environment(\.layoutDirection, .leftToRight)
        }
        .padding(.horizontal, 8).padding(.top, 8).padding(.bottom, 18)   // شريط سفلي خاص بمقبض تغيير الحجم
        .frame(width: s.width, height: s.height)
        .environment(\.layoutDirection, settings.arabic ? .rightToLeft : .leftToRight)
        .background(t.background.opacity(0.94))
        .overlay(CornerBrackets().stroke(t.accent, lineWidth: 1.5))
        .overlay(RoundedRectangle(cornerRadius: 3).stroke(t.dim, lineWidth: 0.6))
        .shadow(color: t.accent.opacity(0.45), radius: 12)
        .overlay(alignment: .bottomTrailing) { resizeHandle(size: s, bounds: bounds).offset(x: 5, y: 5) }   // المقبض على الحافة خارج منطقة الأزرار
    }

    private func transport(full: Bool) -> some View {
        HStack(spacing: 6) {
            Button { mp.previous() } label: { Image(systemName: "backward.end.fill") }
            if full { Button { mp.skip(-10) } label: { Image(systemName: "gobackward.10") } }
            Button { mp.toggle() } label: { Image(systemName: mp.isPlaying ? "pause.fill" : "play.fill").frame(width: 22) }
                .buttonStyle(HUDButtonStyle(active: true))
            if full { Button { mp.skip(10) } label: { Image(systemName: "goforward.10") } }
            Button { mp.next() } label: { Image(systemName: "forward.end.fill") }
        }
        .buttonStyle(HUDButtonStyle())
        .fixedSize()
    }

    private func optionsRow(volumeWidth: CGFloat) -> some View {
        let t = settings.theme
        return HStack(spacing: 6) {
            Image(systemName: mp.volume == 0 ? "speaker.slash" : "speaker.wave.2").font(.system(size: 11)).foregroundStyle(t.accent)
            GlowSlider(value: $mp.volume).frame(width: volumeWidth)
            Spacer(minLength: 4)
            rateButton
            repeatButton
            playlistButton
        }
        .frame(minWidth: volumeWidth + 150)
    }

    private var rateButton: some View {
        Button { mp.cycleRate() } label: { Text(rateLabel).frame(minWidth: 30) }
            .buttonStyle(HUDButtonStyle())
            .accessibilityLabel(tr("Speed", "السرعة"))
            .fixedSize()
    }

    private var repeatButton: some View {
        Button { mp.cycleRepeat() } label: { Image(systemName: mp.repeatMode.icon) }
            .buttonStyle(HUDButtonStyle(active: mp.repeatMode != .off))
            .accessibilityLabel(tr("Repeat", "تكرار"))
            .fixedSize()
    }

    private var playlistButton: some View {
        Button { mp.showPlaylist.toggle() } label: { Image(systemName: "list.bullet") }
            .buttonStyle(HUDButtonStyle(active: mp.showPlaylist))
            .accessibilityLabel(tr("Playlist", "قائمة التشغيل"))
            .fixedSize()
    }

    private var rateLabel: String {
        let r = mp.rate
        return r == r.rounded() ? String(format: "%.0f×", r) : String(format: "%g×", r)
    }

    private func resizeHandle(size s: CGSize, bounds: CGSize) -> some View {
        let t = settings.theme
        return Image(systemName: "arrow.down.right.and.arrow.up.left")
            .rotationEffect(.degrees(90))
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(t.accent.opacity(0.8))
            .frame(width: 18, height: 18)
            .contentShape(Rectangle())
            .gesture(DragGesture(coordinateSpace: .global)
                .onChanged { g in
                    let start = resizeStart ?? s
                    if resizeStart == nil {
                        resizeStart = start
                        dragStart = clampCenter(center ?? .zero, size: s, in: bounds)
                    }
                    // الزاوية العليا اليسرى ثابتة، فيتحرك المركز بنصف التغيّر
                    let ns = clamp(CGSize(width: start.width + g.translation.width, height: start.height + g.translation.height), in: bounds)
                    size = ns
                    if let c0 = dragStart {
                        center = CGPoint(x: c0.x - start.width / 2 + ns.width / 2, y: c0.y - start.height / 2 + ns.height / 2)
                    }
                }
                .onEnded { _ in resizeStart = nil; dragStart = nil })
            .environment(\.layoutDirection, .leftToRight)
    }

    private var playlistView: some View {
        let t = settings.theme
        return ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(mp.playlist, id: \.self) { u in
                    let on = u == mp.current
                    Button {
                        mp.load(u, autoplay: true)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: on ? (mp.isPlaying ? "speaker.wave.2.fill" : "pause.fill") : (MediaPlayer.isMedia(u) && FileKind.of(url: u, isDirectory: false) == .video ? "film" : "music.note"))
                                .frame(width: 14)
                            Text(u.lastPathComponent).lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .font(Mono.font(10, on ? .bold : .regular))
                        .padding(.vertical, 4).padding(.horizontal, 4)
                        .foregroundStyle(on ? Color.black : t.accent)
                        .background(on ? t.accent : Color.clear)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .frame(maxHeight: .infinity)
    }
}
