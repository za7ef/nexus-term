// شاشة الإقلاع: نص سجل متدفق بسرعة، ثم شعار متوهج مع وميض، على طريقة eDEX-UI. اللمس يتخطاها.
import SwiftUI

struct BootView: View {
    let onFinish: () -> Void
    @EnvironmentObject private var settings: AppSettings
    @State private var shown: [String] = []
    @State private var showLogo = false
    @State private var glitch = false
    @State private var finished = false

    private static func bootLines() -> [String] {
        let id = DeviceInfo.identifier
        var l: [String] = [
            tr("NEXUS BIOS v\(UpdateChecker.currentVersion) — POST", "نظام NEXUS الأساسي v\(UpdateChecker.currentVersion) — فحص التشغيل"),
            tr("CPU0: \(id) arm64, \(DeviceInfo.coreCount) cores", "CPU0: \(id) arm64، \(DeviceInfo.coreCount) أنوية"),
            tr("Memory: \(formatBytes(DeviceInfo.memory)) OK", "RAM: \(formatBytes(DeviceInfo.memory)) سليمة"),
            "Kernel: " + DeviceInfo.kernel,
            tr("Loading sandbox root .................. OK", "تحميل جذر الحاوية .................. تم"),
            tr("Mounting /Documents ................... OK", "تركيب /Documents ................... تم"),
            tr("Mounting /Downloads ................... OK", "تركيب /Downloads ................... تم"),
        ]
        let modules = ["netstat", "path_monitor", "vm_stats", "host_cpu_load", "battery_bus", "thermal_zone",
                       "webkit_engine", "file_daemon", "audio_fx", "geo_grid", "keyboard_hid", "tty0", "tty1", "crt_shader"]
        for (i, m) in modules.enumerated() {
            l.append(String(format: tr("[%8.6f] init: module %@ loaded", "[%8.6f] تهيئة: تم تحميل الوحدة %@"), Double(i) * 0.0137 + 0.0021, m))
        }
        for i in 0..<14 {
            let addr = String(format: "0x%08lX", 0x1A2B_0000 &+ i &* 0x3F00)
            l.append(tr("mem: probe \(addr) .... \(i % 5 == 4 ? "remap" : "ok")", "ذاكرة: فحص \(addr) .... \(i % 5 == 4 ? "إعادة تعيين" : "سليم")"))
        }
        l += [
            tr("Starting display server ............... OK", "تشغيل خادم العرض ............... تم"),
            tr("Applying theme: ", "تطبيق الثيم: ") + AppSettings.shared.theme.name,
            tr("Spawning shell on tty0", "تشغيل الطرفية على tty0"),
            tr("All systems nominal.", "كل الأنظمة تعمل بشكل طبيعي."),
        ]
        return l
    }

    var body: some View {
        let t = settings.theme
        ZStack {
            Color.black.ignoresSafeArea()
            if !showLogo {
                ScrollViewReader { proxy in
                    ScrollView(showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 1) {
                            ForEach(Array(shown.enumerated()), id: \.offset) { i, line in
                                Text(line).font(Mono.font(10)).foregroundStyle(t.accent.opacity(0.85)).id(i)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                    }
                    .onChange(of: shown.count) { _, n in proxy.scrollTo(n - 1, anchor: .bottom) }
                }
            } else {
                VStack(spacing: 10) {
                    ZStack {
                        Text("NEXUS TERM")
                            .font(Mono.font(34, .bold)).tracking(6)
                            .foregroundStyle(Color.red.opacity(glitch ? 0.6 : 0))
                            .offset(x: glitch ? -3 : 0)
                        Text("NEXUS TERM")
                            .font(Mono.font(34, .bold)).tracking(6)
                            .foregroundStyle(Color.cyan.opacity(glitch ? 0.6 : 0))
                            .offset(x: glitch ? 3 : 0)
                        Text("NEXUS TERM")
                            .font(Mono.font(34, .bold)).tracking(6)
                            .foregroundStyle(t.accent)
                            .shadow(color: t.accent, radius: 12)
                    }
                    Rectangle().fill(t.accent).frame(width: 220, height: 1).shadow(color: t.accent, radius: 4)
                    Text(tr("ACCESS GRANTED", "تم منح الوصول")).font(Mono.font(12)).tracking(hudTracking(tr("ACCESS GRANTED", "تم منح الوصول"), 4)).foregroundStyle(t.accent.opacity(0.8))
                }
                .transition(.opacity.combined(with: .scale(scale: 1.08)))
            }
            ScanlineOverlay()
        }
        .contentShape(Rectangle())
        .onTapGesture { finish() }
        .task { await run() }
    }

    private func run() async {
        SoundFX.shared.play(.scan, volume: 0.5)
        for line in Self.bootLines() {
            if finished { return }
            shown.append(line)
            SoundFX.shared.play(.stdout, volume: 0.3, minInterval: 0.04)
            try? await Task.sleep(nanoseconds: 45_000_000)
        }
        if finished { return }
        SoundFX.shared.stop(.scan)
        withAnimation(.easeOut(duration: 0.35)) { showLogo = true }
        SoundFX.shared.play(.granted, volume: 0.8)
        for _ in 0..<4 {
            glitch = true
            try? await Task.sleep(nanoseconds: 70_000_000)
            glitch = false
            try? await Task.sleep(nanoseconds: 120_000_000)
        }
        try? await Task.sleep(nanoseconds: 700_000_000)
        finish()
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        SoundFX.shared.stop(.scan)
        onFinish()
    }
}

/// خطوط مسح أفقية خفيفة مع وميض بسيط، مثل شاشات CRT.
struct ScanlineOverlay: View {
    @State private var flicker = false

    var body: some View {
        Canvas { ctx, size in
            var y: CGFloat = 0
            var p = Path()
            while y < size.height {
                p.addRect(CGRect(x: 0, y: y, width: size.width, height: 1))
                y += 3
            }
            ctx.fill(p, with: .color(.black.opacity(0.22)))
        }
        .opacity(flicker ? 0.9 : 1)
        .allowsHitTesting(false)
        .ignoresSafeArea()
        .onAppear {
            withAnimation(.easeInOut(duration: 0.08).repeatForever(autoreverses: true)) { flicker = true }
        }
    }
}
