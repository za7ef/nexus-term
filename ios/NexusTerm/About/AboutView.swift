// شاشة «حول التطبيق»: الإصدار ورقم البناء والمطوّر والسياسات والشكر والتراخيص.
import SwiftUI

struct AboutView: View {
    @ObservedObject private var updater = UpdateChecker.shared
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.dismiss) private var dismiss
    @State private var checking = false
    @State private var upToDate = false

    var body: some View {
        let t = settings.theme
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(spacing: 8) {
                    Image(systemName: "terminal").font(.system(size: 44)).foregroundStyle(t.accent)
                        .shadow(color: t.accent, radius: 8)
                    Text("NEXUS TERM").font(Mono.font(20, .bold)).tracking(3)
                    Text(tr("Sci-fi system monitor and terminal, inspired by eDEX-UI", "مراقب نظام وطرفية بأسلوب الخيال العلمي، مستوحى من eDEX-UI"))
                        .font(Mono.font(11)).foregroundStyle(t.accent.opacity(0.7)).multilineTextAlignment(.center)
                }
                .foregroundStyle(t.accent)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)

                HUDSection(title: tr("VERSION", "الإصدار")) {
                    HUDValueRow(label: tr("Version", "رقم الإصدار"), value: UpdateChecker.currentVersion)
                    HUDDivider()
                    HUDValueRow(label: tr("Build", "رقم البناء"), value: "\(UpdateChecker.currentBuild)")
                    HUDDivider()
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
                            Text(tr("Check for updates", "التحقق من وجود تحديث")).font(Mono.font(12))
                            Spacer()
                            if checking { ProgressView().tint(t.accent) }
                            else if upToDate { Text(tr("Up to date", "الإصدار الحالي هو الأحدث")).font(Mono.font(10)).foregroundStyle(t.accent.opacity(0.7)) }
                        }
                        .foregroundStyle(t.accent)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(checking)
                }

                HUDSection(title: tr("DEVELOPER", "المطوّر")) {
                    Button {
                        Router.shared.showSettings = false
                        if let u = URL(string: "https://github.com/za7ef") { Router.shared.openURL(u, newTab: true) }
                    } label: {
                        HUDLinkLabel(label: "GitHub", value: "za7ef")
                    }
                    .buttonStyle(.plain)
                }

                HUDSection(title: tr("POLICIES", "السياسات")) {
                    NavigationLink { PolicyView(policy: .terms) } label: { HUDLinkLabel(label: Policy.terms.title) }
                        .buttonStyle(.plain)
                    HUDDivider()
                    NavigationLink { PolicyView(policy: .privacy) } label: { HUDLinkLabel(label: Policy.privacy.title) }
                        .buttonStyle(.plain)
                }

                HUDSection(title: tr("CREDITS & LICENSES", "الشكر والتراخيص"), footer: tr("Copyright © 2026 za7ef. Open source, licensed under GPL-3.0.", "Copyright © 2026 za7ef. التطبيق مفتوح المصدر ومرخّص بـ GPL-3.0.")) {
                    ForEach(Credit.all()) { c in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(c.name).font(Mono.font(12, .bold))
                            Text(c.detail).font(Mono.font(11)).foregroundStyle(t.accent.opacity(0.7))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            .padding(14)
        }
        .hudScreen(tr("ABOUT", "حول التطبيق"), .back)
    }
}

struct Credit: Identifiable {
    let id = UUID()
    let name: String
    let detail: String

    static func all() -> [Credit] { [
        Credit(name: "eDEX-UI", detail: tr("The interface is inspired by eDEX-UI by GitSquared, licensed under GPL-3.0 (repository GitSquared/edex-ui). The code in this app is rewritten from scratch in Swift.",
                                           "الواجهة مستوحاة من مشروع eDEX-UI من تطوير GitSquared، المرخّص بـ GPL-3.0 (المستودع GitSquared/edex-ui). الشيفرة في هذا التطبيق مكتوبة من جديد بلغة Swift.")),
        Credit(name: tr("Sound effects", "المؤثرات الصوتية"), detail: tr("Interface sounds are taken unmodified from the eDEX-UI repository, made by IceWolf, and distributed in that repository under GPL-3.0.",
                                                                       "أصوات الواجهة مأخوذة دون تعديل من مستودع eDEX-UI، من تأليف IceWolf، وتُوزَّع ضمن المستودع برخصة GPL-3.0.")),
        Credit(name: "Natural Earth", detail: tr("Land data for the world grid map is generated from the ne_110m_land set, which is in the public domain.",
                                                 "بيانات اليابسة في خريطة العالم الشبكية مولّدة من مجموعة ne_110m_land، وهي ملكية عامة (Public Domain).")),
        Credit(name: "ipwho.is, ipapi.co, ipify", detail: tr("Public services used to find the public IP and its approximate location. Each has its own terms and privacy policy.",
                                                           "خدمات عامة لمعرفة العنوان العام وموقعه التقريبي، ولكل خدمة شروطها وسياسة خصوصيتها.")),
        Credit(name: "DuckDuckGo", detail: tr("Default search engine in the built-in browser. The home page can be changed in Settings.",
                                              "محرك البحث الافتراضي في المتصفح الداخلي، ويمكن تغيير الصفحة الرئيسية من الإعدادات.")),
    ] }
}
