// الثيمات والألوان والعناصر البصرية المشتركة (لوحات بحدود متوهجة وخطوط أحادية العرض).
import SwiftUI

struct AppTheme: Identifiable, Equatable {
    let id: String
    let enName: String
    var arName: String = ""
    let r: Double, g: Double, b: Double
    let background: Color

    var name: String { tr(enName, arName) }

    init(id: String, name: String, ar: String, r: Double, g: Double, b: Double, background: Color) {
        self.id = id; enName = name; arName = ar; self.r = r; self.g = g; self.b = b; self.background = background
    }

    var accent: Color { Color(red: r / 255, green: g / 255, blue: b / 255) }
    var dim: Color { accent.opacity(0.35) }
    var faint: Color { accent.opacity(0.12) }

    static let tron = AppTheme(id: "tron", name: "TRON", ar: "ترون", r: 170, g: 207, b: 209,
                               background: Color(red: 0.02, green: 0.03, blue: 0.05))
    static let crimson = AppTheme(id: "crimson", name: "CRIMSON", ar: "قرمزي", r: 255, g: 45, b: 70,
                                  background: Color(red: 0.03, green: 0.0, blue: 0.01))
    static let matrix = AppTheme(id: "matrix", name: "MATRIX", ar: "ماتريكس", r: 60, g: 255, b: 120,
                                 background: Color(red: 0.0, green: 0.03, blue: 0.01))
    static let amber = AppTheme(id: "amber", name: "AMBER", ar: "كهرماني", r: 255, g: 176, b: 40,
                                background: Color(red: 0.04, green: 0.025, blue: 0.0))
    static let blade = AppTheme(id: "blade", name: "BLADE", ar: "بليد", r: 255, g: 110, b: 220,
                                background: Color(red: 0.03, green: 0.0, blue: 0.04))

    static let all: [AppTheme] = [.tron, .crimson, .matrix, .amber, .blade]

    static func named(_ id: String) -> AppTheme {
        all.first { $0.id == id.lowercased() } ?? .tron
    }
}

/// إعدادات التطبيق المحفوظة على الجهاز.
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    private let d = UserDefaults.standard

    @Published var themeID: String { didSet { d.set(themeID, forKey: "theme") } }
    @Published var sounds: Bool { didSet { d.set(sounds, forKey: "sounds") } }
    @Published var haptics: Bool { didSet { d.set(haptics, forKey: "haptics") } }
    @Published var bootAnimation: Bool { didSet { d.set(bootAnimation, forKey: "bootAnimation") } }
    @Published var systemKeyboard: Bool { didSet { d.set(systemKeyboard, forKey: "systemKeyboard") } }
    @Published var showMapLocation: Bool { didSet { d.set(showMapLocation, forKey: "showMapLocation") } }
    @Published var homePage: String { didSet { d.set(homePage, forKey: "homePage") } }
    /// لغة الواجهة: system (تتبع لغة الجهاز) أو ar أو en.
    @Published var language: String { didSet { d.set(language, forKey: "language") } }

    private init() {
        let d = UserDefaults.standard
        d.register(defaults: ["theme": "tron", "sounds": true, "haptics": true, "bootAnimation": true,
                              "systemKeyboard": false, "showMapLocation": true,
                              "homePage": "https://duckduckgo.com"])
        themeID = d.string(forKey: "theme") ?? "tron"
        sounds = d.bool(forKey: "sounds")
        haptics = d.bool(forKey: "haptics")
        bootAnimation = d.bool(forKey: "bootAnimation")
        systemKeyboard = d.bool(forKey: "systemKeyboard")
        showMapLocation = d.bool(forKey: "showMapLocation")
        homePage = d.string(forKey: "homePage") ?? "https://duckduckgo.com"
        language = d.string(forKey: "language") ?? "system"
    }

    /// هل الواجهة بالعربية الآن.
    var arabic: Bool {
        switch language {
        case "ar": return true
        case "en": return false
        default: return (Locale.preferredLanguages.first ?? "en").hasPrefix("ar")
        }
    }

    var theme: AppTheme { AppTheme.named(themeID) }
}

/// نص الواجهة باللغة المختارة: الإنجليزي أولًا ثم العربي.
func tr(_ en: String, _ ar: String) -> String { AppSettings.shared.arabic ? ar : en }

/// هل يبدأ النص بحرف عربي (لمحاذاة أسطر الطرفية من اليمين).
/// تباعد الحروف للعناوين اللاتينية فقط؛ مع العربية يقطع اتصال الحروف فيُلغى.
func hudTracking(_ s: String, _ value: CGFloat) -> CGFloat {
    s.unicodeScalars.contains { (0x0600...0x06FF).contains($0.value) || (0x0750...0x077F).contains($0.value) || (0xFB50...0xFEFF).contains($0.value) } ? 0 : value
}

func startsRTL(_ s: String) -> Bool {
    // يُنظر لأول حرف غير المسافات فقط، حتى لا تنقلب أسطر مثل شعار sysinfo التي تبدأ برموز
    guard let u = s.unicodeScalars.first(where: { !CharacterSet.whitespaces.contains($0) }) else { return false }
    let v = u.value
    return (0x0600...0x06FF).contains(v) || (0x0750...0x077F).contains(v) || (0xFB50...0xFEFF).contains(v)
}

enum Mono {
    static func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

/// لوحة بإطار رفيع متوهج وعنوان علوي، على طريقة واجهات الخيال العلمي.
struct Panel<Content: View>: View {
    let title: String
    var trailing: String = ""
    @ViewBuilder var content: () -> Content
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        let t = settings.theme
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(title).font(Mono.font(10, .bold)).tracking(hudTracking(title, 1.5))
                Spacer(minLength: 4)
                Text(trailing).font(Mono.font(9)).foregroundStyle(t.accent.opacity(0.6)).lineLimit(1)
            }
            .foregroundStyle(t.accent)
            Rectangle().fill(t.dim).frame(height: 1)
            content()
        }
        .padding(8)
        .background(t.faint.opacity(0.35))
        .overlay(CornerBrackets().stroke(t.accent, lineWidth: 1.5))
        .overlay(RoundedRectangle(cornerRadius: 3).stroke(t.dim, lineWidth: 0.6))
        .shadow(color: t.accent.opacity(0.25), radius: 6)
    }
}

/// زوايا بارزة في أركان اللوحة.
struct CornerBrackets: Shape {
    var length: CGFloat = 10

    func path(in rect: CGRect) -> Path {
        var p = Path()
        let l = min(length, rect.width / 3, rect.height / 3)
        p.move(to: CGPoint(x: rect.minX, y: rect.minY + l)); p.addLine(to: CGPoint(x: rect.minX, y: rect.minY)); p.addLine(to: CGPoint(x: rect.minX + l, y: rect.minY))
        p.move(to: CGPoint(x: rect.maxX - l, y: rect.minY)); p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY)); p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + l))
        p.move(to: CGPoint(x: rect.maxX, y: rect.maxY - l)); p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY)); p.addLine(to: CGPoint(x: rect.maxX - l, y: rect.maxY))
        p.move(to: CGPoint(x: rect.minX + l, y: rect.maxY)); p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY)); p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - l))
        return p
    }
}

/// شريط أفقي بنسبة مئوية.
struct MeterBar: View {
    let value: Double   // من 0 إلى 1
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Rectangle().fill(settings.theme.faint)
                Rectangle().fill(settings.theme.accent)
                    .frame(width: geo.size.width * CGFloat(min(max(value, 0), 1)))
                    .shadow(color: settings.theme.accent.opacity(0.7), radius: 3)
            }
        }
        .frame(height: 4)
    }
}

/// رسم بياني خطي لقيم تاريخية بين 0 و1.
struct LineGraph: Shape {
    let values: [Double]

    func path(in rect: CGRect) -> Path {
        var p = Path()
        guard values.count > 1 else { return p }
        let step = rect.width / CGFloat(values.count - 1)
        for (i, v) in values.enumerated() {
            let pt = CGPoint(x: rect.minX + CGFloat(i) * step,
                             y: rect.maxY - CGFloat(min(max(v, 0), 1)) * rect.height)
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        return p
    }
}

/// زر بنمط الواجهة.
struct HUDButtonStyle: ButtonStyle {
    var active: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        HUDButtonBody(label: configuration.label, active: active, pressed: configuration.isPressed)
    }
}

private struct HUDButtonBody<Label: View>: View {
    let label: Label
    let active: Bool
    let pressed: Bool
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let t = settings.theme
        let lit = active || pressed
        label
            .font(Mono.font(11, .semibold))
            .padding(.horizontal, 8).padding(.vertical, 5)
            .foregroundStyle(lit ? Color.black : t.accent)
            .background(lit ? t.accent : t.faint)
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(t.accent.opacity(0.8), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 3))
            .opacity(isEnabled ? 1 : 0.4)
    }
}

/// خلفية الشبكة الخافتة.
struct GridBackground: View {
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        let t = settings.theme
        ZStack {
            t.background
            Canvas { ctx, size in
                let spacing: CGFloat = 28
                var path = Path()
                var x: CGFloat = 0
                while x < size.width { path.move(to: CGPoint(x: x, y: 0)); path.addLine(to: CGPoint(x: x, y: size.height)); x += spacing }
                var y: CGFloat = 0
                while y < size.height { path.move(to: CGPoint(x: 0, y: y)); path.addLine(to: CGPoint(x: size.width, y: y)); y += spacing }
                ctx.stroke(path, with: .color(t.accent.opacity(0.05)), lineWidth: 0.5)
            }
        }
        .ignoresSafeArea()
    }
}

func formatBytes(_ bytes: Double) -> String {
    let units = ["B", "KB", "MB", "GB", "TB"]
    var v = bytes
    var i = 0
    while v >= 1024 && i < units.count - 1 { v /= 1024; i += 1 }
    return i == 0 ? String(format: "%.0f %@", v, units[i]) : String(format: "%.1f %@", v, units[i])
}

func formatDuration(_ seconds: TimeInterval) -> String {
    let s = Int(seconds)
    let d = s / 86400, h = (s % 86400) / 3600, m = (s % 3600) / 60
    if d > 0 { return String(format: "%dd %02d:%02d", d, h, m) }
    return String(format: "%02d:%02d:%02d", h, m, s % 60)
}
