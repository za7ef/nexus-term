// نقطة بداية التطبيق والشاشة الرئيسية: الإقلاع، الشريط العلوي، وتوزيع اللوحات حسب عرض الشاشة.
import SwiftUI

@main
struct NexusTermApp: App {
    @StateObject private var settings = AppSettings.shared

    init() {
        WebKeyboard.checkPreviousCrash()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(settings)
                // اتجاه الواجهة يتبع اللغة المختارة: من اليمين لليسار في العربية
                .environment(\.layoutDirection, settings.arabic ? .rightToLeft : .leftToRight)
                .environment(\.locale, Locale(identifier: settings.arabic ? "ar" : "en"))
                .preferredColorScheme(.dark)
                .statusBarHidden(true)
                .persistentSystemOverlays(.hidden)
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.scenePhase) private var scenePhase
    @State private var booting = true
    @State private var checkedUpdate = false

    var body: some View {
        ZStack {
            if booting && settings.bootAnimation {
                BootView { withAnimation(.easeInOut(duration: 0.4)) { booting = false } }
                    .transition(.opacity)
            } else {
                MainView()
                    .transition(.opacity)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { SystemMonitor.shared.start() } else { SystemMonitor.shared.stop() }
        }
        .onAppear {
            // كيبورد الحقول يُنشأ هنا مرة واحدة بعد جاهزية المشهد وقبل أي حقل نشط
            AppKeyboardInputView.prepare()
            SystemMonitor.shared.start()
            if !checkedUpdate {
                checkedUpdate = true
                Task { await UpdateChecker.shared.check() }
            }
        }
    }
}

struct MainView: View {
    @EnvironmentObject private var settings: AppSettings
    @ObservedObject private var router = Router.shared
    @ObservedObject private var updater = UpdateChecker.shared
    @State private var keyboardVisible = true
    @State private var appeared = false

    var body: some View {
        let t = settings.theme
        GeometryReader { geo in
            let wide = geo.size.width >= 700 || geo.size.width > geo.size.height * 1.2
            ZStack {
                GridBackground()
                VStack(spacing: 8) {
                    header
                    if wide {
                        HStack(alignment: .top, spacing: 8) {
                            ScrollView(showsIndicators: false) {
                                VStack(spacing: 8) {
                                    ClockPanel().appearEffect(appeared, delay: 0.0)
                                    SystemPanel().appearEffect(appeared, delay: 0.08)
                                    CPUPanel().appearEffect(appeared, delay: 0.16)
                                    MemoryPanel().appearEffect(appeared, delay: 0.24)
                                }
                            }
                            .frame(width: min(geo.size.width * 0.26, 300))
                            center(wide: true)
                                .frame(maxWidth: .infinity)
                                .appearEffect(appeared, delay: 0.12)
                            ScrollView(showsIndicators: false) {
                                VStack(spacing: 8) {
                                    NetworkPanel().appearEffect(appeared, delay: 0.04)
                                    MapPanel().appearEffect(appeared, delay: 0.12)
                                    StoragePanel().appearEffect(appeared, delay: 0.2)
                                    BatteryPanel().appearEffect(appeared, delay: 0.28)
                                }
                            }
                            .frame(width: min(geo.size.width * 0.26, 300))
                        }
                    } else {
                        center(wide: false)
                            .appearEffect(appeared, delay: 0.05)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.top, 4)
                .padding(.bottom, 2)

                ScanlineOverlay()

                MediaPlayerOverlay()

                AIChatOverlay()

                if let toast = router.toast {
                    VStack {
                        Spacer()
                        Text(toast)
                            .font(Mono.font(11, .semibold))
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .foregroundStyle(Color.black)
                            .background(t.accent)
                            .clipShape(RoundedRectangle(cornerRadius: 3))
                            .shadow(color: t.accent, radius: 8)
                            .padding(.bottom, 30)
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .allowsHitTesting(false)
                }
            }
        }
        .animation(.easeInOut(duration: 0.2), value: router.toast)
        .onAppear {
            SoundFX.shared.play(.panels, volume: 0.6)
            withAnimation { appeared = true }
        }
        .sheet(isPresented: $router.showSettings) {
            SettingsView().environmentObject(settings)
                .presentationBackground(settings.theme.background)
        }
        .fullScreenCover(item: Binding(get: { router.previewFile.map(PreviewTarget.init) },
                                       set: { router.previewFile = $0?.url })) { target in
            FilePreviewView(url: target.url).environmentObject(settings)
        }
        .sheet(item: Binding(get: { updater.available }, set: { if $0 == nil { updater.dismiss() } })) { release in
            UpdateSheet(release: release,
                        onLater: { updater.later() },
                        onUpdate: { updater.dismiss() })
                .environmentObject(settings)
        }
    }

    private var header: some View {
        let t = settings.theme
        return HStack(spacing: 6) {
            Text("NEXUS")
                .font(Mono.font(13, .heavy)).tracking(3)
                .foregroundStyle(t.accent)
                .shadow(color: t.accent.opacity(0.8), radius: 5)
            Spacer(minLength: 4)
            ForEach(MainTab.allCases) { tab in
                Button {
                    router.tab = tab
                    if tab == .web { BrowserStore.shared.ensureTab() }
                } label: {
                    Image(systemName: tab.icon)
                        .frame(width: 18, height: 14)
                }
                .buttonStyle(HUDButtonStyle(active: router.tab == tab))
                .accessibilityLabel(tab.title)
            }
            if router.tab == .term && !settings.systemKeyboard {
                Button { keyboardVisible.toggle(); SoundFX.shared.play(.keyboard, volume: 0.5) } label: {
                    Image(systemName: keyboardVisible ? "keyboard.chevron.compact.down" : "keyboard")
                        .frame(width: 18, height: 14)
                }
                .buttonStyle(HUDButtonStyle())
            }
            Button { router.showSettings = true; SoundFX.shared.play(.expand, volume: 0.5) } label: {
                Image(systemName: "gearshape").frame(width: 18, height: 14)
            }
            .buttonStyle(HUDButtonStyle())
        }
    }

    @ViewBuilder
    private func center(wide: Bool) -> some View {
        switch router.tab {
        case .term:
            VStack(spacing: 6) {
                if !wide { StatusStrip() }
                TerminalView(showKeyboard: keyboardVisible)
            }
        case .sys:
            ScrollView(showsIndicators: false) {
                VStack(spacing: 8) {
                    ClockPanel()
                    SystemPanel()
                    CPUPanel()
                    MemoryPanel()
                    NetworkPanel()
                    MapPanel()
                    StoragePanel()
                    BatteryPanel()
                }
            }
        case .files:
            Panel(title: tr("FILESYSTEM", "نظام الملفات"), trailing: tr("PRIVATE", "خاص")) { FilesView() }
        case .web:
            Panel(title: tr("BROWSER", "المتصفح"), trailing: "\(BrowserStore.shared.tabs.count) \(tr("TABS", "تبويبات"))") { BrowserView() }
        }
    }
}

/// أنيميشن ظهور اللوحات: تتمدد عموديًا من خط متوهج ثم تظهر.
private struct AppearEffect: ViewModifier {
    let shown: Bool
    let delay: Double

    func body(content: Content) -> some View {
        content
            .scaleEffect(x: 1, y: shown ? 1 : 0.02, anchor: .center)
            .opacity(shown ? 1 : 0)
            .animation(.easeOut(duration: 0.45).delay(delay), value: shown)
    }
}

extension View {
    func appearEffect(_ shown: Bool, delay: Double) -> some View {
        modifier(AppearEffect(shown: shown, delay: delay))
    }
}
