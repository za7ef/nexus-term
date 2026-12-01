// التحقق من وجود إصدار أحدث في GitHub عند تشغيل التطبيق، وعرض «تحديث جديد متوفر».
import Foundation
import SwiftUI

struct AppRelease: Identifiable, Equatable {
    let id: String          // وسم الإصدار، مثل v0.2.0-b12
    let version: String     // رقم الإصدار التسويقي
    let build: Int          // رقم البناء
    let notes: String
    let url: URL
}

@MainActor
final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker()
    static let repo = "za7ef/nexus-term"

    @Published var available: AppRelease?

    static var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    }
    static var currentBuild: Int {
        Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "") ?? 0
    }

    private struct GHRelease: Decodable {
        let tag_name: String
        let body: String?
        let html_url: String
        let draft: Bool
        let prerelease: Bool
    }

    /// يحلّل وسمًا بصيغة v<الإصدار>-b<البناء>، ويُرجع nil لأي وسم آخر (غير إصدارات التطبيق).
    nonisolated static func parse(tag: String) -> (version: String, build: Int)? {
        guard tag.hasPrefix("v"), let r = tag.range(of: "-b", options: .backwards) else { return nil }
        let version = String(tag[tag.index(after: tag.startIndex)..<r.lowerBound])
        guard !version.isEmpty, let build = Int(tag[r.upperBound...]) else { return nil }
        return (version, build)
    }

    func check() async {
        guard let url = URL(string: "https://api.github.com/repos/\(Self.repo)/releases?per_page=20") else { return }
        var req = URLRequest(url: url)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.timeoutInterval = 20
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let list = try? JSONDecoder().decode([GHRelease].self, from: data) else { return }

        let newest = list
            .filter { !$0.draft && !$0.prerelease }
            .compactMap { r -> AppRelease? in
                guard let p = Self.parse(tag: r.tag_name), let u = URL(string: r.html_url) else { return nil }
                return AppRelease(id: r.tag_name, version: p.version, build: p.build,
                                  notes: (r.body ?? "").trimmingCharacters(in: .whitespacesAndNewlines), url: u)
            }
            .max { $0.build < $1.build }

        guard let newest, newest.build > Self.currentBuild else { return }
        if UserDefaults.standard.string(forKey: "skippedUpdateTag") == newest.id { return }
        available = newest
    }

    func dismiss() { available = nil }

    func later() {
        if let a = available { UserDefaults.standard.set(a.id, forKey: "skippedUpdateTag") }
        available = nil
    }
}

struct UpdateSheet: View {
    let release: AppRelease
    let onLater: () -> Void
    let onUpdate: () -> Void
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        let t = settings.theme
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(tr("New update available", "تحديث جديد متوفر")).font(Mono.font(18, .bold)).shadow(color: t.accent.opacity(0.6), radius: 4)
                    Text(tr("Version \(release.version) (Build \(release.build))", "الإصدار \(release.version) (بناء \(release.build))"))
                        .font(Mono.font(12)).foregroundStyle(t.accent.opacity(0.7))
                    HUDSection(title: tr("What's new", "ما الجديد")) {
                        Text(release.notes.isEmpty ? tr("No notes for this release.", "لا توجد ملاحظات لهذا الإصدار.") : release.notes)
                            .font(Mono.font(12))
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .foregroundStyle(t.accent)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
            }
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 12) {
                    Button { onLater() } label: { Text(tr("Later", "لاحقًا")).frame(maxWidth: .infinity) }
                        .buttonStyle(HUDButtonStyle())
                    // صفحة الإصدار تُفتح في المتصفح الداخلي للتطبيق
                    Button {
                        onUpdate()
                        Router.shared.openURL(release.url, newTab: true)
                    } label: { Text(tr("Update", "تحديث")).frame(maxWidth: .infinity) }
                        .buttonStyle(HUDButtonStyle(active: true))
                }
                .padding(14)
                .background(t.background)
            }
            .hudScreen(tr("UPDATE", "تحديث"))
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(t.background)
    }
}
