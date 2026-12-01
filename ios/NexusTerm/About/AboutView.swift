// شاشة «حول التطبيق»: الإصدار ورقم البناء والمطوّر والسياسات والشكر والتراخيص.
import SwiftUI

struct AboutView: View {
    @ObservedObject private var updater = UpdateChecker.shared
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.dismiss) private var dismiss
    @State private var checking = false
    @State private var upToDate = false

    var body: some View {
        Form {
            Section {
                VStack(spacing: 8) {
                    Image(systemName: "terminal").font(.system(size: 44)).foregroundStyle(settings.theme.accent)
                    Text("Nexus Term").font(.title2.bold())
                    Text("مراقب نظام وطرفية بأسلوب الخيال العلمي، مستوحى من eDEX-UI")
                        .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }

            Section("الإصدار") {
                LabeledContent("رقم الإصدار", value: UpdateChecker.currentVersion)
                LabeledContent("رقم البناء", value: "\(UpdateChecker.currentBuild)")
                Button {
                    Task {
                        checking = true
                        upToDate = false
                        UserDefaults.standard.removeObject(forKey: "skippedUpdateTag")
                        await updater.check()
                        checking = false
                        upToDate = updater.available == nil
                    }
                } label: {
                    HStack {
                        Text("التحقق من وجود تحديث")
                        Spacer()
                        if checking { ProgressView() }
                        else if upToDate { Text("الإصدار الحالي هو الأحدث").font(.footnote).foregroundStyle(.secondary) }
                    }
                }
                .disabled(checking)
            }

            Section("المطوّر") {
                Button {
                    Router.shared.showSettings = false
                    if let u = URL(string: "https://github.com/za7ef") { Router.shared.openURL(u, newTab: true) }
                } label: {
                    LabeledContent("GitHub", value: "za7ef")
                }
            }

            Section("السياسات") {
                NavigationLink("سياسة الاستخدام") { PolicyView(policy: .terms) }
                NavigationLink("سياسة الخصوصية") { PolicyView(policy: .privacy) }
            }

            Section {
                ForEach(Credit.all) { c in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(c.name).font(.subheadline.bold())
                        Text(c.detail).font(.footnote).foregroundStyle(.secondary)
                    }
                }
            } header: { Text("الشكر والتراخيص") } footer: {
                Text("Copyright © 2026 za7ef. التطبيق مفتوح المصدر ومرخّص بـ GPL-3.0.")
            }
        }
        .navigationTitle("حول التطبيق")
    }
}

struct Credit: Identifiable {
    let id = UUID()
    let name: String
    let detail: String

    static let all: [Credit] = [
        Credit(name: "eDEX-UI", detail: "الواجهة مستوحاة من مشروع eDEX-UI من تطوير GitSquared، المرخّص بـ GPL-3.0 (المستودع GitSquared/edex-ui). الشيفرة في هذا التطبيق مكتوبة من جديد بلغة Swift."),
        Credit(name: "المؤثرات الصوتية", detail: "أصوات الواجهة مأخوذة دون تعديل من مستودع eDEX-UI، من تأليف IceWolf، وتُوزَّع ضمن المستودع برخصة GPL-3.0."),
        Credit(name: "Natural Earth", detail: "بيانات اليابسة في خريطة العالم الشبكية مولّدة من مجموعة ne_110m_land، وهي ملكية عامة (Public Domain)."),
        Credit(name: "ipwho.is و ipapi.co و ipify", detail: "خدمات عامة لمعرفة العنوان العام وموقعه التقريبي، ولكل خدمة شروطها وسياسة خصوصيتها."),
        Credit(name: "DuckDuckGo", detail: "محرك البحث الافتراضي في المتصفح الداخلي، ويمكن تغيير الصفحة الرئيسية من الإعدادات."),
    ]
}
