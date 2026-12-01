// الإعدادات: الثيم، الأصوات والاهتزاز، الإقلاع، الكيبورد، الخريطة، المتصفح، وحول التطبيق.
import SwiftUI
import WebKit

struct SettingsView: View {
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.dismiss) private var dismiss
    @State private var clearedData = false

    var body: some View {
        NavigationStack {
            Form {
                Section("THEME") {
                    ForEach(AppTheme.all) { theme in
                        Button {
                            settings.themeID = theme.id
                            SoundFX.shared.play(.theme, volume: 0.6)
                        } label: {
                            HStack {
                                Circle().fill(theme.accent).frame(width: 14, height: 14)
                                    .shadow(color: theme.accent, radius: 4)
                                Text(theme.name).font(Mono.font(14, .semibold)).foregroundStyle(theme.accent)
                                Spacer()
                                if settings.themeID == theme.id { Image(systemName: "checkmark").foregroundStyle(theme.accent) }
                            }
                        }
                    }
                }

                Section {
                    Toggle("أصوات الواجهة", isOn: $settings.sounds)
                    Toggle("الاهتزاز عند الكتابة", isOn: $settings.haptics)
                    Toggle("شاشة الإقلاع", isOn: $settings.bootAnimation)
                } header: { Text("المؤثرات") } footer: {
                    Text("الأصوات تتبع زر الصامت في الجهاز.")
                }

                Section {
                    Toggle("استخدام كيبورد الجهاز", isOn: $settings.systemKeyboard)
                } header: { Text("الكيبورد") } footer: {
                    Text("عند التفعيل يُخفى الكيبورد الظاهر على الشاشة، وتُستخدم لوحة مفاتيح iOS للكتابة في الطرفية.")
                }

                Section {
                    Toggle("إظهار الموقع على الخريطة", isOn: $settings.showMapLocation)
                } header: { Text("الخريطة") } footer: {
                    Text("يُطلب الموقع التقريبي من العنوان العام عبر خدمة خارجية، دون صلاحية الموقع في الجهاز.")
                }

                Section {
                    TextField("https://", text: $settings.homePage)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    Button(role: .destructive) {
                        WKWebsiteDataStore.default().removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
                                                                modifiedSince: .distantPast) {
                            clearedData = true
                        }
                    } label: {
                        HStack {
                            Text("مسح بيانات التصفح")
                            Spacer()
                            if clearedData { Image(systemName: "checkmark") }
                        }
                    }
                } header: { Text("المتصفح") } footer: {
                    Text("الصفحة الرئيسية للتبويبات الجديدة. مسح البيانات يحذف ملفات تعريف الارتباط والذاكرة المؤقتة لكل المواقع.")
                }

                Section {
                    NavigationLink("حول التطبيق") { AboutView() }
                }
            }
            .navigationTitle("الإعدادات")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("تم") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .tint(settings.theme.accent)
    }
}
