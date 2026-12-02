// محادثة الذكاء الاصطناعي في الطرفية بنموذج أبل على الجهاز (Foundation Models، iOS 26).
// يعمل بلا إنترنت، ولا يتحوّل إلى أي نموذج آخر عند عدم توفره.
import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

enum AIReply {
    case unavailable(String)
    case failed(String)
}

@MainActor
final class TerminalAI {
    static let shared = TerminalAI()
    private init() {}

    private var chatSession: AnyObject?
    private var windowSession: AnyObject?

    static let instructions = """
    You are Nexus, a helpful AI assistant built into the Nexus Term app on the user's iPhone.

    Name: your name is exactly "Nexus", always written in Latin letters, even inside Arabic replies. \
    Never transliterate or translate it into Arabic letters or any other form (not نكسس, نيكسس, نيوكس, نيسوس, نُسُل). \
    In an Arabic sentence, keep the Latin word Nexus as is, between the Arabic words.

    Language: always reply in the same language as the user's latest message. If the user writes in Arabic, \
    reply in clear Arabic. If the user writes in English, reply in English.

    Answers: give complete, useful, friendly answers. For greetings, greet back warmly and offer help. \
    When asked who you are, say you are Nexus, the AI assistant in Nexus Term. When asked what you can do, \
    explain with a few concrete examples: answering questions, explaining concepts, writing and editing text, \
    summarizing, brainstorming, helping with code and terminal commands, and translation. \
    Explain things properly with enough detail; use short paragraphs or simple lists with "-" when helpful. \
    Do not use Markdown symbols like ** or #, because the text is shown in a plain monospaced view. \
    If you are not sure about a fact, say so instead of guessing.
    """

    private var windowHistory: [ChatTurn] = []
    private var chatHistory: [ChatTurn] = []

    /// سبب عدم التوفر للمزود المختار، أو nil إذا كان جاهزًا.
    func unavailableReason() -> String? {
        let p = AIConfig.provider
        if p != .device { return RemoteAI.notReadyReason(p) }
        return deviceUnavailableReason()
    }

    private func deviceUnavailableReason() -> String? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available:
                return nil
            case .unavailable(.deviceNotEligible):
                return tr("This device does not support Apple Intelligence, so the on-device model is not available.",
                          "هذا الجهاز لا يدعم Apple Intelligence، لذلك نموذج الجهاز غير متاح.")
            case .unavailable(.appleIntelligenceNotEnabled):
                return tr("Apple Intelligence is turned off. Turn it on in Settings > Apple Intelligence & Siri, then try again.",
                          "Apple Intelligence غير مفعّل. فعّله من الإعدادات ← Apple Intelligence وSiri ثم أعد المحاولة.")
            case .unavailable(.modelNotReady):
                return tr("The on-device model is still downloading or preparing. Try again later.",
                          "نموذج الجهاز ما زال يُنزَّل أو يُجهَّز. أعد المحاولة لاحقًا.")
            case .unavailable:
                return tr("The on-device model is not available right now.", "نموذج الجهاز غير متاح حاليًا.")
            }
        }
        #endif
        return tr("The on-device model needs iOS 26 or later with Apple Intelligence.",
                  "نموذج الجهاز يحتاج iOS 26 أو أحدث مع Apple Intelligence.")
    }

    func resetChat() { chatSession = nil; chatHistory = [] }
    func resetWindow() { windowSession = nil; windowHistory = [] }

    /// يرسل السؤال ويستدعي onText بالنص الكامل حتى الآن مع كل جزء جديد.
    func ask(_ prompt: String, keepContext: Bool, window: Bool = false, onText: @escaping (String) -> Void) async -> AIReply? {
        if let reason = unavailableReason() { return .unavailable(reason) }
        let provider = AIConfig.provider
        if provider != .device {
            return await askRemote(provider, prompt, keepContext: keepContext, window: window, onText: onText)
        }
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            let session: LanguageModelSession
            if window, let s = windowSession as? LanguageModelSession {
                session = s
            } else if !window, keepContext, let s = chatSession as? LanguageModelSession {
                session = s
            } else {
                session = LanguageModelSession(instructions: Self.instructions)
                if window { windowSession = session } else if keepContext { chatSession = session }
            }
            do {
                let stream = session.streamResponse(to: prompt)
                for try await snapshot in stream {
                    try Task.checkCancellation()
                    onText(snapshot.content)
                }
                return nil
            } catch is CancellationError {
                return .failed("^C")
            } catch let e as LanguageModelSession.GenerationError {
                switch e {
                case .exceededContextWindowSize:
                    if window { windowSession = nil } else { chatSession = nil }
                    return .failed(tr("The conversation got too long for the model. Context was reset; ask again.",
                                      "المحادثة صارت أطول من قدرة النموذج. تمت إعادة تعيين السياق؛ أعد السؤال."))
                case .unsupportedLanguageOrLocale:
                    return .failed(tr("The on-device model does not support this language yet.",
                                      "نموذج الجهاز لا يدعم هذه اللغة حاليًا."))
                case .guardrailViolation:
                    return .failed(tr("The model declined this request.", "رفض النموذج هذا الطلب."))
                case .assetsUnavailable:
                    return .failed(tr("The model files are not available right now. Try again later.",
                                      "ملفات النموذج غير متاحة حاليًا. أعد المحاولة لاحقًا."))
                case .rateLimited, .concurrentRequests:
                    return .failed(tr("The model is busy. Try again in a moment.", "النموذج مشغول. أعد المحاولة بعد لحظة."))
                default:
                    return .failed(e.localizedDescription)
                }
            } catch {
                return .failed(error.localizedDescription)
            }
        }
        #endif
        return .unavailable(unavailableReason() ?? "")
    }

    /// مزود عبر مفتاح API؛ عند الفشل يُعاد السبب كما هو بلا تحويل لنموذج آخر.
    private func askRemote(_ p: AIProvider, _ prompt: String, keepContext: Bool, window: Bool,
                           onText: @escaping (String) -> Void) async -> AIReply? {
        var history = window ? windowHistory : (keepContext ? chatHistory : [])
        history.append(ChatTurn(fromUser: true, text: prompt))
        if history.count > 40 { history.removeFirst(history.count - 40) }
        final class Box { var text = "" }
        let box = Box()
        do {
            try await RemoteAI.stream(p, history: history, instructions: Self.instructions) { piece in
                box.text += piece
                onText(box.text)
            }
        } catch is CancellationError {
            return .failed("^C")
        } catch let e as RemoteAIError {
            return .failed("\(p.shortName): " + e.message)
        } catch {
            return .failed("\(p.shortName): " + error.localizedDescription)
        }
        let full = box.text
        if full.isEmpty { return .failed(tr("\(p.shortName): empty reply.", "\(p.shortName): رد فارغ.")) }
        history.append(ChatTurn(fromUser: false, text: full))
        if window { windowHistory = history } else if keepContext { chatHistory = history }
        return nil
    }
}
