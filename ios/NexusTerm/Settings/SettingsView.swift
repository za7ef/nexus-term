// الإعدادات: الثيم، الأصوات والاهتزاز، الإقلاع، الكيبورد، الخريطة، المتصفح، وحول التطبيق.
import SwiftUI
import WebKit

struct SettingsView: View {
    @AppStorage(WebKeyboard.disabledKey) private var webSystemKeyboard = false
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.dismiss) private var dismiss
    @State private var clearedData = false

    var body: some View {
        let t = settings.theme
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HUDSection(title: tr("THEME", "الثيم")) {
                        ForEach(AppTheme.all) { theme in
                            Button {
                                settings.themeID = theme.id
                                SoundFX.shared.play(.theme, volume: 0.6)
                            } label: {
                                HStack {
                                    Circle().fill(theme.accent).frame(width: 12, height: 12)
                                        .shadow(color: theme.accent, radius: 4)
                                    Text(theme.name).font(Mono.font(13, .semibold)).foregroundStyle(theme.accent)
                                    Spacer()
                                    if settings.themeID == theme.id {
                                        Text(tr("[ ACTIVE ]", "[ مفعّل ]")).font(Mono.font(10, .bold)).foregroundStyle(theme.accent)
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    HUDSection(title: tr("LANGUAGE", "اللغة"), footer: tr("Default follows the device language.", "الافتراضي يتبع لغة الجهاز.")) {
                        ForEach([("system", "System (device)", "لغة الجهاز"), ("ar", "العربية", "العربية"), ("en", "English", "English")], id: \.0) { opt in
                            Button {
                                settings.language = opt.0
                                FileStore.shared.refreshReadme()
                                SoundFX.shared.play(.granted, volume: 0.5)
                            } label: {
                                HStack {
                                    Text(tr(opt.1, opt.2)).font(Mono.font(13, .semibold))
                                    Spacer()
                                    if settings.language == opt.0 {
                                        Text(tr("[ ACTIVE ]", "[ مفعّل ]")).font(Mono.font(10, .bold))
                                    }
                                }
                                .foregroundStyle(t.accent)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    AISettingsSection()

                    HUDSection(title: tr("EFFECTS", "المؤثرات"), footer: tr("Sounds follow the device silent switch.", "الأصوات تتبع زر الصامت في الجهاز.")) {
                        Toggle(tr("Interface sounds", "أصوات الواجهة"), isOn: $settings.sounds)
                        HUDDivider()
                        Toggle(tr("Haptics when typing", "الاهتزاز عند الكتابة"), isOn: $settings.haptics)
                        HUDDivider()
                        Toggle(tr("Boot screen", "شاشة الإقلاع"), isOn: $settings.bootAnimation)
                    }

                    HUDSection(title: tr("KEYBOARD", "الكيبورد"),
                               footer: tr("The app keyboard (Arabic and English) is used everywhere: the terminal, the address bar, web page fields, the text editor and name fields. When enabled, the iOS keyboard is used in all of these places instead.",
                                          "كيبورد التطبيق (بالعربي والإنجليزي) يُستخدم في كل مكان: الطرفية، وشريط العنوان، وحقول صفحات الويب، ومحرر النصوص، وحقول الأسماء. عند التفعيل تُستخدم لوحة مفاتيح iOS بدلًا منه في كل هذه الأماكن.")) {
                        Toggle(tr("Use device keyboard", "استخدام كيبورد الجهاز"), isOn: $settings.systemKeyboard)
                            .onChange(of: settings.systemKeyboard) { _, _ in UIResponder.current?.reloadInputViews() }
                        if !settings.systemKeyboard {
                            Toggle(tr("Device keyboard in web pages", "كيبورد الجهاز في صفحات الويب"), isOn: $webSystemKeyboard)
                        }
                    }

                    HUDSection(title: tr("MAP", "الخريطة"), footer: tr("The approximate location is requested from the public IP through an external service, without device location permission.", "يُطلب الموقع التقريبي من العنوان العام عبر خدمة خارجية، دون صلاحية الموقع في الجهاز.")) {
                        Toggle(tr("Show location on map", "إظهار الموقع على الخريطة"), isOn: $settings.showMapLocation)
                    }

                    HUDSection(title: tr("BROWSER", "المتصفح"), footer: tr("Home page for new tabs. Clearing data deletes cookies and cache for all sites.", "الصفحة الرئيسية للتبويبات الجديدة. مسح البيانات يحذف ملفات تعريف الارتباط والذاكرة المؤقتة لكل المواقع.")) {
                        AppTextField(text: $settings.homePage, placeholder: "https://", fontSize: 13, keyboardType: .URL)
                            .frame(height: 22)
                            .padding(.horizontal, 8).padding(.vertical, 5)
                            .background(t.faint)
                            .overlay(RoundedRectangle(cornerRadius: 3).stroke(t.dim, lineWidth: 1))
                        Button {
                            WKWebsiteDataStore.default().removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
                                                                    modifiedSince: .distantPast) {
                                clearedData = true
                                SoundFX.shared.play(.granted, volume: 0.5)
                            }
                        } label: {
                            HStack {
                                Text(tr("Clear browsing data", "مسح بيانات التصفح")).font(Mono.font(12))
                                Spacer()
                                if clearedData { Text(tr("DONE", "تم")).font(Mono.font(10, .bold)) }
                            }
                            .foregroundStyle(Color(red: 1, green: 0.4, blue: 0.4))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }

                    HUDSection(title: tr("SYSTEM", "النظام")) {
                        NavigationLink { AboutView() } label: { HUDLinkLabel(label: tr("About", "حول التطبيق"), value: "v\(UpdateChecker.currentVersion)") }
                            .buttonStyle(.plain)
                    }
                }
                .toggleStyle(HUDToggleStyle())
                .padding(14)
            }
            .hudScreen(tr("SETTINGS", "الإعدادات"), .close(nil) { dismiss() })
        }
    }
}
