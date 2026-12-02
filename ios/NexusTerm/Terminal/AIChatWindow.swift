// نافذة محادثة الذكاء الاصطناعي العائمة (أمر ai): فقاعات رسائل، ورد متدفق، وسجل محفوظ، ومحادثة جديدة.
import SwiftUI

struct ChatMessage: Identifiable, Codable, Equatable {
    var id = UUID()
    let fromUser: Bool
    var text: String
    var isError = false
}

@MainActor
final class AIChat: ObservableObject {
    static let shared = AIChat()

    @Published var visible = false
    @Published var minimized = false
    @Published private(set) var messages: [ChatMessage] = []
    @Published private(set) var busy = false
    @Published var draft = ""
    private var task: Task<Void, Never>?
    private let key = "aiChatHistory"

    private init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode([ChatMessage].self, from: data) {
            messages = saved
        }
    }

    func open(asking question: String? = nil) {
        visible = true
        minimized = false
        SoundFX.shared.play(.expand, volume: 0.5)
        if let q = question, !q.isEmpty { send(q) }
    }

    func send(_ raw: String? = nil) {
        let text = (raw ?? draft).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !busy else { return }
        if raw == nil { draft = "" }
        messages.append(ChatMessage(fromUser: true, text: text))
        let reply = ChatMessage(fromUser: false, text: "")
        messages.append(reply)
        busy = true
        SoundFX.shared.play(.stdin, volume: 0.4)
        task = Task { @MainActor in
            let failure = await TerminalAI.shared.ask(text, keepContext: true, window: true) { full in
                self.update(reply.id) { $0.text = full }
                SoundFX.shared.play(.stdout, volume: 0.25, minInterval: 0.06)
            }
            switch failure {
            case .none: break
            case .unavailable(let r)?, .failed(let r)?:
                if r == "^C" {
                    self.update(reply.id) { if $0.text.isEmpty { $0.text = tr("(stopped)", "(أُوقف)") } }
                } else {
                    self.update(reply.id) { $0.text = r; $0.isError = true }
                    SoundFX.shared.play(.error, volume: 0.4)
                }
            }
            self.busy = false
            self.task = nil
            self.save()
        }
    }

    func stop() { task?.cancel() }

    func newChat() {
        stop()
        messages = []
        TerminalAI.shared.resetWindow()
        save()
        SoundFX.shared.play(.folder, volume: 0.5)
    }

    func close() { stop(); visible = false }

    private func update(_ id: UUID, _ change: (inout ChatMessage) -> Void) {
        guard let i = messages.firstIndex(where: { $0.id == id }) else { return }
        change(&messages[i])
    }

    private func save() {
        let keep = Array(messages.suffix(200))
        if let data = try? JSONEncoder().encode(keep) { UserDefaults.standard.set(data, forKey: key) }
    }
}

struct AIChatOverlay: View {
    @ObservedObject private var chat = AIChat.shared
    @AppStorage("aiProvider") private var providerRaw = "device"
    @AppStorage("aiModelChange") private var modelStamp = 0.0
    @EnvironmentObject private var settings: AppSettings
    @State private var center: CGPoint?
    @State private var size = CGSize(width: 340, height: 420)
    @State private var dragStart: CGPoint?
    @State private var resizeStart: CGSize?
    @State private var focused = false

    var body: some View {
        GeometryReader { geo in
            if chat.visible {
                let b = geo.size
                let s = chat.minimized ? CGSize(width: min(240, b.width - 16), height: 44) : clamp(size, b)
                let c = clampCenter(center ?? CGPoint(x: b.width / 2, y: s.height / 2 + 50), s, b)
                Group {
                    if chat.minimized { mini(s, b) } else { window(s, b) }
                }
                .frame(width: s.width, height: s.height)
                .position(c)
                .transition(.scale(scale: 0.9).combined(with: .opacity))
                .onAppear { if center == nil { center = c } }
            }
        }
        .animation(.easeOut(duration: 0.18), value: chat.minimized)
        .animation(.easeOut(duration: 0.18), value: chat.visible)
        // طبقة النوافذ بإحداثيات LTR ثابتة حتى يتبع السحب الإصبع في الواجهة العربية؛ المحتوى يرجع لاتجاه اللغة
        .environment(\.layoutDirection, .leftToRight)
    }

    private func clamp(_ s: CGSize, _ b: CGSize) -> CGSize {
        CGSize(width: min(max(s.width, 260), b.width - 8), height: min(max(s.height, 240), b.height - 8))
    }

    private func clampCenter(_ c: CGPoint, _ s: CGSize, _ b: CGSize) -> CGPoint {
        CGPoint(x: min(max(c.x, s.width / 2 + 4), b.width - s.width / 2 - 4),
                y: min(max(c.y, s.height / 2 + 4), b.height - s.height / 2 - 4))
    }

    private func move(_ s: CGSize, _ b: CGSize) -> some Gesture {
        DragGesture(coordinateSpace: .global)
            .onChanged { g in
                let start = dragStart ?? clampCenter(center ?? .zero, s, b)
                if dragStart == nil { dragStart = start }
                center = clampCenter(CGPoint(x: start.x + g.translation.width, y: start.y + g.translation.height), s, b)
            }
            .onEnded { _ in dragStart = nil }
    }

    private func frame<V: View>(_ v: V) -> some View {
        let t = settings.theme
        return v
            .environment(\.layoutDirection, settings.arabic ? .rightToLeft : .leftToRight)
            .background(t.background.opacity(0.94))
            .overlay(CornerBrackets().stroke(t.accent, lineWidth: 1.5))
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(t.dim, lineWidth: 0.6))
            .shadow(color: t.accent.opacity(0.45), radius: 12)
    }

    private func mini(_ s: CGSize, _ b: CGSize) -> some View {
        let t = settings.theme
        return frame(HStack(spacing: 8) {
            Image(systemName: "sparkles").foregroundStyle(t.accent)
            Text(tr("AI CHAT", "محادثة AI")).font(Mono.font(10, .bold)).foregroundStyle(t.accent)
            if chat.busy { Text("…").foregroundStyle(t.accent) }
            Spacer(minLength: 2)
            Button { chat.minimized = false } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }
                .buttonStyle(HUDButtonStyle())
                .accessibilityLabel(tr("Expand", "تكبير"))
        }
        .padding(.horizontal, 8)
        .frame(width: s.width, height: s.height))
        .gesture(move(s, b))
    }

    private func window(_ s: CGSize, _ b: CGSize) -> some View {
        let t = settings.theme
        return frame(VStack(spacing: 6) {
            HStack(spacing: 6) {
                Text(tr("AI CHAT", "محادثة AI")).font(Mono.font(10, .bold)).tracking(hudTracking(tr("AI CHAT", "محادثة AI"), 1.5))
                Text(AIConfig.label).font(Mono.font(9)).foregroundStyle(t.accent.opacity(0.6)).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 4)
                Button { chat.newChat() } label: { Image(systemName: "square.and.pencil").frame(width: 12, height: 10) }
                    .buttonStyle(HUDButtonStyle())
                    .accessibilityLabel(tr("New chat", "محادثة جديدة"))
                Button { chat.minimized = true; focused = false } label: { Image(systemName: "minus").frame(width: 12, height: 10) }
                    .buttonStyle(HUDButtonStyle())
                    .accessibilityLabel(tr("Minimize", "تصغير"))
                Button { chat.close(); focused = false } label: { Image(systemName: "xmark").frame(width: 12, height: 10) }
                    .buttonStyle(HUDButtonStyle())
                    .accessibilityLabel(tr("Close", "إغلاق"))
            }
            .foregroundStyle(t.accent)
            .contentShape(Rectangle())
            .gesture(move(s, b))
            Rectangle().fill(t.dim).frame(height: 1)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 8) {
                        if chat.messages.isEmpty {
                            Text(AIConfig.provider == .device
                                 ? tr("Ask anything. Runs on Apple's on-device model, offline.", "اسأل أي شيء. يعمل بنموذج أبل على الجهاز بدون إنترنت.")
                                 : tr("Ask anything. Messages are sent to ", "اسأل أي شيء. الرسائل تُرسل إلى ") + AIConfig.label)
                                .font(Mono.font(11)).foregroundStyle(t.accent.opacity(0.6))
                                .multilineTextAlignment(.center).padding(.top, 20)
                        }
                        ForEach(chat.messages) { m in bubble(m).id(m.id) }
                    }
                    .padding(.vertical, 4)
                }
                .onChange(of: chat.messages) { _, list in
                    if let last = list.last { proxy.scrollTo(last.id, anchor: .bottom) }
                }
                .onAppear { if let last = chat.messages.last { proxy.scrollTo(last.id, anchor: .bottom) } }
            }

            HStack(spacing: 6) {
                AppTextField(text: $chat.draft, placeholder: tr("Message", "رسالة"), fontSize: 13, returnKey: .send,
                             focused: $focused, onSubmit: { chat.send() })
                    .frame(height: 22)
                    .padding(.horizontal, 8).padding(.vertical, 5)
                    .overlay(RoundedRectangle(cornerRadius: 3).stroke(t.dim, lineWidth: 1))
                if chat.busy {
                    Button { chat.stop() } label: { Image(systemName: "stop.fill") }
                        .buttonStyle(HUDButtonStyle(active: true))
                        .accessibilityLabel(tr("Stop", "إيقاف"))
                } else {
                    Button { chat.send() } label: { Image(systemName: "arrow.up") }
                        .buttonStyle(HUDButtonStyle(active: true))
                        .disabled(chat.draft.trimmingCharacters(in: .whitespaces).isEmpty)
                        .accessibilityLabel(tr("Send", "إرسال"))
                }
            }
        }
        .padding(.horizontal, 8).padding(.top, 8).padding(.bottom, 18)   // شريط سفلي خاص بمقبض تغيير الحجم
        .frame(width: s.width, height: s.height))
        .overlay(alignment: .bottomTrailing) { resizeHandle(s, b).offset(x: 5, y: 5) }   // المقبض على الحافة خارج منطقة الأزرار
    }

    private func bubble(_ m: ChatMessage) -> some View {
        let t = settings.theme
        let rtl = startsRTL(m.text)
        return HStack {
            if m.fromUser { Spacer(minLength: 30) }
            Group {
                if m.text.isEmpty && !m.fromUser {
                    Text("▍").opacity(0.8)
                } else {
                    Text(m.text)
                }
            }
            .font(Mono.font(12))
            .multilineTextAlignment(rtl ? .trailing : .leading)
            .environment(\.layoutDirection, rtl ? .rightToLeft : .leftToRight)
            .textSelection(.enabled)
            .padding(.horizontal, 9).padding(.vertical, 6)
            .foregroundStyle(m.fromUser ? Color.black : (m.isError ? Color(red: 1, green: 0.4, blue: 0.4) : t.accent))
            .background(m.fromUser ? t.accent : t.faint)
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(m.fromUser ? Color.clear : t.dim, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .shadow(color: m.fromUser ? t.accent.opacity(0.5) : .clear, radius: 4)
            if !m.fromUser { Spacer(minLength: 30) }
        }
    }

    private func resizeHandle(_ s: CGSize, _ b: CGSize) -> some View {
        let t = settings.theme
        return Image(systemName: "arrow.down.right.and.arrow.up.left")
            .rotationEffect(.degrees(90))
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(t.accent.opacity(0.8))
            .frame(width: 18, height: 18)
            .contentShape(Rectangle())
            .gesture(DragGesture(coordinateSpace: .global)
                .onChanged { g in
                    let start = resizeStart ?? s
                    if resizeStart == nil { resizeStart = start; dragStart = clampCenter(center ?? .zero, s, b) }
                    let ns = clamp(CGSize(width: start.width + g.translation.width, height: start.height + g.translation.height), b)
                    size = ns
                    if let c0 = dragStart {
                        center = CGPoint(x: c0.x - start.width / 2 + ns.width / 2, y: c0.y - start.height / 2 + ns.height / 2)
                    }
                }
                .onEnded { _ in resizeStart = nil; dragStart = nil })
    }
}
