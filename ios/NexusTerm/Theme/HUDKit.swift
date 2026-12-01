// عناصر الشاشات الفرعية (الإعدادات، حول التطبيق، السياسات، التحديث، المعاينة) بنفس ثيم الواجهة:
// خلفية داكنة، ولوحات بحواف متوهجة، وخط mono، ومفاتيح تشغيل بنمط الواجهة.
import SwiftUI

enum HUDNavButton {
    case none, back, close(String?, () -> Void)
}

/// خلفية الشاشة وهيدر مخصص بثيم التطبيق. شريط التنقل في النظام مخفي، فلا تظهر خلفية
/// الزجاج (Liquid Glass) خلف الأزرار في iOS 26 وما بعده.
struct HUDScreen: ViewModifier {
    let title: String
    let button: HUDNavButton
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        let t = settings.theme
        VStack(spacing: 0) {
            ZStack {
                Text(title).font(Mono.font(13, .bold)).tracking(hudTracking(title, 1.5)).foregroundStyle(t.accent)
                    .shadow(color: t.accent.opacity(0.6), radius: 4)
                    .lineLimit(1)
                    .padding(.horizontal, 70)
                HStack {
                    if case .back = button {
                        Button { dismiss() } label: {
                            Image(systemName: settings.arabic ? "chevron.right" : "chevron.left")
                        }
                        .buttonStyle(HUDButtonStyle())
                        .accessibilityLabel(tr("Back", "رجوع"))
                    }
                    Spacer()
                    if case .close(let label, let action) = button {
                        Button(label ?? tr("Done", "تم"), action: action).buttonStyle(HUDButtonStyle())
                    }
                }
            }
            .frame(height: 44)
            .padding(.horizontal, 12)
            Rectangle().fill(t.dim).frame(height: 1)
            content
                .scrollContentBackground(.hidden)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background { ZStack { t.background; GridBackground().opacity(0.6) }.ignoresSafeArea() }
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden(true)
        .tint(t.accent)
        .foregroundStyle(t.accent)
        .preferredColorScheme(.dark)
    }
}

extension View {
    func hudScreen(_ title: String, _ button: HUDNavButton = .none) -> some View {
        modifier(HUDScreen(title: title, button: button))
    }
}

/// قسم بلوحة متوهجة، مع تذييل اختياري.
struct HUDSection<Content: View>: View {
    let title: String
    var footer: String? = nil
    @ViewBuilder var content: () -> Content
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        let t = settings.theme
        VStack(alignment: .leading, spacing: 6) {
            Panel(title: title) {
                VStack(alignment: .leading, spacing: 10) { content() }
                    .padding(.vertical, 2)
            }
            if let footer {
                Text(footer).font(Mono.font(10)).foregroundStyle(t.accent.opacity(0.6))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }
        }
    }
}

/// مفتاح تشغيل بنمط الواجهة: مستطيل بإطار متوهج ومؤشر مضيء.
struct HUDToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HUDToggleBody(configuration: configuration)
    }
}

private struct HUDToggleBody: View {
    let configuration: ToggleStyleConfiguration
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        let t = settings.theme
        let on = configuration.isOn
        Button {
            withAnimation(.easeOut(duration: 0.15)) { configuration.isOn.toggle() }
            SoundFX.shared.play(on ? .denied : .granted, volume: 0.4)
        } label: {
            HStack {
                configuration.label.font(Mono.font(12)).foregroundStyle(t.accent)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ZStack(alignment: on ? .trailing : .leading) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(on ? t.accent.opacity(0.25) : Color.clear)
                        .overlay(RoundedRectangle(cornerRadius: 3).stroke(on ? t.accent : t.dim, lineWidth: 1))
                    RoundedRectangle(cornerRadius: 2)
                        .fill(on ? t.accent : t.dim)
                        .frame(width: 18, height: 14)
                        .shadow(color: on ? t.accent : .clear, radius: 5)
                        .padding(3)
                }
                .frame(width: 46, height: 22)
                Text(on ? tr("ON", "تشغيل") : tr("OFF", "إيقاف")).font(Mono.font(9, .bold)).foregroundStyle(on ? t.accent : t.dim)
                    .frame(width: 34, alignment: .leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(on ? tr("On", "مفعّل") : tr("Off", "متوقف"))
    }
}

/// سطر «اسم: قيمة».
struct HUDValueRow: View {
    let label: String
    let value: String
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        let t = settings.theme
        HStack {
            Text(label).font(Mono.font(12)).foregroundStyle(t.accent)
            Spacer()
            Text(value).font(Mono.font(12, .semibold)).foregroundStyle(t.accent.opacity(0.75))
        }
    }
}

/// محتوى سطر قابل للضغط بسهم في نهايته.
struct HUDLinkLabel: View {
    let label: String
    var value: String = ""
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        let t = settings.theme
        HStack {
            Text(label).font(Mono.font(12)).foregroundStyle(t.accent)
            Spacer()
            if !value.isEmpty { Text(value).font(Mono.font(12, .semibold)).foregroundStyle(t.accent.opacity(0.75)) }
            Image(systemName: "chevron.forward").font(.system(size: 11, weight: .semibold)).foregroundStyle(t.dim)
        }
        .contentShape(Rectangle())
    }
}

/// فاصل رفيع بين أسطر القسم.
struct HUDDivider: View {
    @EnvironmentObject private var settings: AppSettings
    var body: some View { Rectangle().fill(settings.theme.dim.opacity(0.5)).frame(height: 0.6) }
}
