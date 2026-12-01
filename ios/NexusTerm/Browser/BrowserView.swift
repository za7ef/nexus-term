// واجهة المتصفح الداخلي: شريط التبويبات، شريط العنوان، أزرار التنقل، وقائمة التنزيلات.
import SwiftUI
import WebKit

struct WebViewHost: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.backgroundColor = .black
        attach(webView, to: container)
        return container
    }

    func updateUIView(_ container: UIView, context: Context) {
        if webView.superview !== container {
            container.subviews.forEach { $0.removeFromSuperview() }
            attach(webView, to: container)
        }
    }

    private func attach(_ web: WKWebView, to container: UIView) {
        web.removeFromSuperview()
        web.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(web)
        NSLayoutConstraint.activate([
            web.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            web.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            web.topAnchor.constraint(equalTo: container.topAnchor),
            web.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
    }
}

struct BrowserView: View {
    @ObservedObject var store = BrowserStore.shared
    @EnvironmentObject private var settings: AppSettings
    @State private var showDownloads = false

    var body: some View {
        let t = settings.theme
        VStack(spacing: 6) {
            tabStrip
            if let tab = store.selected {
                BrowserTabView(tab: tab)
                    .id(tab.id)
            } else {
                Spacer()
                Text(tr("NO TABS", "لا توجد تبويبات")).font(Mono.font(12)).foregroundStyle(t.dim)
                Spacer()
            }
        }
        .onAppear { store.ensureTab() }
        .sheet(isPresented: $showDownloads) {
            DownloadsSheet().environmentObject(settings)
                .presentationBackground(settings.theme.background)
        }
    }

    private var tabStrip: some View {
        let t = settings.theme
        return HStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(store.tabs) { tab in
                        TabChip(tab: tab, selected: tab.id == store.selected?.id,
                                onSelect: { store.selectedID = tab.id; SoundFX.shared.play(.folder, volume: 0.5) },
                                onClose: { store.close(tab) })
                    }
                }
            }
            Button { store.addTab(url: URL(string: settings.homePage)) } label: { Image(systemName: "plus") }
                .buttonStyle(HUDButtonStyle())
            Button { showDownloads = true } label: {
                Image(systemName: store.downloads.contains(where: { !$0.finished && $0.failed == nil }) ? "arrow.down.circle.fill" : "arrow.down.circle")
            }
            .buttonStyle(HUDButtonStyle())
        }
        .foregroundStyle(t.accent)
    }
}

private struct TabChip: View {
    @ObservedObject var tab: BrowserTab
    let selected: Bool
    let onSelect: () -> Void
    let onClose: () -> Void
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        let t = settings.theme
        HStack(spacing: 4) {
            Text(tab.title).lineLimit(1).frame(maxWidth: 110, alignment: .leading)
            Button(action: onClose) { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)) }
        }
        .font(Mono.font(10))
        .padding(.horizontal, 8).padding(.vertical, 5)
        .foregroundStyle(selected ? Color.black : t.accent)
        .background(selected ? t.accent : t.faint)
        .overlay(RoundedRectangle(cornerRadius: 3).stroke(t.dim, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 3))
        .onTapGesture(perform: onSelect)
    }
}

private struct BrowserTabView: View {
    @ObservedObject var tab: BrowserTab
    @EnvironmentObject private var settings: AppSettings
    @State private var address = ""
    @State private var addressFocused = false

    var body: some View {
        let t = settings.theme
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                Button { tab.webView.goBack() } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(HUDButtonStyle()).disabled(!tab.canGoBack).opacity(tab.canGoBack ? 1 : 0.4)
                Button { tab.webView.goForward() } label: { Image(systemName: "chevron.right") }
                    .buttonStyle(HUDButtonStyle()).disabled(!tab.canGoForward).opacity(tab.canGoForward ? 1 : 0.4)
                AppTextField(text: $address, placeholder: tr("URL OR SEARCH", "رابط أو بحث"), keyboardType: .webSearch, returnKey: .go,
                             focused: $addressFocused) {
                    if let u = BrowserStore.urlFromInput(address) { tab.load(u) }
                    addressFocused = false
                }
                    .frame(height: 18)
                    .padding(.horizontal, 8).padding(.vertical, 6)
                    .background(t.faint)
                    .overlay(RoundedRectangle(cornerRadius: 3).stroke(addressFocused ? t.accent : t.dim, lineWidth: 1))
                Button {
                    if tab.isLoading { tab.webView.stopLoading() } else { tab.webView.reload() }
                } label: { Image(systemName: tab.isLoading ? "xmark" : "arrow.clockwise") }
                    .buttonStyle(HUDButtonStyle())
            }
            if tab.isLoading {
                MeterBar(value: tab.progress)
            }
            if let msg = tab.blockedMessage {
                Text(msg).font(Mono.font(10)).foregroundStyle(t.accent)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            WebViewHost(webView: tab.webView)
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(t.dim, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 3))
        }
        .onAppear { address = tab.url?.absoluteString ?? "" }
        .onChange(of: tab.url) { _, newValue in
            if !addressFocused { address = newValue?.absoluteString ?? "" }
        }
        // نوافذ alert وconfirm من الصفحة بنمط الواجهة بدل التنبيه الرمادي
        .overlay {
            if let d = tab.dialog {
                HUDDialog(title: tab.url?.host ?? tr("PAGE", "الصفحة")) {
                    ScrollView {
                        Text(d.message).font(Mono.font(12)).foregroundStyle(t.accent)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 220)
                    HStack(spacing: 10) {
                        if d.isConfirm {
                            Button { tab.dialog = nil; d.respond(false) } label: { Text(tr("Cancel", "إلغاء")).frame(maxWidth: .infinity) }
                                .buttonStyle(HUDButtonStyle())
                        }
                        Button { tab.dialog = nil; d.respond(true) } label: { Text(tr("OK", "موافق")).frame(maxWidth: .infinity) }
                            .buttonStyle(HUDButtonStyle(active: true))
                    }
                }
            }
        }
    }
}

private struct DownloadsSheet: View {
    @ObservedObject var store = BrowserStore.shared
    @ObservedObject var router = Router.shared
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let t = settings.theme
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        Button(tr("Clear finished", "مسح المكتملة")) { store.clearFinishedDownloads() }
                            .buttonStyle(HUDButtonStyle())
                        Button(tr("Open folder", "فتح المجلد")) {
                            dismiss()
                            router.openFiles(at: FileStore.shared.downloads)
                        }
                        .buttonStyle(HUDButtonStyle())
                    }
                    HUDSection(title: tr("SESSION", "هذه الجلسة")) {
                        if store.downloads.isEmpty {
                            Text(tr("No downloads in this session.", "لا توجد تنزيلات في هذه الجلسة."))
                                .font(Mono.font(12)).foregroundStyle(t.accent.opacity(0.6))
                        }
                        ForEach(store.downloads) { d in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(d.name).font(Mono.font(12, .semibold)).foregroundStyle(t.accent)
                                if let f = d.failed {
                                    Text(tr("FAILED: ", "فشل: ") + f).font(Mono.font(10)).foregroundStyle(Color(red: 1, green: 0.4, blue: 0.4))
                                } else if d.finished {
                                    Text("/Downloads/\(d.name)").font(Mono.font(10)).foregroundStyle(t.accent.opacity(0.6))
                                } else {
                                    MeterBar(value: d.progress)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                if d.finished, let u = d.destination {
                                    dismiss()
                                    router.preview(u)
                                }
                            }
                            if d.id != store.downloads.last?.id { HUDDivider() }
                        }
                    }
                }
                .padding(14)
            }
            .hudScreen(tr("DOWNLOADS", "التنزيلات"))
            .hudCloseButton(tr("Done", "تم")) { dismiss() }
        }
    }
}
