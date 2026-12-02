// قسم «نماذج الذكاء الاصطناعي» في الإعدادات: المزود، والمفتاح (Keychain)، والرابط المخصص، واختيار النموذج.
import SwiftUI

struct AISettingsSection: View {
    @EnvironmentObject private var settings: AppSettings
    @AppStorage("aiProvider") private var providerRaw = "device"
    @AppStorage("aiModelChange") private var modelStamp = 0.0
    @State private var keyText = ""
    @State private var urlText = AIConfig.customBaseURL
    @State private var models: [String] = []
    @State private var filter = ""
    @State private var status: (ok: Bool, text: String)?
    @State private var working = false
    @State private var showModels = false

    private var provider: AIProvider { AIProvider(rawValue: providerRaw) ?? .device }

    var body: some View {
        let t = settings.theme
        HUDSection(title: tr("AI MODELS", "نماذج الذكاء الاصطناعي"), footer: footer) {
            ForEach(AIProvider.allCases) { p in
                Button { select(p) } label: {
                    HStack {
                        Text(p.title).font(Mono.font(12, .semibold))
                        Spacer()
                        if provider == p { Text(tr("[ ACTIVE ]", "[ مفعّل ]")).font(Mono.font(10, .bold)) }
                    }
                    .foregroundStyle(t.accent)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            if provider != .device {
                HUDDivider()
                if provider == .custom {
                    Text(tr("Base URL (OpenAI-compatible)", "الرابط الأساسي (متوافق مع OpenAI)")).font(Mono.font(10)).foregroundStyle(t.accent.opacity(0.7))
                    field(AppTextField(text: $urlText, placeholder: "https://openrouter.ai/api/v1", fontSize: 12, keyboardType: .URL,
                                       onSubmit: { AIConfig.customBaseURL = urlText }))
                    Text(tr("e.g. OpenRouter https://openrouter.ai/api/v1 , Groq https://api.groq.com/openai/v1",
                            "مثل OpenRouter https://openrouter.ai/api/v1 أو Groq https://api.groq.com/openai/v1"))
                        .font(Mono.font(9)).foregroundStyle(t.accent.opacity(0.5))
                }
                Text(tr("API key (stored in Keychain)", "مفتاح API (محفوظ في Keychain)")).font(Mono.font(10)).foregroundStyle(t.accent.opacity(0.7))
                field(AppTextField(text: $keyText, placeholder: RemoteAI.key(provider).isEmpty ? tr("paste key", "الصق المفتاح") : "••••••••  " + tr("(saved)", "(محفوظ)"),
                                   fontSize: 12, secure: true, onSubmit: saveKey))
                HStack(spacing: 8) {
                    Button(tr("Save key", "حفظ المفتاح")) { saveKey() }.buttonStyle(HUDButtonStyle())
                        .disabled(keyText.isEmpty)
                    Button(tr("Test connection", "اختبار الاتصال")) { test() }.buttonStyle(HUDButtonStyle())
                        .disabled(working)
                    if !RemoteAI.key(provider).isEmpty {
                        Button(tr("Delete", "حذف")) {
                            KeychainStore.set("", for: "key." + provider.rawValue)
                            status = (true, tr("Key deleted.", "حُذف المفتاح."))
                            models = []
                            modelStamp = Date().timeIntervalSince1970
                        }
                        .buttonStyle(HUDButtonStyle())
                    }
                }
                if working { Text(tr("Connecting…", "جارٍ الاتصال…")).font(Mono.font(10)).foregroundStyle(t.accent.opacity(0.7)) }
                if let status {
                    Text(status.text).font(Mono.font(10))
                        .foregroundStyle(status.ok ? t.accent : Color(red: 1, green: 0.4, blue: 0.4))
                }

                HUDDivider()
                HStack {
                    Text(tr("Model", "النموذج")).font(Mono.font(12, .semibold))
                    Spacer()
                    Text(currentModel.isEmpty ? tr("not selected", "غير مختار") : currentModel)
                        .font(Mono.font(11)).lineLimit(1).truncationMode(.middle)
                }
                .foregroundStyle(t.accent)
                Button(models.isEmpty ? tr("Load models from the provider", "جلب النماذج من المزود") : (showModels ? tr("Hide list", "إخفاء القائمة") : tr("Show list", "عرض القائمة"))) {
                    if models.isEmpty { test() } else { showModels.toggle() }
                }
                .buttonStyle(HUDButtonStyle())
                .disabled(working)
                if showModels && !models.isEmpty {
                    field(AppTextField(text: $filter, placeholder: tr("filter", "تصفية"), fontSize: 12))
                    ScrollView {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(models.filter { filter.isEmpty || $0.localizedCaseInsensitiveContains(filter) }, id: \.self) { m in
                                Button {
                                    AIConfig.setModel(m, for: provider)
                                    modelStamp = Date().timeIntervalSince1970
                                    resetChats()
                                    showModels = false
                                } label: {
                                    Text(m).font(Mono.font(11, m == currentModel ? .bold : .regular))
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.vertical, 4).padding(.horizontal, 4)
                                        .foregroundStyle(m == currentModel ? Color.black : t.accent)
                                        .background(m == currentModel ? t.accent : Color.clear)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .frame(maxHeight: 220)
                }
            }
        }
        .onAppear { urlText = AIConfig.customBaseURL }
    }

    private var currentModel: String {
        _ = modelStamp
        return AIConfig.model(for: provider)
    }

    private var footer: String {
        provider == .device
            ? tr("Apple's on-device model: free, offline, needs Apple Intelligence on iOS 26 or later.",
                 "نموذج أبل على الجهاز: مجاني وبدون إنترنت، ويحتاج Apple Intelligence على iOS 26 أو أحدث.")
            : tr("Messages in the AI chat are sent to the selected provider and handled under its privacy policy. If it fails, the reason is shown and no other model is used.",
                 "رسائل محادثة الذكاء الاصطناعي تُرسل للمزود المختار وتخضع لسياسة خصوصيته. عند الفشل يظهر السبب ولا يُستخدم أي نموذج آخر.")
    }

    private func field<V: View>(_ v: V) -> some View {
        v.frame(height: 22)
            .padding(.horizontal, 8).padding(.vertical, 5)
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(settings.theme.dim, lineWidth: 1))
            .environment(\.layoutDirection, .leftToRight)
    }

    private func select(_ p: AIProvider) {
        providerRaw = p.rawValue
        AIConfig.provider = p
        keyText = ""
        models = []
        status = nil
        showModels = false
        resetChats()
        SoundFX.shared.play(.granted, volume: 0.5)
    }

    private func resetChats() {
        TerminalAI.shared.resetChat()
        TerminalAI.shared.resetWindow()
    }

    private func saveKey() {
        let k = keyText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !k.isEmpty else { return }
        KeychainStore.set(k, for: "key." + provider.rawValue)
        keyText = ""
        status = (true, tr("Key saved.", "حُفظ المفتاح."))
        modelStamp = Date().timeIntervalSince1970
        test()
    }

    /// يختبر المفتاح بجلب قائمة النماذج.
    private func test() {
        if provider == .custom { AIConfig.customBaseURL = urlText.trimmingCharacters(in: .whitespaces) }
        let p = provider
        let k = RemoteAI.key(p)
        guard !k.isEmpty else { status = (false, tr("Add the API key first.", "أضف مفتاح API أولًا.")); return }
        working = true
        status = nil
        Task { @MainActor in
            do {
                let list = try await RemoteAI.listModels(p, key: k)
                models = list
                showModels = true
                status = (true, tr("Connected. \(list.count) models available.", "تم الاتصال. \(list.count) نموذج متاح."))
                SoundFX.shared.play(.granted, volume: 0.5)
            } catch let e as RemoteAIError {
                status = (false, e.message)
                SoundFX.shared.play(.error, volume: 0.4)
            } catch {
                status = (false, error.localizedDescription)
            }
            working = false
        }
    }
}
