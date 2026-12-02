// مزودات الذكاء الاصطناعي عبر مفتاح API: Gemini وOpenAI ومزود متوافق مع OpenAI برابط مخصص.
// المفتاح محفوظ في Keychain فقط، ولا يُكتب في الشيفرة ولا في أي سجل. لا تحويل تلقائي لمزود آخر عند الفشل.
import Foundation
import Security

enum AIProvider: String, CaseIterable, Identifiable {
    case device, gemini, openai, custom
    var id: String { rawValue }

    var title: String {
        switch self {
        case .device: return tr("On-device (Apple)", "نموذج الجهاز (أبل)")
        case .gemini: return "Google Gemini"
        case .openai: return "OpenAI"
        case .custom: return tr("OpenAI-compatible (custom URL)", "متوافق مع OpenAI (رابط مخصص)")
        }
    }

    var shortName: String {
        switch self {
        case .device: return tr("on-device", "على الجهاز")
        case .gemini: return "Gemini"
        case .openai: return "OpenAI"
        case .custom: return URL(string: AIConfig.customBaseURL)?.host ?? tr("custom", "مخصص")
        }
    }
}

/// إعدادات المزود والنموذج (المفاتيح في Keychain وليست هنا).
enum AIConfig {
    private static let d = UserDefaults.standard

    static var provider: AIProvider {
        get { AIProvider(rawValue: d.string(forKey: "aiProvider") ?? "") ?? .device }
        set { d.set(newValue.rawValue, forKey: "aiProvider") }
    }

    static func model(for p: AIProvider) -> String { d.string(forKey: "aiModel." + p.rawValue) ?? "" }
    static func setModel(_ m: String, for p: AIProvider) { d.set(m, forKey: "aiModel." + p.rawValue) }

    static var customBaseURL: String {
        get { d.string(forKey: "aiCustomBaseURL") ?? "https://openrouter.ai/api/v1" }
        set { d.set(newValue, forKey: "aiCustomBaseURL") }
    }

    /// اسم المزود والنموذج لرأس نافذة المحادثة.
    static var label: String {
        let p = provider
        if p == .device { return p.shortName }
        let m = model(for: p)
        return m.isEmpty ? p.shortName : "\(p.shortName) · \(m)"
    }
}

enum KeychainStore {
    private static let service = "com.za7ef.nexusterm.ai"

    static func get(_ account: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecReturnData as String: true,
                                kSecMatchLimit as String: kSecMatchLimitOne]
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func set(_ value: String, for account: String) {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                   kSecAttrAccount as String: account]
        SecItemDelete(base as CFDictionary)
        guard !value.isEmpty else { return }
        var add = base
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
    }
}

struct RemoteAIError: Error {
    let message: String
}

struct ChatTurn {
    let fromUser: Bool
    let text: String
}

enum RemoteAI {
    static func key(_ p: AIProvider) -> String { KeychainStore.get("key." + p.rawValue) ?? "" }

    /// سبب عدم الجاهزية (مفتاح أو نموذج ناقص)، أو nil.
    static func notReadyReason(_ p: AIProvider) -> String? {
        if key(p).isEmpty { return tr("No API key for \(p.shortName). Add it in Settings > AI models.", "لا يوجد مفتاح API لـ \(p.shortName). أضفه من الإعدادات ← نماذج الذكاء الاصطناعي.") }
        if AIConfig.model(for: p).isEmpty { return tr("No model selected for \(p.shortName). Pick one in Settings > AI models.", "لم يُختر نموذج لـ \(p.shortName). اختره من الإعدادات ← نماذج الذكاء الاصطناعي.") }
        if p == .custom, URL(string: AIConfig.customBaseURL)?.scheme?.hasPrefix("http") != true {
            return tr("The custom provider URL is invalid.", "رابط المزود المخصص غير صالح.")
        }
        return nil
    }

    private static func openAIBase(_ p: AIProvider) -> String {
        p == .openai ? "https://api.openai.com/v1" : AIConfig.customBaseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
    }

    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral   // لا ذاكرة مؤقتة ولا ملفات تعريف ارتباط
        c.timeoutIntervalForRequest = 60
        return URLSession(configuration: c)
    }()

    // MARK: - قائمة النماذج

    static func listModels(_ p: AIProvider, key: String) async throws -> [String] {
        var req: URLRequest
        switch p {
        case .gemini:
            req = URLRequest(url: URL(string: "https://generativelanguage.googleapis.com/v1beta/models?pageSize=1000")!)
            req.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        case .openai, .custom:
            guard let u = URL(string: openAIBase(p) + "/models") else { throw RemoteAIError(message: tr("Invalid URL.", "رابط غير صالح.")) }
            req = URLRequest(url: u)
            req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        case .device:
            return []
        }
        let (data, resp) = try await perform(req)
        try check(resp, data)
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        if p == .gemini {
            let models = json["models"] as? [[String: Any]] ?? []
            return models.compactMap { m -> String? in
                guard let name = m["name"] as? String,
                      (m["supportedGenerationMethods"] as? [String])?.contains("generateContent") == true else { return nil }
                return name.replacingOccurrences(of: "models/", with: "")
            }.sorted()
        }
        let items = json["data"] as? [[String: Any]] ?? []
        return items.compactMap { $0["id"] as? String }.sorted()
    }

    // MARK: - المحادثة المتدفقة

    static func stream(_ p: AIProvider, history: [ChatTurn], instructions: String,
                       onDelta: @escaping @MainActor (String) -> Void) async throws {
        let key = key(p)
        let model = AIConfig.model(for: p)
        var req: URLRequest
        var body: [String: Any]
        switch p {
        case .gemini:
            let enc = model.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? model
            req = URLRequest(url: URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(enc):streamGenerateContent?alt=sse")!)
            req.setValue(key, forHTTPHeaderField: "x-goog-api-key")
            body = [
                "systemInstruction": ["parts": [["text": instructions]]],
                "contents": history.map { ["role": $0.fromUser ? "user" : "model", "parts": [["text": $0.text]]] },
            ]
        case .openai, .custom:
            guard let u = URL(string: openAIBase(p) + "/chat/completions") else { throw RemoteAIError(message: tr("Invalid URL.", "رابط غير صالح.")) }
            req = URLRequest(url: u)
            req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            var msgs: [[String: String]] = [["role": "system", "content": instructions]]
            msgs += history.map { ["role": $0.fromUser ? "user" : "assistant", "content": $0.text] }
            body = ["model": model, "messages": msgs, "stream": true]
        case .device:
            return
        }
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let bytes: URLSession.AsyncBytes
        let resp: URLResponse
        do {
            (bytes, resp) = try await session.bytes(for: req)
        } catch {
            throw networkError(error)
        }
        if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            var data = Data()
            for try await b in bytes { data.append(b); if data.count > 64_000 { break } }
            try check(resp, data)
        }
        do {
            for try await line in bytes.lines {
                try Task.checkCancellation()
                guard line.hasPrefix("data:") else { continue }
                let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                if payload == "[DONE]" { break }
                guard let obj = (try? JSONSerialization.jsonObject(with: Data(payload.utf8))) as? [String: Any] else { continue }
                if let e = obj["error"] as? [String: Any] {
                    throw RemoteAIError(message: (e["message"] as? String) ?? tr("Provider error.", "خطأ من المزود."))
                }
                var piece = ""
                if p == .gemini {
                    let cands = obj["candidates"] as? [[String: Any]] ?? []
                    let parts = ((cands.first?["content"] as? [String: Any])?["parts"] as? [[String: Any]]) ?? []
                    piece = parts.compactMap { ($0["thought"] as? Bool) == true ? nil : $0["text"] as? String }.joined()
                    if piece.isEmpty, let reason = cands.first?["finishReason"] as? String, reason == "SAFETY" {
                        throw RemoteAIError(message: tr("The provider blocked this reply (safety).", "حجب المزود هذا الرد (أمان)."))
                    }
                } else {
                    let choices = obj["choices"] as? [[String: Any]] ?? []
                    piece = ((choices.first?["delta"] as? [String: Any])?["content"] as? String) ?? ""
                }
                if !piece.isEmpty { await onDelta(piece) }
            }
        } catch let e as RemoteAIError {
            throw e
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw networkError(error)
        }
    }

    // MARK: - الأخطاء

    private static func perform(_ req: URLRequest) async throws -> (Data, URLResponse) {
        do { return try await session.data(for: req) } catch { throw networkError(error) }
    }

    private static func networkError(_ error: Error) -> Error {
        if error is CancellationError { return error }
        if let u = error as? URLError {
            if u.code == .cancelled { return CancellationError() }
            switch u.code {
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed:
                return RemoteAIError(message: tr("No internet connection.", "لا يوجد اتصال بالإنترنت."))
            case .timedOut:
                return RemoteAIError(message: tr("The provider took too long to respond.", "تأخر رد المزود كثيرًا."))
            case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
                return RemoteAIError(message: tr("Can't reach the provider. Check the URL or the connection.", "تعذّر الوصول للمزود. تحقّق من الرابط أو الاتصال."))
            default: break
            }
        }
        return RemoteAIError(message: tr("Network error: ", "خطأ في الشبكة: ") + error.localizedDescription)
    }

    private static func check(_ resp: URLResponse, _ data: Data) throws {
        guard let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) else { return }
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let err = json?["error"] as? [String: Any]
        var detail = (err?["message"] as? String) ?? ""
        if detail.count > 200 { detail = String(detail.prefix(200)) + "…" }
        let status = (err?["status"] as? String) ?? ""
        let text: String
        switch http.statusCode {
        case 401, 403:
            text = tr("The API key is wrong or not allowed.", "مفتاح API غير صحيح أو غير مصرّح له.")
        case 400 where detail.lowercased().contains("api key") || status == "INVALID_ARGUMENT" && detail.lowercased().contains("key"):
            text = tr("The API key is wrong.", "مفتاح API غير صحيح.")
        case 429:
            text = tr("Usage limit or quota reached for this key. Try later or check the plan.", "وصل المفتاح لحد الاستخدام أو الحصة. أعد المحاولة لاحقًا أو تحقّق من الخطة.")
        case 404:
            text = tr("Model or URL not found.", "النموذج أو الرابط غير موجود.")
        case 500...599:
            text = tr("The provider has a server problem (\(http.statusCode)).", "مشكلة في خادم المزود (\(http.statusCode)).")
        default:
            text = tr("Request failed (\(http.statusCode)).", "فشل الطلب (\(http.statusCode)).")
        }
        throw RemoteAIError(message: detail.isEmpty ? text : text + " — " + detail)
    }
}
